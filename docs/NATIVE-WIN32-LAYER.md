# Native Win32 Compatibility Layer

Status: specification, not implemented.

Part of the wider platform plan in `PLATFORM-SCOPE.md`. This document covers the
Win32 backend only.

## Goal

Run Windows `.exe` files on iiSU OS with no Wine and no Proton installed on the
device. The layer is written from scratch in C and ships as part of the OS image.

First target application: `mspaint.exe`.

Decisions this document is built on:

- Written from scratch in C. Not a Wine fork, not Wine-derived code.
- Wine is removed from the image, not kept as a fallback.
- 32-bit and 64-bit `.exe` files are both in scope from the first milestone.

## What This Is Not

- It is not CPU emulation. The x86-64 processor in the target hardware already
  executes both x86-64 and x86 guest code natively. Guest code runs on the real
  CPU. The work is reimplementing the Windows API surface, not interpreting
  instructions.
- It is not Windows. It is not a kernel. It does not run Windows drivers.
- It is not a compatibility guarantee. Coverage is measured app by app.
- It will not run DirectX, 3D, or DRM titles. See Non-Goals.
- It is not a small project. See Risks.

## The Key Design Decision

Windows cannot load a 32-bit process into a 64-bit OS without a translation
layer, so it built WoW64: a full 32-bit user environment running inside a
64-bit kernel behind a syscall thunk layer.

We do not need any of that. Linux runs native 32-bit processes directly.

The design is therefore:

```text
64-bit .exe  ->  iisu-win32-x64 process  ->  guest x86-64 code on real CPU
32-bit .exe  ->  iisu-win32-x86 process  ->  guest x86 code on real CPU
```

Each `.exe` runs in its own process, whose host architecture matches the guest
architecture. One process, one ABI. There is no WoW64-equivalent, no syscall
thunk layer, and no cross-ABI marshalling to get wrong.

Cost: a 64-bit process cannot host a 32-bit DLL and vice versa. That is
acceptable, because no real target application needs it. Both runtime variants
are built from the same source tree with different ABI flags.

## Subsystems

Five subsystems. Each is large enough to be its own project.

### 1. PE Loader

Parses and maps Windows PE images. This is the foundation; nothing works until
it is correct.

Required:

- DOS header, DOS stub, PE32 and PE32+ headers.
- COFF header, optional header, section table.
- Map each section at its requested RVA with correct page protections.
- Apply base relocations when the load address is not preferred.
- Build the import table: resolve each import descriptor, module, and thunk,
  including ordinal imports and bound imports.
- Delay-load imports.
- Export tables, for DLLs we provide.
- TLS directories: static TLS arrays and TLS callback lists.
- x64 exception directory (`.pdata`) registration for guest unwinding.
- Process and thread stacks with guard pages.
- Build `PEB`, `TEB`, and `PEB_LDR_DATA` module lists.
- Entry point invocation, `DllMain` ordering for loaded modules.
- Reject or explicitly refuse: `.NET` managed assemblies, `ARM64EC`/`EC` images,
  packed or encrypted images, and drivers.

### 2. System Layer

- `ntdll.dll` and the `Nt*`/`Zw*` subset, implemented over Linux syscalls.
- `kernel32.dll`: process, thread, file, memory, heap, sync, console, string,
  and error handling entry points.
- Fibers. `CreateFiberEx`, `ConvertThreadToFiberEx`, `SwitchToFiber`, and
  `ConvertFiberToThread` are required by real binaries and are not optional.
  On Linux this needs `makecontext`/`swapcontext` plus per-fiber stack and
  guard-page management.
- Stack walking and minidump generation. `RtlCaptureContext`,
  `RtlLookupFunctionEntry`, `RtlPcToFileHeader`, `RtlVirtualUnwind`, and
  `dbghelp!SymFromAddr` appear together in installers that write crash dumps.
- `msvcrt.dll` runtime: heap, `printf` family, string and memory, file streams,
  locale, `wchar`.

### 2b. Registry, Crypto, and Network

Not in the original milestone plan. These were added after analysing a real
target binary, and are the largest gap between the plan and reality.

