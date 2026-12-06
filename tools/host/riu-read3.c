/*
 * riu-read3.c -- read RIU registers on Android through /dev/miomap, correctly.
 *
 * The first attempt (riu-read-and.c) used MAP_FIXED at 0x1F200000 with offset 0
 * and rebooted the box twice.  HAL_MMIO_GetBase() in libutopia carries a table
 * of (physical base, size) windows -- 0x1F000000 len 4M among them -- which is
 * what the vendor maps: one window, offset = the physical base, and reads done
 * at (pa - base) inside it.  Do exactly that: mmap(NULL, len, ..., offset=pa_base)
 * and no MAP_FIXED.
 *
 * Usage: riu-read3 [pa ...]      (default: the documented-safe trio)
 * Prints one line per read, flushed, so a hang leaves the earlier lines behind.
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>
#include <sys/mman.h>

#define WIN_PA   0x1F000000UL
#define WIN_LEN  0x00400000UL          /* the PM bank, per HAL_MMIO_GetBase */

int main(int argc, char **argv)
{
	unsigned long pa[16];
	int n = 0, i, fd;
	volatile uint8_t *win;

	setvbuf(stdout, NULL, _IOLBF, 0);

	pa[n++] = 0x1F260018;              /* OSD enable   (safe, known) */
	pa[n++] = 0x1F2405F8;              /* GOP_MUX      (safe, expect 0x42) */
	pa[n++] = 0x1F264040;              /* SC win enable(safe) */
	for (i = 1; i < argc && n < 16; i++)
		pa[n++] = strtoul(argv[i], NULL, 16);

	fd = open("/dev/miomap", O_RDWR);
	if (fd < 0) { printf("open /dev/miomap: %s\n", strerror(errno)); return 1; }

	win = mmap(NULL, WIN_LEN, PROT_READ | PROT_WRITE, MAP_SHARED, fd, WIN_PA);
	if (win == MAP_FAILED) {
		printf("mmap(window 0x%lx, %lu) failed: %s\n", WIN_PA, WIN_LEN,
		       strerror(errno));
		return 1;
	}
	printf("window 0x%lx..0x%lx mapped at %p, delta 0x%lx\n", WIN_PA,
	       WIN_PA + WIN_LEN, (void *)win, (unsigned long)win - WIN_PA);

	for (i = 0; i < n; i++) {
		unsigned long off = pa[i] - WIN_PA;

		if (pa[i] < WIN_PA || pa[i] >= WIN_PA + WIN_LEN) {
			printf("0x%08lx: outside window, skipped\n", pa[i]);
			continue;
		}
		printf("0x%08lx = 0x%08x\n", pa[i],
		       *(volatile uint32_t *)(win + off));
	}
	printf("done\n");
	return 0;
}
