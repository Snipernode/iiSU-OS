#!/usr/bin/env bash
set -euo pipefail

# iiSU OS update checker.
#
# Mirrors the update model used by the original iiSU Android frontend: a
# catalog.json is published in the repository and the running system compares
# its own revision against the catalog's "system" artifact. The kiosk shell
# calls this with --json; humans can run it without flags.

IISU_BASE="${IISU_BASE:-/opt/iisu-os}"
VERSION_FILE="${IISU_VERSION_FILE:-${IISU_BASE}/version}"
GITHUB_REPO="${IISU_GITHUB_REPO:-Snipernode/iiSU-OS}"
GITHUB_BRANCH="${IISU_GITHUB_BRANCH:-popos-windows-compat}"
CATALOG_URL="${IISU_CATALOG_URL:-https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/updates/catalog.json}"
API_URL="https://api.github.com/repos/${GITHUB_REPO}/commits/${GITHUB_BRANCH}"
CURL_TIMEOUT="${IISU_UPDATE_TIMEOUT:-10}"

remote_version=
remote_release_page=

installed_version() {
  if [[ -f "${VERSION_FILE}" ]]; then
    grep -E '^version=' "${VERSION_FILE}" | head -n1 | cut -d= -f2-
    return
  fi

  echo "0.0.0-unknown"
}

installed_source() {
  if [[ -f "${VERSION_FILE}" ]]; then
    grep -E '^repo=' "${VERSION_FILE}" | head -n1 | cut -d= -f2-
  fi
}

fetch_catalog() {
  local body
  body="$(curl --silent --max-time "${CURL_TIMEOUT}" --fail "${CATALOG_URL}")" || return 1

  remote_version="$(printf '%s' "${body}" \
    | awk '
        /"system"[[:space:]]*:/ { in_system = 1 }
        in_system && /"version"[[:space:]]*:[[:space:]]*"/ {
          line = $0
          sub(/^.*"version"[[:space:]]*:[[:space:]]*"/, "", line)
          sub(/".*$/, "", line)
          print line
          exit
        }
      ' \
    | head -n1)"
  remote_release_page="$(printf '%s' "${body}" \
    | awk '
        /"system"[[:space:]]*:/ { in_system = 1 }
        in_system && /"releasePageUrl"[[:space:]]*:[[:space:]]*"/ {
          line = $0
          sub(/^.*"releasePageUrl"[[:space:]]*:[[:space:]]*"/, "", line)
          sub(/".*$/, "", line)
          print line
          exit
        }
      ' \
    | head -n1)"

  [[ -n "${remote_version}" ]]
}

fetch_latest_commit() {
  local body
  body="$(curl --silent --max-time "${CURL_TIMEOUT}" --fail "${API_URL}")" || return 1

  remote_version="$(printf '%s' "${body}" \
    | grep -o '"date": *"[^"]*"' \
    | head -n1 \
    | sed 's/"date": *"\([^"]*\)"/\1/')"

  [[ -n "${remote_version}" ]]
}

resolve_remote() {
  if ! command -v curl >/dev/null 2>&1; then
    echo "curl is required for update checks." >&2
    return 1
  fi

  if fetch_catalog; then
    return 0
  fi

  if fetch_latest_commit; then
    return 0
  fi

  remote_version="offline"
  remote_release_page=""
  return 0
}

compare_versions() {
  local local_version="$1"
  local remote_version="$2"

  if [[ "${remote_version}" == "offline" || "${remote_version}" == "error" ]]; then
    printf 'offline'
    return
  fi

  local local_date="${local_version%%T*}"
  local remote_date="${remote_version%%T*}"
  local_date="${local_date:0:10}"
  remote_date="${remote_date:0:10}"

  if [[ -z "${remote_date}" ]]; then
    printf 'error'
    return
  fi

  if [[ "${local_date}" > "${remote_date}" ]]; then
    printf 'ahead'
    return
  fi

  if [[ "${local_date}" == "${remote_date}" ]]; then
    printf 'current'
    return
  fi

  printf 'outdated'
}

report_human() {
  local local_version="$1"
  local remote_version="$2"
  local status="$3"

  cat <<EOF
iiSU OS update status
  installed from: ${installed_source:-unknown}
  installed revision: ${local_version}
  catalog revision (${GITHUB_REPO} @ ${GITHUB_BRANCH}): ${remote_version}
  release page: ${remote_release_page:-https://github.com/${GITHUB_REPO}/releases}

Status: ${status}
EOF

  case "${status}" in
    outdated)
      echo "An update is available. Visit the release page above or:"
      echo "  git -C <your iiSU OS checkout> pull --rebase"
      echo "  sudo bash os/pop-os/install-iisu-pop-shell.sh"
      ;;
    current)
      echo "Your install is up to date."
      ;;
    ahead)
      echo "Your local build is ahead of the published catalog."
      ;;
    offline)
      echo "Could not reach GitHub. Check network connectivity and try again."
      ;;
  esac
}

report_json() {
  local local_version="$1"
  local remote_version="$2"
  local status="$3"

  local source="unknown"
  if [[ -n "${installed_source:-}" ]]; then
    source="${installed_source//\"/\\\"}"
  fi

  local release_page="${remote_release_page:-https://github.com/${GITHUB_REPO}/releases}"
  local page_escaped="${release_page//\"/\\\"}"

  printf '{"repo":"%s","branch":"%s","installed_source":"%s","installed_ref":"%s","latest_ref":"%s","release_page":"%s","status":"%s"}\n' \
    "${GITHUB_REPO}" \
    "${GITHUB_BRANCH}" \
    "${source}" \
    "${local_version}" \
    "${remote_version}" \
    "${page_escaped}" \
    "${status}"
}

usage() {
  cat >&2 <<EOF
Usage: iisu-check-update [--json]

Checks the published updates/catalog.json in the iiSU OS GitHub repository and
compares its "system" artifact revision with the revision this system was
installed from. Falls back to the branch commit date if the catalog is missing.

  --json   Print JSON for the kiosk shell instead of human text.
EOF
}

LOCAL_VERSION="$(installed_version)"
installed_source="$(installed_source)"
resolve_remote
STATUS="$(compare_versions "${LOCAL_VERSION}" "${remote_version}")"

case "${1:-}" in
  "")
    report_human "${LOCAL_VERSION}" "${remote_version}" "${STATUS}"
    ;;
  --json)
    report_json "${LOCAL_VERSION}" "${remote_version}" "${STATUS}"
    ;;
  -h|--help)
    usage
    exit 0
    ;;
  *)
    usage
    exit 64
    ;;
esac