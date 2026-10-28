/* PE32+ parsing and validation. See pefile.h and win32/docs/M0-DESIGN.md. */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include "pefile.h"

#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static void set_err(char *err, size_t err_size, const char *fmt, ...) {
    if (err == NULL || err_size == 0) {
        return;
    }
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(err, err_size, fmt, ap);
    va_end(ap);
}

static uint16_t rd16(const uint8_t *p) {
    return (uint16_t)(p[0] | ((uint16_t)p[1] << 8));
}

static uint32_t rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
}

static uint64_t rd64(const uint8_t *p) {
    return (uint64_t)rd32(p) | ((uint64_t)rd32(p + 4) << 32);
}

/* True when [off, off+len) lies inside a buffer of the given size. Guards every
 * read below, so a truncated file produces a diagnostic and not a crash. */
static int in_bounds(size_t size, size_t off, size_t len) {
    return off <= size && len <= size - off;
}

static int is_aligned(uint64_t value, uint32_t alignment) {
    return alignment != 0 && (value % alignment) == 0;
}

uint8_t *pe_read_file(const char *path, size_t *size_out, char *err,
                      size_t err_size) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        set_err(err, err_size, "cannot open %s: %s", path, strerror(errno));
        return NULL;
    }

    struct stat st;
    if (fstat(fd, &st) != 0) {
        set_err(err, err_size, "cannot stat %s: %s", path, strerror(errno));
        close(fd);
        return NULL;
    }
    if (!S_ISREG(st.st_mode)) {
        set_err(err, err_size, "%s is not a regular file", path);
        close(fd);
        return NULL;
    }
    if (st.st_size <= 0) {
        set_err(err, err_size, "%s is empty", path);
        close(fd);
        return NULL;
    }
    if ((uint64_t)st.st_size > IISU_MAX_IMAGE_SIZE) {
        set_err(err, err_size, "%s is %lld bytes, over the %llu byte limit",
                path, (long long)st.st_size,
                (unsigned long long)IISU_MAX_IMAGE_SIZE);
        close(fd);
        return NULL;
    }

    size_t size = (size_t)st.st_size;
    uint8_t *buf = malloc(size);
    if (buf == NULL) {
        set_err(err, err_size, "out of memory reading %s", path);
        close(fd);
        return NULL;
    }

    size_t got = 0;
    while (got < size) {
        ssize_t n = read(fd, buf + got, size - got);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            set_err(err, err_size, "read error on %s: %s", path, strerror(errno));
            free(buf);
            close(fd);
            return NULL;
        }
        if (n == 0) {
            set_err(err, err_size, "%s ended early at %zu of %zu bytes", path,
                    got, size);
            free(buf);
            close(fd);
            return NULL;
        }
        got += (size_t)n;
    }

    close(fd);
    *size_out = size;
    return buf;
}

/* Locates the section containing an RVA. Returns index, or -1. */
static int section_for_rva(const PeImage *img, uint32_t rva) {
    for (int i = 0; i < (int)img->section_count; i++) {
        const PeSection *s = &img->sections[i];
        uint64_t span = s->virtual_size ? s->virtual_size : 1;
        if (rva >= s->virtual_address && rva < s->virtual_address + span) {
            return i;
        }
    }
    return -1;
}

/* Records why an otherwise well formed image cannot be run yet. In strict mode
 * that is a hard failure; otherwise it is reported but parsing continues. */
static int block_image(PeImage *out, char *err, size_t err_size, int strict,
                       const char *reason) {
    if (strict) {
        set_err(err, err_size, "%s", reason);
        return IISU_EX_BAD_IMAGE;
    }
    out->blocked = 1;
    snprintf(out->block_reason, sizeof(out->block_reason), "%s", reason);
    return IISU_EX_OK;
}

