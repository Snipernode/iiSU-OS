# Platform Scope And Image Flavours

Status: scope decision. Supersedes the format assumptions in the earlier
roadmap.

## Goal

Run three kinds of application file, through one launcher and one library:

```text
Windows   .exe
Linux     .deb, AppImage, scripts, Flatpak, Snap
Android   .apk
```

Those three are the project. Everything else in this document exists to explain
why something is *not* one of the three.

## What Is Not Supported

Decided, not deferred. Reopening any of these is a separate decision.

| Format | Why not |
| --- | --- |
| macOS `.app` | Apple frameworks cannot be redistributed, and the macOS licence forbids virtualising macOS on non-Apple hardware. Two independent blockers. |
| `.msi` | Not an executable. A Windows Installer database plus an installer engine. Supporting `.exe` covers the payload; the installer shell is not worth a second engine. |
| `.xapk`, `.apkm` | Packaging convenience, not runtime capability. The formats inside are already supported individually. |
| DirectX / 3D titles | Out of scope for the Win32 layer, see `NATIVE-WIN32-LAYER.md`. |

## Current State

Honest status, because two of these are very different sizes:

| Backend | State |
| --- | --- |
| `linux` | **Working.** Launcher, backends, install path, library index, smoke tested. |
| `win32` | **M0 done.** PE32+ loader runs code. Imports are M1, so no real `.exe` yet. See `win32/docs/M0-DESIGN.md`. |
| `android` | **Not started.** Larger than the entire Win32 layer. Full flavour only. |

The Linux backend is done because the OS is already Debian, so a `.deb` needs a
dispatcher and not a compatibility layer. The other two do not have that
property, which is why one is a week of work and the others are not.

## Core Principle

Do not build a compatibility layer for a format that is already native.

Ordering the work by ambition rather than by cost-to-first-win is how a project
like this stalls.

## Format Matrix

| Format | Backend | Backend state |
| --- | --- | --- |
| `.deb` `.rpm` | `linux` | Working, needs `iisu-install` |
| `.AppImage` | `linux` | Working |
| `.sh` `.run` bare executables | `linux` | Working |
| `.flatpakref` | `linux` | Working, if flatpak is present |
| `.exe` | `win32` | M0 done, no imports yet |
| `.apk` | `android` | Not started, Full only |

## Why These Are Excluded

Detail behind the table above.

### macOS

Two independent blockers, either of which is sufficient.

Apple's frameworks cannot be redistributed with iiSU OS. The macOS licence terms
prohibit virtualising macOS on non-Apple hardware. Separately, modern macOS
binaries are code-signed with hardened runtime enforcement.

There is no version of this that works, so it is dropped rather than deferred.

### Windows Installer (`.msi`)

A `.msi` is not an executable. It is a database plus an installer engine's
metadata. Supporting it means reimplementing `msiexec`, the install sequencing
engine, the UI, and then every custom action the package uses, which are
usually bundled `.exe` files, DLLs, or VBScript.

The practical alternative is that software distributed as `.msi` is usually also
distributed some other way. Supporting `.exe` covers the payload; the installer
shell itself is not worth a second engine.

### Sideloading Bundles (`.xapk`, `.apkm`)

A `.xapk` is a ZIP containing several APKs plus OBB asset directories. Handling
one means parsing the bundle, splitting it, installing several packages in a
dependency-aware order, and mounting large asset directories into the right
Android paths.

The payload formats inside a bundle are already supported individually. The
bundle format itself is packaging convenience, not new runtime capability, so it
is not worth a backend.

## Architecture

### One dispatcher, several backends

`iisu-launch` is the entry point. It identifies the file, picks a backend, and
execs it inside the existing kiosk display. `iisu-run-exe` becomes the Win32
backend rather than a separate public command, so the existing command contract
is preserved by delegation.

Dispatch is by **file extension**, matching the supported set in the table above.
The set is fixed and controlled, so extension dispatch is adequate.

A content-sniffing fallback is only needed for files that arrive with no
extension, such as browser downloads. Such a file fails safe into "unsupported
format" rather than being misrouted, so the fallback is optional and is not
scheduled.

