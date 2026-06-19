# Legacy Rufus UEFI Test Plan

This checklist belongs to the older Debian live-media path. It is not the
default setup flow for this Pop!_OS branch.

iiSU OS now has an early live-build ISO path and a raw USB disk image path.

Use this checklist after building `dist/iisu-os-lite-amd64-trixie-usb.img`.

## Rufus Settings

Recommended first test:

- Boot selection: `dist/iisu-os-lite-amd64-trixie-usb.img`
- Partition scheme: GPT
- Target system: UEFI, non-CSM
- File system: FAT32 if Rufus allows it
- Cluster size: default
- Image mode: DD/raw image mode. Do not use NTFS ISO mode for the Acer test.

## Acer AO1-431 Firmware Steps

1. Back up anything important from the Acer.
2. Plug in AC power.
3. Insert the Rufus-created USB drive.
4. Power on and press `F2` for firmware setup.
5. Enable the `F12` boot menu if it is disabled.
6. If the firmware exposes a touchpad mode option, change it to `Basic`.
7. Disable Secure Boot for early iiSU OS test builds.
8. Save and reboot.
9. Press `F12`.
10. Choose the USB entry that starts with `UEFI:`.

## Pass Criteria

The UEFI smoke test passes if:

- The firmware shows the USB as a UEFI boot option.
- The bootloader starts without falling back to legacy BIOS/CSM.
- The text live menu appears.
- The iiSU OS shell starts or the installer reaches its first screen.

## Fail Criteria

The test fails if:

- Only a non-UEFI USB entry appears.
- Secure Boot blocks the bootloader.
- The bootloader starts but cannot find the Linux kernel or root filesystem.
- The system reaches a black screen before logs can be collected.

## Notes

Secure Boot support should be treated as a later milestone. The first target is unsigned UEFI boot with Secure Boot disabled.