- Registry: `advapi32!Reg*`, `RegDeleteTreeW`, value and key enumeration.
- Crypto: `advapi32!Crypt*` and `bcrypt`. CAPI and CNG are both needed.
- Certificate store and Authenticode: `crypt32!Cert*`, chain building, and
  signature verification. Any installer that verifies its own signature or its
  payload needs this in full.
- Winsock: `ws2_32!WSA*`, `getaddrinfo`, `getnameinfo`, socket options,
  overlapped I/O, `WSAPoll` semantics, and DNS resolution. WinSock is imported
  by ordinal, so the ordinal table must be exact.
- `iphlpapi` adapter enumeration, and `GetAdaptersAddresses`.
- TLS: OpenSSL or mbedTLS behind `bcrypt!BCrypt*` and `crypt32` for the TLS
  record layer. Needed for any HTTPS download.
- Structured Exception Handling. This is harder than it looks and is the most
  commonly underestimated item in the whole project.
  - x64: table-based, not chain-based. Register the guest's `.pdata` with the
    host unwinder and dispatch faults from a `sigaction` handler for
    `SIGSEGV`, `SIGILL`, `SIGFPE`, and `SIGTRAP` into the guest's registered
    handlers.
  - x86: chain-based, via `fs:[0]` and `_except_handler3`/`_except_handler4`
    compatibility.
- `msvcrt.dll` runtime: heap, `printf` family, string and memory, file streams,
  locale, `wchar`.

### 3. Windowing

The target session is Xorg with openbox, so the windowing backend is Xlib.

- `HWND` registry, window class registry with `WndProc` dispatch.
- Per-thread message queues, `GetMessage`/`PeekMessage`/`TranslateMessage`/
  `DispatchMessage`, `PostMessage`/`SendMessage` semantics.
- `WM_PAINT` driven by X expose and damage regions.
- Input: keyboard, mouse, buttons, wheel, with correct focus and capture
  behaviour, and modifier translation including the Windows key rules.
- Menus, accelerators, dialogs.
- Timers, clipboard, cursors, icons, monitor and virtual-screen geometry.

### 4. Graphics

Two separate layers, both required by Paint.

- `gdi32.dll` GDI object model: DCs, pens, brushes, fonts, bitmaps, regions,
  clipping, palettes, and text output. Backed by Cairo or pixman.
- `gdiplus.dll`: the flat C API plus the COM class wrappers, with image
  encode/decode for PNG, JPEG, BMP, GIF, and TIFF, and FreeType for text.

### 5. Object Model

- COM: `IUnknown`, `IClassFactory`, `IDispatch`, `IStream`, `IPersistFile`,
  marshalling for the vtable types these need.
- `ole32.dll` and `oleaut32.dll`: automation types, `VARIANT`, `BSTR`,
  `OleInitialize`, OLE clipboard.
- `shell32.dll` and `shlwapi.dll`: path handling, shell items, and the subset
  `comdlg32` needs for Open and Save.
- `comctl32.dll`: toolbars, status bars, common controls.
- `mfc140.dll` and the MFC runtime: Paint is an MFC application, so `CString`,
  `CFile`, `CImage`, `CWnd`, `CDialog`, and MFC message maps all have to work.

## Milestones

Each milestone ends with something runnable and testable. A milestone is not
done because the code exists; it is done when the exit criterion passes on
real hardware.

| Milestone | Contents | Exit criterion |
| --- | --- | --- |
| M0 | PE32+ loader, no API | A freestanding PE32+ test binary runs and returns an exit code |
| M1 | `kernel32`, `msvcrt` basics | A console `.exe` runs, does file I/O and `printf` |
| M2 | x64 SEH, TLS, relocations, imports | A crashing `.exe` runs its own handler correctly |
| M3 | i386: PE32, x86 SEH, x86 ABI | The same test binaries run as 32-bit |
| M4 | `ntdll`, PEB/TEB, syscall mapping | Syscall-tracing tools work against the runtime |
| M5 | `user32` on X11 | A Win32 window opens and runs a message loop with input |
| M6 | `gdi32` | Blits, shapes, and text render correctly at 1366x768 |
| M7 | `mfc140`, `comctl32`, `comdlg32` | `mspaint.exe` launches and shows its window |
| M8 | `gdiplus` | Paint opens and saves BMP, PNG, and JPEG round-trip |
| M9 | `shell32`, `ole32`, polish | Open and Save dialogs work; Paint is usable |
| M10 | Registry, crypto, cert store, Winsock, TLS | An HTTPS download works end to end |

