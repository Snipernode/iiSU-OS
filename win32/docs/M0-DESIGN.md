# M0: PE Loader Design

Status: **implemented and passing.**

M0 answers one question: can we map a PE32+ image and execute its entry point on
real x86-64 hardware? Yes. Everything after this depends on that working.

## Scope

In:

- PE32+ DOS header, PE signature, COFF header, optional header, section table.
- Map each section at its RVA with the requested page protections.
- Apply base relocations when the image is not at its preferred base.
- Set up a stack and transfer control to the entry point.
- Read the return value as the process exit code.
- Refuse malformed, 32-bit, and managed images with a distinct exit code.

Out, all of which are later milestones:

- Imports of any kind. M0 fixtures have no import table.
- TLS, SEH, `DllMain`, PEB/TEB beyond a placeholder.
- PE32 (32-bit) guests. That is M3, and M0 must reject it cleanly.

## Exit Criterion

```bash
bash build.sh
bash tests/run-tests.sh
```

Eight cases, all passing:

| Case | Expected |
| --- | --- |
| returns 42 from entry point | 42 |
| applies DIR64 base relocations | 0x1234 |
| relocations when based elsewhere | 0x1234 |
| refuses to move an image with no reloc table | 65 |
| zero-fills an uninitialized section tail | 0 |
| rejects a 32-bit PE | 65 |
| rejects a non-PE file | 65 |
| rejects a missing file | 66 |

A Unix exit status is 8 bits, so a guest returning 0x1234 is observed by the
shell as 52. The test runner masks its expectations for that reason rather than
comparing a 16-bit value against a truncated one.

The second fixture is the important one. It returns a constant read indirectly
through a pointer that only resolves if DIR64 relocations were applied. If the
loader skips relocation, the guest dereferences an unrelocated address and
faults. So the test cannot pass by accident, and it distinguishes "loaded and
relocated correctly" from "loaded and got lucky".

## Algorithm

### 1. Parse and validate

Read the whole file into memory. Then, in order:

1. `e_magic` must be `MZ`. Otherwise: `not a PE`, exit 65.
2. `e_lfanew` must be within the file. Read `PE\0\0`.
3. COFF `Machine` must be `0x8664`. `0x014c` means 32-bit: reject with a
   message pointing at M3. Anything else: reject.
4. Optional header `Magic` must be `0x20b`. `0x10b` is PE32, reject as above.
5. `Characteristics` must have `IMAGE_FILE_EXECUTABLE_IMAGE` (`0x0002`).
   A DLL is not an entry-point run, so reject for M0.
6. `SizeOfOptionalHeader` and the section table must fit inside the file. This
   is the check that stops a truncated or hostile file from over-reading.
7. Every section must satisfy `VirtualAddress` aligned to `SectionAlignment`,
   and `PointerToRawData + SizeOfRawData` inside the file.
8. `AddressOfEntryPoint` must fall inside a section that is executable.

Data directory index 14 is the CLR header. If it is non-zero the image is a
.NET assembly and needs a runtime, so reject it. This is a listed non-goal.

### 2. Reserve the image

Compute `SizeOfImage`, rounded up to `SectionAlignment`. Map it
`PROT_NONE` first, with `MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE`.

Try the preferred `ImageBase` first. Use `MAP_FIXED_NOREPLACE` so a failed
attempt returns `EEXIST` instead of clobbering whatever is there. If the
preferred base is unavailable, map anywhere and rely on relocation. Either way
record `delta = actual_base - ImageBase`.

Mapping `PROT_NONE` and adding protections per section afterwards matters: it
means a header claiming an overlapping or out-of-range section cannot produce a
mapping that overlaps live data.

### 3. Map sections

For each section with a non-zero `SizeOfRawData`, copy from the file at
`PointerToRawData` to `base + VirtualAddress`.

Then apply protections derived from the section characteristics:

