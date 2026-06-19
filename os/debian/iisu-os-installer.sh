#!/usr/bin/env bash
set -euo pipefail

TARGET_ROOT="/mnt/iisu-target"
EFI_SIZE_MIB=512
INSTALLER_NAME="iiSU OS Installer"
ROOT_PARTITION=""
EFI_PARTITION=""
TARGET_DISK=""
ADMIN_USER=""
ADMIN_PASSWORD=""

cleanup() {
  local mountpoint

  for mountpoint in \
    "${TARGET_ROOT}/dev/pts" \
    "${TARGET_ROOT}/dev" \
    "${TARGET_ROOT}/proc" \
    "${TARGET_ROOT}/sys" \
    "${TARGET_ROOT}/run" \
    "${TARGET_ROOT}/boot/efi" \
    "${TARGET_ROOT}"; do
    if mountpoint -q "${mountpoint}" 2>/dev/null; then
      umount -lf "${mountpoint}" >/dev/null 2>&1 || true
    fi
  done
}

trap cleanup EXIT

die() {
  echo "Error: $*" >&2
  exit 1
}

need_command() {
  local command_name="$1"

  if ! command -v "${command_name}" >/dev/null 2>&1; then
    die "Missing required command: ${command_name}"
  fi
}

confirm() {
  local prompt="$1"

  whiptail \
    --title "${INSTALLER_NAME}" \
    --yesno "${prompt}" 0 0
}

message() {
  local prompt="$1"

  whiptail \
    --title "${INSTALLER_NAME}" \
    --msgbox "${prompt}" 0 0
}

menu() {
  local title="$1"
  local prompt="$2"
  shift 2

  whiptail \
    --title "${title}" \
    --menu "${prompt}" 0 0 0 \
    "$@" \
    3>&1 1>&2 2>&3
}

input_box() {
  local title="$1"
  local prompt="$2"
  local default_value="${3:-}"

  whiptail \
    --title "${title}" \
    --inputbox "${prompt}" 0 0 "${default_value}" \
    3>&1 1>&2 2>&3
}

password_box() {
  local title="$1"
  local prompt="$2"

  whiptail \
    --title "${title}" \
    --passwordbox "${prompt}" 0 0 \
    3>&1 1>&2 2>&3
}

valid_admin_username() {
  local username="$1"

  [[ "${username}" =~ ^[a-z][a-z0-9_-]{0,30}$ ]] || return 1
  [[ "${username}" != "root" ]] || return 1
  [[ "${username}" != "iisu" ]] || return 1
}

prompt_admin_credentials() {
  local username=""
  local password=""
  local password_confirm=""
  local prompt=""

  prompt="Create the maintenance admin account for the installed system. This account is added to the sudo group. The iiSU kiosk user will still auto-login for the shell."

  while true; do
    username="$(input_box "${INSTALLER_NAME}" "${prompt}" "${ADMIN_USER:-player}")" || exit 1

    if ! valid_admin_username "${username}"; then
      message "Choose a lowercase admin username that starts with a letter and uses only letters, numbers, dashes, or underscores. Do not use root or iisu."
      continue
    fi

    password="$(password_box "${INSTALLER_NAME}" "Enter the password for ${username}.")" || exit 1

    if [[ -z "${password}" ]]; then
      message "The admin password cannot be empty."
      continue
    fi

    password_confirm="$(password_box "${INSTALLER_NAME}" "Re-enter the password for ${username}.")" || exit 1

    if [[ "${password}" != "${password_confirm}" ]]; then
      message "The passwords did not match. Try again."
      continue
    fi

    ADMIN_USER="${username}"
    ADMIN_PASSWORD="${password}"
    return
  done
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

partition_path() {
  local disk="$1"
  local number="$2"

  if [[ "${disk}" =~ [0-9]$ ]]; then
    printf "%sp%s" "${disk}" "${number}"
  else
    printf "%s%s" "${disk}" "${number}"
  fi
}

wait_for_block_device() {
  local device="$1"
  local attempt

  for attempt in $(seq 1 20); do
    if [[ -b "${device}" ]]; then
      return
    fi

    udevadm settle >/dev/null 2>&1 || true
    sleep 1
  done

  die "Timed out waiting for ${device} to appear."
}

unmount_disk_partitions() {
  local disk="$1"
  local partition=""

  while IFS= read -r partition; do
    if [[ -n "${partition}" ]]; then
      umount -lf "${partition}" >/dev/null 2>&1 || true
    fi
  done < <(
    lsblk -ln -p -o NAME,MOUNTPOINT "${disk}" | awk '$2 != "" {print $1}' | sort -r
  )
}

select_target_disk() {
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
    die "No writable internal disks were found. The live USB is excluded from installation."
  fi

  menu "${INSTALLER_NAME}" "Choose the disk that will receive iiSU OS." "${options[@]}"
}

select_partition_mode() {
  menu \
    "${INSTALLER_NAME}" \
    "Choose how to prepare the selected disk." \
    "automatic" "Erase the whole disk and create EFI + ext4 root automatically." \
    "manual" "Open GParted first, then select the EFI and root partitions yourself."
}

select_disk_partition() {
  local disk="$1"
  local title="$2"
  local prompt="$3"
  local name=""
  local size=""
  local fstype=""
  local type=""
  local description=""
  local options=()

  while read -r name size fstype type; do
    if [[ "${type}" != "part" ]]; then
      continue
    fi

    description="${size}"

    if [[ -n "${fstype}" ]]; then
      description="${description} ${fstype}"
    else
      description="${description} unformatted"
    fi

    options+=("${name}" "${description}")
  done < <(lsblk -ln -p -o NAME,SIZE,FSTYPE,TYPE "${disk}")

  if [[ "${#options[@]}" -eq 0 ]]; then
    die "No partitions were found on ${disk}."
  fi

  menu "${title}" "${prompt}" "${options[@]}"
}

format_partition_if_requested() {
  local partition="$1"
  local filesystem="$2"

  case "${filesystem}" in
    ext4)
      if confirm "Format ${partition} as ext4? Choose No only if it already contains the root filesystem you want to reuse."; then
        mkfs.ext4 -F -L iisu-root "${partition}"
      else
        [[ "$(blkid -s TYPE -o value "${partition}" 2>/dev/null || true)" == "ext4" ]] || \
          die "${partition} must already be formatted as ext4."
      fi
      ;;
    vfat)
      if confirm "Format ${partition} as FAT32 for EFI boot? Choose No only if it already contains an EFI System Partition."; then
        mkfs.vfat -F 32 -n IISU_EFI "${partition}"
      else
        [[ "$(blkid -s TYPE -o value "${partition}" 2>/dev/null || true)" =~ ^(vfat|fat16|fat32)$ ]] || \
          die "${partition} must already be formatted as FAT."
      fi
      ;;
    *)
      die "Unsupported filesystem request: ${filesystem}"
      ;;
  esac
}

