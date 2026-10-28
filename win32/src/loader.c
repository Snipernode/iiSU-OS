/* Mapping, relocation and entry point invocation for the iiSU OS Win32 layer.
 *
 * Milestone M0. See win32/docs/M0-DESIGN.md for the rules implemented here.
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include "loader.h"
#include "pefile.h"

#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

/* Set IISU_DEBUG=1 to trace mapping decisions. A loader that maps memory is
 * exactly the place where you want to be able to see what it decided. */
static int debug_enabled(void) {
    static int cached = -1;
    if (cached < 0) {
        const char *v = getenv("IISU_DEBUG");
        cached = (v != NULL && *v != '\0' && strcmp(v, "0") != 0) ? 1 : 0;
    }
    return cached;
}

#define TRACE(...)             \
    do {                       \
        if (debug_enabled()) { \
            fprintf(stderr, __VA_ARGS__); \
        }                      \
    } while (0)

/* Where a guest return lands. Defined in main.c. Taking the address of a plain
 * C function would mean accepting whatever stack alignment the guest left
 * behind, which is not the 16-byte rule the compiler assumes. These stubs touch
 * nothing but the registers they name. */
extern void iisu_exit_trampoline(void);
extern void iisu_enter_guest(uint64_t rsp, uint64_t entry);

static void set_err(char *err, size_t err_size, const char *fmt, ...) {
    if (err == NULL || err_size == 0) {
        return;
    }
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(err, err_size, fmt, ap);
    va_end(ap);
}

static int prot_for_section(uint32_t characteristics) {
    int prot = 0;
    if (characteristics & IISU_SCN_MEM_READ) {
        prot |= PROT_READ;
    }
    if (characteristics & IISU_SCN_MEM_WRITE) {
        prot |= PROT_WRITE;
    }
    if (characteristics & IISU_SCN_MEM_EXECUTE) {
        prot |= PROT_EXEC;
    }
    /* CNT_CODE implies execute even if MEM_EXECUTE was not also set. */
    if ((characteristics & IISU_SCN_CNT_CODE) && !(prot & PROT_EXEC)) {
        prot |= PROT_EXEC;
    }
    /* A readable data section still needs to be readable. */
    if ((characteristics & IISU_SCN_CNT_INITIALIZED_DATA) && !(prot & PROT_READ)) {
        prot |= PROT_READ;
    }
    return prot;
}

/* Reserves the whole image address range with no access, so that a malformed
 * section table cannot cause a mapping over live data. Sections are then given
 * their protections one at a time. */
static uint8_t *reserve_image(const PeImage *img, char *err, size_t err_size) {
    size_t total = (size_t)img->size_of_image;
    void *hint = (void *)(uintptr_t)img->image_base;

    int flags = MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE;

    /* Prefer the preferred base. MAP_FIXED_NOREPLACE returns EEXIST rather than
     * clobbering an existing mapping, so falling back is safe.
     *
     * IISU_WIN32_AVOID_PREFERRED_BASE forces the fallback path. Without it the
     * preferred base is usually free, delta is zero, and the relocation code is
     * never reached, which would leave the relocation tests proving nothing. */
    const char *avoid = getenv("IISU_WIN32_AVOID_PREFERRED_BASE");
    int use_preferred = !(avoid != NULL && *avoid != '\0' && strcmp(avoid, "0") != 0);

    void *at = MAP_FAILED;
    if (use_preferred) {
        at = mmap(hint, total, PROT_NONE, flags | MAP_FIXED_NOREPLACE, -1, 0);
        TRACE("reserve: preferred base 0x%llx -> %p (%s)\n",
              (unsigned long long)img->image_base, at,
              at == MAP_FAILED ? strerror(errno) : "ok");
    }
    if (at == MAP_FAILED) {
        at = mmap(NULL, total, PROT_NONE, flags, -1, 0);
        TRACE("reserve: fallback -> %p (%s)\n", at,
              at == MAP_FAILED ? strerror(errno) : "ok");
        if (at == MAP_FAILED) {
            set_err(err, err_size, "cannot reserve %zu bytes for the image: %s",
                    total, strerror(errno));
            return NULL;
        }
    }
    return (uint8_t *)at;
}

