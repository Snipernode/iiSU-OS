#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_ROOT="${IISU_POP_ISO_BUILD_ROOT:-/tmp/iisu-pop-os-iso-build}"
DIST_DIR="${REPO_ROOT}/dist"
SOURCE_ISO=""
OUTPUT_ISO="${DIST_DIR}/iisu-pop-os-custom.iso"

usage() {
  cat <<'EOF'
Usage: bash scripts/build-popos-iso.sh --source-iso /path/to/pop-os.iso [--output /path/to/output.iso]

Remasters an official Pop!_OS ISO by injecting the iiSU shell, embedded setup
scripts, and desktop launchers into the live filesystem.
EOF
}

need_command() {
  local command_name="$1"

  if ! command -v "${command_name}" >/dev/null 2>&1; then
    echo "Missing required command: ${command_name}" >&2
    exit 69
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --source-iso)
      SOURCE_ISO="${2:-}"
      shift 2
      ;;
    --output)
      OUTPUT_ISO="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

if [[ -z "${SOURCE_ISO}" ]]; then
  echo "--source-iso is required." >&2
  usage >&2
  exit 64
fi

if [[ ! -f "${SOURCE_ISO}" ]]; then
  echo "Source ISO not found: ${SOURCE_ISO}" >&2
  exit 66
fi

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run this remaster script as root so it can unpack and rebuild the squashfs." >&2
  exit 77
fi

need_command xorriso
need_command unsquashfs
need_command mksquashfs
need_command rsync