int pe_parse(const uint8_t *data, size_t size, PeImage *out, char *err,
             size_t err_size, int strict) {
    memset(out, 0, sizeof(*out));
    out->data = data;
    out->size = size;

    /* --- DOS header --- */
    if (!in_bounds(size, 0, 64)) {
        set_err(err, err_size, "file is %zu bytes, too small for a DOS header",
                size);
        return IISU_EX_BAD_IMAGE;
    }
    if (!(data[0] == 'M' && data[1] == 'Z')) {
        set_err(err, err_size, "not a PE: expected MZ, found %02x %02x", data[0],
                data[1]);
        return IISU_EX_BAD_IMAGE;
    }

    uint32_t e_lfanew = rd32(data + 0x3c);
    if (!in_bounds(size, e_lfanew, 4)) {
        set_err(err, err_size, "e_lfanew %u is outside the %zu byte file",
                e_lfanew, size);
        return IISU_EX_BAD_IMAGE;
    }
    if (!(data[e_lfanew] == 'P' && data[e_lfanew + 1] == 'E' &&
          data[e_lfanew + 2] == 0 && data[e_lfanew + 3] == 0)) {
        set_err(err, err_size, "not a PE: no PE signature at e_lfanew %u",
                e_lfanew);
        return IISU_EX_BAD_IMAGE;
    }

    /* --- COFF header --- */
    size_t coff = (size_t)e_lfanew + 4;
    if (!in_bounds(size, coff, 20)) {
        set_err(err, err_size, "COFF header runs past end of file");
        return IISU_EX_BAD_IMAGE;
    }

    out->machine = rd16(data + coff + 0);
    out->section_count = rd16(data + coff + 2);
    uint16_t optional_size = rd16(data + coff + 16);
    out->characteristics = rd16(data + coff + 18);

    if (out->machine == IISU_MACHINE_I386) {
        set_err(err, err_size,
                "this is a 32-bit (i386) PE. M0 is the x86-64 loader only; "
                "32-bit support is milestone M3");
        return IISU_EX_BAD_IMAGE;
    }
    if (out->machine != IISU_MACHINE_AMD64) {
        set_err(err, err_size, "unsupported machine type 0x%04x, expected 0x8664 "
                               "(x86-64)",
                out->machine);
        return IISU_EX_BAD_IMAGE;
    }
    if (!(out->characteristics & IISU_FILE_EXECUTABLE_IMAGE)) {
        set_err(err, err_size,
                "not marked as an executable image (Characteristics 0x%04x)",
                out->characteristics);
        return IISU_EX_BAD_IMAGE;
    }
    if (out->characteristics & IISU_FILE_DLL) {
        set_err(err, err_size,
                "this is a DLL. M0 runs entry points, not DllMain");
        return IISU_EX_BAD_IMAGE;
    }
    if (out->section_count == 0) {
        set_err(err, err_size, "image has no sections");
        return IISU_EX_BAD_IMAGE;
    }
    if (out->section_count > IISU_MAX_SECTIONS) {
        set_err(err, err_size, "image claims %u sections, limit is %d",
                out->section_count, IISU_MAX_SECTIONS);
        return IISU_EX_BAD_IMAGE;
    }

    /* --- optional header --- */
    size_t opt = coff + 20;
    if (!in_bounds(size, opt, optional_size)) {
        set_err(err, err_size,
                "optional header (%u bytes) runs past end of file", optional_size);
        return IISU_EX_BAD_IMAGE;
    }
    if (optional_size < 112) {
        set_err(err, err_size, "optional header is only %u bytes, too small for "
                               "PE32+",
                optional_size);
        return IISU_EX_BAD_IMAGE;
    }

    out->optional_magic = rd16(data + opt + 0);
    if (out->optional_magic == IISU_PE32) {
        set_err(err, err_size,
                "this is a PE32 (32-bit) image. 32-bit support is milestone M3");
        return IISU_EX_BAD_IMAGE;
    }
    if (out->optional_magic != IISU_PE32_PLUS) {
        set_err(err, err_size, "unknown optional header magic 0x%04x",
                out->optional_magic);
        return IISU_EX_BAD_IMAGE;
    }

    out->entry_point = rd32(data + opt + 16);
    out->image_base = rd64(data + opt + 24);
    out->section_alignment = rd32(data + opt + 32);
    out->file_alignment = rd32(data + opt + 36);
    out->size_of_image = rd32(data + opt + 56);
    out->size_of_headers = rd32(data + opt + 60);
    out->subsystem = rd16(data + opt + 68);
    out->dll_characteristics = rd16(data + opt + 70);

    if (out->section_alignment == 0 || (out->section_alignment & (out->section_alignment - 1)) != 0) {
        set_err(err, err_size, "SectionAlignment %u is not a power of two",
                out->section_alignment);
        return IISU_EX_BAD_IMAGE;
    }
    if (out->size_of_headers == 0 || out->size_of_headers > size) {
        set_err(err, err_size, "SizeOfHeaders %u does not fit in a %zu byte file",
                out->size_of_headers, size);
        return IISU_EX_BAD_IMAGE;
    }
    if (out->size_of_image < out->size_of_headers) {
        set_err(err, err_size, "SizeOfImage %u is smaller than SizeOfHeaders %u",
                out->size_of_image, out->size_of_headers);
        return IISU_EX_BAD_IMAGE;
    }
    if (out->size_of_image > IISU_MAX_IMAGE_SIZE) {
        set_err(err, err_size, "SizeOfImage %u exceeds the %llu byte limit",
                out->size_of_image, (unsigned long long)IISU_MAX_IMAGE_SIZE);
        return IISU_EX_BAD_IMAGE;
    }
    if (out->image_base == 0) {
        set_err(err, err_size, "ImageBase is zero");
        return IISU_EX_BAD_IMAGE;
    }
    if (!is_aligned(out->image_base, 0x1000)) {
        set_err(err, err_size, "ImageBase 0x%llx is not page aligned",
                (unsigned long long)out->image_base);
        return IISU_EX_BAD_IMAGE;
    }

    /* --- data directories --- */
    uint32_t dir_count = rd32(data + opt + 108);
    size_t dir_base = opt + 112;
    if (dir_count > IISU_DIRECTORY_COM_DESCRIPTOR) {
        uint32_t needed = IISU_DIRECTORY_COM_DESCRIPTOR + 1;
        if (!in_bounds(size, dir_base, (size_t)needed * 8)) {
            set_err(err, err_size, "data directory table runs past end of file");
            return IISU_EX_BAD_IMAGE;
        }
        out->dir_import_rva = rd32(data + dir_base + IISU_DIRECTORY_IMPORT * 8);
        out->dir_import_size = rd32(data + dir_base + IISU_DIRECTORY_IMPORT * 8 + 4);
        out->dir_reloc_rva = rd32(data + dir_base + IISU_DIRECTORY_BASERELOC * 8);
        out->dir_reloc_size = rd32(data + dir_base + IISU_DIRECTORY_BASERELOC * 8 + 4);
        out->dir_com_rva = rd32(data + dir_base + IISU_DIRECTORY_COM_DESCRIPTOR * 8);
    }

    if (out->dir_com_rva != 0) {
        int rc = block_image(out, err, err_size, strict,
                             "this is a .NET assembly and needs a CLR host, "
                             "which is a listed non-goal");
        if (rc != IISU_EX_OK) {
            return rc;
        }
    }
    if (out->dir_import_rva != 0 && out->dir_import_size != 0) {
        int rc = block_image(out, err, err_size, strict,
                             "image has imports, and M0 does not resolve them. "
                             "Import resolution is milestone M1");
        if (rc != IISU_EX_OK) {
            return rc;
        }
    }

    /* --- section table --- */
    size_t table = opt + optional_size;
    if (!in_bounds(size, table, (size_t)out->section_count * 40)) {
        set_err(err, err_size, "section table runs past end of file");
        return IISU_EX_BAD_IMAGE;
    }

    for (unsigned i = 0; i < out->section_count; i++) {
        const uint8_t *e = data + table + i * 40;
        PeSection *s = &out->sections[i];
        memcpy(s->name, e, 8);
        s->name[8] = '\0';
        s->virtual_size = rd32(e + 8);
        s->virtual_address = rd32(e + 12);
        s->size_of_raw_data = rd32(e + 16);
        s->pointer_to_raw_data = rd32(e + 20);
        s->characteristics = rd32(e + 36);

        if (s->virtual_address == 0) {
            set_err(err, err_size, "section %u (%s) has a zero VirtualAddress", i,
                    s->name);
            return IISU_EX_BAD_IMAGE;
        }
        if (!is_aligned(s->virtual_address, out->section_alignment)) {
            set_err(err, err_size,
                    "section %u (%s) VirtualAddress 0x%x is not aligned to "
                    "SectionAlignment 0x%x",
                    i, s->name, s->virtual_address, out->section_alignment);
            return IISU_EX_BAD_IMAGE;
        }
        if (s->size_of_raw_data != 0) {
            if (!in_bounds(size, s->pointer_to_raw_data, s->size_of_raw_data)) {
                set_err(err, err_size,
                        "section %u (%s) raw data [%u,%u) runs past the %zu byte "
                        "file",
                        i, s->name, s->pointer_to_raw_data,
                        s->pointer_to_raw_data + s->size_of_raw_data, size);
                return IISU_EX_BAD_IMAGE;
            }
            /* SizeOfRawData smaller than VirtualSize is normal and legal: the
             * tail is uninitialized data that the loader zero-fills. A large
             * .bss is the usual cause. Rejecting it would refuse ordinary
             * binaries, so only the file bounds above are checked. */
        }
        if ((uint64_t)s->virtual_address + s->virtual_size > out->size_of_image) {
            set_err(err, err_size,
                    "section %u (%s) extends to 0x%x, past SizeOfImage 0x%x", i,
                    s->name, s->virtual_address + s->virtual_size,
                    out->size_of_image);
            return IISU_EX_BAD_IMAGE;
        }
    }

    /* Sections must not overlap. Page-aligned sections that overlapped would
     * make the per-section mprotect below ambiguous. */
    for (unsigned i = 0; i < out->section_count; i++) {
        for (unsigned j = i + 1; j < out->section_count; j++) {
            const PeSection *a = &out->sections[i];
            const PeSection *b = &out->sections[j];
            uint64_t a_end = (uint64_t)a->virtual_address + a->virtual_size;
            uint64_t b_end = (uint64_t)b->virtual_address + b->virtual_size;
            if (a->virtual_address < b_end && b->virtual_address < a_end) {
                set_err(err, err_size,
                        "sections %s and %s overlap: [0x%x,0x%x) and [0x%x,0x%x)",
                        a->name, b->name, a->virtual_address, (unsigned)a_end,
                        b->virtual_address, (unsigned)b_end);
                return IISU_EX_BAD_IMAGE;
            }
        }
    }

    /* The entry point has to be somewhere real and executable. */
    if (out->entry_point == 0) {
        set_err(err, err_size, "AddressOfEntryPoint is zero");
        return IISU_EX_BAD_IMAGE;
    }
    int entry_section = section_for_rva(out, out->entry_point);
    if (entry_section < 0) {
        set_err(err, err_size,
                "entry point RVA 0x%x is not inside any section", out->entry_point);
        return IISU_EX_BAD_IMAGE;
    }
    if (!(out->sections[entry_section].characteristics &
          IISU_SCN_MEM_EXECUTE)) {
        set_err(err, err_size, "entry point is in section %s, which is not "
                               "executable",
                out->sections[entry_section].name);
        return IISU_EX_BAD_IMAGE;
    }

    /* A relocation directory that does not land in a section cannot be walked. */
    if (out->dir_reloc_size != 0) {
        int s = section_for_rva(out, out->dir_reloc_rva);
        if (s < 0) {
            set_err(err, err_size,
                    "relocation directory RVA 0x%x is not inside any section",
                    out->dir_reloc_rva);
            return IISU_EX_BAD_IMAGE;
        }
        const PeSection *sec = &out->sections[s];
        if (out->dir_reloc_size > sec->size_of_raw_data) {
            set_err(err, err_size,
                    "relocation directory is %u bytes but section %s holds only "
                    "0x%x",
                    out->dir_reloc_size, sec->name, sec->size_of_raw_data);
            return IISU_EX_BAD_IMAGE;
        }
    }

    return IISU_EX_OK;
}
