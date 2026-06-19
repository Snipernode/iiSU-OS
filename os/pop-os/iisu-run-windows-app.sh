#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage: iisu-run-windows-app /path/to/program.exe [args...]

Runs a Windows executable with the default Wine prefix on Pop!_OS.
MSIX/AppX packages are not launched here because they typically require a real
Windows environment; use the VM fallback for those.
EOF
}

if [[ $# -lt 1 ]]; then
  usage
  exit 64
fi

target_path="$1"
shift

if [[ ! -f "${target_path}" ]]; then
  echo "Windows payload not found: ${target_path}" >&2
  exit 66
fi

if ! command -v wine >/dev/null 2>&1; then
  echo "Wine is not installed. Run os/pop-os/install-popos-compat.sh first." >&2
  exit 69
fi

target_name="$(basename "${target_path}")"
target_lower="${target_name,,}"
export WINEPREFIX="${IISU_WINEPREFIX:-${HOME}/.local/share/iisu-os/wineprefix}"
mkdir -p "$(dirname "${WINEPREFIX}")"

case "${target_lower}" in
  *.exe|*.bat|*.cmd|*.com)
    exec wine "${target_path}" "$@"
    ;;
  *.msi)
    exec wine msiexec /i "${target_path}" "$@"
    ;;
  *.appx|*.appxbundle|*.msix|*.msixbundle)
    echo "MSIX/AppX packages should be installed inside the Windows VM fallback." >&2
    exit 78
    ;;
  *)
    echo "Unsupported Windows payload type: ${target_name}" >&2
    exit 65
    ;;
esac
