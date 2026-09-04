#!/usr/bin/env bash
set -euo pipefail

# iisu:// URL scheme router for the iiSU OS kiosk shell.
#
# The desktop file iisu-os-handler.desktop registers x-scheme-handler/iisu and
# Exec is this script with %u (the full iisu://... URI). It routes to the
# account manager UI or the Files/cloud bridge depending on the path.

ACCOUNTS_UI="${IISU_ACCOUNTS_UI_BIN:-/usr/local/bin/iisu-account-ui}"
FILES_BIN="${IISU_FILES_BIN:-/usr/local/bin/iisu-files}"

target="${1:-}"

case "${target}" in
  iisu://accounts/*)
    exec "${ACCOUNTS_UI}" "${target}"
    ;;
  iisu://files/*)
    files_args="${target#iisu://files/}"
    files_args="${files_args//\// }"
    read -r -a parts <<<"${files_args}"
    exec "${FILES_BIN}" "${parts[@]}"
    ;;
  "")
    echo "Expected an iisu:// target." >&2
    exit 64
    ;;
  *)
    echo "Unhandled iisu:// target: ${target}" >&2
    exit 64
    ;;
esac