case "${WORK_ROOT}" in
  /tmp/iisu-pop-os-iso-build|/tmp/iisu-pop-os-iso-build/*) ;;
  *)
    echo "Refusing to use unexpected work path: ${WORK_ROOT}" >&2
    exit 1
    ;;
esac

ISO_ROOT="${WORK_ROOT}/iso-root"
ROOTFS_DIR="${WORK_ROOT}/rootfs"
SQUASHFS_PATH="${ISO_ROOT}/casper/filesystem.squashfs"
OVERLAY_DIR="${ROOTFS_DIR}/usr/local/share/iisu-os/pop-os"
SETUP_WRAPPER="${ROOTFS_DIR}/usr/local/bin/iisu-setup-pop-host"
DESKTOP_DIR="${ROOTFS_DIR}/usr/share/applications"
SKEL_DESKTOP_DIR="${ROOTFS_DIR}/etc/skel/Desktop"
LIVE_USER_DESKTOP_DIR="${ROOTFS_DIR}/home/pop-os/Desktop"
SIZE_FILE="${ISO_ROOT}/casper/filesystem.size"
MD5_FILE="${ISO_ROOT}/md5sum.txt"

rm -rf "${WORK_ROOT}"
mkdir -p "${ISO_ROOT}" "${ROOTFS_DIR}" "${DIST_DIR}" "$(dirname "${OUTPUT_ISO}")"

xorriso -osirrox on -indev "${SOURCE_ISO}" -extract / "${ISO_ROOT}" >/dev/null 2>&1

if [[ ! -f "${SQUASHFS_PATH}" ]]; then
  echo "Expected squashfs not found in source ISO: ${SQUASHFS_PATH}" >&2
  exit 65
fi

unsquashfs -d "${ROOTFS_DIR}" "${SQUASHFS_PATH}" >/dev/null

install -d "${ROOTFS_DIR}/opt/iisu-os/shell"
cp -a "${REPO_ROOT}/shell/." "${ROOTFS_DIR}/opt/iisu-os/shell/"

git_rev="$(git -C "${REPO_ROOT}" rev-parse --short HEAD 2>/dev/null || true)"
git_rev="${git_rev:-unknown}"
git_date="$(git -C "${REPO_ROOT}" log -1 --format=%cs 2>/dev/null || true)"
git_date="${git_date:-1970-01-01}"
full_version="${git_date}-${git_rev}"

cat >"${ROOTFS_DIR}/opt/iisu-os/version" <<EOF
version=${full_version}
repo=${REPO_ROOT}
installed=iso-build
EOF

sed \
  -e "s|__IISU_VERSION__|${full_version}|g" \
  -e "s|__IISU_INSTALLED_AT__|${REPO_ROOT}|g" \
  "${REPO_ROOT}/shell/config.js.template" \
  >"${ROOTFS_DIR}/opt/iisu-os/shell/config.js"

install -d "${OVERLAY_DIR}"
cp -a "${REPO_ROOT}/os/pop-os/." "${OVERLAY_DIR}/"

install -d "$(dirname "${SETUP_WRAPPER}")"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-setup-pop-host.sh" "${SETUP_WRAPPER}"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-os-session.sh" "${ROOTFS_DIR}/usr/local/bin/iisu-os-session"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-run-windows-app.sh" "${ROOTFS_DIR}/usr/local/bin/iisu-run-windows-app"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-check-update.sh" "${ROOTFS_DIR}/usr/local/bin/iisu-check-update"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-account.sh" "${ROOTFS_DIR}/usr/local/bin/iisu-account"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-account-ui.sh" "${ROOTFS_DIR}/usr/local/bin/iisu-account-ui"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-actions.sh" "${ROOTFS_DIR}/usr/local/bin/iisu-actions"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-files.sh" "${ROOTFS_DIR}/usr/local/bin/iisu-files"

install -d "${DESKTOP_DIR}" "${SKEL_DESKTOP_DIR}" "${LIVE_USER_DESKTOP_DIR}"
install -m 0644 "${REPO_ROOT}/os/pop-os/iisu-os-setup.desktop" "${DESKTOP_DIR}/iisu-os-setup.desktop"
install -m 0644 "${REPO_ROOT}/os/pop-os/iisu-os-preview.desktop" "${DESKTOP_DIR}/iisu-os-preview.desktop"
install -m 0644 \
  "${REPO_ROOT}/os/pop-os/iisu-account-microsoft.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-account-google.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-account-apple.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-account-local.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-account-iisu.desktop" \
  "${REPO_ROOT}/os/pop-os/iisu-files-open.desktop" \
  "${DESKTOP_DIR}/"
for account_desktop in \
  "iisu-account-microsoft.desktop:Microsoft Account.desktop" \
  "iisu-account-google.desktop:Google Account.desktop" \
  "iisu-account-apple.desktop:Apple ID.desktop" \
  "iisu-account-local.desktop:Local Account.desktop" \
  "iisu-account-iisu.desktop:iiSU Account.desktop" \
  "iisu-files-open.desktop:COSMIC Files.desktop"; do
  source_file="${account_desktop%%:*}"
  display_name="${account_desktop#*:}"
  install -m 0755 "${REPO_ROOT}/os/pop-os/${source_file}" "${SKEL_DESKTOP_DIR}/${display_name}"
  install -m 0755 "${REPO_ROOT}/os/pop-os/${source_file}" "${LIVE_USER_DESKTOP_DIR}/${display_name}"
done
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-os-setup.desktop" "${SKEL_DESKTOP_DIR}/iiSU OS Setup.desktop"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-os-preview.desktop" "${SKEL_DESKTOP_DIR}/iiSU OS Preview.desktop"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-os-setup.desktop" "${LIVE_USER_DESKTOP_DIR}/iiSU OS Setup.desktop"
install -m 0755 "${REPO_ROOT}/os/pop-os/iisu-os-preview.desktop" "${LIVE_USER_DESKTOP_DIR}/iiSU OS Preview.desktop"

cat >"${ROOTFS_DIR}/usr/share/applications/iisu-os-handler.desktop" <<'EOF'
[Desktop Entry]
Name=iiSU OS Actions
Comment=Handle iisu:// links for accounts, cloud storage, and files
Exec=/usr/local/bin/iisu-actions %u
Terminal=false
Type=Application
NoDisplay=true
MimeType=x-scheme-handler/iisu;
EOF

rm -f "${SQUASHFS_PATH}"
mksquashfs "${ROOTFS_DIR}" "${SQUASHFS_PATH}" -noappend >/dev/null

if [[ -f "${SIZE_FILE}" ]]; then
  du -sx --block-size=1 "${ROOTFS_DIR}" | cut -f1 >"${SIZE_FILE}"
fi

if [[ -f "${MD5_FILE}" ]]; then
  (
    cd "${ISO_ROOT}"
    find . -type f ! -name md5sum.txt ! -path './isolinux/boot.cat' -print0 \
      | sort -z \
      | xargs -0 md5sum >"${MD5_FILE}"
  )
fi

rm -f "${OUTPUT_ISO}" "${OUTPUT_ISO}.sha256"
xorriso \
  -indev "${SOURCE_ISO}" \
  -outdev "${OUTPUT_ISO}" \
  -boot_image any replay \
  -map "${ISO_ROOT}" / \
  -commit \
  -end >/dev/null 2>&1

sha256sum "${OUTPUT_ISO}" >"${OUTPUT_ISO}.sha256"

echo "Built ${OUTPUT_ISO}"
echo "Built ${OUTPUT_ISO}.sha256"
