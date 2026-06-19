#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGES_FILE="${SCRIPT_DIR}/packages.txt"
FLATPAKS_FILE="${SCRIPT_DIR}/flatpaks.txt"
TARGET_USER="${SUDO_USER:-${TARGET_USER:-}}"

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    echo "Run this script as root with sudo." >&2
    exit 77
  fi
}

require_file() {
  local path="$1"

  if [[ ! -f "${path}" ]]; then
    echo "Missing required file: ${path}" >&2
    exit 66
  fi
}

read_list_file() {
  local path="$1"

  grep -Ev '^[[:space:]]*($|#)' "${path}"
}

install_apt_packages() {
  local -a available_packages=()
  local -a missing_packages=()
  local package_name

  while IFS= read -r package_name; do
    if apt-cache show "${package_name}" >/dev/null 2>&1; then
      available_packages+=("${package_name}")
    else
      missing_packages+=("${package_name}")
    fi
  done < <(read_list_file "${PACKAGES_FILE}")

  if [[ ${#available_packages[@]} -gt 0 ]]; then
    apt-get install -y "${available_packages[@]}"
  fi

  if [[ ${#missing_packages[@]} -gt 0 ]]; then
    echo "Skipped unavailable packages on this release:" >&2
    printf '  %s\n' "${missing_packages[@]}" >&2
  fi
}

install_flatpaks() {
  local app_id

  if ! command -v flatpak >/dev/null 2>&1; then
    echo "Flatpak is not installed; skipping Flatpak app setup." >&2
    return
  fi

  flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

  while IFS= read -r app_id; do
    flatpak install -y --system flathub "${app_id}"
  done < <(read_list_file "${FLATPAKS_FILE}")
}

configure_libvirt() {
  if command -v systemctl >/dev/null 2>&1; then
    systemctl enable --now libvirtd 2>/dev/null || true
    systemctl enable --now virtqemud 2>/dev/null || true
  fi

  if [[ -n "${TARGET_USER}" ]]; then
    usermod -aG kvm,libvirt "${TARGET_USER}"
  fi
}

print_next_steps() {
  cat <<EOF
Pop!_OS compatibility bootstrap complete.

Notes:
- Reboot before expecting Wine32, KVM, and new group membership to behave cleanly.
- Run scripts/setup-popos-host.sh if you have not installed the iiSU shell yet.
- Do not expect Linux to run every Windows 10+ application directly.
- Use the Windows VM fallback for MSIX/AppX, kernel drivers, anti-cheat, and apps that require a full Windows shell.
EOF
}

require_root
require_file "${PACKAGES_FILE}"
require_file "${FLATPAKS_FILE}"

if [[ -f /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release

  if [[ "${ID:-}" != "pop" && "${ID_LIKE:-}" != *"ubuntu"* && "${ID:-}" != "ubuntu" ]]; then
    echo "This bootstrap is intended for Pop!_OS or a close Ubuntu-family base." >&2
  fi
fi

dpkg --add-architecture i386
apt-get update
install_apt_packages
install_flatpaks
configure_libvirt
print_next_steps
