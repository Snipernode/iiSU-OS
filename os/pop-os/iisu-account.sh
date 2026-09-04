#!/usr/bin/env bash
set -euo pipefail

# iiSU OS account manager.
#
# Links five account kinds on the host:
#   local     - a real Linux user account (created via useradd when run as root)
#   microsoft - links a Microsoft account by opening the official sign-in page;
#               the shell never captures or stores the Microsoft password
#   google    - links a Google account via the official sign-in page
#   apple     - links an Apple ID via the official sign-in page
#   iisu      - links the iiSU community account (browser, or the iisu.network
#               API when IISU_API_URL is configured)
#
# Account records are non-secret metadata only (type, identifier, status,
# linked-at). No passwords or tokens are ever written to disk by this tool.

IISU_ACCOUNTS_FILE="${IISU_ACCOUNTS_FILE:-/opt/iisu-os/accounts.json}"
MICROSOFT_SIGNIN_URL="https://account.microsoft.com/"
GOOGLE_SIGNIN_URL="https://accounts.google.com/"
APPLE_SIGNIN_URL="https://account.apple.com/"
IISU_SIGNUP_URL="https://iisu.network/"
IISU_API_URL="${IISU_API_URL:-}"

usage() {
  cat <<'EOF'
Usage: iisu-account <command> [options]

Commands:
  list                              Show linked accounts.
  status                            Show account sync status.
  add local --username NAME         Create a local Linux user (needs root).
  add microsoft --email EMAIL       Link a Microsoft account (opens browser).
  add google --email EMAIL          Link a Google account (opens browser).
  add apple --email EMAIL           Link an Apple ID (opens browser).
  add iisu --username NAME          Link an iiSU account (opens browser / API).
  remove --type TYPE --name NAME    Remove an account record.

Options:
  --username NAME
  --email EMAIL
  --type local|microsoft|google|apple|iisu
  --name NAME

Environment:
  IISU_API_URL   iisu.network API base URL. When set, `add iisu` registers the
                 username against ${IISU_API_URL}/accounts/link before opening
                 the browser for confirmation.
EOF
}

load_state() {
  if [[ -f "${IISU_ACCOUNTS_FILE}" ]]; then
    python3 - "${IISU_ACCOUNTS_FILE}" <<'PYEOF'
import json
import sys

try:
    with open(sys.argv[1]) as fh:
        data = json.load(fh)
    print(json.dumps(data.get("accounts", [])))
except (OSError, ValueError):
    print("[]")
PYEOF
  else
    echo "[]"
  fi
}

account_exists() {
  local type_name="$1"
  local identifier="$2"
  local state
  state="$(load_state)"

  python3 - "${state}" "${type_name}" "${identifier}" <<'PYEOF'
import json
import sys

accounts = json.loads(sys.argv[1])
wanted_type = sys.argv[2]
wanted_id = sys.argv[3]
sys.exit(0 if any(a.get("type") == wanted_type and a.get("identifier") == wanted_id for a in accounts) else 1)
PYEOF
}

write_state() {
  local json_body="$1"
  mkdir -p "$(dirname "${IISU_ACCOUNTS_FILE}")"
  printf '{"accounts":%s}\n' "${json_body}" >"${IISU_ACCOUNTS_FILE}"
  chmod 600 "${IISU_ACCOUNTS_FILE}"
}

append_account() {
  local type_name="$1"
  local identifier="$2"
  local state
  state="$(load_state)"

  local json_body
  json_body="$(python3 - "${state}" "${type_name}" "${identifier}" "linked" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" <<'PYEOF'
import json
import sys

accounts = json.loads(sys.argv[1])
accounts.append({
    "type": sys.argv[2],
    "identifier": sys.argv[3],
    "status": sys.argv[4],
    "linked_at": sys.argv[5],
})
print(json.dumps(accounts, indent=2))
PYEOF
)"

  write_state "${json_body}"
  echo "Linked ${type_name} account \"${identifier}\"." >&2
}

open_browser() {
  local url="$1"

  if command -v xdg-open >/dev/null 2>&1; then
    DISPLAY="${DISPLAY:-:0}" nohup xdg-open "${url}" >/dev/null 2>&1 &
    echo "Opened browser: ${url}" >&2
    echo "Complete the sign-in there. iiSU OS never sees your password." >&2
    return 0
  fi

  echo "No browser opener found. Visit manually: ${url}" >&2
  return 0
}

cmd_list() {
  local state
  state="$(load_state)"

  python3 - "${state}" <<'PYEOF'
import json
import sys

accounts = json.loads(sys.argv[1])
if not accounts:
    print("No accounts linked yet.")
    sys.exit(0)

print(f"{len(accounts)} account(s) linked:")
for a in accounts:
    print(f"  {a['type']:<10} {a['identifier']:<32} {a['status']} (linked {a['linked_at']})")
PYEOF
}

cmd_status() {
  local state
  state="$(load_state)"

  python3 - "${state}" <<'PYEOF'
import json
import sys

accounts = json.loads(sys.argv[1])
kinds = {}
for a in accounts:
    kind = a.get("type", "?")
    kinds[kind] = kinds.get(kind, 0) + 1
print("Account status")
for merged in sorted(set(kinds.keys()) | {"local", "microsoft", "google", "apple", "iisu"}):
    print(f"  {merged:<10} {kinds.get(merged, 0)}")
PYEOF
}