automatic_partition_disk() {
  local disk="$1"

  unmount_disk_partitions "${disk}"
  wipefs -af "${disk}"
  parted -s "${disk}" mklabel gpt
  parted -s "${disk}" mkpart ESP fat32 1MiB "$((EFI_SIZE_MIB + 1))MiB"
  parted -s "${disk}" set 1 esp on
  parted -s "${disk}" mkpart root ext4 "$((EFI_SIZE_MIB + 1))MiB" 100%
  partprobe "${disk}"
  udevadm settle >/dev/null 2>&1 || true

  EFI_PARTITION="$(partition_path "${disk}" 1)"
  ROOT_PARTITION="$(partition_path "${disk}" 2)"

  wait_for_block_device "${EFI_PARTITION}"
  wait_for_block_device "${ROOT_PARTITION}"

  mkfs.vfat -F 32 -n IISU_EFI "${EFI_PARTITION}"
  mkfs.ext4 -F -L iisu-root "${ROOT_PARTITION}"
}

mount_target() {
  mkdir -p "${TARGET_ROOT}"
  mount "${ROOT_PARTITION}" "${TARGET_ROOT}"
  mkdir -p "${TARGET_ROOT}/boot/efi"
  mount "${EFI_PARTITION}" "${TARGET_ROOT}/boot/efi"
}

