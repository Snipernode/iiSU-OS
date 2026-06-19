#!/usr/bin/env bash
set -euo pipefail

MENU_TITLE="iiSU OS Live Installer"

confirm() {
  local prompt="$1"

  whiptail \
    --title "${MENU_TITLE}" \
    --yesno "${prompt}" 0 0
}

message() {
  local prompt="$1"

  whiptail \
    --title "${MENU_TITLE}" \
    --msgbox "${prompt}" 0 0
}

menu() {
  local prompt="$1"
  shift

  whiptail \
    --title "${MENU_TITLE}" \
    --menu "${prompt}" 0 0 0 \
    "$@" \
    3>&1 1>&2 2>&3
}

live_source_disk() {
  local live_source=""
  local live_parent=""

  if [[ -d /run/live/medium ]]; then
    live_source="$(findmnt -n -o SOURCE /run/live/medium 2>/dev/null || true)"
  elif [[ -d /lib/live/mount/medium ]]; then
    live_source="$(findmnt -n -o SOURCE /lib/live/mount/medium 2>/dev/null || true)"
  fi

  if [[ -z "${live_source}" ]]; then
    return
  fi

  live_parent="$(lsblk -no PKNAME "${live_source}" 2>/dev/null || true)"

  if [[ -n "${live_parent}" ]]; then
    printf "/dev/%s" "${live_parent}"
    return
  fi

  if [[ "${live_source}" == /dev/* ]]; then
    printf "%s" "${live_source}"
  fi
}

select_disk() {
  local live_disk=""
  local name=""
  local size=""
  local type=""
  local ro=""
  local model=""
  local description=""
  local options=()

  live_disk="$(live_source_disk || true)"

  while read -r name size type ro model; do
    if [[ "${type}" != "disk" || "${ro}" != "0" ]]; then
      continue
    fi

    if [[ -n "${live_disk}" && "${name}" == "${live_disk}" ]]; then
      continue
    fi

    description="${size}"

    if [[ -n "${model}" ]]; then
      description="${description} ${model}"
    fi

    options+=("${name}" "${description}")
  done < <(lsblk -d -n -p -o NAME,SIZE,TYPE,RO,MODEL)

  if [[ "${#options[@]}" -eq 0 ]]; then
    message "No writable internal disks were found. The live USB is excluded from partition editing."
    return 1
  fi

  menu "Choose the internal disk to edit with cfdisk." "${options[@]}"
}

run_partition_manager() {
  local disk=""

  disk="$(select_disk)" || return

  clear
  echo "Launching cfdisk for ${disk}."
  echo
  echo "Create or resize the EFI and root partitions here."
  echo "When you exit cfdisk, the live menu will return."
  echo
  sudo -n /usr/sbin/cfdisk "${disk}" || true
}

run_shell() {
  clear
  echo "Starting the iiSU OS shell."
  echo
  echo "Press Ctrl+Alt+F1 to return to the text installer later."
  echo
  startx /usr/local/bin/iisu-os-session --shell-only
}

main() {
  while true; do
    choice="$(
      menu \
        "Choose what to do from the live USB." \
        "Install to Disk" "Run the installer and create an admin account for the laptop." \
        "Partition Manager" "Open cfdisk to create or resize EFI and root partitions." \
        "Try iiSU OS Shell" "Start the shell without installing anything." \
        "Reboot" "Restart the machine." \
        "Power Off" "Shut the machine down." \
        2>/dev/null || true
    )"

    case "${choice}" in
      "Install to Disk")
        sudo -n /usr/local/bin/iisu-os-installer || \
          message "The installer could not start from the live console."
        ;;
      "Partition Manager")
        run_partition_manager
        ;;
      "Try iiSU OS Shell")
        run_shell
        ;;
      "Reboot")
        if confirm "Reboot the machine now?"; then
          sudo -n /usr/sbin/reboot
        fi
        ;;
      "Power Off")
        if confirm "Power off the machine now?"; then
          sudo -n /usr/sbin/poweroff
        fi
        ;;
      *)
        ;;
    esac
  done
}

main "$@"
