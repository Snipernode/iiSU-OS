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

case "${STAGE_ROOT}" in
  "${REPO_ROOT}/build/stage-root") ;;
  *)
    echo "Refusing to clean unexpected stage path: ${STAGE_ROOT}" >&2
    exit 1
    ;;
esac

rm -rf "${STAGE_ROOT}"
mkdir -p "${STAGE_ROOT}"

bash -n "${REPO_ROOT}/os/pop-os/install-popos-compat.sh"
bash -n "${REPO_ROOT}/os/pop-os/install-iisu-pop-shell.sh"
bash -n "${REPO_ROOT}/os/pop-os/iisu-os-session.sh"
bash -n "${REPO_ROOT}/os/pop-os/iisu-run-windows-app.sh"
bash -n "${REPO_ROOT}/os/pop-os/iisu-setup-pop-host.sh"
bash -n "${REPO_ROOT}/os/pop-os/iisu-account.sh"
bash -n "${REPO_ROOT}/os/pop-os/iisu-account-ui.sh"
bash -n "${REPO_ROOT}/os/pop-os/iisu-actions.sh"
bash -n "${REPO_ROOT}/os/pop-os/iisu-files.sh"
bash -n "${REPO_ROOT}/scripts/setup-popos-host.sh"
bash -n "${REPO_ROOT}/scripts/build-popos-iso.sh"

if ! bash "${REPO_ROOT}/scripts/build-popos-iso.sh" --help >/dev/null; then
  echo "build-popos-iso.sh --help failed" >&2
  exit 1
fi

IISU_OS_ROOT="${STAGE_ROOT}" bash "${REPO_ROOT}/os/pop-os/install-iisu-pop-shell.sh" >/tmp/iisu-os-pop-smoke-install.log

assert_file "${STAGE_ROOT}/opt/iisu-os/shell/index.html"
assert_file "${STAGE_ROOT}/opt/iisu-os/shell/styles.css"
assert_file "${STAGE_ROOT}/opt/iisu-os/shell/app.js"
assert_file "${STAGE_ROOT}/opt/iisu-os/shell/config.js"
assert_file "${STAGE_ROOT}/opt/iisu-os/version"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-os-session"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-run-windows-app"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-check-update"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-account"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-account-ui"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-actions"
assert_file "${STAGE_ROOT}/usr/local/bin/iisu-files"
assert_file "${STAGE_ROOT}/usr/share/applications/iisu-account-microsoft.desktop"
assert_file "${STAGE_ROOT}/usr/share/applications/iisu-account-google.desktop"
assert_file "${STAGE_ROOT}/usr/share/applications/iisu-account-apple.desktop"
assert_file "${STAGE_ROOT}/usr/share/applications/iisu-account-local.desktop"
assert_file "${STAGE_ROOT}/usr/share/applications/iisu-account-iisu.desktop"
assert_file "${STAGE_ROOT}/usr/share/applications/iisu-files-open.desktop"
assert_file "${STAGE_ROOT}/usr/share/applications/iisu-os-handler.desktop"
assert_file "${STAGE_ROOT}/usr/share/xsessions/iisu-os.desktop"
assert_file "${STAGE_ROOT}/etc/systemd/system/getty@tty1.service.d/iisu-os-autologin.conf"
assert_file "${STAGE_ROOT}/home/iisu/.bash_profile"

assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/index.html" '<script src="./config.js"></script>'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/config.js" 'Snipernode/iiSU-OS'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/config.js" 'updates/catalog.json'
assert_contains "${STAGE_ROOT}/opt/iisu-os/version" 'version='
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-check-update" 'updates/catalog.json'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-account" 'account.microsoft.com'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-account" 'accounts.google.com'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-account" 'account.apple.com'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-account" 'IISU_API_URL'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-account-ui" 'iisu://accounts/add'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-files" 'cosmic-files'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-actions" 'iisu://accounts/*'
assert_contains "${STAGE_ROOT}/usr/share/applications/iisu-os-handler.desktop" 'x-scheme-handler/iisu'
assert_contains "${STAGE_ROOT}/usr/share/applications/iisu-os-handler.desktop" 'iisu-actions'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/index.html" 'data-panel="setup"'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/index.html" 'data-panel="accounts"'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/index.html" 'data-panel="files"'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/index.html" 'toast-container'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/app.js" 'iisu://accounts/add/microsoft'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/app.js" 'iisu://accounts/add/google'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/app.js" 'iisu://accounts/add/apple'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/app.js" 'showToast'
assert_contains "${STAGE_ROOT}/opt/iisu-os/shell/app.js" 'iisu://files/cloud-link/google'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-os-session" 'org.chromium.Chromium'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-os-session" 'openbox-session'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-os-session" 'lxpolkit'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-run-windows-app" 'msiexec /i'
assert_contains "${STAGE_ROOT}/usr/local/bin/iisu-run-windows-app" 'MSIX/AppX packages should be installed inside the Windows VM fallback.'
assert_contains "${STAGE_ROOT}/usr/share/xsessions/iisu-os.desktop" 'Exec=/usr/local/bin/iisu-os-session'
assert_contains "${STAGE_ROOT}/etc/systemd/system/getty@tty1.service.d/iisu-os-autologin.conf" 'ExecStart=-/sbin/agetty --autologin iisu'
assert_contains "${STAGE_ROOT}/home/iisu/.bash_profile" 'startx /usr/local/bin/iisu-os-session'