static int copy_sections(const PeImage *img, uint8_t *base, char *err,
                         size_t err_size) {
    size_t total = (size_t)img->size_of_image;

    /* The reservation is PROT_NONE, so nothing may be written until access is
     * temporarily granted. Whole-image RW for the copy, then back to none, then
     * each section gets its real protection. Doing it in that order keeps the
     * gaps between sections inaccessible in the final image. */
    if (mprotect(base, total, PROT_READ | PROT_WRITE) != 0) {
        set_err(err, err_size, "cannot open the image for writing: %s",
                strerror(errno));
        return IISU_EX_OS;
    }

    /* Headers first, so a later milestone's module lookups find them. */
    memcpy(base, img->data, img->size_of_headers);

    for (unsigned i = 0; i < img->section_count; i++) {
        const PeSection *s = &img->sections[i];
        if (s->size_of_raw_data == 0) {
            /* Pure .bss. The anonymous mapping is already zero. */
            continue;
        }
        /* Copy only what the section actually owns. When VirtualSize exceeds
         * SizeOfRawData the tail is uninitialized and must stay zero, and when
         * SizeOfRawData exceeds VirtualSize the excess is file padding that must
         * not be written over the following section. */
        size_t copy = s->size_of_raw_data;
        if (s->virtual_size != 0 && copy > s->virtual_size) {
            copy = s->virtual_size;
        }
        if (copy == 0) {
            continue;
        }
        memcpy(base + s->virtual_address,
               img->data + s->pointer_to_raw_data, copy);
    }

    if (mprotect(base, total, PROT_NONE) != 0) {
        set_err(err, err_size, "cannot close the image for writing: %s",
                strerror(errno));
        return IISU_EX_OS;
    }

    for (unsigned i = 0; i < img->section_count; i++) {
        const PeSection *s = &img->sections[i];
        size_t span = s->virtual_size ? s->virtual_size : 1;
        size_t offset = s->virtual_address;
        int prot = prot_for_section(s->characteristics);

        if (prot == PROT_NONE) {
            /* Nothing to open up. Leave it inaccessible, which is correct for a
             * discardable section. */
            continue;
        }
        TRACE("copy: section %-8s at %p span 0x%zx prot %s%s%s\n", s->name,
              (void *)(base + offset), span, (prot & PROT_READ) ? "r" : "-",
              (prot & PROT_WRITE) ? "w" : "-", (prot & PROT_EXEC) ? "x" : "-");
        if (mprotect(base + offset, span, prot) != 0) {
            set_err(err, err_size,
                    "cannot set section %s protections to %s%s%s: %s", s->name,
                    (prot & PROT_READ) ? "r" : "", (prot & PROT_WRITE) ? "w" : "",
                    (prot & PROT_EXEC) ? "x" : "", strerror(errno));
            return IISU_EX_OS;
        }
    }
    return IISU_EX_OK;
}

static int apply_relocations(const PeImage *img, uint8_t *base, int64_t delta,
                             char *err, size_t err_size) {
    if (delta == 0) {
        return IISU_EX_OK;
    }
    if (img->dir_reloc_size == 0) {
        set_err(err, err_size,
                "image needs to be based at 0x%llx but carries no relocation "
                "table, so it cannot be moved",
                (unsigned long long)img->image_base);
        return IISU_EX_BAD_IMAGE;
    }

    /* Translate the directory RVA into the mapped image. */
    int sec = -1;
    for (unsigned i = 0; i < img->section_count; i++) {
        const PeSection *s = &img->sections[i];
        uint64_t span = s->virtual_size ? s->virtual_size : 1;
        if (img->dir_reloc_rva >= s->virtual_address &&
            img->dir_reloc_rva < s->virtual_address + span) {
            sec = (int)i;
            break;
        }
    }
    if (sec < 0) {
        set_err(err, err_size, "relocation directory is not inside any section");
        return IISU_EX_BAD_IMAGE;
    }

    const PeSection *rs = &img->sections[sec];
    size_t table_off = rs->pointer_to_raw_data + (img->dir_reloc_rva - rs->virtual_address);
    size_t table_len = img->dir_reloc_size;

    size_t consumed = 0;
    while (consumed + 8 <= table_len) {
        const uint8_t *block = img->data + table_off + consumed;
        uint32_t page_rva = (uint32_t)block[0] | ((uint32_t)block[1] << 8) |
                           ((uint32_t)block[2] << 16) | ((uint32_t)block[3] << 24);
        uint32_t block_size = (uint32_t)block[4] | ((uint32_t)block[5] << 8) |
                             ((uint32_t)block[6] << 16) | ((uint32_t)block[7] << 24);

        if (block_size < 8) {
            set_err(err, err_size,
                    "relocation block at offset %zu has SizeOfBlock %u, minimum is 8",
                    consumed, block_size);
            return IISU_EX_BAD_IMAGE;
        }
        if (block_size % 2 != 0) {
            set_err(err, err_size,
                    "relocation block at offset %zu has odd SizeOfBlock %u",
                    consumed, block_size);
            return IISU_EX_BAD_IMAGE;
        }
        if (block_size > table_len - consumed) {
            set_err(err, err_size,
                    "relocation block at offset %zu claims %u bytes but only %zu "
                    "remain",
                    consumed, block_size, table_len - consumed);
            return IISU_EX_BAD_IMAGE;
        }

        for (uint32_t k = 8; k < block_size; k += 2) {
            const uint8_t *e = block + k;
            uint16_t word = (uint16_t)(e[0] | ((uint16_t)e[1] << 8));
            uint16_t type = (uint16_t)(word >> 12);
            uint32_t target = page_rva + (word & 0x0fffu);

            if (type == IISU_RELOC_ABSOLUTE) {
                continue; /* padding */
            }
            if (type != IISU_RELOC_DIR64) {
                set_err(err, err_size,
                        "unsupported relocation type %u at RVA 0x%x", type, target);
                return IISU_EX_BAD_IMAGE;
            }

            /* The target must land inside a section, and DIR64 needs 8 bytes. */
            int owner = -1;
            uint64_t in_section = 0;
            for (unsigned i = 0; i < img->section_count; i++) {
                const PeSection *s = &img->sections[i];
                uint64_t span = s->virtual_size ? s->virtual_size : 1;
                if (target >= s->virtual_address && target < s->virtual_address + span) {
                    owner = (int)i;
                    in_section = target - s->virtual_address;
                    break;
                }
            }
            if (owner < 0 || in_section + 8 > img->sections[owner].virtual_size) {
                set_err(err, err_size,
                        "DIR64 relocation targets RVA 0x%x, which does not have 8 "
                        "bytes inside a section",
                        target);
                return IISU_EX_BAD_IMAGE;
            }

            uint8_t *slot = base + target;
            uint64_t value = (uint64_t)slot[0] | ((uint64_t)slot[1] << 8) |
                             ((uint64_t)slot[2] << 16) | ((uint64_t)slot[3] << 24) |
                             ((uint64_t)slot[4] << 32) | ((uint64_t)slot[5] << 40) |
                             ((uint64_t)slot[6] << 48) | ((uint64_t)slot[7] << 56);
            value = (uint64_t)((int64_t)value + delta);
            for (int b = 0; b < 8; b++) {
                slot[b] = (uint8_t)(value >> (b * 8));
            }
        }

        consumed += block_size;
    }

    if (consumed != table_len) {
        set_err(err, err_size,
                "relocation blocks total %zu bytes but the directory says %zu",
                consumed, table_len);
        return IISU_EX_BAD_IMAGE;
    }
    return IISU_EX_OK;
}