```text
0x20000000  IMAGE_SCN_MEM_EXECUTE
0x40000000  IMAGE_SCN_MEM_READ
0x80000000  IMAGE_SCN_MEM_WRITE
0x00000020  IMAGE_SCN_CNT_CODE       implies execute
0x00000040  IMAGE_SCN_CNT_INITIALIZED_DATA  implies at least read
```

Combine with the mappings of adjacent pages. A `PROT_NONE` gap must stay
`PROT_NONE`; do not let one section's write permission leak into a neighbouring
section that did not ask for it.

Copy the headers themselves into the first `SizeOfHeaders` bytes, which is what
makes `GetModuleHandle`-style lookups by the guest behave later.

### 4. Apply base relocations

Skip entirely when `delta == 0`.

Read `DataDirectory[5]`, the base relocation table. It is a sequence of blocks:

```c
struct IMAGE_BASE_RELOCATION {
    uint32_t VirtualAddress;   /* page RVA */
    uint32_t SizeOfBlock;      /* includes this header, always >= 8, even */
    /* uint16_t entries[ (SizeOfBlock - 8) / 2 ]; */
};
```

Each entry is **one** 16-bit word, not two fields:

```text
bits 15..12   relocation type
bits 11..0    offset within the page
target RVA = VirtualAddress + (entry & 0x0FFF)
```

For PE32+ only type 10, `IMAGE_REL_BASED_DIR64`, occurs. Apply:

```c
*(uint64_t *)(base + target_rva) += delta;
```

Types to reject or ignore explicitly rather than mishandle:

| Type | Meaning | M0 behaviour |
| --- | --- | --- |
| 0 | `IMAGE_REL_BASED_ABSOLUTE` | padding, skip |
| 1 | `HIGH` | unused, skip |
| 2 | `LOW` | unused, skip |
| 3 | `HIGHLOW` | 32-bit image, cannot occur in PE32+ |
| 4 | `HIGHADJ` | unused, skip |
| 10 | `DIR64` | apply |
| anything else | unknown | reject the image |

Stop on a `SizeOfBlock` below 8 or an odd value, and on a target RVA outside
every section. A malformed table is a hard failure, never a partial application,
because a half-relocated image fails later in ways that are far harder to
diagnose.

### 5. Stack and control transfer

Map a stack region with a guard page below it, matching `SizeOfStackReserve`
and `SizeOfStackCommit`.

The SysV ABI and the Windows x64 ABI agree on the important detail here: at a
function's entry, `RSP` is congruent to 8 modulo 16, because `CALL` pushed a
return address onto a 16-byte-aligned stack.

So set `RSP` to a 16-byte-aligned address minus 8, then write the return
address at `[RSP]`:

```c
uintptr_t stack_top = (uintptr_t)stack_region + stack_size;
stack_top &= ~(uintptr_t)0xF;
uintptr_t rsp = stack_top - 8;
*(uint64_t *)rsp = (uint64_t)(uintptr_t)m0_finish;
```

Zero the argument registers. For M0 set `RCX`, `RDX`, `R8`, `R9` to zero, which
is the `_al == 0` convention. M1 replaces this with a real argument push.

`m0_finish` is ordinary C in the runtime. It takes the low 32 bits of the
return value and exits with it, so a guest that does `mov eax, 42; ret` yields
exit code 42.

Do not use `setjmp` to capture the return. The guest's `ret` has to land on a
real address, and the cleanest one is a real function.

## Failure Handling

Every rejection is a message on stderr and a distinct exit code. No signal
handlers in M0: a loader that segfaults on a malformed image is a loader that
will be used to run untrusted files.

| Code | Meaning |
| --- | --- |
| 0 | guest ran and returned |
| 64 | bad command line |
| 65 | malformed, 32-bit, managed, or otherwise unsupported image |
| 66 | file not found or unreadable |
| 69 | an internal invariant failed |
| 70 | the OS refused a mapping or protection change |

## Fixtures

Generated by `win32/tools/make-test-pe.py`, never committed. Building them
rather than borrowing them avoids any licensing question and lets each fixture
exercise exactly one behaviour.

