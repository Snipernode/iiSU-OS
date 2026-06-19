# iiSU OS

iiSU OS is a community-made console-style operating system project.

On this branch, the project is a standalone Pop!_OS host path focused on two
things:

- booting straight into the iiSU shell
- running as many Windows applications and games as Linux can realistically support

## Important Notice

iiSU OS is not the original iiSU Android frontend.

This project is not made by the original iiSU team, does not represent them,
and does not announce features for iiSU itself. It is a separate community OS
project inspired by the idea of a clean, controller-friendly gaming interface.

## What This Branch Does

- Installs the iiSU shell on top of Pop!_OS.
- Creates a dedicated `iisu` kiosk user with tty1 autologin.
- Launches the shell from `/opt/iisu-os/shell/index.html`.
- Installs a Windows compatibility stack built around Wine, Wine32, Bottles,
  Heroic, Lutris, Steam, and a Windows VM fallback.
- Exposes `/usr/local/bin/iisu-run-windows-app` for local Windows payloads.
- Keeps games, ROMs, BIOS files, and user content out of the repo.

## Quick Start

Run this on the Pop!_OS machine:

```bash
sudo bash scripts/setup-popos-host.sh
```

That setup path installs the compatibility stack, installs the shell, and wires
autologin on tty1.

## Windows Compatibility Model

This branch does not claim Linux can run every Windows 10 and newer
application directly.

The supported strategy is:

- direct Wine execution for normal `.exe` and `.msi` payloads
- managed prefixes and storefront tooling through Bottles, Heroic, Lutris, and Steam
- a Windows VM fallback for MSIX/AppX packages, driver installers, anti-cheat,
  DRM-heavy software, and apps that need real Windows services

## Target Hardware

The original low-end target is still:

- Acer Aspire One AO1-431 / Cloudbook 14 class hardware
- Intel Celeron N3050 or similar
- 2 GB RAM
- 32 GB or 64 GB eMMC storage

Other x86-64 PCs may work better than that hardware, especially for modern
Windows applications and VM use.

## What Is Not Included

- No games.
- No ROMs.
- No BIOS files.
- No guarantee that every Windows application will run through Linux alone.
- No Secure Boot signing yet.

## Useful Docs

- [Pop!_OS Host Setup](docs/POP-OS-SETUP.md)
- [Windows EXE Support](docs/WINDOWS-EXE-SUPPORT.md)
- [Pop!_OS Windows Compatibility](docs/POP-OS-WINDOWS-COMPAT.md)
- [Acer AO1-431 Hardware Notes](docs/HARDWARE-AO1-431.md)
- [Roadmap](docs/ROADMAP.md)
- [Legal Notice](docs/LEGAL-NOTICE.md)

## License

iiSU OS is licensed under the MIT License. See [LICENSE](LICENSE).
