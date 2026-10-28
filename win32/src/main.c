/* iisu-win32: the native Win32 runtime entry point for iiSU OS.
 *
 * Milestone M0: load a PE32+ image and run its entry point. See
 * win32/docs/M0-DESIGN.md.
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "loader.h"
#include "pefile.h"

/* The guest's RET lands here. Written in assembly rather than C because it is
 * entered with whatever stack the guest left, which is not the alignment the
 * compiler assumes at a call boundary. This touches eax and nothing else.
 *
 * On return from the guest entry point, eax holds the return value. That
 * becomes the process exit code, which is how the M0 fixtures report. */
__asm__(".text\n"
        ".globl iisu_exit_trampoline\n"
        ".type iisu_exit_trampoline,@function\n"
        "iisu_exit_trampoline:\n"
        "    movl %eax, %edi\n"
        "    movl $231, %eax\n" /* __NR_exit_group */
        "    syscall\n"
        "    hlt\n"
        ".size iisu_exit_trampoline,.-iisu_exit_trampoline\n");

/* Hands control to the guest.
 *
 * This has to be assembly. Written as inline C it would be wrong: the operands
 * have to be in registers the compiler also wants for the argument-zeroing
 * below, and it will happily allocate one of them to rax. Getting this wrong
 * jumps to a zeroed address.
 *
 * Arguments arrive in rdi and rsi per the SysV ABI. Does not return. */
__asm__(".text\n"
        ".globl iisu_enter_guest\n"
        ".type iisu_enter_guest,@function\n"
        "iisu_enter_guest:\n"
        "    movq %rdi, %rsp\n"
        "    xorl %ecx, %ecx\n"
        "    xorl %edx, %edx\n"
        "    xorl %r8d, %r8d\n"
        "    xorl %r9d, %r9d\n"
        "    xorl %eax, %eax\n"
        "    jmp *%rsi\n"
        ".size iisu_enter_guest,.-iisu_enter_guest\n");

extern void iisu_exit_trampoline(void);
extern void iisu_enter_guest(uint64_t rsp, uint64_t entry);

static void usage(FILE *out) {
    fprintf(out,
            "Usage: iisu-win32 <command> [arguments]\n"
            "\n"
            "  run <file.exe>   load a PE32+ image and run its entry point\n"
            "  info <file.exe>  print the parsed headers and exit\n"
            "  help             this text\n"
            "\n"
            "Milestone M0: no imports, no TLS, no SEH, 64-bit images only.\n"
            "See win32/docs/M0-DESIGN.md.\n");
}

static void print_info(const PeImage *img) {
    printf("machine            0x%04x (%s)\n", img->machine,
           img->machine == IISU_MACHINE_AMD64 ? "x86-64" : "other");
    printf("optional magic     0x%04x (PE32+)\n", img->optional_magic);
    printf("entry point RVA    0x%x\n", img->entry_point);
    printf("image base         0x%llx\n", (unsigned long long)img->image_base);
    printf("section alignment  0x%x\n", img->section_alignment);
    printf("size of image      0x%x\n", img->size_of_image);
    printf("size of headers    0x%x\n", img->size_of_headers);
    printf("subsystem          %u\n", img->subsystem);
    printf("dll characteristics 0x%04x\n", img->dll_characteristics);
    printf("relocation dir     rva 0x%x size 0x%x\n", img->dir_reloc_rva,
           img->dir_reloc_size);
    printf("imports            rva 0x%x size 0x%x\n", img->dir_import_rva,
           img->dir_import_size);
    printf("sections           %u\n", img->section_count);
    for (unsigned i = 0; i < img->section_count; i++) {
        const PeSection *s = &img->sections[i];
        printf("  %-8s rva 0x%06x  vsize 0x%06x  raw 0x%06x  chars 0x%08x\n", s->name,
               s->virtual_address, s->virtual_size, s->size_of_raw_data,
               s->characteristics);
    }
    if (img->blocked) {
        printf("\nnot runnable yet: %s\n", img->block_reason);
    }
}

int main(int argc, char **argv) {
    char err[512];

    if (argc < 2) {
        usage(stderr);
        return IISU_EX_USAGE;
    }

    if (strcmp(argv[1], "help") == 0 || strcmp(argv[1], "--help") == 0 ||
        strcmp(argv[1], "-h") == 0) {
        usage(stdout);
        return IISU_EX_OK;
    }

    if (argc != 3) {
        usage(stderr);
        return IISU_EX_USAGE;
    }

    const char *command = argv[1];
    const char *path = argv[2];

    size_t size = 0;
    uint8_t *data = pe_read_file(path, &size, err, sizeof(err));
    if (data == NULL) {
        fprintf(stderr, "iisu-win32: %s\n", err);
        return IISU_EX_NOFILE;
    }

    int want_info = (strcmp(command, "info") == 0);
    if (!want_info && strcmp(command, "run") != 0) {
        fprintf(stderr, "iisu-win32: unknown command '%s'\n", command);
        usage(stderr);
        free(data);
        return IISU_EX_USAGE;
    }

    PeImage img;
    /* Inspecting a header does not require the image to be runnable, so info
     * parses leniently and reports why an image is blocked instead. */
    int rc = pe_parse(data, size, &img, err, sizeof(err), !want_info);
    if (rc != IISU_EX_OK) {
        fprintf(stderr, "iisu-win32: %s: %s\n", path, err);
        free(data);
        return rc;
    }

    if (want_info) {
        print_info(&img);
        free(data);
        return IISU_EX_OK;
    }

    rc = loader_run(&img, err, sizeof(err));
    if (rc != IISU_EX_OK) {
        fprintf(stderr, "iisu-win32: %s: %s\n", path, err);
    }
    free(data);
    return rc;
}
