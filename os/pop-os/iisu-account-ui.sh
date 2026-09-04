#!/usr/bin/env bash
set -euo pipefail

# iiSU OS account GUI bridge.
#
# Launched from the kiosk shell via the custom iisu:// URL scheme. Accepts a
# scheme target like:
#   iisu://accounts/add/microsoft
#   iisu://accounts/add/google
#   iisu://accounts/add/apple
#   iisu://accounts/add/local
#   iisu://accounts/add/iisu
#   iisu://accounts/list
#
# Picks the best available dialog (zenity, kdialog, whiptail, plain read).
# Success is also reflected as a desktop toast when notify-send is present.

ACCOUNT_BIN="${IISU_ACCOUNT_BIN:-/usr/local/bin/iisu-account}"

require_account_bin() {
  if [[ ! -x "${ACCOUNT_BIN}" ]]; then
    echo "Account manager not found: ${ACCOUNT_BIN}" >&2
    exit 66
  fi
}

notify_desktop() {
  local title="$1"
  local text="$2"

  if command -v notify-send >/dev/null 2>&1; then
    DISPLAY="${DISPLAY:-:0}" notify-send -a "iiSU OS" -i dialog-information \
      "${title}" "${text}" >/dev/null 2>&1 || true
  fi
}

require_account_bin() {
  if [[ ! -x "${ACCOUNT_BIN}" ]]; then
    echo "Account manager not found: ${ACCOUNT_BIN}" >&2
    exit 66
  fi
}

prompt_text() {
  local title="$1"
  local label="$2"

  if command -v zenity >/dev/null 2>&1; then
    zenity --entry --title "${title}" --text "${label}" 2>/dev/null || true
    return
  fi

  if command -v kdialog >/dev/null 2>&1; then
    kdialog --inputbox "${label}" --title "${title}" 2>/dev/null || true
    return
  fi

  printf '%s\n' "${label}"
  read -r -p "> " value
  printf '%s\n' "${value}"
}

prompt_yes_no() {
  local title="$1"
  local label="$2"

  if command -v zenity >/dev/null 2>&1; then
    zenity --question --title "${title}" --text "${label}" 2>/dev/null || true
    return
  fi

  if command -v kdialog >/dev/null 2>&1; then
    kdialog --yesno "${label}" --title "${title}" 2>/dev/null || true
    return
  fi

  printf '%s [y/N] ' "${label}"
  read -r answer
  [[ "${answer,,}" == "y" ]]
}

notify() {
  local title="$1"
  local text="$2"

  if command -v zenity >/dev/null 2>&1; then
    zenity --info --title "${title}" --text "${text}" 2>/dev/null || return
    return
  fi

  echo "${text}"
}

ensure_root_or_pkexec() {
  if [[ "${EUID}" -eq 0 ]]; then
    return 0
  fi

  if command -v pkexec >/dev/null 2>&1; then
    exec pkexec "$0" "$@"
  fi
}

run_add_microsoft() {
  local email
  email="$(prompt_text "Link Microsoft Account" "Enter the Microsoft account email:")"
  if [[ -z "${email}" ]]; then
    notify "Link Microsoft Account" "No email entered. Cancelled."
    return
  fi
  "${ACCOUNT_BIN}" add microsoft --email "${email}" 2>&1
  notify "Link Microsoft Account" "Microsoft account ${email} linked."
  notify_desktop "Microsoft account linked" "${email}"
}

run_add_google() {
  local email
  email="$(prompt_text "Link Google Account" "Enter the Google account email:")"
  if [[ -z "${email}" ]]; then
    notify "Link Google Account" "No email entered. Cancelled."
    return
  fi
  "${ACCOUNT_BIN}" add google --email "${email}" 2>&1
  notify "Link Google Account" "Google account ${email} linked."
  notify_desktop "Google account linked" "${email}"
}

run_add_apple() {
  local email
  email="$(prompt_text "Link Apple ID" "Enter the Apple ID email:")"
  if [[ -z "${email}" ]]; then
    notify "Link Apple ID" "No email entered. Cancelled."
    return
  fi
  "${ACCOUNT_BIN}" add apple --email "${email}" 2>&1
  notify "Link Apple ID" "Apple ID ${email} linked."
  notify_desktop "Apple ID linked" "${email}"
}

run_add_local() {
  local username
  username="$(prompt_text "Add Local Account" "Choose a username for the local Linux account:")"
  if [[ -z "${username}" ]]; then
    notify "Add Local Account" "No username entered. Cancelled."
    return
  fi

  if [[ "${EUID}" -ne 0 ]] && prompt_yes_no "Add Local Account" "Creating a local account needs root. Continue with pkexec?"; then
    ensure_root_or_pkexec
  fi

  "${ACCOUNT_BIN}" add local --username "${username}" 2>&1
  notify "Add Local Account" "Local account ${username} linked."
}

run_add_iisu() {
  local username
  username="$(prompt_text "Link iiSU Account" "Enter your iiSU username:")"
  if [[ -z "${username}" ]]; then
    notify "Link iiSU Account" "No username entered. Cancelled."
    return
  fi
  "${ACCOUNT_BIN}" add iisu --username "${username}" 2>&1
  notify "Link iiSU Account" "iiSU account ${username} linked."
  notify_desktop "iiSU account linked" "${username}"
}

run_list() {
  require_account_bin
  "${ACCOUNT_BIN}" list
}

usage() {
  cat >&2 <<'EOF'
Usage: iisu-account-ui [--list] [target]

  target            iisu://accounts/add/<microsoft|google|apple|local|iisu>
  --list            Show linked accounts in the terminal.
EOF
}

target="${1:-}"
case "${target}" in
  --list|"iisu://accounts/list")
    require_account_bin
    run_list
    ;;
  "iisu://accounts/add/microsoft")
    require_account_bin
    run_add_microsoft
    ;;
  "iisu://accounts/add/google")
    require_account_bin
    run_add_google
    ;;
  "iisu://accounts/add/apple")
    require_account_bin
    run_add_apple
    ;;
  "iisu://accounts/add/local")
    require_account_bin
    run_add_local
    ;;
  "iisu://accounts/add/iisu")
    require_account_bin
    run_add_iisu
    ;;
  *)
    require_account_bin
    run_list
    ;;
esac