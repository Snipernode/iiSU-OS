#!/usr/bin/env python3
"""Generate PE32+ test fixtures for the Win32 loader.

These are built rather than borrowed so the test corpus carries no licensing
risk, and so a fixture can be constructed to exercise one specific loader
behaviour instead of whatever a real program happens to do.

The two working fixtures are designed so their return value is a known constant
that is independent of where the image happens to be mapped:

  m0-ret42-x64.exe    returns 42. No relocations. Simplest possible path.
  m0-reloc-x64.exe    returns 0x1234, read indirectly through a pointer that
                      only resolves if DIR64 base relocations were applied.
                      If the loader skips relocation, this segfaults instead of
                      returning the wrong value, which makes the failure
                      unambiguous.

Two negative fixtures check that the loader refuses bad input rather than
crashing:

  m0-pe32-x86.exe     a valid PE32 (32-bit) image. The x86-64 loader must
                      reject it with a clear error. 32-bit is milestone M3.
  m0-badmagic.bin     not a PE at all.

Run with --verify to re-parse every generated file and check it.
"""

import argparse
import struct
import sys

FILE_ALIGN = 0x200
SECT_ALIGN = 0x1000
IMAGE_BASE = 0x140000000
PE32_IMAGE_BASE = 0x00400000

DIR_BASERELOC = 5

COFF_EXECUTABLE = 0x0002
COFF_LARGE_ADDRESS_AWARE = 0x0020

OPT_DLLCHARACTERISTICS = 0x0160  # HIGH_ENTROPY_VA | DYNAMIC_BASE | NX_COMPAT

SUBSYSTEM_CONSOLE = 3

SCN_CNT_CODE = 0x00000020
SCN_CNT_INITIALIZED_DATA = 0x00000040
SCN_CNT_MEM_EXECUTE = 0x20000000
SCN_CNT_MEM_READ = 0x40000000
SCN_CNT_MEM_WRITE = 0x80000000


def align_up(value, alignment):
    return (value + alignment - 1) & ~(alignment - 1)


class Section:
    def __init__(self, name, flags, data=b""):
        self.name = name
        self.flags = flags
        self.data = bytearray(data)
        self.rva = 0
        self.raw_offset = 0
        self.raw_size = 0

    def virtual_size(self):
        return len(self.data)


