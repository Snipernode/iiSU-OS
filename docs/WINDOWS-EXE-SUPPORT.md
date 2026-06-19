# Windows EXE Support

This branch supports Windows payloads through a layered compatibility model.

The main launcher is:

```bash
/usr/local/bin/iisu-run-windows-app /path/to/program.exe
```

The wrapper uses this Wine prefix by default:

```text
~/.local/share/iisu-os/wineprefix
```

Set `IISU_WINEPREFIX` to use a different prefix.

## What The Wrapper Handles

- `.exe`
- `.bat`
- `.cmd`
- `.com`
- `.msi`

`.msi` files are launched with `msiexec /i`.

## What It Does Not Pretend To Support

- AppX and MSIX packages
- kernel driver installers
- anti-cheat workloads that still require real Windows
- software that depends on a full Windows shell and service stack

Those classes should go to the Windows VM fallback instead.

## Wider Compatibility Stack

The full host setup includes:

- Wine and Winetricks
- Wine32 where the host release makes it available
- Bottles
- Heroic
- Steam
- Lutris
- KVM/libvirt/OVMF for the Windows VM path

## Important Constraint

This is not native Linux execution of Windows programs.

It is a compatibility stack plus a Windows fallback path. That is the practical
way to target broad Windows 10 and newer application coverage on a Linux host
without making false promises about unsupported software classes.