Note for future maintainers: `.deb` and `.apk` are both ZIP containers and share
the same magic bytes. Extension dispatch is what keeps them apart. Any move to
content-based dispatch must special-case ZIP by looking inside for
`data.tar` versus `AndroidManifest.xml`.

### Backend Contract

Per backend:

- Accept a path and optional arguments.
- **Install if needed, then launch.** Not every backend is a bare `exec`.
- Report failure with a distinct exit code and a plain message.
- Never leave a half-started process behind.
- Say whether it needs root and whether it needs a writable filesystem.

That last pair is what makes `.deb` and `.apk` different from everything else.
Both are packages, not programs:

```text
.deb  ->  apt install ./pkg.deb     (not dpkg -i, which will not resolve Depends)
      ->  run postinst, as root
      ->  locate the new /usr/share/applications/*.desktop
      ->  parse [Desktop Entry] Exec= and expand its field codes
      ->  exec

.apk  ->  install into the Android runtime
      ->  hand off to the runtime
      ->  never exec
```

Everything else, `.exe` included, is a straight `exec`.

### Root And Persistence

Both package backends need to write to the filesystem as root, and the ISO is a
live image. So a **persistent writable layer is a prerequisite for the `native`
backend**, in both flavours, not just Full.

Implemented via live-boot's overlay mechanism. See `PERSISTENCE.md` for the
volume layout, the `persistence.conf` format, and the image-upgrade conflict
that overlay persistence inherently carries.

### Library index

The shell already expects a library index (`shell/app.js` currently hardcodes
placeholder panels). The index should be one file listing every discovered app,
each with an id, a display name, a path, and a backend name.

This is what makes the format support feel like one feature rather than four.
Without it, four backends means four separate menus.

## Image Flavours: Lite And Full

Two images, one source tree, selected by build flavour.

| | Lite | Full |
| --- | --- | --- |
| Target | Acer AO1-431 class, 2 GB RAM, 32 GB eMMC | 8 GB RAM or better |
| Native formats | Yes | Yes |
| Win32 backend | When implemented | When implemented |
| Android backend | **No** | Yes |
| Storage budget | Tight, per `HARDWARE-AO1-431.md` | Relaxed |
| Expected use | Low-end appliance | General machine |

Build mechanism:

```text
IISU_FLAVOR=lite   scripts/build-iso.sh
IISU_FLAVOR=full   scripts/build-iso.sh
```

Each flavour selects its own package list and ISO volume label. The current
script hardcodes `iisu-os-lite-amd64-trixie.iso`, the publisher string, and the
`IISU_OS_LITE` volume ID, so all three need to become flavour-derived.

### Why Android Is Full Only

An Android runtime needs a Dalvik or ART VM, the Android framework, a compositor
equivalent to SurfaceFlinger, and bionic plus a linker for any native libraries.

It is a larger project than the entire Win32 layer, and it needs more memory than
the Lite target physically has. More decisively, an Android runtime and a Win32
application cannot both be resident in 2 GB.

Packaging it into Full rather than dropping it is the compromise. Lite stays
honest about what 2 GB can do.

## Implementation Order

Cheapest first-win first, hardest last.

1. **`iisu-launch`, the `native` backend, and persistence.** Extension dispatch,
   `.deb` install and launch, persistent writable layer, library index. Cheapest
   work in the plan, immediately useful, and it is the substrate every later
   backend plugs into.
2. **Win32 backend, M0 to M4.** PE loader. See `NATIVE-WIN32-LAYER.md`.
3. **Win32 backend, M5 to M9.** Windowing, GDI, MFC, GDI+. First real `.exe`
   application target is `mspaint.exe`.
4. **Android backend, Full only.** Deferred until the Win32 layer is proven.

The library index is step 1 and must not be deferred, because retrofitting it
across four backends later is much more work than building it first.

## Legal

No Windows, Apple, or Android runtime binaries are redistributed or committed.
`LEGAL-NOTICE.md` applies to every backend here. Android backend work in
particular must use legally obtained APKs supplied by the user.