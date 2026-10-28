#!/usr/bin/env bash
# iisu-launch: unified entry point for launching applications.
#
# Identifies a file, selects a backend, and runs it inside the current display.
# Never runs as root. Installing packages is a separate, explicit step.
set -euo pipefail

IISU_LIB_DIR="${IISU_LIB_DIR:-/usr/lib/iisu}"
IISU_WIN32_RUNNER="${IISU_WIN32_RUNNER:-/usr/local/libexec/iisu-win32}"

EX_UNAVAILABLE=69
EX_USAGE=64
EX_NOFILE=66
EX_NOBACKEND=69

usage() {
  cat >&2 <<'EOF'
Usage: iisu-launch <file> [args...]

Identifies a file by extension and runs it with the matching backend.

  .deb .rpm        install, then launch   (requires root, see iisu-install)
  .AppImage        exec directly
  .sh .run         exec through a shell
  .flatpakref      flatpak run
  .exe             native Win32 layer, when available
  .desktop         exec its Exec= line
  (no extension)   executable file, exec directly

Environment:
  IISU_LIB_DIR          backend scripts, default /usr/lib/iisu
  IISU_WIN32_RUNNER      Win32 runtime entry point
EOF
}

die() {
  local code="$1"
  shift
  printf 'iisu-launch: %s\n' "$*" >&2
  exit "${code}"
}

backend_for() {
  local path="$1"
  local lower_name
  lower_name="$(printf '%s' "${path}" | tr '[:upper:]' '[:lower:]')"

  case "${lower_name}" in
    *.deb|*.rpm)      printf 'package\n' ;;
    *.appimage)       printf 'native\n' ;;
    *.sh|*.run|*.bin) printf 'native\n' ;;
    *.flatpakref)     printf 'flatpak\n' ;;
    *.exe)            printf 'win32\n' ;;
    *.desktop)        printf 'desktop\n' ;;
    *)                printf 'native\n' ;;
  esac
}

run_backend() {
  local name="$1"
  shift

  local script="${IISU_LIB_DIR}/backends/${name}"

  if [[ ! -x "${script}" ]]; then
    return "${EX_NOBACKEND}"
  fi

  "${script}" "$@"
}

main() {
  if [[ $# -lt 1 ]]; then
    usage
    exit "${EX_USAGE}"
  fi

  local target="$1"
  shift

  if [[ "${target}" == "--help" || "${target}" == "-h" ]]; then
    usage
    exit 0
  fi

  if [[ ! -e "${target}" ]]; then
    die "${EX_NOFILE}" "no such file: ${target}"
  fi

  local backend
  backend="$(backend_for "${target}")"

  case "${backend}" in
    package)
      printf 'iisu-launch: %s is a package, not a program.\n' "${target}" >&2
      printf 'Run: sudo iisu-install %s\n' "${target}" >&2
      exit "${EX_UNAVAILABLE}"
      ;;
    win32)
      if [[ ! -x "${IISU_WIN32_RUNNER}" ]]; then
        die "${EX_UNAVAILABLE}" \
          "the native Win32 layer is not built yet. See docs/NATIVE-WIN32-LAYER.md"
      fi
      run_backend win32 "${target}" "$@" || exit $?
      ;;
    *)
      run_backend "${backend}" "${target}" "$@" || exit $?
      ;;
  esac
}

main "$@"
