# Pop!_OS Host Setup

This branch is designed to stand on its own as a Pop!_OS host install path.

The main entry point is:

```bash
sudo bash scripts/setup-popos-host.sh
```

That script runs two layers:

1. [os/pop-os/install-popos-compat.sh](../os/pop-os/install-popos-compat.sh)
2. [os/pop-os/install-iisu-pop-shell.sh](../os/pop-os/install-iisu-pop-shell.sh)

## What It Sets Up

- `i386` multiarch for Wine32 support where the host release provides it
- Wine, Winetricks, Steam, Lutris, Bottles, Heroic, and KVM/VM tooling
- the iiSU shell under `/opt/iisu-os/shell`
- `/usr/local/bin/iisu-os-session`
- `/usr/local/bin/iisu-run-windows-app`
- a dedicated `iisu` user with tty1 autologin
- `startx` on tty1 into the iiSU shell

## Notes

- Reboot after setup so new groups and autologin changes apply cleanly.
- The session script prefers a local Chromium-family browser, then falls back to the Flathub Chromium app ID `org.chromium.Chromium`.
- The Windows wrapper handles `.exe`, `.bat`, `.cmd`, `.com`, and `.msi`.
- `AppX` and `MSIX` payloads are intentionally redirected to the Windows VM fallback.

## Legacy Files

The older Debian live-media files still exist under `os/debian` for reference,
but they are not the default path for this branch.
