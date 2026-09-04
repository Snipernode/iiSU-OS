# Windows EXE Support

This branch supports Windows payloads through a layered compatibility model.
For managed binaries it avoids Wine entirely.

The main launcher is:

```bash
/usr/local/bin/iisu-run-windows-app /path/to/program.exe
```

## Native .NET First, Wine As Fallback

The wrapper checks each payload and runs it with the least heavyweight option:

- **Managed .NET assemblies** (`.exe` / `.dll` with a CLI manifest) are executed
  **natively with Mono**. No Wine process is spawned, no Windows compatibility
  process runs, and no Windows-update bloatware is ever pulled in.
- **`.msi` packages** are first extracted with `msiextract`; if the entry
  payload is a managed assembly it is run natively. Otherwise Wine's
  `msiexec /i` is used for full MSI install semantics.
- **True Win32 / WPF payloads**, `.bat`, `.cmd`, and `.com` fall back to Wine.

The Wine fallback uses this prefix by default:

```text
~/.local/share/iisu-os/wineprefix
```

Set `IISU_WINEPREFIX` to use a different prefix.

## What The Wrapper Handles

- `.exe`
- `.dll`
- `.msi`
- `.bat`
- `.cmd`
- `.com`

## What It Does Not Pretend To Support

- AppX and MSIX packages
- kernel driver installers
- anti-cheat workloads that still require real Windows
- software that depends on a full Windows shell and service stack

Those classes should go to the Windows VM fallback instead.

## Wider Compatibility Stack

The full host setup includes:

- Mono runtime, utils, and WinForms (native .NET execution)
- msitools (native MSI extraction and table inspection)
- Wine and Winetricks
- Wine32 where the host release makes it available
- Bottles
- Heroic
- Steam
- Lutris
- KVM/libvirt/OVMF for the Windows VM path
