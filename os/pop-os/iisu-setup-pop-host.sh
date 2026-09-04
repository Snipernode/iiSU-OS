#!/usr/bin/env bash
set -euo pipefail

BASE_DIR="${IISU_POP_BASE_DIR:-/usr/local/share/iisu-os/pop-os}"
COMPAT_INSTALLER="${BASE_DIR}/install-popos-compat.sh"
SHELL_INSTALLER="${BASE_DIR}/install-iisu-pop-shell.sh"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run this setup as root." >&2
  exit 77
fi

if [[ ! -x "${COMPAT_INSTALLER}" ]]; then
  echo "Missing Pop!_OS compatibility installer: ${COMPAT_INSTALLER}" >&2
  exit 66
fi

if [[ ! -x "${SHELL_INSTALLER}" ]]; then
  echo "Missing Pop!_OS shell installer: ${SHELL_INSTALLER}" >&2
  exit 66
fi

bash "${COMPAT_INSTALLER}"
bash "${SHELL_INSTALLER}"