def build_pe(sections, entry_rva, machine=0x8664, magic=0x20B,
             image_base=IMAGE_BASE,
             characteristics=COFF_EXECUTABLE | COFF_LARGE_ADDRESS_AWARE,
             subsystem=SUBSYSTEM_CONSOLE, bad_magic=False):
    """Assemble a PE image. sections must already have .rva assigned."""
    number_of_sections = len(sections)
    optional_header_size = 240 if magic == 0x20B else 224

    # --- DOS header and stub ---
    dos = bytearray(64)
    dos[0:2] = b"MZ" if not bad_magic else b"ZM"
    struct.pack_into("<I", dos, 0x3C, 64)  # e_lfanew

    coff_size = 20
    headers_size = 64 + 4 + coff_size + optional_header_size + number_of_sections * 40
    size_of_headers = align_up(headers_size, FILE_ALIGN)

    # --- section table placement and raw file offsets ---
    # SizeOfRawData must be the VirtualSize rounded up to FileAlignment, and
    # the file has to be padded to match, or no loader will accept the image.
    cursor = size_of_headers
    for section in sections:
        section.raw_offset = cursor
        section.raw_size = align_up(len(section.data), FILE_ALIGN)
        cursor += section.raw_size
    total_raw = cursor - size_of_headers
    size_of_image = align_up(
        max((s.rva + max(s.virtual_size(), 1) for s in sections), default=SECT_ALIGN),
        SECT_ALIGN)

    # --- COFF header ---
    coff = struct.pack(
        "<HHIIIHH",
        machine,
        number_of_sections,
        0x5F000000,          # TimeDateStamp, fixed so builds are reproducible
        0,                   # PointerToSymbolTable
        0,                   # NumberOfSymbols
        optional_header_size,
        characteristics,
    )

    # --- optional header ---
    size_of_code = sum(s.raw_size for s in sections if s.flags & SCN_CNT_CODE)
    size_of_init_data = sum(s.raw_size for s in sections
                            if s.flags & SCN_CNT_INITIALIZED_DATA)

    dirs = [(0, 0)] * 16
    for section in sections:
        if section.name == ".reloc":
            dirs[DIR_BASERELOC] = (section.rva, len(section.data))

    opt = bytearray(optional_header_size)
    struct.pack_into("<H", opt, 0, magic)
    opt[2] = 14              # MajorLinkerVersion
    opt[3] = 0               # MinorLinkerVersion
    struct.pack_into("<I", opt, 4, size_of_code)
    struct.pack_into("<I", opt, 8, size_of_init_data)
    struct.pack_into("<I", opt, 12, 0)          # SizeOfUninitializedData
    struct.pack_into("<I", opt, 16, entry_rva)
    struct.pack_into("<I", opt, 20, 0x1000)     # BaseOfCode

    # PE32 has BaseOfData at 24 and a 4-byte ImageBase at 28; PE32+ has an
    # 8-byte ImageBase at 24. Either way SectionAlignment lands at 32.
    if magic == 0x20B:
        struct.pack_into("<Q", opt, 24, image_base)
    else:
        struct.pack_into("<I", opt, 24, 0x2000)   # BaseOfData
        struct.pack_into("<I", opt, 28, image_base)
    offset = 32

    struct.pack_into("<II", opt, offset, SECT_ALIGN, FILE_ALIGN)
    offset += 8
    struct.pack_into("<HHHHHH", opt, offset, 6, 0, 0, 0, 6, 0)
    offset += 12
    struct.pack_into("<I", opt, offset, 0)      # Win32VersionValue
    offset += 4
    struct.pack_into("<II", opt, offset, size_of_image, size_of_headers)
    offset += 8
    struct.pack_into("<I", opt, offset, 0)      # CheckSum
    offset += 4
    struct.pack_into("<HH", opt, offset, subsystem, OPT_DLLCHARACTERISTICS)
    offset += 4
    # Stack and heap sizes are 8 bytes each in PE32+ and 4 in PE32.
    if magic == 0x20B:
        struct.pack_into("<QQQQ", opt, offset,
                         0x00100000, 0x00001000,   # stack reserve/commit
                         0x00100000, 0x00001000)   # heap reserve/commit
        offset += 32
    else:
        struct.pack_into("<IIII", opt, offset,
                         0x00100000, 0x00001000,
                         0x00100000, 0x00001000)
        offset += 16
    struct.pack_into("<I", opt, offset, 0)      # LoaderFlags
    offset += 4
    struct.pack_into("<I", opt, offset, 16)     # NumberOfRvaAndSizes
    offset += 4

    for rva, size in dirs:
        struct.pack_into("<II", opt, offset, rva, size)
        offset += 8

    assert offset == optional_header_size, (offset, optional_header_size)

    # --- section table ---
    table = bytearray()
    for section in sections:
        name = section.name.encode("ascii")[:8].ljust(8, b"\0")
        table += name
        table += struct.pack(
            "<IIII",
            section.virtual_size(),
            section.rva,
            section.raw_size,
            section.raw_offset,
        )
        table += struct.pack("<IIHHI", 0, 0, 0, 0, section.flags)

    # --- file image ---
    image = bytearray(size_of_headers + total_raw)
    image[0:64] = dos
    image[64:68] = b"PE\0\0"
    image[68:68 + len(coff)] = coff
    image[68 + len(coff):68 + len(coff) + len(opt)] = opt
    table_at = 68 + len(coff) + len(opt)
    image[table_at:table_at + len(table)] = table

    for section in sections:
        start = section.raw_offset
        image[start:start + len(section.data)] = section.data

    return bytes(image)


def reloc_block(page_rva, entries):
    """One IMAGE_BASE_RELOCATION block.

    Each entry is a single 16-bit word: relocation type in the top 4 bits,
    offset within the page in the bottom 12. This is not two separate fields,
    which is an easy and silent mistake to make.
    """
    out = bytearray(struct.pack("<II", page_rva, 8 + 2 * len(entries)))
    for reloc_type, rva in entries:
        offset_in_page = rva - page_rva
        if not 0 <= offset_in_page <= 0xFFF:
            raise ValueError(
                f"reloc target {rva:#x} is not within page {page_rva:#x}")
        out += struct.pack("<H", ((reloc_type & 0xF) << 12) | offset_in_page)
    return bytes(out)


