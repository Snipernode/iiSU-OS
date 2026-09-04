#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage: iisu-run-windows-app /path/to/program.exe [args...]

Runs a Windows executable on Pop!_OS without always needing Wine:

  - Managed .NET assemblies (.exe/.dll) are executed natively with Mono, so no
    Wine process is started and no Windows compatibility process is loaded.
  - .msi packages are extracted with msiextract; if the payload is a managed
    assembly it is run with Mono directly.
  - True Win32/WPF payloads, .bat/.cmd/.com, and MSIX/AppX fall back to Wine or
    the VM fallback as appropriate.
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

target_name="$(basename "${target_path}")"
target_lower="${target_name,,}"
export WINEPREFIX="${IISU_WINEPREFIX:-${HOME}/.local/share/iisu-os/wineprefix}"
mkdir -p "$(dirname "${WINEPREFIX}")"

is_dotnet_assembly() {
  local candidate="$1"

  if ! command -v monodis >/dev/null 2>&1; then
    return 1
  fi

  monodis --assembly "${candidate}" >/dev/null 2>&1
}

uses_wpf() {
  local candidate="$1"

  # WPF (PresentationFramework / System.Xaml) requires the Windows
  # Presentation Framework stack, which Mono cannot host. Route these to Wine.
  tr -d '\0' < "${candidate}" 2>/dev/null \
    | grep -qaE 'PresentationFramework|System\.Xaml' 2>/dev/null
}

can_run_managed_native() {
  local candidate="$1"

  if ! is_dotnet_assembly "${candidate}"; then
    return 1
  fi

  if uses_wpf "${candidate}"; then
    return 1
  fi

  return 0
}

run_managed_native() {
  local payload="$1"

  if ! command -v mono >/dev/null 2>&1; then
    echo "Managed .NET payload detected, but mono is not installed." >&2
    echo "Run os/pop-os/install-popos-compat.sh (or install mono-runtime)." >&2
    return 69
  fi

  echo "Running managed .NET payload natively with Mono: ${payload}" >&2
  exec mono "${payload}" "$@"
}

require_wine() {
  if ! command -v wine >/dev/null 2>&1; then
    echo "Wine is not installed. Run os/pop-os/install-popos-compat.sh first." >&2
    exit 69
  fi
}

case "${target_lower}" in
  *.dll)
    if can_run_managed_native "${target_path}"; then
      run_managed_native "${target_path}" "$@"
    fi
    require_wine
    exec wine "${target_path}" "$@"
    ;;
  *.exe)
    if can_run_managed_native "${target_path}"; then
      run_managed_native "${target_path}" "$@"
    fi
    require_wine
    exec wine "${target_path}" "$@"
    ;;
  *.msi)
    if command -v msiextract >/dev/null 2>&1; then
      msi_dir="${TMPDIR:-/tmp}/iisu-msi-$$"
      mkdir -p "${msi_dir}"
      if msiextract -C "${msi_dir}" "${target_path}" >/dev/null 2>&1; then
        managed_entry="$(find "${msi_dir}" -maxdepth 3 -type f \( -iname '*.exe' -o -iname '*.dll' \) -print -quit 2>/dev/null)"
        if [[ -n "${managed_entry}" ]] && can_run_managed_native "${managed_entry}"; then
          echo "MSI extracted with msiextract; running managed payload natively." >&2
          run_managed_native "${managed_entry}" "$@"
        fi
        echo "MSI extracted with msiextract to ${msi_dir}." >&2
        echo "Using Wine for full MSI install semantics." >&2
      fi
      rm -rf "${msi_dir}"
    fi
    require_wine
    exec wine msiexec /i "${target_path}" "$@"
    ;;
  *.bat|*.cmd|*.com)
    require_wine
    exec wine "${target_path}" "$@"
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
