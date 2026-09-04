# Pop!_OS Windows Compatibility

This branch uses Pop!_OS as the primary host path instead of the older Debian
live-image flow.

The goal is not to pretend Linux can run every Windows 10 and newer workload
directly. That claim is not defensible. The actual target is:

- Run managed .NET payloads natively with Mono so no Wine process is involved.
- Run as many normal Windows desktop applications and games as possible through
  Wine, Wine32, Proton-adjacent launchers, and Bottles.
- Keep a clean launcher path for local `.exe` and `.msi` payloads.
- Provide a Windows VM fallback for the classes of software Linux compatibility
  layers still do not cover reliably.

## Compatibility Model

Tier 0: Native .NET execution

- `mono-runtime`, `mono-utils`, `libmono-system-windows-forms4.0-cil`
- `msitools` (`msiextract`) for native MSI inspection and extraction
- `iisu-run-windows-app` automatically runs managed `.exe`/`.dll` directly with
  Mono, skipping Wine entirely for non-WPF managed assemblies
- No Windows-update bloatware, no Wine server, and a minimal RAM footprint

Tier 1: Wine-first local execution

- `wine`, `wine64`, `wine32`, and `winetricks`
- `iisu-run-windows-app` wrapper for local `.exe` and `.msi`
- WPF (Mono-unsupported) and true Win32 binaries still route through Wine
- Best fit for ordinary desktop tools, launchers, indie games, and older
  commercial software

Tier 2: Storefront and managed-prefix tooling

- Bottles from Flathub: `com.usebottles.bottles`
- Heroic from Flathub: `com.heroicgameslauncher.hgl`
- Lutris and Steam on the host

Tier 3: Real Windows fallback

- QEMU/KVM via `virt-manager`, `ovmf`, `swtpm`, and `libvirt`
- Required for software that depends on kernel drivers, anti-cheat, protected
  DRM paths, or a full Windows shell and service stack

## Classes That Still Need Windows

- Microsoft Store, AppX, and MSIX packages
- Kernel-mode drivers and driver installers
- Games with unsupported anti-cheat
- Software with invasive DRM or device-service dependencies
- Enterprise apps that require exact Windows services, COM behavior, or group
  policy expectations

## Bootstrap

On a Pop!_OS install:

```bash
sudo bash scripts/setup-popos-host.sh
```

The setup path:

1. Enables `i386` multiarch
2. Installs the Pop!_OS apt package set from [os/pop-os/packages.txt](../os/pop-os/packages.txt)
3. Adds Flathub and installs the Flatpak apps from [os/pop-os/flatpaks.txt](../os/pop-os/flatpaks.txt)
4. Enables libvirt services where available
5. Adds the target user to the `kvm` and `libvirt` groups
6. Installs the iiSU shell and kiosk session on the host

## Launcher Wrapper

The branch includes [os/pop-os/iisu-run-windows-app.sh](../os/pop-os/iisu-run-windows-app.sh).

- `.exe` and `.dll` are checked for a CLI manifest first; managed non-WPF
  assemblies run natively with Mono
- `.msi` files are extracted with `msiextract` first; full install semantics fall
  back to `wine msiexec /i`
- `.bat`, `.cmd`, and `.com` files route through Wine
- `.appx` and `.msix` payloads are rejected and redirected to the Windows VM path

That split is intentional. It avoids pretending unsupported Windows package
types can be launched cleanly on Linux while keeping managed payloads out of
Wine entirely.