IMAGE_REL_BASED_DIR64 = 10


def make_ret42():
    """mov eax, 42 ; ret"""
    code = b"\xB8\x2A\x00\x00\x00\xC3"
    text = Section(".text", SCN_CNT_CODE | SCN_CNT_MEM_EXECUTE | SCN_CNT_MEM_READ, code)
    text.rva = 0x1000
    return build_pe([text], entry_rva=text.rva)


def make_reloc():
    """Return 0x1234, but only by way of a relocated pointer.

    Layout:
      .text  lea rax, [rip+d_ptr]   ; &ptr, no relocation needed
             mov rax, [rax]        ; the pointer, needs a DIR64 relocation
             mov eax, [rax]        ; the magic it points at
             ret
      .data  ptr   (absolute, needs DIR64)
             magic (0x1234)
      .reloc DIR64 entries for both

    If the loader fails to apply base relocations, [rax] reads from an
    unrelocated address and the process faults instead of returning 0x1234.
    """
    data_rva = 0x2000
    ptr_rva = data_rva        # the pointer lives at .data+0
    magic_rva = data_rva + 8  # the magic lives at .data+8

    # Instruction offsets within .text, resolved after we fix the layout.
    # lea rax, [rip+disp32] is 7 bytes (48 8D 05 xx xx xx xx)
    # mov rax, [rax]       is 3 bytes (48 8B 00)
    # mov eax, [rax]       is 2 bytes (8B 00)
    # ret                  is 1 byte (C3)
    lea_len = 7
    mov_len = 3
    total = lea_len + mov_len + 2 + 1

    text_rva = 0x1000
    after_lea = text_rva + lea_len

    # RIP after the lea instruction is after_lea; we want &ptr at ptr_rva.
    disp = ptr_rva - after_lea

    code = bytearray()
    code += b"\x48\x8D\x05" + struct.pack("<i", disp)
    code += b"\x48\x8B\x00"
    code += b"\x8B\x00"
    code += b"\xC3"
    assert len(code) == total, (len(code), total)

    data = bytearray(16)
    struct.pack_into("<Q", data, 0, IMAGE_BASE + magic_rva)
    struct.pack_into("<I", data, 8, 0x1234)

    text = Section(".text", SCN_CNT_CODE | SCN_CNT_MEM_EXECUTE | SCN_CNT_MEM_READ, bytes(code))
    text.rva = text_rva
    data_section = Section(".data", SCN_CNT_INITIALIZED_DATA | SCN_CNT_MEM_READ | SCN_CNT_MEM_WRITE, bytes(data))
    data_section.rva = data_rva

    # DIR64 relocations: the imm64 of the lea is RIP-relative so it needs none.
    # The pointer at .data+0 is absolute, so it does.
    entries = [(IMAGE_REL_BASED_DIR64, ptr_rva)]
    rel = Section(".reloc", SCN_CNT_INITIALIZED_DATA | SCN_CNT_MEM_READ,
                  reloc_block(ptr_rva, entries))
    rel.rva = 0x3000

    return build_pe([text, data_section, rel], entry_rva=text_rva)


def make_pe32():
    """A structurally valid 32-bit PE. The x86-64 loader must refuse it."""
    code = b"\xB8\x2A\x00\x00\x00\xC3"  # mov eax, 42; ret, valid x86 too
    text = Section(".text", SCN_CNT_CODE | SCN_CNT_MEM_EXECUTE | SCN_CNT_MEM_READ, code)
    text.rva = 0x1000
    return build_pe([text], entry_rva=text.rva, machine=0x14C, magic=0x10B,
                    image_base=PE32_IMAGE_BASE)


