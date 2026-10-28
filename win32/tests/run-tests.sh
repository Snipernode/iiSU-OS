#!/usr/bin/env bash
# Win32 layer tests. See docs/M0-DESIGN.md for what each stage covers.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WIN32_DIR="${REPO_ROOT}/win32"
FIXTURE_DIR="${WIN32_DIR}/fixtures"
RUNTIME="${IISU_WIN32_RUNTIME:-${WIN32_DIR}/build/iisu-win32}"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

printf '== generating fixtures ==\n'
python3 "${WIN32_DIR}/tools/make-test-pe.py" --outdir "${FIXTURE_DIR}" --verify

if [[ ! -x "${RUNTIME}" ]]; then
  printf '\nSKIP: no runtime built at %s\n' "${RUNTIME}"
  printf 'Build it with: make -C %s\n' "${WIN32_DIR}"
  printf 'Then re-run: %s\n\n' "$0"
  exit 0
fi

printf '\n== running M0 loader tests ==\n'

expect_status() {
  local label="$1" want="$2" want_out="$3"
  shift 3

  # A Unix exit status is only 8 bits wide, so the shell can never report more
  # than 0..255 no matter what the guest returned. Mask the expectation for the
  # same reason rather than comparing a 16-bit value against a truncated one.
  want=$(( want & 0xff ))

  local got=0 out
  out="$("$@" 2>&1)" || got=$?

  if [[ "${got}" -ne "${want}" ]]; then
    fail "${label}: exit ${got}, expected ${want} (raw ${want}). Output: ${out}"
  fi
  if [[ -n "${want_out}" && "${out}" != *"${want_out}"* ]]; then
    fail "${label}: output did not mention '${want_out}'. Got: ${out}"
  fi
  printf 'ok   %s (exit %s)\n' "${label}" "${got}"
}

# The happy path. Return values come from the guest's entry point.
expect_status "returns 42 from entry point" 42 "" \
  "${RUNTIME}" run "${FIXTURE_DIR}/m0-ret42-x64.exe"

# This fixture can only return 0x1234 if DIR64 base relocations were applied.
# Without relocation it faults instead, so this cannot pass by accident.
expect_status "applies DIR64 base relocations" 4660 "" \
  "${RUNTIME}" run "${FIXTURE_DIR}/m0-reloc-x64.exe"

# The run above almost certainly loaded at the image's preferred base, which
# makes delta zero and skips the relocation code entirely. Force the image to be
# based somewhere else so the relocation walk is genuinely executed.
relocated="$(
  IISU_WIN32_AVOID_PREFERRED_BASE=1 "${RUNTIME}" run "${FIXTURE_DIR}/m0-reloc-x64.exe" 2>&1
)" && relocated_status=0 || relocated_status=$?

if [[ "${relocated_status}" -ne $(( 4660 & 0xff )) ]]; then
  fail "relocations when based elsewhere: exit ${relocated_status}, expected $(( 4660 & 0xff )). Output: ${relocated}"
fi
printf 'ok   %s (exit %s)\n' "relocations when based elsewhere" "${relocated_status}"

# A fixture with no relocation table cannot be moved, so asking for a different
# base must fail loudly rather than run at the wrong address.
unrelocated_status=0
IISU_WIN32_AVOID_PREFERRED_BASE=1 "${RUNTIME}" run "${FIXTURE_DIR}/m0-ret42-x64.exe" \
  >/dev/null 2>&1 || unrelocated_status=$?
if [[ "${unrelocated_status}" -ne 65 ]]; then
  fail "moving an image with no relocation table: exit ${unrelocated_status}, expected 65"
fi
printf 'ok   %s (exit %s)\n' "refuses to move an image with no reloc table" "${unrelocated_status}"

# The guest reads from beyond its section's raw data. The tail must read as
# zero, because VirtualSize legitimately exceeds SizeOfRawData.
expect_status "zero-fills an uninitialized section tail" 0 "" \
  "${RUNTIME}" run "${FIXTURE_DIR}/m0-bss-x64.exe"

# Negative fixtures: refuse, do not crash.
expect_status "rejects a 32-bit PE" 65 "32-bit" \
  "${RUNTIME}" run "${FIXTURE_DIR}/m0-pe32-x86.exe"

expect_status "rejects a non-PE file" 65 "not a PE" \
  "${RUNTIME}" run "${FIXTURE_DIR}/m0-badmagic.bin"

expect_status "rejects a missing file" 66 "" \
  "${RUNTIME}" run "${FIXTURE_DIR}/does-not-exist.exe"

printf '\nAll win32 tests passed.\n'
