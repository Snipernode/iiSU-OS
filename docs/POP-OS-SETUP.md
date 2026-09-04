# Pop!_OS Host Setup

This file documents the embedded host setup path used by the remastered Pop!_OS
ISO.

The live ISO and the installed system can run:

```bash
sudo /usr/local/bin/iisu-setup-pop-host
```

That wrapper runs:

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