M7 is the stated first goal. M8 and M9 are required before the target counts as
reached, because Paint cannot open or save a file without them. M10 is not
needed for Paint and exists because of the installer analysis below.

## Analysis Of A Real Target Binary

`RobloxPlayerInstaller.exe` was inspected to derive requirements. It is a user's
own file and is not added to this repository.

Observed properties:

```text
PE32+  x86-64  GUI subsystem  ASLR + NX + HIGH_ENTROPY_VA
7 sections, mapped image ~17 MB, .reloc present, TLS directory present
Authenticode signed (certificate table present)
No delay-load imports, no CLR/.NET header, no TLS directory callbacks beyond the
  standard pair
17 imported DLLs, 424 statically imported functions
largest: KERNEL32 244, WS2_32 46 (ordinal only), ADVAPI32 40, USER32 35
```

What it proves for the loader, at M0 to M4:

- Base relocation application can be tested against a real `.reloc` section.
- Ordinal import resolution can be tested, because `WS2_32` is imported purely
  by ordinal.
- x64 exception handling can be tested against a 414 KB `.pdata` directory.
- TLS directory parsing can be tested.
- A large mapped image can be used to sanity check memory behaviour.

What it proves about scope, and this is the important part: this binary is **not**
a viable M7 application target. Its Win32 surface is concentrated in areas the
plan had not scoped:

- `ws2_32`, `getaddrinfo`, `iphlpapi` for network.
- `CryptAcquireContext`, `CryptDecrypt`, `CryptExportKey`, `CryptSignHash`,
  `crypt32!Cert*` for crypto and certificate validation.
- Twenty-plus `Reg*` entry points for the registry.
- Fibers, stack walking, and `dbghelp` for crash reporting.
- `CreateProcessW`, `ShellExecuteExW`, and `Shell_NotifyIconW` for install flow.

It is also the least forgiving kind of target: a signed, self-verifying
installer that downloads its own payload. Even a fully correct implementation is
likely to refuse to run, and its actual payload is a DirectX title that the
non-goals already exclude.

Conclusion: use this binary as an **M0 to M4 loader and relocation test**, and
keep `mspaint.exe` as the M7 application target. Do not let this result change
the first-application decision.

## Integration

- `iisu-launch` is the unified entry point per `PLATFORM-SCOPE.md`. This layer is
  the `win32` backend behind it. `iisu-run-exe` is preserved as the direct
  command and delegates here, so the existing contract in `README.md` still
  holds.
- The shell routes Windows entries through the launcher, per the existing
  roadmap decision.
- `wine` and `wine64` are removed from `os/debian/packages.txt` and from the
  live-build package list, at the start of M5, not at the end. Earlier than that
  would leave the device with no way to run any `.exe` for months.

## Non-Goals

Not planned, and will not be added without a separate decision:

- DirectX, Direct3D, OpenGL translation, or any 3D rendering.
- DirectSound, DirectInput, or game controllers.
- .NET Framework or .NET runtime hosting.
- DRM, activation, and licensing enforcement.
- Kernel drivers, or any privileged operation.
- Sandboxing or security isolation. This layer is not a security boundary and
  must not be treated as one.
- Concurrency correctness beyond what a single foreground app needs.

## Testing

- A curated PE corpus, one directory per feature area, with a runner that
  reports pass/fail per binary.
- `RobloxPlayerInstaller.exe` is the initial M0 to M4 fixture, because it has a
  real relocation table, ordinal-only imports, a large exception directory, and
  a TLS directory. It is a loader fixture only, and it is a user-supplied file
  that is never committed.

### Where The API Surface Comes From

Do not derive the API surface from a Windows installation media image. An ISO
contains binaries, not a specification, and it cannot tell you how anything
behaves.

Use, in this order:

1. Microsoft `win32metadata`, which is the official machine-readable description
   of the whole Win32 surface: names, ordinals, signatures, and attributes.
