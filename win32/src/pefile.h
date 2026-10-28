/* PE32+ parsing and validation for the iiSU OS native Win32 layer.
 *
 * Milestone M0. See win32/docs/M0-DESIGN.md.
 *
 * Every field is read out of the file buffer by explicit offset rather than by
 * casting a struct over it. PE headers are packed to arbitrary alignment and the
 * host compiler's idea of the layout is not something to trust here.
 */

#ifndef IISU_PEFILE_H
#define IISU_PEFILE_H

#include <stddef.h>
#include <stdint.h>

/* Exit codes, shared with win32/docs/M0-DESIGN.md and the test runner. */
#define IISU_EX_OK 0
#define IISU_EX_USAGE 64
#define IISU_EX_BAD_IMAGE 65
#define IISU_EX_NOFILE 66
#define IISU_EX_INTERNAL 69
#define IISU_EX_OS 70

#define IISU_MAX_IMAGE_SIZE (512ull * 1024 * 1024)

/* COFF Machine */
#define IISU_MACHINE_I386 0x014c
#define IISU_MACHINE_AMD64 0x8664

/* Optional header Magic */
#define IISU_PE32 0x10b
#define IISU_PE32_PLUS 0x20b

/* COFF Characteristics */
#define IISU_FILE_EXECUTABLE_IMAGE 0x0002
#define IISU_FILE_DLL 0x2000

/* Section Characteristics */
#define IISU_SCN_CNT_CODE 0x00000020
#define IISU_SCN_CNT_INITIALIZED_DATA 0x00000040
#define IISU_SCN_MEM_EXECUTE 0x20000000
#define IISU_SCN_MEM_READ 0x40000000
#define IISU_SCN_MEM_WRITE 0x80000000

/* Data directory indices actually inspected at M0. */
#define IISU_DIRECTORY_IMPORT 1
#define IISU_DIRECTORY_BASERELOC 5
#define IISU_DIRECTORY_COM_DESCRIPTOR 14

/* IMAGE_BASE_RELOCATION Type */
#define IISU_RELOC_ABSOLUTE 0
#define IISU_RELOC_DIR64 10

#define IISU_MAX_SECTIONS 96

typedef struct {
    char name[9];
    uint32_t virtual_size;
    uint32_t virtual_address;
    uint32_t size_of_raw_data;
    uint32_t pointer_to_raw_data;
    uint32_t characteristics;
} PeSection;

typedef struct {
    const uint8_t *data;
    size_t size;

    uint16_t machine;
    uint16_t section_count;
    uint16_t characteristics;
    uint16_t optional_magic;

    uint32_t entry_point;
    uint64_t image_base;
    uint32_t section_alignment;
    uint32_t file_alignment;
    uint32_t size_of_image;
    uint32_t size_of_headers;
    uint32_t subsystem;
    uint32_t dll_characteristics;

    uint32_t dir_import_rva, dir_import_size;
    uint32_t dir_reloc_rva, dir_reloc_size;
    uint32_t dir_com_rva;

    PeSection sections[IISU_MAX_SECTIONS];

    /* Set when the headers are structurally sound but the image cannot be run
     * yet, currently because it has imports or is a .NET assembly. Reported by
     * the info command instead of blocking it, so real binaries stay
     * inspectable before M1 lands. */
    int blocked;
    char block_reason[256];
} PeImage;

/* Parses and fully validates an image.
 *
 * On failure returns non-zero and writes a human readable reason into err,
 * which always names the specific field or rule that was violated. A loader
 * that reports "bad file" is a loader that wastes somebody's afternoon.
 *
 * With strict set, an image that is well formed but not yet runnable is also a
 * failure. Without it, such an image parses successfully and out->blocked
 * explains why it cannot be executed.
 */
int pe_parse(const uint8_t *data, size_t size, PeImage *out, char *err,
             size_t err_size, int strict);

/* Reads a file fully into memory. Returns NULL and sets *err_out on failure. */
uint8_t *pe_read_file(const char *path, size_t *size_out, char *err,
                      size_t err_size);

#endif /* IISU_PEFILE_H */