| Fixture | Purpose | Expected |
| --- | --- | --- |
| `m0-ret42-x64.exe` | trivial entry point, no relocations | exit 42 |
| `m0-reloc-x64.exe` | reads a magic through a relocated pointer | exit 0x1234 |
| `m0-bss-x64.exe` | reads past its section's raw data, which must be zero | exit 0 |
| `m0-pe32-x86.exe` | valid PE32, must be refused | exit 65, mentions 32-bit |
| `m0-badmagic.bin` | not a PE at all | exit 65, mentions not a PE |

The generator verifies its own output, and `--verify` re-parses each file
independently of the code that produced it. That check earned its keep: it caught
a relocation entry encoded as two 16-bit words instead of one packed word, and a
data-directory base that was 16 bytes too high, which had silently skipped
relocation validation altogether.

## Toolchain

The authoring machine had no system C compiler and no `make`, so M0 was built
with a self-contained toolchain:

```bash
IISU_CC="zig cc" bash build.sh
```

`build.sh` finds a compiler on its own, preferring `cc`, then `gcc`, `clang`,
then `zig cc`. A `Makefile` is also provided for normal environments.

The code compiles clean under `-Wall -Wextra -Wpedantic -Wshadow -Wvla
-Wstrict-prototypes -Werror`.

## Implementation Notes

Four things the code got wrong first time, all caught by tests:

**Copying into a PROT_NONE mapping.** The image is reserved with no access, so
section data cannot be written until access is granted. The sequence is
whole-image RW, copy, whole-image none, then per-section protections. Copying
straight into the reserved mapping segfaults immediately. Leaving it RW would
leave the gaps between sections writable.

**Inline asm for the control transfer.** Written as inline C, the operands for
the stack pointer and entry address can be allocated to any register, including
the ones being zeroed first. The compiler will hand back a jump to address zero.
Both stubs are now top-level assembly, where register allocation cannot reach
them.

**A control transfer stub must be assembly anyway.** The guest's `RET` lands
with whatever stack alignment the guest left, which is not the 16-byte rule a C
function assumes at a call boundary. The stub touches `eax` and nothing else.

**Rejecting VirtualSize greater than SizeOfRawData.** This is legal and common:
it is how a large zero-filled `.bss` tail is expressed. The first validator
refused it, and refused a real 13 MB signed installer whose `.data` is 4 MB
virtual and 236 KB raw. The loader now copies `min(SizeOfRawData, VirtualSize)`
and leaves the remainder as the zeros the anonymous mapping already provides.
`m0-bss-x64.exe` exists to keep that fixed.

## Verifying Against A Real Binary

`RobloxPlayerInstaller.exe`, a real signed x86-64 installer:

```console
$ iisu-win32 info RobloxPlayerInstaller.exe
...
relocation dir     rva 0x104e000 size 0x147e8
imports            rva 0xbc8ce0 size 0x168
sections           7
  .text    rva 0x001000  vsize 0x9584c0  raw 0x958600  chars 0x60000020
  ...
not runnable yet: image has imports, and M0 does not resolve them. Import
resolution is milestone M1

$ iisu-win32 run RobloxPlayerInstaller.exe
iisu-win32: RobloxPlayerInstaller.exe: image has imports, and M0 does not
resolve them. Import resolution is milestone M1
```

`info` parses leniently so real binaries stay inspectable before M1; `run` is
strict. Every header is parsed correctly from a binary nothing in this project
produced.

## What M0 Does Not Do

Stated plainly, because the boundary is easy to overstate:

- No imports. Any image with an import table is refused.
- No TLS, no SEH, no `DllMain`, no PEB or TEB beyond what the entry point
  happens not to touch.
- No `argv`/`argc`, no environment, no stdio.
- 64-bit only. 32-bit is M3.

So M0 runs code that does arithmetic and returns. It does not run `mspaint.exe`,
which is M1 through M7.