copy_live_system() {
  rsync -aAXH --numeric-ids \
    --exclude=/boot/efi \
    --exclude=/dev/* \
    --exclude=/proc/* \
    --exclude=/run/* \
    --exclude=/sys/* \
    --exclude=/tmp/* \
    --exclude=/mnt/* \
    --exclude=/media/* \
    --exclude=/cdrom/* \
    --exclude=/lib/live/mount/* \
    --exclude="${TARGET_ROOT}/*" \
    / "${TARGET_ROOT}/"
}

write_fstab() {
  local root_uuid=""
  local efi_uuid=""

  root_uuid="$(blkid -s UUID -o value "${ROOT_PARTITION}")"
  efi_uuid="$(blkid -s UUID -o value "${EFI_PARTITION}")"

  cat >"${TARGET_ROOT}/etc/fstab" <<EOF
UUID=${root_uuid} / ext4 defaults,noatime 0 1
UUID=${efi_uuid} /boot/efi vfat umask=0077 0 1
tmpfs /tmp tmpfs defaults,nosuid 0 0
EOF
}

prepare_target_system() {
  mkdir -p "${TARGET_ROOT}/var/lib/dbus"
  : >"${TARGET_ROOT}/etc/machine-id"
  rm -f "${TARGET_ROOT}/var/lib/dbus/machine-id"
  ln -s /etc/machine-id "${TARGET_ROOT}/var/lib/dbus/machine-id"
  rm -f "${TARGET_ROOT}/etc/sudoers.d/iisu-live-installer"
}

mount_chroot_support() {
  mount --bind /dev "${TARGET_ROOT}/dev"
  mount --bind /dev/pts "${TARGET_ROOT}/dev/pts"
  mount --bind /proc "${TARGET_ROOT}/proc"
  mount --bind /sys "${TARGET_ROOT}/sys"
  mount --bind /run "${TARGET_ROOT}/run"
}

configure_installed_users() {
  [[ -n "${ADMIN_USER}" ]] || die "Admin username was not collected."
  [[ -n "${ADMIN_PASSWORD}" ]] || die "Admin password was not collected."

  if chroot "${TARGET_ROOT}" id "${ADMIN_USER}" >/dev/null 2>&1; then
    die "The admin account ${ADMIN_USER} already exists in the target system."
  fi

  chroot "${TARGET_ROOT}" useradd \
    --create-home \
    --shell /bin/bash \
    --groups sudo,audio,video,input,plugdev,netdev,cdrom \
    "${ADMIN_USER}"

  printf "%s:%s\n" "${ADMIN_USER}" "${ADMIN_PASSWORD}" | chroot "${TARGET_ROOT}" chpasswd
}

install_bootloader() {
  if [[ ! -d /sys/firmware/efi ]]; then
    die "This installer currently supports UEFI systems only."
  fi

  chroot "${TARGET_ROOT}" systemctl set-default graphical.target >/dev/null 2>&1 || true
  chroot "${TARGET_ROOT}" systemctl enable iisu-os-kiosk.service >/dev/null 2>&1 || true
  chroot "${TARGET_ROOT}" update-initramfs -u

  if ! chroot "${TARGET_ROOT}" grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=iisu-os --recheck; then
    chroot "${TARGET_ROOT}" grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=iisu-os --removable --no-nvram --recheck
  fi

  chroot "${TARGET_ROOT}" update-grub
}

main() {
  local install_mode=""

  [[ "${EUID}" -eq 0 ]] || die "Run the installer as root."

  for required_command in \
    awk \
    blkid \
    chpasswd \
    chroot \
    findmnt \
    grub-install \
    id \
    lsblk \
    mkfs.ext4 \
    mkfs.vfat \
    mount \
    passwd \
    parted \
    partprobe \
    poweroff \
    rsync \
    sort \
    udevadm \
    umount \
    update-grub \
    update-initramfs \
    useradd \
    whiptail \
    wipefs; do
    need_command "${required_command}"
  done

  if [[ ! -d /run/live/medium && ! -d /lib/live/mount/medium ]]; then
    die "This installer is intended to run from the iiSU OS live USB session."
  fi

  clear
  echo "iiSU OS Installer"
  echo
  echo "This will copy the live system to an internal disk and install GRUB for UEFI boot."
  echo

  TARGET_DISK="$(select_target_disk)"

  confirm "All data on ${TARGET_DISK} can be lost during installation. Continue?" || exit 1
  prompt_admin_credentials

  install_mode="$(select_partition_mode)"

  case "${install_mode}" in
    automatic)
      automatic_partition_disk "${TARGET_DISK}"
      ;;
    manual)
      unmount_disk_partitions "${TARGET_DISK}"
      if confirm "Open GParted now to prepare the EFI and root partitions on ${TARGET_DISK}?"; then
        /usr/sbin/gparted "${TARGET_DISK}" || true
      fi
      ROOT_PARTITION="$(select_disk_partition "${TARGET_DISK}" "${INSTALLER_NAME}" "Select the ext4 partition that should be mounted as /.")"
      EFI_PARTITION="$(select_disk_partition "${TARGET_DISK}" "${INSTALLER_NAME}" "Select the FAT32 EFI System Partition that should be mounted at /boot/efi.")"
      [[ "${ROOT_PARTITION}" != "${EFI_PARTITION}" ]] || die "The root and EFI partitions must be different."
      format_partition_if_requested "${ROOT_PARTITION}" ext4
      format_partition_if_requested "${EFI_PARTITION}" vfat
      ;;
    *)
      die "Unsupported partition mode: ${install_mode}"
      ;;
  esac

  mount_target
  copy_live_system
  write_fstab
  prepare_target_system
  mount_chroot_support
  configure_installed_users
  install_bootloader

  sync
  cleanup
  trap - EXIT
  unset ADMIN_PASSWORD

  message "Installation complete. Remove the USB drive and reboot into the internal disk. The kiosk shell still auto-logs into iisu, and ${ADMIN_USER} is the new sudo-enabled admin account."
}

main "$@"
