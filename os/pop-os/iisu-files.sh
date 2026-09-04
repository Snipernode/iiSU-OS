#!/usr/bin/env bash
set -euo pipefail

# iiSU OS Files bridge.
#
# Opens the COSMIC Files file manager and connects linked cloud accounts to
# the file system. rclone performs its own browser-based OAuth flow and keeps
# tokens in the user's home config; this tool never stores credentials itself.
#
# Usage: iisu-files <command> [options]
#
#   open                        Open COSMIC Files (fallbacks: nautilus, pcmanfm).
#   cloud-status                Show linked accounts + rclone remotes + mounts.
#   cloud-link <kind>           Link cloud storage (interactive rclone config).
#   cloud-mount <remote>        Mount an rclone remote to ~/iisu-cloud/<remote>.
#   cloud-unmount <remote>      Unmount a previously mounted rclone remote.

ACCOUNTS_FILE="${IISU_ACCOUNTS_FILE:-/opt/iisu-os/accounts.json}"
RCLONE_BIN="${RCLONE_BIN:-rclone}"
MOUNT_ROOT="${IISU_CLOUD_MOUNT_ROOT:-${HOME}/iisu-cloud}"
RCLONE_REMOTE_PREFIX="iisu"

usage() {
  cat >&2 <<'EOF'
Usage: iisu-files <command> [options]

Commands:
  open                        Open COSMIC Files.
  cloud-status                Show cloud accounts, rclone remotes, and mounts.
  cloud-link <kind>           Link Google Drive / OneDrive via rclone.
  cloud-mount <remote>        Mount an rclone remote.
  cloud-unmount <remote>      Unmount an rclone remote.
EOF
}

existing_accounts() {
  if [[ -f "${ACCOUNTS_FILE}" ]]; then
    python3 - "${ACCOUNTS_FILE}" <<'PYEOF'
import json
import sys

try:
    with open(sys.argv[1]) as fh:
        data = json.load(fh)
except (OSError, ValueError):
    data = {}
for a in data.get("accounts", []):
    kind = a.get("type", "?")
    ident = a.get("identifier", "?")
    if kind in ("microsoft", "google", "apple"):
        print(f"{kind} {ident}")
PYEOF
  fi
}

cmd_open() {
  if command -v cosmic-files >/dev/null 2>&1; then
    DISPLAY="${DISPLAY:-:0}" nohup cosmic-files >/dev/null 2>&1 &
    echo "Opened COSMIC Files." >&2
    return 0
  fi

  if command -v cosmic-files-analyzer >/dev/null 2>&1; then
    echo "COSMIC Files is not runnable here; trying the preview launcher." >&2
  fi

  for fallback in nautilus pcmanfm thunar dolphin; do
    if command -v "${fallback}" >/dev/null 2>&1; then
      DISPLAY="${DISPLAY:-:0}" nohup "${fallback}" "${HOME}" >/dev/null 2>&1 &
      echo "Opened ${fallback} (COSMIC Files not installed)." >&2
      return 0
    fi
  done

  echo "No file manager found. Install cosmic-files." >&2
  exit 69
}

cmd_cloud_status() {
  echo "== Linked cloud accounts =="
  local linked
  linked="$(existing_accounts)"
  if [[ -z "${linked}" ]]; then
    echo "  none (add a Microsoft, Google, or Apple account in the Accounts panel)"
  else
    echo "${linked}" | sed 's/^/  /'
  fi

  echo "== rclone remotes =="
  if command -v "${RCLONE_BIN}" >/dev/null 2>&1; then
    "${RCLONE_BIN}" listremotes 2>/dev/null | sed 's/^/  /' || true
  else
    echo "  rclone not installed."
  fi

  echo "== Cloud mounts =="
  if [[ -d "${MOUNT_ROOT}" ]]; then
    find "${MOUNT_ROOT}" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | while read -r mount; do
      if mountpoint -q "${MOUNT_ROOT}/${mount}" 2>/dev/null; then
        echo "  ${mount} (mounted)"
      else
        echo "  ${mount} (unmounted)"
      fi
    done
  else
    echo "  none"
  fi
}