assert_file "${REPO_ROOT}/docs/POP-OS-SETUP.md"
assert_file "${REPO_ROOT}/docs/POP-OS-WINDOWS-COMPAT.md"
assert_file "${REPO_ROOT}/docs/POP-OS-ISO.md"
assert_file "${REPO_ROOT}/updates/catalog.json"
assert_contains "${REPO_ROOT}/updates/catalog.json" '"system"'
assert_contains "${REPO_ROOT}/README.md" 'build-popos-iso-wsl.ps1'
assert_contains "${REPO_ROOT}/docs/POP-OS-ISO.md" 'build-popos-iso-wsl.ps1'
assert_contains "${REPO_ROOT}/docs/WINDOWS-EXE-SUPPORT.md" '/usr/local/bin/iisu-run-windows-app'
assert_contains "${REPO_ROOT}/docs/ACCOUNTS.md" '/usr/local/bin/iisu-account'
assert_contains "${REPO_ROOT}/docs/ACCOUNTS.md" 'accounts.google.com'
assert_contains "${REPO_ROOT}/docs/ACCOUNTS.md" 'IISU_API_URL'
assert_contains "${REPO_ROOT}/README.md" 'docs/ACCOUNTS.md'
assert_contains "${REPO_ROOT}/os/pop-os/packages.txt" 'wine32'
assert_contains "${REPO_ROOT}/os/pop-os/packages.txt" 'openbox'
assert_contains "${REPO_ROOT}/os/pop-os/packages.txt" 'cosmic-files'
assert_contains "${REPO_ROOT}/os/pop-os/packages.txt" 'rclone'
assert_contains "${REPO_ROOT}/os/pop-os/packages.txt" 'libnotify-bin'
assert_contains "${REPO_ROOT}/os/pop-os/packages.txt" 'xinit'
assert_contains "${REPO_ROOT}/os/pop-os/packages.txt" 'dbus-x11'
assert_contains "${REPO_ROOT}/os/pop-os/packages.txt" 'lxpolkit'
assert_contains "${REPO_ROOT}/os/pop-os/flatpaks.txt" 'com.usebottles.bottles'
assert_contains "${REPO_ROOT}/os/pop-os/flatpaks.txt" 'com.heroicgameslauncher.hgl'
assert_contains "${REPO_ROOT}/os/pop-os/flatpaks.txt" 'org.chromium.Chromium'
assert_contains "${REPO_ROOT}/os/pop-os/install-popos-compat.sh" 'dpkg --add-architecture i386'
assert_contains "${REPO_ROOT}/os/pop-os/install-popos-compat.sh" 'flatpak remote-add --if-not-exists flathub'
assert_contains "${REPO_ROOT}/os/pop-os/install-popos-compat.sh" 'usermod -aG kvm,libvirt'
assert_contains "${REPO_ROOT}/os/pop-os/install-iisu-pop-shell.sh" 'passwd -d "${IISU_USER}"'
assert_contains "${REPO_ROOT}/os/pop-os/install-iisu-pop-shell.sh" 'ExecStart=-/sbin/agetty --autologin ${IISU_USER}'
assert_contains "${REPO_ROOT}/os/pop-os/iisu-setup-pop-host.sh" '/usr/local/share/iisu-os/pop-os'
assert_contains "${REPO_ROOT}/os/pop-os/iisu-os-setup.desktop" 'Exec=pkexec /usr/local/bin/iisu-setup-pop-host'
assert_contains "${REPO_ROOT}/os/pop-os/iisu-os-preview.desktop" 'xdg-open file:///opt/iisu-os/shell/index.html'
assert_contains "${REPO_ROOT}/scripts/build-popos-iso.sh" 'filesystem.squashfs'
assert_contains "${REPO_ROOT}/scripts/build-popos-iso.sh" 'iisu-pop-os-custom.iso'
assert_contains "${REPO_ROOT}/scripts/build-popos-iso-wsl.ps1" 'SourceIso'
assert_contains "${REPO_ROOT}/scripts/setup-popos-host.sh" 'install-popos-compat.sh'
assert_contains "${REPO_ROOT}/scripts/setup-popos-host.sh" 'install-iisu-pop-shell.sh'

echo "Smoke test passed. Pop!_OS staged install is at: ${STAGE_ROOT}"
