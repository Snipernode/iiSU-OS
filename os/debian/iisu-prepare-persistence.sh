#!/usr/bin/env bash
# iisu-prepare-persistence: create the writable overlay that iiSU OS Live uses
# for installed packages and user data.
#
# live-boot probes for a volume labelled "persistence" and ignores it unless the
# volume's root contains a persistence.conf file. This script creates such a
# volume and writes that file.
#
# This is a destructive operation. It never guesses which device you meant, it
# refuses to touch the device the running system booted from, and it refuses to
# touch a device with mounted partitions unless forced.
set -euo pipefail

EX_USAGE=64
EX_NOTROOT=77
EX_NODEVICE=66
EX_REFUSED=76
EX_MISSINGCMD=69
EX_CONFLICT=75

MODE=auto
DEVICE=""
SIZE=""
FORCE=0
ASSUME_YES=0
CONF_SOURCE=""

usage() {
  cat >&2 <<'EOF'
Usage: sudo iisu-prepare-persistence --device <path> [options]

Creates the persistence overlay that lets iiSU OS Live keep installed packages
and user files across reboots. Without it the live image is read-only and
iisu-install cannot work.

Options:
  --device <path>   Block device or mount point to create the volume on.
                    Required. This script will not guess.
  --mode <mode>     partition  add a labelled partition to a whole device
                    image      write a labelled image file onto a filesystem
                    auto       image if the device is mounted, else partition
                    (default)
  --size <size>     Size for image mode, e.g. 2G. Default 2G.
  --force           Allow a device that has mounted partitions.
  --yes             Do not prompt.
  --help            This text.

Examples:
  sudo iisu-prepare-persistence --device /dev/sdb
  sudo iisu-prepare-persistence --device /media/$USER/USB --mode image

Notes:
  * Partition mode repartitions the device. Everything on it is lost.
  * Image mode needs 2 GB free, and FAT32 volumes cap the file at 4 GB.
  * Resetting is manual: see docs/PERSISTENCE.md.
EOF
}

die() {
  local code="$1"
  shift
  printf 'iisu-prepare-persistence: %s\n' "$*" >&2
  exit "${code}"
}

need_command() {
  command -v "$1" >/dev/null 2>&1 \
    || die "${EX_MISSINGCMD}" "required command not found: $1"
}

PERSISTENCE_CONF_BODY='# Created by iisu-prepare-persistence.
# Directories whose changes are kept across reboots.
#
# This is a union: each line stores only the changes, layered over the
# read-only image. Edit while booted at /live/persistence/<device>/.

/var union
/usr union
/etc union
/opt union
/home union
'

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --device) DEVICE="${2:-}"; shift 2 ;;
      --mode) MODE="${2:-}"; shift 2 ;;
      --size) SIZE="${2:-}"; shift 2 ;;
      --force) FORCE=1; shift ;;
      --yes) ASSUME_YES=1; shift ;;
      --help|-h) usage; exit 0 ;;
      *) die "${EX_USAGE}" "unknown option: $1" ;;
    esac
  done
}

validate() {
  [[ -n "${DEVICE}" ]] || die "${EX_USAGE}" "--device is required"
  [[ -e "${DEVICE}" ]] || die "${EX_NODEVICE}" "no such device or mount point: ${DEVICE}"

  case "${MODE}" in
    auto|partition|image) ;;
    *) die "${EX_USAGE}" "--mode must be auto, partition or image" ;;
  esac

  # Never touch the device we are running from.
  local root_src
  root_src="$(findmnt -n -o SOURCE / 2>/dev/null || true)"
  if [[ -n "${root_src}" ]]; then
    local root_disk="${root_src}"
    while [[ -L "${root_disk}" ]]; do
      root_disk="$(readlink -f "${root_disk}")"
    done
    if [[ "${root_disk}" == "${DEVICE}" ]]; then
      die "${EX_REFUSED}" "${DEVICE} is the device this system booted from"
    fi
  fi

  # Refuse mounted partitions unless forced.
  if ! findmnt -rn --source "${DEVICE}" >/dev/null 2>&1; then
    local mounted
    mounted="$(findmnt -rn -o SOURCE --target "${DEVICE}" 2>/dev/null | grep -c "^${DEVICE}" || true)"
    if [[ "${mounted}" -gt 0 && ${FORCE} -eq 0 ]]; then
      die "${EX_REFUSED}" \
        "${DEVICE} has mounted partitions. Reboot into a live system first, or pass --force."
    fi
  fi
}

check_dependencies() {
  need_command blkid
  need_command findmnt
  need_command mkfs.ext4

  if [[ "${MODE}" == "partition" ]]; then
    need_command sfdisk
    need_command lsblk
  fi
}

resolve_mode() {
  if [[ "${MODE}" != "auto" ]]; then
    return
  fi

  if findmnt -rn --source "${DEVICE}" >/dev/null 2>&1 || [[ -d "${DEVICE}" ]]; then
    MODE=image
  else
    MODE=partition
  fi

  printf 'iisu-prepare-persistence: resolved mode to %s\n' "${MODE}" >&2
}

