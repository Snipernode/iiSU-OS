#!/usr/bin/env bash
set -euo pipefail

SHELL_ENTRY="${IISU_OS_SHELL_ENTRY:-/opt/iisu-os/shell/index.html}"
SHELL_URL="file://${SHELL_ENTRY}"

run_shell() {
  exec chromium \
    --kiosk "${SHELL_URL}" \
    --no-first-run \
    --disable-translate \
    --disable-features=Translate \
    --disable-session-crashed-bubble \
    --overscroll-history-navigation=0
}

run_installer() {
  if ! xterm \
    -fa "DejaVu Sans Mono" \
    -fs 11 \
    -geometry 120x36 \
    -title "iiSU OS Installer" \
    -e sudo -n /usr/local/bin/iisu-os-installer; then
    zenity --error \
      --width=420 \
      --title="iiSU OS Installer" \
      --text="The live installer could not start. Check the live sudoers setup and terminal packages."
  fi
}

run_partition_manager() {
  if ! sudo -n /usr/sbin/gparted; then
    zenity --error \
      --width=420 \
      --title="Partition Manager" \
      --text="GParted could not start. Check the live sudoers setup and X session."
  fi
}

power_off() {
  sudo -n /usr/sbin/poweroff
}

main() {
  if [[ ! -d /run/live/medium && ! -d /lib/live/mount/medium ]]; then
    run_shell
  fi

  if ! command -v zenity >/dev/null 2>&1; then
    run_shell
  fi

  while true; do
    choice="$(
      zenity --list \
        --title="iiSU OS Live Launcher" \
        --text="Choose what to do before booting from the USB drive." \
        --width=760 \
        --height=360 \
        --column="Action" \
        --column="Description" \
        "Try iiSU OS" "Open the shell without touching the internal drive." \
        "Install to Disk" "Copy iiSU OS to the laptop and install the bootloader." \
        "Partition Manager" "Open GParted to create or resize the EFI and root partitions." \
        "Power Off" "Shut the machine down safely." \
        2>/dev/null || true
    )"

    case "${choice}" in
      "Try iiSU OS")
        chromium \
          --kiosk "${SHELL_URL}" \
          --no-first-run \
          --disable-translate \
          --disable-features=Translate \
          --disable-session-crashed-bubble \
          --overscroll-history-navigation=0
        ;;
      "Install to Disk")
        run_installer
        ;;
      "Partition Manager")
        run_partition_manager
        ;;
      "Power Off"|"")
        power_off
        ;;
    esac
  done
}

main "$@"
