// SPDX-License-Identifier: GPL-2.0
/*
 * mem-fill -- fill one known-reserved buffer with a byte, through /dev/mem.
 *
 * This is the display line's bistable test: with the panel lit (which only
 * happens when mboot's bootcmd road boots us), painting a whole candidate
 * buffer white either shows up on the TV or does not, and that answers "is
 * this the buffer the display engine scans" without interpreting any colour.
 *
 * It deliberately refuses everything except the two buffers mboot's own
 * environment names and our device tree reserves:
 *
 *   0x2d100000  MI_AN_RECOVERY_BUF_ADR / MI_GOP_GWIN_RB_ADR   (32 MB window,
 *               we only ever touch the first 8 MB the fb uses)
 *   0x24e00000  MI_BOOTLOGO_BUF_ADR                            (16 MB)
 *
 * Writing anything else -- especially MMIO -- is the thing that kills this
 * board, so the guard is not a convenience, it is the contract.
 *
 * usage: mem-fill <base> <length> <byte> [--dry]
 */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define PAGE 4096
#define FB_BASE 0x2d100000UL
#define FB_LEN  0x007e9000UL		/* 1920 * 1080 * 4 */
#define LOGO_BASE 0x24e00000UL
#define LOGO_LEN  0x01000000UL

int main(int argc, char **argv)
{
	unsigned long base, len, span, page_base, off;
	int byte, dry = 0, fd, i;
	unsigned char *map;

	if (argc < 4) {
		fprintf(stderr, "usage: %s <base> <length> <byte> [--dry]\n", argv[0]);
		return 2;
	}
	base = strtoul(argv[1], NULL, 0);
	len = strtoul(argv[2], NULL, 0);
	byte = (int)strtoul(argv[3], NULL, 0) & 0xff;
	for (i = 4; i < argc; i++)
		if (!strcmp(argv[i], "--dry"))
			dry = 1;

	if (!((base == FB_BASE && len <= FB_LEN) ||
	      (base == LOGO_BASE && len <= LOGO_LEN))) {
		fprintf(stderr, "refusing %#lx+%#lx: not one of the two reserved buffers\n",
			base, len);
		return 3;
	}

	if (dry) {
		printf("would fill %#lx..%#lx with %#x (dry run, nothing written)\n",
		       base, base + len, byte);
		return 0;
	}

	fd = open("/dev/mem", O_RDWR | O_SYNC);
	if (fd < 0) {
		perror("/dev/mem");
		return 1;
	}
	page_base = base & ~(unsigned long)(PAGE - 1);
	off = base - page_base;
	span = len + off;
	map = mmap(NULL, span, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)page_base);
	if (map == MAP_FAILED) {
		perror("mmap");
		return 1;
	}
	memset(map + off, byte, len);
	msync(map, span, MS_SYNC);
	munmap(map, span);
	printf("filled %#lx..%#lx with %#x\n", base, base + len, byte);
	close(fd);
	return 0;
}
