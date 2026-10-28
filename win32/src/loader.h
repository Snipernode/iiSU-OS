#ifndef IISU_LOADER_H
#define IISU_LOADER_H

#include <stddef.h>

#include "pefile.h"

/* Maps the image, relocates it, and transfers control to its entry point.
 *
 * Does not return on success: the guest's RET goes to the exit trampoline,
 * which exits the process with the guest's return value. Returns a non-zero
 * IISU_EX_* code if the image cannot be run.
 */
int loader_run(const PeImage *img, char *err, size_t err_size);

#endif /* IISU_LOADER_H */
