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

select_browser() {
  if command -v chromium >/dev/null 2>&1; then
    BROWSER_KIND="chromium"
    BROWSER_CMD=(chromium)
    return
  fi

  if command -v chromium-browser >/dev/null 2>&1; then
    BROWSER_KIND="chromium"
    BROWSER_CMD=(chromium-browser)
    return
  fi

  if command -v google-chrome >/dev/null 2>&1; then
    BROWSER_KIND="chromium"
    BROWSER_CMD=(google-chrome)
    return
  fi

  if command -v microsoft-edge >/dev/null 2>&1; then
    BROWSER_KIND="chromium"
    BROWSER_CMD=(microsoft-edge)
    return
  fi

  if command -v flatpak >/dev/null 2>&1 && flatpak info org.chromium.Chromium >/dev/null 2>&1; then
    BROWSER_KIND="chromium"
    BROWSER_CMD=(flatpak run org.chromium.Chromium)
    return
  fi

  if command -v flatpak >/dev/null 2>&1 && flatpak info org.mozilla.firefox >/dev/null 2>&1; then
    BROWSER_KIND="firefox"
    BROWSER_CMD=(flatpak run org.mozilla.firefox)
    return
  fi

  echo "No supported kiosk browser found. Install org.chromium.Chromium or another Chromium-family browser." >&2
  exit 69
}

launch_shell() {
  case "${BROWSER_KIND}" in
    chromium)
      exec "${BROWSER_CMD[@]}" \
        --kiosk "${SHELL_URL}" \
        --no-first-run \
        --disable-translate \
        --disable-features=Translate \
        --disable-session-crashed-bubble \
        --overscroll-history-navigation=0
      ;;
    firefox)
      exec "${BROWSER_CMD[@]}" --kiosk "${SHELL_URL}"
      ;;
  esac
}

export DISPLAY="${DISPLAY:-:0}"
export XDG_SESSION_TYPE=x11
export XDG_CURRENT_DESKTOP="${XDG_CURRENT_DESKTOP:-Openbox}"

ensure_dbus_session
start_session_services
select_browser

sleep 1
launch_shell