cmd_cloud_link() {
  local kind="${1:-}"

  if ! command -v "${RCLONE_BIN}" >/dev/null 2>&1; then
    echo "rclone is required to link cloud storage: sudo apt install rclone" >&2
    exit 69
  fi

  case "${kind}" in
    google)
      echo "Linking Google Drive via rclone. Complete the browser flow when it opens."
      echo "Name the remote: ${RCLONE_REMOTE_PREFIX}-google"
      "${RCLONE_BIN}" config create "${RCLONE_REMOTE_PREFIX}-google" drive
      ;;
    microsoft)
      echo "Linking Microsoft OneDrive via rclone. Complete the browser flow when it opens."
      echo "Name the remote: ${RCLONE_REMOTE_PREFIX}-microsoft"
      "${RCLONE_BIN}" config create "${RCLONE_REMOTE_PREFIX}-microsoft" onedrive
      ;;
    apple)
      echo "Apple iCloud has no official rclone backend."
      echo "Cloud-fuse and other community tools are not bundled for security."
      echo "Use icloud.com in the browser, or SMB/WebDAV if your NAS hosts iCloud shares."
      ;;
    *)
      echo "cloud-link expects 'google', 'microsoft', or 'apple'." >&2
      exit 64
      ;;
  esac
}

cmd_cloud_mount() {
  local remote="${1:-}"

  if [[ -z "${remote}" ]]; then
    echo "cloud-mount expects a remote name (see cloud-status)." >&2
    exit 64
  fi

  if ! command -v "${RCLONE_BIN}" >/dev/null 2>&1; then
    echo "rclone is required to mount cloud storage." >&2
    exit 69
  fi

  local point="${MOUNT_ROOT}/${remote}"
  install -d "${MOUNT_ROOT}"
  mkdir -p "${point}"

  if mountpoint -q "${point}" 2>/dev/null; then
    echo "${remote} is already mounted at ${point}." >&2
    return 0
  fi

  echo "Mounting ${remote}: to ${point} ..." >&2
  DISPLAY="${DISPLAY:-:0}" nohup "${RCLONE_BIN}" mount "${remote}:" "${point}" --daemon >/dev/null 2>&1 &
  sleep 1

  if mountpoint -q "${point}" 2>/dev/null; then
    echo "Mounted ${remote} at ${point}." >&2
  else
    echo "Mount attempt started; check 'rclone mount' output if it failed." >&2
  fi
}

cmd_cloud_unmount() {
  local remote="${1:-}"

  if [[ -z "${remote}" ]]; then
    echo "cloud-unmount expects a remote name." >&2
    exit 64
  fi

  local point="${MOUNT_ROOT}/${remote}"
  if ! mountpoint -q "${point}" 2>/dev/null; then
    echo "${remote} is not mounted at ${point}." >&2
    return 0
  fi

  if command -v fusermount3 >/dev/null 2>&1; then
    fusermount3 -u "${point}"
  elif command -v fusermount >/dev/null 2>&1; then
    fusermount -u "${point}"
  else
    echo "No fusermount available to unmount ${point}." >&2
    exit 69
  fi

  echo "Unmounted ${remote}." >&2
}

command_name="${1:-}"
shift 2>/dev/null || true

case "${command_name}" in
  open)
    cmd_open
    ;;
  cloud-status)
    cmd_cloud_status
    ;;
  cloud-link)
    cmd_cloud_link "${1:-}"
    ;;
  cloud-mount)
    cmd_cloud_mount "${1:-}"
    ;;
  cloud-unmount)
    cmd_cloud_unmount "${1:-}"
    ;;
  *)
    usage
    exit 64
    ;;
esac