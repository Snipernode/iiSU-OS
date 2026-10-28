# Roadmap

Format and flavour decisions live in `PLATFORM-SCOPE.md`. The Win32 backend is
specified in `NATIVE-WIN32-LAYER.md`.

## Stage 3: iiSU OS Lite

Goal: make a low-end PC boot directly into the iiSU OS shell.

This stage is complete as a bootable prototype.

Delivered:

- Debian base with a dedicated `iisu` user and automatic login.
- Kiosk X session instead of a normal desktop.
- iiSU OS shell from `/opt/iisu-os/shell/index.html`.
- Rufus-testable ISO with UEFI and Secure Boot disabled.

## Stage 4: Native iiSU OS Shell

Goal: build our own shell so iiSU OS does not depend on Android.

Initial shell principles:

- Gamepad-first navigation.
- Fast on 2 GB RAM hardware.
- No account requirement for local library usage.
- Clear separation between iiSU OS and the original iiSU project.
- Local games, Steam games, emulator entries, Direct archive, settings, and power controls in one UI.
- Every application entry routes through `iisu-launch`, regardless of format.

First prototype, shipped:

- Static HTML/CSS/JS.
- No build tooling.
- Launchable in any browser.
- Suitable for a Linux kiosk session.

## Stage 5: Unified Launcher

Goal: one launcher and one library index across every supported format.

This is the substrate for every later stage, so it comes first.

Delivered:

- `iisu-launch`, dispatching on file extension.
- `native` backend for AppImage, shell scripts, and bare executables.
- `desktop` backend that runs a desktop entry's `Exec=` line.
- `flatpak` backend, and a `win32` backend stub.
- `iisu-library`, generating the JSON application index.
- The shell reads that index and lists every discovered application.
- Backends wired into `build-iso.sh` and `install-iisu-os-lite.sh`.
- Smoke test coverage for dispatch, exit codes, and index correctness.

Still to do:

- Launching from the shell by clicking. The shell is Chromium on a `file://`
  URL and cannot start processes, so this needs the small local service already
  described in `shell/README.md`. Until then, launch from a terminal with
  `iisu-launch`.

## Stage 5a: Persistence

Goal: give the live image a writable layer so packages can be installed.

Delivered, but **not tested on hardware** yet:

- `persistence` added to the kernel boot parameters. Harmless on its own; live-
  boot only probes when asked.
- `iisu-prepare-persistence`, which creates the volume live-boot requires. Label
  plus a `persistence.conf`, in either partition or image-file form.
- `iisu-library.service`, refreshing the index each boot.
- Safety refusals: no device guessing, refuses the boot device, refuses mounted
  partitions without `--force`, requires typing `PERSIST` before writing.
- Full notes, including the image-upgrade conflict, in `PERSISTENCE.md`.

Outstanding, and the reason `.deb` install is still unproven on a device:

- `sfdisk --append` and the whole destructive path need real hardware.
- It must be confirmed that live-boot activates the overlay at boot.
- An `apt install` into the overlay has never survived a reboot yet.

## Stage 6: Win32 Backend

Goal: run Windows `.exe` files with no Wine and no Proton on the device.

Full specification in `NATIVE-WIN32-LAYER.md`, milestones M0 to M9.
M0 design, including the exact relocation and ABI rules, in
`win32/docs/M0-DESIGN.md`.

First application target: `mspaint.exe`.

Delivered, **M0 complete and passing**:

- `win32/src/`, about 1100 lines of C. Parses PE32+, validates it, maps sections
  with real page protections, applies DIR64 base relocations, sets up a stack,
  and transfers to the entry point.
- Five generated fixtures, self-verified by `win32/tools/make-test-pe.py`.
- `win32/tests/run-tests.sh`, eight cases, all passing.
- `build.sh`, which finds a compiler itself, plus a `Makefile`. Built clean
  under `-Werror`.
- Headers parse correctly from `RobloxPlayerInstaller.exe`, a real signed
  13 MB installer, and it is refused for the right reason: imports are M1.

Still to do: M1, import resolution, `DllMain` ordering, `PEB`/`TEB`, and a real
argument vector. Until then no real `.exe` runs, including Paint.

## Stage 7: Image Flavours

Goal: ship Lite and Full as separate ISOs from one tree.

- `IISU_FLAVOR=lite` and `IISU_FLAVOR=full`.
- Flavour-derived package lists, ISO names, and volume labels.
- Lite stays within the AO1-431 memory and storage budget.

## Stage 8: Android Backend, Full Only

Goal: run `.apk` applications.

Deferred. Larger than the Win32 layer, and out of scope for the 2 GB Lite
target. Requires the user to supply their own APKs.

## Not Planned

- macOS / Mach-O applications. Blocked by redistribution and licensing. See
  `PLATFORM-SCOPE.md`.
- Windows Installer (`.msi`) as a compatibility target. See `PLATFORM-SCOPE.md`.
- Sideloading bundles (`.xapk`, `.apkm`). The formats inside them are already
  supported individually. See `PLATFORM-SCOPE.md`.

## Later Versions

Later shell versions can move to a stronger native stack if the prototype outgrows
static web tech.