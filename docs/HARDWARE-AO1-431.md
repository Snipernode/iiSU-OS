# Acer Aspire One AO1-431 Target Notes

The AO1-431 / Cloudbook 14 class machine is useful as a low-end target because it forces the shell to stay lean.

Expected constraints:

- Low-power Intel Celeron CPU.
- Usually 2 GB RAM.
- Usually 32 GB or 64 GB eMMC.
- Integrated Intel graphics.
- 1366x768 display.
- Limited internal storage.

Known boot quirk on this hardware family:

- Linux installers often need `noapic`, and sometimes `edd=off noapic`, to get past early live-boot black screens.
- If that still is not enough, a fail-safe GRUB entry now adds `nomodeset pci=nomsi nolapic nosmp` and blacklists `iwlwifi`/`iwlmvm` so the system can try a text-only boot without the Intel Wi-Fi driver.
- BIOS touchpad mode may need to be changed from advanced/I2C mode to `Basic`.

## Practical Rules

- Prefer lightweight Linux packages.
- Avoid GNOME, KDE Plasma, Electron, and large background services for the first image.
- Store ROMs and large media on SD card or USB storage.
- Keep the shell cache small and easy to rebuild.
- Use a browser kiosk shell first because it is simple and reliable.

## Recommended Base

On this branch, start with Pop!_OS on x86-64 hardware and layer the iiSU shell
plus the Windows compatibility stack on top of that host install.
