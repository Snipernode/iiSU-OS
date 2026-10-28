#!/usr/bin/env bash
# iisu-install: install a package, then report how to launch it.
#
# Separate from iisu-launch on purpose. Launching an application never needs
# root; installing one does. Keeping them apart means the kiosk shell can launch
# without any privileged helper, and the privileged path is a single auditable
# script rather than a general-purpose root shell.
set -euo pipefail

EX_USAGE=64
EX_NOFILE=66
EX_NOTPKG=65
EX_NOTROOT=77

usage() {
  cat >&2 <<'EOF'
Usage: sudo iisu-install <package.deb>

Installs a Debian package, resolves dependencies, runs its maintainer scripts,
then lists the desktop entries it registered.

This needs root. Launching an already-installed application does not; use
iisu-launch for that.

Note: a live ISO has no writable system filesystem. Until a persistent
partition exists, installing to the running image is not possible and this
command will fail. See docs/PLATFORM-SCOPE.md.
EOF
}

die() {
  local code="$1"
  shift
  printf 'iisu-install: %s\n' "$*" >&2
  exit "${code}"
}

main() {
  if [[ $# -ne 1 ]]; then
    usage
    exit "${EX_USAGE}"
  fi

  local pkg="$1"

  if [[ ! -f "${pkg}" ]]; then
    die "${EX_NOFILE}" "no such file: ${pkg}"
  fi

  case "${pkg}" in
    *.deb) ;;
    *) die "${EX_NOTPKG}" "not a .deb package: ${pkg}" ;;
  esac

  if [[ "${EUID}" -ne 0 ]]; then
    die "${EX_NOTROOT}" "must run as root. Try: sudo iisu-install ${pkg}"
  fi

  local abs
  abs="$(readlink -f "${pkg}")"

  # Record what is registered before install, so the diff is meaningful.
  local before
  before="$(mktemp)"
  after="$(mktemp)"
  trap 'rm -f "${before}" "${after}"' EXIT
  ls -1 /usr/share/applications/ 2>/dev/null | sort >"${before}" || true

  # apt, not dpkg -i: only apt resolves Depends from the archive.
  if command -v apt-get >/dev/null 2>&1; then
    apt-get install -y "${abs}"
  else
    dpkg -i "${abs}"
  fi

  ls -1 /usr/share/applications/ 2>/dev/null | sort >"${after}" || true

  printf '\nRegistered desktop entries:\n'
  comm -13 "${before}" "${after}" | while IFS= read -r entry; do
    [[ -n "${entry}" ]] || continue
    printf '  iisu-launch /usr/share/applications/%s\n' "${entry}"
  done

  printf '\nInstalled. Run: iisu-library  (to refresh the shell library)\n'
}

main "$@"
