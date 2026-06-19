#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run this setup as root on the Pop!_OS host: sudo bash scripts/setup-popos-host.sh" >&2
  exit 77
fi

bash "${REPO_ROOT}/os/pop-os/install-popos-compat.sh"
bash "${REPO_ROOT}/os/pop-os/install-iisu-pop-shell.sh"

cat <<'EOF'
iiSU OS Pop!_OS host setup complete.

Next steps:
- Reboot to apply group membership and autologin changes cleanly.
- Launch Windows payloads with /usr/local/bin/iisu-run-windows-app.
- Use Bottles, Heroic, Lutris, or the Windows VM fallback for apps that Wine alone cannot handle.
EOF