cmd_add_local() {
  local username="${1:-}"

  if [[ -z "${username}" ]]; then
    echo "--username is required for local accounts." >&2
    exit 64
  fi

  if account_exists local "${username}"; then
    echo "Local account \"${username}\" is already linked." >&2
    return 0
  fi

  if [[ "${EUID}" -ne 0 ]]; then
    echo "Creating a local Linux user requires root. Re-run with sudo or pkexec." >&2
    exit 77
  fi

  if id "${username}" >/dev/null 2>&1; then
    echo "Linux user \"${username}\" already exists." >&2
  else
    useradd --create-home --shell /bin/bash "${username}"
    echo "Created local Linux user \"${username}\"." >&2
    echo "Set a password with: sudo passwd ${username}" >&2
  fi

  append_account local "${username}"
}

cmd_add_microsoft() {
  local email="${1:-}"

  if [[ -z "${email}" ]]; then
    echo "--email is required for Microsoft accounts." >&2
    exit 64
  fi

  if account_exists microsoft "${email}"; then
    echo "Microsoft account \"${email}\" is already linked." >&2
    return 0
  fi

  open_browser "${MICROSOFT_SIGNIN_URL}"
  append_account microsoft "${email}"
}

cmd_add_google() {
  local email="${1:-}"

  if [[ -z "${email}" ]]; then
    echo "--email is required for Google accounts." >&2
    exit 64
  fi

  if account_exists google "${email}"; then
    echo "Google account \"${email}\" is already linked." >&2
    return 0
  fi

  open_browser "${GOOGLE_SIGNIN_URL}"
  append_account google "${email}"
}

cmd_add_apple() {
  local email="${1:-}"

  if [[ -z "${email}" ]]; then
    echo "--email is required for Apple accounts." >&2
    exit 64
  fi

  if account_exists apple "${email}"; then
    echo "Apple account \"${email}\" is already linked." >&2
    return 0
  fi

  open_browser "${APPLE_SIGNIN_URL}"
  append_account apple "${email}"
}

cmd_add_iisu() {
  local username="${1:-}"

  if [[ -z "${username}" ]]; then
    echo "--username is required for iiSU accounts." >&2
    exit 64
  fi

  if account_exists iisu "${username}"; then
    echo "iiSU account \"${username}\" is already linked." >&2
    return 0
  fi

  if [[ -n "${IISU_API_URL}" && -n "${IISU_API_URL%/}" ]]; then
    local api="${IISU_API_URL%/}/accounts/link"
    if command -v curl >/dev/null 2>&1; then
      if curl -fsS --connect-timeout 6 --max-time 15 \
        -X POST \
        -H "Content-Type: application/json" \
        --data "{\"username\":\"${username}\",\"source\":\"iisu-os\"}" \
        "${api}" >/dev/null 2>&1; then
        echo "Registered ${username} with the iiSU API (${api})." >&2
      else
        echo "iiSU API unreachable (${api}); falling back to the browser flow." >&2
      fi
    fi
  fi

  open_browser "${IISU_SIGNUP_URL}"
  append_account iisu "${username}"
}

cmd_remove() {
  local type_name="${1:-}"
  local name="${2:-}"
  local state
  state="$(load_state)"

  if [[ -z "${type_name}" || -z "${name}" ]]; then
    echo "--type and --name are required to remove an account." >&2
    exit 64
  fi

  local json_body
  json_body="$(python3 - "${state}" "${type_name}" "${name}" <<'PYEOF'
import json
import sys

accounts = [a for a in json.loads(sys.argv[1])
            if not (a.get("type") == sys.argv[2] and a.get("identifier") == sys.argv[3])]
print(json.dumps(accounts, indent=2))
PYEOF
)"

  write_state "${json_body}"
  echo "Removed ${type_name} account \"${name}\" (or nothing matched)." >&2
}

main() {
  local command="${1:-}"
  shift 2>/dev/null || true

  case "${command}" in
    list)
      cmd_list
      ;;
    status)
      cmd_status
      ;;
    add)
      local kind="${1:-}"
      shift 2>/dev/null || true
      case "${kind}" in
        local)
          local username=""
          while [[ $# -gt 0 ]]; do
            case "$1" in
              --username) username="${2:-}"; shift 2 ;;
              *) shift ;;
            esac
          done
          cmd_add_local "${username}"
          ;;
        microsoft)
          local email=""
          while [[ $# -gt 0 ]]; do
            case "$1" in
              --email) email="${2:-}"; shift 2 ;;
              *) shift ;;
            esac
          done
          cmd_add_microsoft "${email}"
          ;;
        google)
          local email=""
          while [[ $# -gt 0 ]]; do
            case "$1" in
              --email) email="${2:-}"; shift 2 ;;
              *) shift ;;
            esac
          done
          cmd_add_google "${email}"
          ;;
        apple)
          local email=""
          while [[ $# -gt 0 ]]; do
            case "$1" in
              --email) email="${2:-}"; shift 2 ;;
              *) shift ;;
            esac
          done
          cmd_add_apple "${email}"
          ;;
        iisu)
          local username=""
          while [[ $# -gt 0 ]]; do
            case "$1" in
              --username) username="${2:-}"; shift 2 ;;
              *) shift ;;
            esac
          done
          cmd_add_iisu "${username}"
          ;;
        *)
          usage
          exit 64
          ;;
      esac
      ;;
    remove)
      local remove_type=""
      local remove_name=""
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --type) remove_type="${2:-}"; shift 2 ;;
          --name) remove_name="${2:-}"; shift 2 ;;
          *) shift ;;
        esac
      done
      cmd_remove "${remove_type}" "${remove_name}"
      ;;
    *)
      usage
      exit 64
      ;;
  esac
}

main "$@"