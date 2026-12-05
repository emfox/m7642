// SPDX-License-Identifier: GPL-2.0
/*
 * fb-pattern -- write a four-quadrant colour pattern into a framebuffer.
 *
 * The point is to read the scan-out mapping by eye: if the panel is fed with the
 * wrong stride or split into quadrants, the colours land in the wrong places, and
 * which colour ends up where says exactly how the buffer is being walked.
 *
 * usage: fb-pattern <phys> [w] [h] [bpp]     (bpp 32 = ARGB8888, 16 = RGB565)
 */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <unistd.h>

int main(int argc, char **argv)
{
	unsigned long pa;
	unsigned int w = 1920, h = 1080, bpp = 32, x, y;
	unsigned long len;
	void *map;
	int fd, i;

	if (argc < 2) { fprintf(stderr, "usage: %s <phys> [w] [h] [bpp]\n", argv[0]); return 2; }
	pa = strtoul(argv[1], NULL, 0);
	if (argc > 2) w = strtoul(argv[2], NULL, 0);
	if (argc > 3) h = strtoul(argv[3], NULL, 0);
	if (argc > 4) bpp = strtoul(argv[4], NULL, 0);
	len = (unsigned long)w * h * (bpp / 8);

	fd = open("/dev/mem", O_RDWR | O_SYNC);
	if (fd < 0) { perror("/dev/mem"); return 1; }
	map = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, pa);
	if (map == MAP_FAILED) { perror("mmap"); return 1; }

	for (y = 0; y < h; y++) {
		for (x = 0; x < w; x++) {
			/* quadrants: TL red, TR green, BL blue, BR white */
			unsigned int q = (y >= h / 2 ? 2 : 0) + (x >= w / 2 ? 1 : 0);
			unsigned int border = (x < 4 || y < 4 || x >= w - 4 || y >= h - 4);
			uint32_t c;
			if (border)
				c = 0xffffff00;			/* yellow frame */
			else if (q == 0) c = 0xffff0000;	/* red   */
			else if (q == 1) c = 0xff00ff00;	/* green */
			else if (q == 2) c = 0xff0000ff;	/* blue  */
			else c = 0xffffffff;			/* white */
			if (bpp == 32) {
				((uint32_t *)map)[(unsigned long)y * w + x] = c;
			} else {
				uint16_t v = (c & 0xf80000) >> 8 | (c & 0xfc00) >> 5 | (c & 0xf8) >> 3;
				((uint16_t *)map)[(unsigned long)y * w + x] = v;
			}
		}
	}
	for (i = 0; i < 1; i++) { }
	printf("pattern written to %#lx (%ux%u, %u bpp, %lu bytes)\n", pa, w, h, bpp, len);
	return 0;
}