def make_bss():
    """Return 0, read from beyond a section's raw data.

    A section whose VirtualSize is much larger than its SizeOfRawData has an
    uninitialized tail that the loader must present as zeros. This reads from
    inside that tail, so a loader that copied the raw data without zero-filling
    the remainder, or that rejected the section outright, fails here.

    Real binaries depend on this: a 4 MB .data with 236 KB of raw bytes is
    ordinary, not malformed.
    """
    data_rva = 0x2000
    data_virtual_size = 0x2000
    data_raw = 0x200              # 512 bytes on disk
    probe_offset = 0x1000         # far beyond the raw data, inside the tail

    text_rva = 0x1000
    lea_len = 7
    after_lea = text_rva + lea_len
    disp = (data_rva + probe_offset) - after_lea

    code = bytearray()
    code += b"\x48\x8D\x05" + struct.pack("<i", disp)   # lea rax,[rip+disp]
    code += b"\x8B\x00"                                 # mov eax,[rax]
    code += b"\xC3"                                     # ret

    # Deliberately non-zero raw content, so a wrong offset cannot read as 0.
    raw = bytearray(b"\xa5" * data_raw)

    text = Section(".text", SCN_CNT_CODE | SCN_CNT_MEM_EXECUTE | SCN_CNT_MEM_READ,
                   bytes(code))
    text.rva = text_rva
    data_section = Section(".data",
                          SCN_CNT_INITIALIZED_DATA | SCN_CNT_MEM_READ | SCN_CNT_MEM_WRITE,
                          bytes(raw))
    data_section.rva = data_rva

    image = bytearray(build_pe([text, data_section], entry_rva=text_rva))

    # build_pe derives VirtualSize from the data length, so patch it to describe
    # the uninitialized tail. Everything else about the section stays valid.
    e_lfanew = struct.unpack_from("<I", image, 0x3C)[0]
    optional_size = struct.unpack_from("<H", image, e_lfanew + 4 + 16)[0]
    table_at = e_lfanew + 4 + 20 + optional_size
    section_entry = table_at + 40          # second section
    assert image[section_entry:section_entry + 8].rstrip(b"\0") == b".data"
    struct.pack_into("<I", image, section_entry + 8, data_virtual_size)

    # SizeOfImage was derived from the pre-patch size, so grow it to match.
    opt = e_lfanew + 4 + 20
    new_size_of_image = align_up(data_rva + data_virtual_size, SECT_ALIGN)
    struct.pack_into("<I", image, opt + 56, new_size_of_image)
    return bytes(image)


def make_bad_magic():
    return build_pe([], entry_rva=0, bad_magic=True)


# --------------------------------------------------------------------------
# verification
# --------------------------------------------------------------------------

