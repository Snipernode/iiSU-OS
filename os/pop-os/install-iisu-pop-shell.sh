#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IISU_USER="${IISU_USER:-iisu}"
STAGE_ROOT="${IISU_OS_ROOT:-}"

target_path() {
  local absolute_path="$1"

  if [[ -n "${STAGE_ROOT}" ]]; then
    printf "%s/%s" "${STAGE_ROOT%/}" "${absolute_path#/}"
    return
  fi

  printf "%s" "${absolute_path}"
}

ensure_root_or_stage() {
  if [[ -z "${STAGE_ROOT}" && "${EUID}" -ne 0 ]]; then
    echo "Run this installer as root: sudo bash os/pop-os/install-iisu-pop-shell.sh" >&2
    echo "For a non-destructive test, set IISU_OS_ROOT to a staging directory." >&2
    exit 77
  fi
}

existing_kiosk_groups() {
  local candidate
  local -a groups=()

  for candidate in audio video input plugdev netdev; do
    if getent group "${candidate}" >/dev/null 2>&1; then
      groups+=("${candidate}")
    fi
  done

  if [[ ${#groups[@]} -gt 0 ]]; then
    IFS=, printf '%s' "${groups[*]}"
  fi
}

INSTALL_DIR="$(target_path /opt/iisu-os)"
SESSION_BIN="$(target_path /usr/local/bin/iisu-os-session)"
WINDOWS_RUNNER_BIN="$(target_path /usr/local/bin/iisu-run-windows-app)"
UPDATE_CHECKER_BIN="$(target_path /usr/local/bin/iisu-check-update)"
ACCOUNT_MANAGER_BIN="$(target_path /usr/local/bin/iisu-account)"
ACCOUNT_UI_BIN="$(target_path /usr/local/bin/iisu-account-ui)"
ACTIONS_BIN="$(target_path /usr/local/bin/iisu-actions)"
FILES_BIN="$(target_path /usr/local/bin/iisu-files)"
XSESSION_DIR="$(target_path /usr/share/xsessions)"
APPLICATIONS_DIR="$(target_path /usr/share/applications)"
SYSTEMD_GETTY_DIR="$(target_path /etc/systemd/system/getty@tty1.service.d)"
HOME_DIR="$(target_path "/home/${IISU_USER}")"
PROFILE_FILE="${HOME_DIR}/.bash_profile"

ensure_root_or_stage

KIOSK_GROUPS="$(existing_kiosk_groups)"

if [[ -z "${STAGE_ROOT}" ]]; then
  if ! id "${IISU_USER}" >/dev/null 2>&1; then
    if [[ -n "${KIOSK_GROUPS}" ]]; then
      useradd --create-home --shell /bin/bash --groups "${KIOSK_GROUPS}" "${IISU_USER}"
    else
      useradd --create-home --shell /bin/bash "${IISU_USER}"
    fi
    passwd -d "${IISU_USER}" >/dev/null
  elif [[ -n "${KIOSK_GROUPS}" ]]; then
    usermod -aG "${KIOSK_GROUPS}" "${IISU_USER}"
  fi
else
  install -d "${HOME_DIR}"
fi

install -d "${INSTALL_DIR}/shell"
cp -R "${REPO_ROOT}/shell/." "${INSTALL_DIR}/shell/"

install -d "$(dirname "${SESSION_BIN}")"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-os-session.sh" "${SESSION_BIN}"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-run-windows-app.sh" "${WINDOWS_RUNNER_BIN}"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-check-update.sh" "${UPDATE_CHECKER_BIN}"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-account.sh" "${ACCOUNT_MANAGER_BIN}"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-account-ui.sh" "${ACCOUNT_UI_BIN}"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-actions.sh" "${ACTIONS_BIN}"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-files.sh" "${FILES_BIN}"

write_version_file() {
  local version_file="$1"
  local git_rev="unknown"
  local git_date="unknown"

  if command -v git >/dev/null 2>&1 && git -C "${REPO_ROOT}" rev-parse HEAD >/dev/null 2>&1; then
    git_rev="$(git -C "${REPO_ROOT}" rev-parse --short HEAD)"
    git_date="$(git -C "${REPO_ROOT}" log -1 --format=%cs)"
  fi

  local full_version="${git_date}-${git_rev}"

  cat >"${version_file}" <<EOF
version=${full_version}
repo=${REPO_ROOT}
installed=$(date +%Y-%m-%dT%H:%M:%S%z)
EOF

  sed \
    -e "s|__IISU_VERSION__|${full_version}|g" \
    -e "s|__IISU_INSTALLED_AT__|${REPO_ROOT}|g" \
    "${REPO_ROOT}/shell/config.js.template" \
    >"${INSTALL_DIR}/shell/config.js"
}

install -d "${INSTALL_DIR}"
write_version_file "${INSTALL_DIR}/version"
install -d "${XSESSION_DIR}"
install -m 0644 "${REPO_ROOT}/os/pop-os/iisu-os.desktop" "${XSESSION_DIR}/iisu-os.desktop"

install -d "${APPLICATIONS_DIR}"
install -m 0644 \
  "${REPO_ROOT}/os/pop-os/iisu-account-microsoft.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-account-google.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-account-apple.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-account-local.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-account-iisu.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-files-open.desktop" \
  "${APPLICATIONS_DIR}/"

cat >"${APPLICATIONS_DIR}/iisu-os-handler.desktop" <<'EOF'
[Desktop Entry]
Name=iiSU OS Actions
Comment=Handle iisu:// links for accounts, cloud storage, and files
Exec=/usr/local/bin/iisu-actions %u
Terminal=false
Type=Application
NoDisplay=true
MimeType=x-scheme-handler/iisu;
EOF

if [[ -z "${STAGE_ROOT}" ]]; then
  update-desktop-database "${APPLICATIONS_DIR}" >/dev/null 2>&1 || true
  xdg-mime default iisu-os-handler.desktop x-scheme-handler/iisu 2>/dev/null || true
fi

install -d "${SYSTEMD_GETTY_DIR}"
cat >"${SYSTEMD_GETTY_DIR}/iisu-os-autologin.conf" <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin ${IISU_USER} --noclear %I \$TERM
EOF

cat >"${PROFILE_FILE}" <<'EOF'
if [[ -z "${DISPLAY:-}" ]] && [[ "$(tty)" == "/dev/tty1" ]]; then
  startx /usr/local/bin/iisu-os-session
fi
EOF

if [[ -z "${STAGE_ROOT}" ]]; then
  chown "${IISU_USER}:${IISU_USER}" "${PROFILE_FILE}"
  systemctl daemon-reload
  systemctl enable getty@tty1.service
  echo "iiSU OS Pop!_OS shell installed. Reboot to start the kiosk shell."
else
  echo "iiSU OS Pop!_OS shell staged at ${STAGE_ROOT}."
fi
