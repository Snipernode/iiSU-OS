#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAGE_ROOT="${REPO_ROOT}/build/stage-root"

assert_file() {
  local path="$1"

  if [[ ! -f "${path}" ]]; then
    echo "Missing expected file: ${path}" >&2
    exit 1
  fi
}

assert_contains() {
  local path="$1"
  local pattern="$2"

  if ! grep -Fq -- "${pattern}" "${path}"; then
    echo "Expected '${pattern}' in ${path}" >&2
    exit 1
  fi
}

assert_exit() {
  local expected="$1"
  local label="$2"
  shift 2

  local actual=0
  "$@" >/dev/null 2>&1 || actual=$?

  if [[ "${actual}" -ne "${expected}" ]]; then
    echo "Expected exit ${expected} for ${label}, got ${actual}" >&2
    exit 1
  fi
}

case "${STAGE_ROOT}" in
  "${REPO_ROOT}/build/stage-root") ;;
  *)
    echo "Refusing to clean unexpected stage path: ${STAGE_ROOT}" >&2
    exit 1
    ;;
esac

rm -rf "${STAGE_ROOT}"
mkdir -p "${STAGE_ROOT}"

bash -n "${REPO_ROOT}/os/debian/install-iisu-os-lite.sh"
bash -n "${REPO_ROOT}/os/debian/iisu-os-session.sh"
bash -n "${REPO_ROOT}/os/debian/iisu-run-exe.sh"
bash -n "${REPO_ROOT}/os/debian/iisu-launch.sh"
bash -n "${REPO_ROOT}/os/debian/iisu-install.sh"
bash -n "${REPO_ROOT}/os/debian/iisu-library.sh"
bash -n "${REPO_ROOT}/os/debian/iisu-prepare-persistence.sh"
for backend in "${REPO_ROOT}"/os/debian/backends/*; do
  bash -n "${backend}"
done

IISU_OS_ROOT="${STAGE_ROOT}" bash "${REPO_ROOT}/os/debian/install-iisu-os-lite.sh" >/tmp/iisu-os-smoke-install.log

assert_file "${STAGE_ROOT}/opt/iisu-os/shell/index.html"
assert_file "${STAGE_ROOT}/opt/iisu-os/shell/styles.css"
assert_file "${STAGE_ROOT}/opt/iisu-os/shell/app.js"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-os-session"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-run-exe"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-launch"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-install"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-library"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-prepare-persistence"
assert_file "${STAGE_ROOT}/etc/systemd/system/iisu-library.service"
assert_file "${STAGE_ROOT}/usr/lib/iisu/backends/native"
assert_file "${STAGE_ROOT}/usr/lib/iisu/backends/desktop"
assert_file "${STAGE_ROOT}/usr/lib/iisu/backends/flatpak"
assert_file "${STAGE_ROOT}/usr/lib/iisu/backends/win32"
assert_file "${STAGE_ROOT}/usr/share/xsessions/iisu-os.desktop"
assert_file "${STAGE_ROOT}/etc/systemd/system/getty@tty1.service.d/iisu-os-autologin.conf"
assert_file "${STAGE_ROOT}/home/iisu/.bash_profile"

assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/index.html" '<link rel="stylesheet" href="./styles.css">'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/index.html" '<script src="./app.js"></script>'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-os-session" '--kiosk'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-run-exe" 'exec wine'
assert_contains "${STAGE_ROOT}/usr/share/xsessions/iisu-os.desktop" 'Exec=/usr/local/bin/iisu-os-session'
assert_contains "${STAGE_ROOT}/etc/systemd/system/getty@tty1.service.d/iisu-os-autologin.conf" 'ExecStart=-/sbin/agetty --autologin iisu'
assert_contains "${STAGE_ROOT}/home/iisu/.bash_profile" 'startx /usr/local/bin/iisu-os-session'

# live-boot only probes for persistence when the kernel parameter is present
assert_contains "${REPO_ROOT}/os/debian/live-build/auto/config" 'persistence'
assert_contains "${STAGE_ROOT}/etc/systemd/system/iisu-library.service" 'ExecStart=/usr/local/bin/iisu-library'

# iisu-prepare-persistence must be safe by default: it refuses bad input,
# refuses to run unprivileged, and never proceeds without explicit confirmation.
PERSIST="${REPO_ROOT}/os/debian/iisu-prepare-persistence.sh"
ABSENT_DEVICE="${REPO_ROOT}/build/definitely-not-a-device"

assert_exit 0 "prepare-persistence --help" "${PERSIST}" --help
assert_exit 64 "prepare-persistence requires a device" "${PERSIST}"
assert_exit 66 "prepare-persistence rejects a missing device" \
  "${PERSIST}" --device "${ABSENT_DEVICE}"
assert_exit 64 "prepare-persistence rejects an unknown option" "${PERSIST}" --nope
assert_exit 77 "prepare-persistence requires root" "${PERSIST}" --device /dev/null

# Structural check: in main(), the confirmation must be reached before either
# destructive path. Cheaper and more durable than trying to run mkfs here.
confirm_line="$(grep -n '^  confirm$' "${PERSIST}" | cut -d: -f1)"
partition_line="$(grep -n 'do_partition$' "${PERSIST}" | tail -1 | cut -d: -f1)"
image_line="$(grep -n 'do_image$' "${PERSIST}" | tail -1 | cut -d: -f1)"

for pair in "partition:${partition_line}" "image:${image_line}"; do
  name="${pair%%:*}"
  line="${pair##*:}"
  if [[ -z "${confirm_line}" || -z "${line}" ]]; then
    echo "could not locate confirm/${name} in ${PERSIST}" >&2
    exit 1
  fi
  if [[ "${confirm_line}" -ge "${line}" ]]; then
    echo "confirm() is not called before do_${name}() in ${PERSIST}" >&2
    exit 1
  fi
done

# It must also refuse the device the running system booted from.
grep -Fq 'is the device this system booted from' "${PERSIST}"

# the persistence.conf it writes is the one live-boot requires
grep -Fq '/var union' "${PERSIST}"
grep -Fq '/usr union' "${PERSIST}"
grep -Fq '/etc union' "${PERSIST}"
grep -Fq '/home union' "${PERSIST}"

# iisu-launch behaviour, against a scratch workspace
WORK="${REPO_ROOT}/build/launch-test"
rm -rf "${WORK}"
mkdir -p "${WORK}/apps" "${WORK}/media"

printf '#!/bin/sh\nprintf "RAN %%s\\n" "$*"\n' >"${WORK}/media/hello.sh"
chmod +x "${WORK}/media/hello.sh"
: >"${WORK}/media/pkg.deb"
: >"${WORK}/media/fake.exe"

cat >"${WORK}/apps/good.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Good App
Exec=/bin/echo desktop-ran
Categories=Utility;
DESKTOP

cat >"${WORK}/apps/hidden.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Hidden App
NoDisplay=true
Exec=/bin/false
Categories=Utility;
DESKTOP

cat >"${WORK}/apps/folder.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Directory
Name=Not An App
DESKTOP

export IISU_LIB_DIR="${REPO_ROOT}/os/debian"

# Capture output rather than piping, so pipefail does not turn a successful
# grep into a failure when the launcher itself exits non-zero.
out="$("${REPO_ROOT}/os/debian/iisu-launch.sh" "${WORK}/media/hello.sh" a b)"
if [[ "${out}" != "RAN a b" ]]; then
  echo "native backend did not pass arguments through: ${out}" >&2
  exit 1
fi

out="$("${REPO_ROOT}/os/debian/iisu-launch.sh" "${WORK}/apps/good.desktop")"
if [[ "${out}" != "desktop-ran" ]]; then
  echo "desktop backend did not run the Exec= line: ${out}" >&2
  exit 1
fi

out="$("${REPO_ROOT}/os/debian/iisu-launch.sh" "${WORK}/media/pkg.deb" 2>&1 || true)"
if [[ "${out}" != *iisu-install* ]]; then
  echo "iisu-launch should refuse a .deb and point at iisu-install: ${out}" >&2
  exit 1
fi
assert_exit 69 "launch refuses a .deb" \
  "${REPO_ROOT}/os/debian/iisu-launch.sh" "${WORK}/media/pkg.deb"

# the Win32 backend must report that the layer is unbuilt, not pretend to work
assert_exit 69 "launch reports unbuilt win32 layer" \
  "${REPO_ROOT}/os/debian/iisu-launch.sh" "${WORK}/media/fake.exe"

assert_exit 66 "launch rejects a missing file" \
  "${REPO_ROOT}/os/debian/iisu-launch.sh" "${WORK}/media/absent.deb"

# iisu-install must refuse to run unprivileged, and reject non-debs
assert_exit 77 "iisu-install requires root" \
  "${REPO_ROOT}/os/debian/iisu-install.sh" "${WORK}/media/pkg.deb"
assert_exit 65 "iisu-install rejects non-deb" \
  "${REPO_ROOT}/os/debian/iisu-install.sh" "${WORK}/media/hello.sh"

# library index: valid JSON, correct backends, NoDisplay and Type=Directory excluded
IISU_SCAN_DIRS="${WORK}/apps" \
  IISU_MEDIA_DIRS="${WORK}/media" \
  IISU_INDEX_OUT="${WORK}/library.json" \
  IISU_SHELL_INDEX="${WORK}/shell-library.json" \
  "${REPO_ROOT}/os/debian/iisu-library.sh" >/dev/null

# the shell copy must exist, because Chromium on file:// cannot read /var/lib
assert_file "${WORK}/shell-library.json"

python3 - "${WORK}/library.json" "${WORK}/shell-library.json" <<'PY'
import json, sys

with open(sys.argv[1]) as fh:
    data = json.load(fh)

apps = {a["name"]: a for a in data["applications"]}

assert "Good App" in apps, "desktop app missing from index"
assert "Hidden App" not in apps, "NoDisplay app leaked into index"
assert "Not An App" not in apps, "Type=Directory leaked into index"
assert apps["hello"]["backend"] == "native", "wrong backend for .sh"
assert apps["pkg"]["backend"] == "package", "wrong backend for .deb"
assert apps["fake"]["backend"] == "win32", "wrong backend for .exe"

with open(sys.argv[2]) as fh:
    shell_copy = json.load(fh)

assert shell_copy == data, "shell index copy differs from the canonical index"
PY

# Win32 layer sources must all be present. The runtime itself only builds where a C
# compiler exists, so it is exercised by win32/tests/run-tests.sh, not here.
for src in pefile.h pefile.c loader.h loader.c main.c; do
  assert_file "${REPO_ROOT}/win32/src/${src}"
done
assert_file "${REPO_ROOT}/win32/Makefile"
assert_file "${REPO_ROOT}/win32/build.sh"
assert_file "${REPO_ROOT}/win32/tests/run-tests.sh"
assert_file "${REPO_ROOT}/win32/tools/make-test-pe.py"
assert_file "${REPO_ROOT}/win32/docs/M0-DESIGN.md"

# Win32 fixtures must generate and self-verify. They are the M0 test corpus, so
# a silent regression in the generator would invalidate the whole loader suite.
python3 - "${REPO_ROOT}/win32/tools/make-test-pe.py" <<'PY'
import importlib.util
import struct
import sys

spec = importlib.util.spec_from_file_location("makepe", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

cases = [
    ("m0-ret42-x64.exe", module.make_ret42, {}),
    ("m0-reloc-x64.exe", module.make_reloc, {}),
    ("m0-bss-x64.exe", module.make_bss, {}),
    ("m0-pe32-x86.exe", module.make_pe32,
     {"expect_machine": 0x14C, "expect_magic": 0x10B}),
]

for name, builder, expectations in cases:
    problems = module.verify(builder(), **expectations)
    assert not problems, f"{name}: {problems}"

# The bad-magic fixture must be rejected by the verifier, or the loader's
# negative test proves nothing.
assert module.verify(module.make_bad_magic()), \
    "verifier accepted the deliberately malformed fixture"

# The relocation fixture only tests anything if it really relocates the pointer
# at RVA 0x2000. Check the packed encoding directly instead of trusting layout.
data = module.make_reloc()
e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
opt = e_lfanew + 4 + 20
reloc_rva, reloc_size = struct.unpack_from("<II", data, opt + 112 + 5 * 8)
assert reloc_rva and reloc_size, "relocation directory is empty"

opt_size = struct.unpack_from("<H", data, e_lfanew + 4 + 16)[0]
table_at = opt + opt_size
reloc_off = None
for i in range(struct.unpack_from("<H", data, e_lfanew + 4 + 2)[0]):
    entry = table_at + i * 40
    vsz, rva = struct.unpack_from("<II", data, entry + 8)
    raw = struct.unpack_from("<I", data, entry + 20)[0]
    if rva <= reloc_rva < rva + vsz:
        reloc_off = raw + (reloc_rva - rva)

assert reloc_off is not None, "relocation directory is not inside any section"

page, size = struct.unpack_from("<II", data, reloc_off)
assert size == 10, f"expected a single 2-byte entry, block size is {size}"

word = struct.unpack_from("<H", data, reloc_off + 8)[0]
assert word >> 12 == 10, f"expected DIR64 (10), got type {word >> 12}"
target = page + (word & 0xFFF)
assert target == 0x2000, f"relocation targets {target:#x}, expected the .data pointer"

# And the guest code must read that pointer, so the fixture returns 0x1234 only
# when relocation actually happened.
text = data[0x200:0x200 + 13]
assert text[:3] == b"\x48\x8d\x05", "expected lea rax,[rip+disp32]"
assert text[7:10] == b"\x48\x8b\x00", "expected mov rax,[rax]"
assert text[10:12] == b"\x8b\x00", "expected mov eax,[rax]"
assert text[12] == 0xC3, "expected ret"
PY

echo "Smoke test passed. Staged install is at: ${STAGE_ROOT}"