confirm() {
  [[ ${ASSUME_YES} -eq 1 ]] && return 0

  printf '\nAbout to create a persistence overlay in %s mode on:\n  %s\n\n' "${MODE}" "${DEVICE}"
  case "${MODE}" in
    partition)
      printf 'THIS REPARTITIONS THE DEVICE. ALL DATA ON IT WILL BE LOST.\n\n'
      ;;
    image)
      printf 'This writes a %s file. Existing files are not touched.\n\n' "${SIZE:-2G}"
      ;;
  esac

  printf 'Type the word PERSIST to continue: '
  local reply
  read -r reply
  [[ "${reply}" == "PERSIST" ]] || die "${EX_REFUSED}" "aborted"
}

do_partition() {
  local dev="${DEVICE}"
  local dev_disk="${dev}"
  while [[ -L "${dev_disk}" ]]; do
    dev_disk="$(readlink -f "${dev_disk}")"
  done

  printf 'iisu-prepare-persistence: creating a GPT partition on %s\n' "${dev_disk}" >&2

  # Append a partition in whatever free space is left, rather than recreating
  # a partition table, so an existing Rufus layout survives.
  sfdisk --append "${dev_disk}" <<'PARTITION_EOF' >&2
,,L
PARTITION_EOF

  # udev needs a moment to create the node. Poll, then take the highest
  # numbered partition on the disk.
  local part_node=""
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    part_node="$(lsblk -nrpo NAME,TYPE "${dev_disk}" 2>/dev/null \
      | awk '$2 == "part" {print $1}' | tail -n 1)"
    [[ -n "${part_node}" && -b "${part_node}" ]] && break
    part_node=""
    sleep 1
  done

  [[ -n "${part_node}" ]] || die "${EX_CONFLICT}" \
    "no partition node appeared under ${dev_disk}. Check dmesg."

  printf 'iisu-prepare-persistence: formatting %s as ext4 labelled persistence\n' "${part_node}" >&2
  mkfs.ext4 -q -L persistence "${part_node}" >&2

  local mount_dir
  mount_dir="$(mktemp -d /tmp/iisu-persist.XXXXXX)"
  trap 'umount "${mount_dir}" 2>/dev/null || true; rmdir "${mount_dir}" 2>/dev/null || true' EXIT

  mount "${part_node}" "${mount_dir}"
  printf '%s' "${PERSISTENCE_CONF_BODY}" >"${mount_dir}/persistence.conf"
  sync
  umount "${mount_dir}"
  rmdir "${mount_dir}"
  trap - EXIT

  printf '\nCreated %s, labelled persistence.\n' "${part_node}"
  printf 'Reboot and boot iiSU OS Live from this USB stick.\n'
}

do_image() {
  local dir="${DEVICE}"
  [[ -d "${dir}" ]] || die "${EX_NODEVICE}" "image mode needs a directory: ${dir}"
  [[ -w "${dir}" ]] || die "${EX_REFUSED}" "not writable: ${dir}"

  local size="${SIZE:-2G}"
  local img="${dir}/persistence"

  if [[ -e "${img}" ]]; then
    die "${EX_CONFLICT}" "${img} already exists. Remove it first if you want to start over."
  fi

  local avail_kb
  avail_kb="$(df -Pk "${dir}" | awk 'NR==2 {print $4}')"
  local want_kb
  want_kb="$(numfmt --from=iec --to=iec-i --suffix=B "${size}" 2>/dev/null | tr -dc '0-9' || echo 0)"
  if [[ "${want_kb}" -gt 0 && "${avail_kb}" -lt $((want_kb + 65536)) ]]; then
    die "${EX_CONFLICT}" "not enough free space on ${dir} for a ${size} image"
  fi

  printf 'iisu-prepare-persistence: creating a %s image at %s\n' "${size}" "${img}" >&2
  truncate -s "${size}" "${img}"
  mkfs.ext4 -q -L persistence "${img}" >&2

  local mount_dir
  mount_dir="$(mktemp -d /tmp/iisu-persist.XXXXXX)"
  trap 'umount -o loop "${mount_dir}" 2>/dev/null || true; rmdir "${mount_dir}" 2>/dev/null || true' EXIT

  mount -o loop "${img}" "${mount_dir}"
  printf '%s' "${PERSISTENCE_CONF_BODY}" >"${mount_dir}/persistence.conf"
  sync
  umount -o loop "${mount_dir}"
  rmdir "${mount_dir}"
  trap - EXIT

  printf '\nCreated %s, labelled persistence.\n' "${img}"
  printf 'Leave it in place. Reboot and boot iiSU OS Live from this USB stick.\n'
}

main() {
  parse_args "$@"
  validate

  # Checked after validate so that a usage mistake reports a usage error rather
  # than telling the user to sudo something that was never going to run.
  if [[ "${EUID}" -ne 0 ]]; then
    die "${EX_NOTROOT}" \
      "must run as root. Try: sudo iisu-prepare-persistence --device <device>"
  fi

  resolve_mode
  check_dependencies
  confirm

  if [[ "${MODE}" == "partition" ]]; then
    do_partition
  else
    do_image
  fi
}

main "$@"