static int map_stack(const PeImage *img, uint8_t **out, char *err,
                     size_t err_size) {
    /* The optional header's stack sizes are not trustworthy at M0, and 2 GB is
     * the documented target's ceiling anyway. A fixed, generous stack with a
     * guard page below it is simpler and easier to reason about. */
    const size_t stack_size = 2u * 1024 * 1024;
    const size_t guard_size = 4096;

    void *mem = mmap(NULL, stack_size + guard_size, PROT_NONE,
                     MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (mem == MAP_FAILED) {
        set_err(err, err_size, "cannot reserve a %zu byte stack: %s", stack_size,
                strerror(errno));
        return IISU_EX_OS;
    }
    if (mprotect((uint8_t *)mem + guard_size, stack_size,
                 PROT_READ | PROT_WRITE) != 0) {
        set_err(err, err_size, "cannot make the stack writable: %s",
                strerror(errno));
        return IISU_EX_OS;
    }
    (void)img;
    *out = (uint8_t *)mem + guard_size;
    return IISU_EX_OK;
}

int loader_run(const PeImage *img, char *err, size_t err_size) {
    uint8_t *base = reserve_image(img, err, err_size);
    if (base == NULL) {
        return IISU_EX_OS;
    }

    int rc = copy_sections(img, base, err, err_size);
    if (rc != IISU_EX_OK) {
        return rc;
    }

    int64_t delta = (int64_t)((uintptr_t)base - (uintptr_t)img->image_base);
    TRACE("reloc: delta=%lld (0x%llx)\n", (long long)delta,
          (unsigned long long)delta);

    rc = apply_relocations(img, base, delta, err, err_size);
    if (rc != IISU_EX_OK) {
        return rc;
    }

    uint8_t *stack = NULL;
    rc = map_stack(img, &stack, err, err_size);
    if (rc != IISU_EX_OK) {
        return rc;
    }

    uintptr_t entry = (uintptr_t)(base + img->entry_point);

    /* At a function's entry RSP is congruent to 8 modulo 16, because CALL pushed
     * a return address onto a 16-byte aligned stack. Place the guest's return
     * address at a matching RSP so its RET lands on our trampoline. */
    uintptr_t top = (uintptr_t)stack + (2u * 1024 * 1024);
    top &= ~(uintptr_t)0xF;
    uintptr_t rsp = top - 8;
    *(uint64_t *)rsp = (uint64_t)(uintptr_t)iisu_exit_trampoline;

    /* Zero the argument registers per the _al == 0 convention. M1 replaces this
     * with a real argument push. */
    TRACE("enter: stack=%p rsp=0x%lx entry=%p trampoline=%p\n", (void *)stack,
          (unsigned long)rsp, (void *)entry, (void *)iisu_exit_trampoline);
    TRACE("enter: bytes at entry %02x %02x %02x %02x %02x %02x\n",
          ((uint8_t *)entry)[0], ((uint8_t *)entry)[1], ((uint8_t *)entry)[2],
          ((uint8_t *)entry)[3], ((uint8_t *)entry)[4], ((uint8_t *)entry)[5]);
    iisu_enter_guest((uint64_t)rsp, (uint64_t)entry);

    /* Not reached: the guest is expected to RET to the trampoline. If it does
     * not, it has corrupted the stack, so fail loudly rather than continuing
     * with an unknown state. */
    set_err(err, err_size, "guest returned without executing a RET to the "
                           "trampoline");
    return IISU_EX_INTERNAL;
}
