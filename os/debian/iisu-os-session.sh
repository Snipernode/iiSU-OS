#!/usr/bin/env bash
set -euo pipefail

SHELL_ENTRY="${IISU_OS_SHELL_ENTRY:-/opt/iisu-os/shell/index.html}"
SHELL_URL="file://${SHELL_ENTRY}"

ensure_dbus_session() {
  if [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
    return
  fi

  if command -v dbus-launch >/dev/null 2>&1; then
    eval "$(dbus-launch --sh-syntax --exit-with-session)"
  fi
}

start_session_services() {
  openbox-session >/tmp/iisu-openbox.log 2>&1 &

  if command -v lxpolkit >/dev/null 2>&1; then
    lxpolkit >/tmp/iisu-lxpolkit.log 2>&1 &
  fi
}

export DISPLAY="${DISPLAY:-:0}"
export XDG_SESSION_TYPE=x11
export XDG_CURRENT_DESKTOP="${XDG_CURRENT_DESKTOP:-Openbox}"

ensure_dbus_session
start_session_services

sleep 1

if [[ "${1:-}" == "--shell-only" ]]; then
  exec chromium \
    --kiosk "${SHELL_URL}" \
    --no-first-run \
    --disable-translate \
    --disable-features=Translate \
    --disable-session-crashed-bubble \
    --overscroll-history-navigation=0
fi

if [[ -x /usr/local/bin/iisu-live-menu ]] && [[ -d /run/live/medium || -d /lib/live/mount/medium ]]; then
  exec /usr/local/bin/iisu-live-menu
fi

exec chromium \
  --kiosk "${SHELL_URL}" \
  --no-first-run \
  --disable-translate \
  --disable-features=Translate \
  --disable-session-crashed-bubble \
  --overscroll-history-navigation=0
