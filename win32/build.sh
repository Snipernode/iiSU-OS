#!/usr/bin/env bash
# Build the Win32 runtime without make.
#
# Useful where make is unavailable, and it is how M0 was first built: with a
# self-contained toolchain on a machine that had no system compiler.
#
#   CC="zig cc" bash build.sh
#   IISU_CC=/opt/toolchain/bin/gcc bash build.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${HERE}/build"
OUT="${BUILD_DIR}/iisu-win32"

if [[ -n "${IISU_CC:-}" ]]; then
  read -r -a CC_CMD <<<"${IISU_CC}"
elif [[ -n "${CC:-}" ]]; then
  read -r -a CC_CMD <<<"${CC}"
elif command -v cc >/dev/null 2>&1; then
  CC_CMD=(cc)
elif command -v gcc >/dev/null 2>&1; then
  CC_CMD=(gcc)
elif command -v clang >/dev/null 2>&1; then
  CC_CMD=(clang)
elif command -v zig >/dev/null 2>&1; then
  CC_CMD=(zig cc)
else
  cat >&2 <<'EOF'
No C compiler found. Tried cc, gcc, clang and zig.

Set one explicitly, for example:

  CC="zig cc" bash build.sh
  IISU_CC=/usr/bin/gcc-12 bash build.sh

Or install build-essential.
EOF
  exit 1
fi

CFLAGS=(
  -std=c11 -O2 -g
  -Wall -Wextra -Wpedantic -Wshadow -Wvla -Wstrict-prototypes -Werror
  -D_GNU_SOURCE
  "-I${HERE}/src"
)

mkdir -p "${BUILD_DIR}"

printf 'building with: %s\n' "${CC_CMD[*]}"

if [[ "${CC_CMD[0]}" == "zig" ]]; then
  # zig cc does not accept the -std/-Werror spellings identically, but it does
  # accept these, which keeps the warning set strict.
  "${CC_CMD[@]}" cc "${CFLAGS[@]}" -o "${OUT}" \
    "${HERE}/src/main.c" "${HERE}/src/pefile.c" "${HERE}/src/loader.c"
else
  "${CC_CMD[@]}" "${CFLAGS[@]}" -o "${OUT}" \
    "${HERE}/src/main.c" "${HERE}/src/pefile.c" "${HERE}/src/loader.c"
fi

printf 'built %s\n' "${OUT}"
