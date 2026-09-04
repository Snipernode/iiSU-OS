# iiSU OS

iiSU OS is a community-made console-style operating system project.

On this branch, the project is a standalone Pop!_OS ISO path focused on two
things:

- booting from a Pop!_OS-based ISO that already contains the iiSU overlay
- running as many Windows applications and games as Linux can realistically support

## Important Notice

iiSU OS is not the original iiSU Android frontend.

This project is not made by the original iiSU team, does not represent them,
and does not announce features for iiSU itself. It is a separate community OS
project inspired by the idea of a clean, controller-friendly gaming interface.

## What This Branch Does

- Remasters an official Pop!_OS ISO into an iiSU-customized ISO.
- Injects the iiSU shell into the live filesystem.
- Embeds the Pop!_OS setup and compatibility scripts in the ISO.
- Adds desktop launchers for `iiSU OS Setup` and `iiSU OS Preview`.
- Keeps the Windows compatibility stack centered on Wine, Wine32, Bottles,
  Heroic, Lutris, Steam, and a Windows VM fallback.

## Quick Start

From Windows with WSL installed:

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/build-popos-iso-wsl.ps1 -SourceIso C:\path\to\pop-os.iso
```

That writes:

```text
dist/iisu-pop-os-custom.iso
dist/iisu-pop-os-custom.iso.sha256
```

## Windows Compatibility Model

This branch does not claim Linux can run every Windows 10 and newer
application directly.

The supported strategy is:

- native `.NET` execution with Mono for managed `.exe`/`.dll` (no Wine process,
  no Windows update bloatware, minimal RAM footprint)
- direct Wine execution for Win32/WPF `.exe`, `.msi`, `.bat`, `.cmd`, and `.com`
- managed prefixes and storefront tooling through Bottles, Heroic, Lutris, and Steam
- a Windows VM fallback for MSIX/AppX packages, driver installers, anti-cheat,
  DRM-heavy software, and apps that need real Windows services

## Updates

iiSU OS checks its own GitHub repository for updates, not Windows Update.
There is no Windows Update bloatware to worry about. The update model mirrors
the original iiSU Android frontend: a `updates/catalog.json` is published in the
repository and the running system compares its own revision against the
catalog's `"system"` artifact.

- At install time, the installer records the source revision in
  `/opt/iisu-os/version` and bakes `config.js` into the shell.
- The kiosk shell fetches `updates/catalog.json` from the `popos-windows-compat`
  branch of `github.com/Snipernode/iiSU-OS` and shows update status plus a
  release-page link when an update is available. It falls back to the branch
  commit date if the catalog is unreachable.
- `iisu-check-update` is installed at `/usr/local/bin/iisu-check-update` and
  reports status as plain text or JSON:

  ```bash
  iisu-check-update
  iisu-check-update --json
  ```

- The check degrades to "offline" without breaking the shell if GitHub is
  unreachable, so a network outage never blocks the OS.

## Accounts

iiSU OS links accounts without ever storing passwords:

- `iisu-account` at `/usr/local/bin/iisu-account` manages five account kinds
  (Microsoft, Google, Apple, local, and iiSU) and records only non-secret
  metadata in `/opt/iisu-os/accounts.json`.
- Every online sign-in happens in the user's browser on the official page
  (Microsoft, Google, Apple); the shell and manager never capture the password.
- Local accounts are real Linux users (`useradd`), not fake entries.
- iiSU accounts link through iisu.network and can use `IISU_API_URL` when an API
  endpoint is published.
- The kiosk shell exposes **Accounts** and **Files** panels (`iisu://...` scheme
  handled by `iisu-actions`, which routes to `iisu-account-ui` and `iisu-files`),
  with desktop toasts for account and update events. Launchers installed:
  *Microsoft Account*, *Google Account*, *Apple ID*, *Local Account*,
  *iiSU Account*, and *COSMIC Files*.
- **Files** opens COSMIC Files and mounts Google Drive / OneDrive through
  `rclone` (browser OAuth, tokens stay in the user's rclone config).

```bash
iisu-account list
iisu-account add microsoft --email user@example.com
iisu-account add google --email user@gmail.com
iisu-account add apple --email user@icloud.com
iisu-account add iisu --username player1
iisu-account add local --username guest        # needs root
iisu-account remove --type iisu --name player1
iisu-files open
iisu-files cloud-status
```

## Useful Docs

- [Pop!_OS ISO Path](docs/POP-OS-ISO.md)
- [Pop!_OS Host Setup](docs/POP-OS-SETUP.md)
- [Windows EXE Support](docs/WINDOWS-EXE-SUPPORT.md)
- [Pop!_OS Windows Compatibility](docs/POP-OS-WINDOWS-COMPAT.md)
- [Accounts](docs/ACCOUNTS.md)
- [Acer AO1-431 Hardware Notes](docs/HARDWARE-AO1-431.md)
- [Roadmap](docs/ROADMAP.md)
- [Legal Notice](docs/LEGAL-NOTICE.md)

## License

iiSU OS is licensed under the MIT License. See [LICENSE](LICENSE).