2. The Windows SDK headers, which give the same data in C form with documented
   semantics.
3. A Windows ISO, held locally, only to answer specific behavioural questions
   and to obtain test binaries. Never committed, never redistributed, never
   shipped in the image.

Item 3 is a fallback for "what does this actually do on failure", not a source
of truth.

### Windows Version For Fixtures

Use **Windows 10** for the fixture set, and **8.1** as a second baseline.

Windows 11 is the wrong source for the first application target. Paint in
Windows 11 is the Store-packaged `Microsoft.Paint` app, reached through an
`mspaint.exe` app execution alias rather than the classic MFC binary this project
targets. WordPad's `write.exe` was removed outright in Windows 11 24H2. So the
one binary needed for M7 is not usefully present in a Windows 11 image.

`ntdll`, `kernel32`, `user32`, `gdi32` and `gdiplus` in Windows 11 are close
enough to Windows 10 that a Windows 11 image is still usable for export-table
reference. It is only the application targets that are wrong.

### Test Corpus

Fixtures live outside the repository and are supplied by the user:

```text
iisu-fixtures/
  mspaint-x64.exe           Windows 10 System32, primary M7 target
  mspaint-x86.exe           Windows 10 SysWOW64, i386 variant
  mfc140.dll mfc140u.dll     MFC runtime Paint needs before it can load
  notepad.exe charmap.exe    small single-ABI Win32 targets
  mmc.exe regedit.exe       GUI targets using common controls
```

Do not commit these. `LEGAL-NOTICE.md` applies.
- Regression fixtures for every fixed bug, added at the time of the fix.
- Smoke tests for `iisu-run-exe` in the existing `tests/` harness, consistent
  with the current pattern in `tests/smoke-test.sh`.
- Everything runs on the AO1-431 target, not only on a developer machine. A
  milestone that only works on fast hardware does not pass.

## Legal

The layer is original code. Windows binaries are not redistributed and are not
stored in this repository, consistent with `LEGAL-NOTICE.md`.

Test binaries must be either the user's own legally obtained files, or binaries
from sources that permit redistribution and testing. This is a real constraint
on the test corpus and needs resolving before M2.

## Risks

Stated plainly, because the combination of decisions chosen is the highest-risk
option available.

- **Scope.** The GDI and `user32` work alone is comparable to the largest single
  components of Wine, which took many years to reach the current state. Scoped
  strictly to what Paint calls, the realistic estimate for M0 through M9 is
  15,000 to 25,000 lines of C. That is plausibly 6 to 12 months of focused
  full-time work, or considerably longer part-time.
- **Scope grew after analysis.** Registry, crypto, certificate validation,
  Winsock, and TLS were not in the original plan. Adding them roughly doubles
  the total, because Authenticode chain validation and a full TLS stack are
  themselves large. If the goal stays Paint only, M10 can stay deferred, and it
  should.
- **No fallback.** Removing Wine means that from now until roughly M7, iiSU OS
  cannot run any `.exe` file at all. This is a deliberate choice, but it is a
  real cost, and it should be a conscious one.
- **MFC.** Paint depends on MFC, so MFC has to work before Paint can start.
  MFC is a large framework that assumes a lot of Win32 correctness. This is the
  single most likely reason M7 slips.
- **Both ABIs from the start.** Supporting 32-bit and 64-bit in the first
  release doubles the loader, exception handling, and test matrix, and it is
  the reason M3 exists. Doing 64-bit first would reach a runnable Paint sooner.
- **GDI+ correctness.** Pixel-exact `GDI+` behaviour, especially text rendering
  and anti-aliasing, is slow to match and slow to debug.
- **Hardware.** 2 GB RAM and 32 GB eMMC leave little headroom. The runtime must
  stay lean, and the 32 GB image size budget in `HARDWARE-AO1-431.md` has to
  absorb two runtime variants plus codec and font libraries.

## References

- Microsoft PE and COFF specification.
- Microsoft Windows Win32 API documentation.
- ReactOS `win32ss`, as a design reference for module and object model structure.
- Wine source, as a reference for behavioural details and edge cases. No Wine
  code is copied into this project.