def verify(data, expect_machine=0x8664, expect_magic=0x20B):
    problems = []

    if data[0:2] != b"MZ":
        problems.append("missing MZ")
        return problems

    e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
    if data[e_lfanew:e_lfanew + 4] != b"PE\0\0":
        problems.append("missing PE signature")
        return problems

    coff = e_lfanew + 4
    machine, nsec, _, _, _, opt_size, _ = struct.unpack_from("<HHIIIHH", data, coff)
    if machine != expect_machine:
        problems.append(f"machine {machine:#x} != {expect_machine:#x}")
    if nsec == 0:
        problems.append("no sections")

    opt = coff + 20
    magic = struct.unpack_from("<H", data, opt)[0]
    if magic != expect_magic:
        problems.append(f"magic {magic:#x} != {expect_magic:#x}")

    # NumberOfRvaAndSizes sits at opt+108 for PE32+ (opt+92 for PE32), and the
    # directory table starts immediately after it. Adding a further 16 bytes
    # here silently reads the wrong directory, which makes the relocation checks
    # below quietly pass over everything.
    dir_base = opt + (112 if magic == 0x20B else 96)
    table_at = opt + opt_size

    for i in range(nsec):
        entry = table_at + i * 40
        name = data[entry:entry + 8].rstrip(b"\0").decode("ascii", "replace")
        vsz, rva, rsz, raw = struct.unpack_from("<IIII", data, entry + 8)
        flags = struct.unpack_from("<I", data, entry + 36)[0]

        if rva % SECT_ALIGN:
            problems.append(f"{name}: RVA {rva:#x} is not section aligned")
        if raw % FILE_ALIGN:
            problems.append(f"{name}: raw offset {raw:#x} is not file aligned")
        # SizeOfRawData smaller than VirtualSize is legal: the tail is
        # uninitialized data. Only an over-large raw block is a problem.
        if rsz > align_up(vsz, FILE_ALIGN):
            problems.append(
                f"{name}: SizeOfRawData {rsz:#x} exceeds FileAlignment-padded "
                f"VirtualSize {align_up(vsz, FILE_ALIGN):#x}")
        if raw + rsz > len(data):
            problems.append(
                f"{name}: raw data [{raw:#x},{raw + rsz:#x}) runs past end of "
                f"file ({len(data):#x})")
        # Only code sections need to be executable. Demanding it of .data or
        # .reloc would be wrong, and Windows itself rejects that combination.
        if (flags & SCN_CNT_CODE) and not (flags & SCN_CNT_MEM_EXECUTE):
            problems.append(f"{name}: code section is not marked executable")

    reloc_rva, reloc_size = struct.unpack_from("<II", data, dir_base + DIR_BASERELOC * 8)
    if reloc_size:
        section_ranges = []
        for i in range(nsec):
            entry = table_at + i * 40
            vsz, rva = struct.unpack_from("<II", data, entry + 8)
            raw = struct.unpack_from("<I", data, entry + 20)[0]
            rsz = struct.unpack_from("<I", data, entry + 16)[0]
            section_ranges.append((rva, vsz, raw))
            if rva <= reloc_rva < rva + vsz:
                offset = raw + (reloc_rva - rva)

        if 'offset' not in dir():
            problems.append("reloc directory does not fall inside any section")
        else:
            decoded = 0
            while decoded < reloc_size:
                if offset + 8 > len(data):
                    problems.append("reloc block header runs past end of file")
                    break
                page, size = struct.unpack_from("<II", data, offset)
                if size < 8:
                    problems.append(f"reloc block size {size} is too small")
                    break
                if size % 2:
                    problems.append(f"reloc block size {size} is not even")
                for k in range(8, size, 2):
                    if offset + k + 2 > len(data):
                        problems.append("reloc entry runs past end of file")
                        break
                    word = struct.unpack_from("<H", data, offset + k)[0]
                    rtype = word >> 12
                    target = page + (word & 0xFFF)
                    if rtype not in (0, IMAGE_REL_BASED_DIR64):
                        problems.append(f"unexpected relocation type {rtype}")
                    elif not any(lo <= target < lo + max(vsz, 1)
                                 for lo, vsz, _ in section_ranges):
                        # Catches a mis-encoded target, which otherwise only
                        # shows up as a crash inside the guest program.
                        problems.append(
                            f"DIR64 relocation targets {target:#x}, which is "
                            f"outside every section")
                offset += size
                decoded += size
            if decoded != reloc_size:
                problems.append(
                    f"reloc blocks total {decoded} != directory size {reloc_size}")

    return problems


FIXTURES = {
    "m0-ret42-x64.exe": (make_ret42, {}),
    "m0-reloc-x64.exe": (make_reloc, {}),
    "m0-bss-x64.exe": (make_bss, {}),
    "m0-pe32-x86.exe": (make_pe32, {"expect_machine": 0x14C, "expect_magic": 0x10B}),
    "m0-badmagic.bin": (make_bad_magic, {}),
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--outdir", default="win32/fixtures")
    parser.add_argument("--verify", action="store_true",
                        help="re-parse each generated file and report problems")
    args = parser.parse_args()

    import os
    os.makedirs(args.outdir, exist_ok=True)

    failures = 0
    for name, (builder, expectations) in FIXTURES.items():
        data = builder()
        path = os.path.join(args.outdir, name)
        with open(path, "wb") as fh:
            fh.write(data)

        status = ""
        if args.verify:
            problems = verify(data, **expectations)
            if name == "m0-badmagic.bin":
                problems = [] if problems else ["expected the verifier to reject this"]
            if problems:
                failures += 1
                status = "  FAILED: " + "; ".join(problems)
            else:
                status = "  verified"
        print(f"{name:22s} {len(data):6d} bytes{status}")

    if failures:
        print(f"\n{failures} fixture(s) failed verification", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
