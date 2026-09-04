#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage: iisu-run-exe /path/to/program.exe [args...]

Runs a Windows x86-64 .exe without always needing Wine. Managed .NET assemblies
are executed natively with Mono so no Windows compatibility process is loaded;
true Win32/WPF payloads are run through Wine (an API layer on the same x86-64
hardware, not CPU emulation).
EOF
}

if [[ $# -lt 1 ]]; then
  usage
  exit 64
fi

exe_path="$1"
shift

if [[ ! -f "${exe_path}" ]]; then
  echo "Windows executable not found: ${exe_path}" >&2
  exit 66
fi

if ! command -v mono >/dev/null 2>&1 && ! command -v wine >/dev/null 2>&1; then
  echo "Neither mono nor wine is installed. Install the iiSU OS Windows compatibility package set." >&2
  exit 69
fi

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

if command -v mono >/dev/null 2>&1 && can_run_managed_native "${exe_path}"; then
  echo "Running managed .NET payload natively with Mono: ${exe_path}" >&2
  exec mono "${exe_path}" "$@"
fi

if ! command -v wine >/dev/null 2>&1; then
  echo "Wine is not installed. Install the iiSU OS Windows compatibility package set." >&2
  exit 69
fi

export WINEPREFIX="${IISU_WINEPREFIX:-${HOME}/.local/share/iisu-os/wineprefix}"
mkdir -p "$(dirname "${WINEPREFIX}")"

exec wine "${exe_path}" "$@"
