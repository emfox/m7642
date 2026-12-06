/*
 * fb-corners.c -- draw four corner markers and a centre cross, to calibrate the
 * display engine's source geometry (offset, mirroring, row stride, scaling).
 *
 * usage: fb-corners <pa> <width> <height> <bytes-per-px>
 *   top-left red, top-right green, bottom-left blue, bottom-right white,
 *   centre cross yellow.
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>

#define SZ 120		/* marker size in pixels */

static void box(volatile uint8_t *p, unsigned stride, unsigned bpp,
		unsigned x0, unsigned y0, uint32_t colour)
{
	unsigned y, x;

	for (y = y0; y < y0 + SZ; y++) {
		volatile uint8_t *row = p + (size_t)y * stride;
		for (x = x0; x < x0 + SZ; x++) {
			if (bpp == 4)
				*(volatile uint32_t *)(row + (size_t)x * 4) = colour;
			else
				*(volatile uint16_t *)(row + (size_t)x * 2) = (uint16_t)colour;
		}
	}
}

int main(int argc, char **argv)
{
	unsigned long pa, w, h, bpp, stride;
	int fd;
	volatile uint8_t *p, *base;

	if (argc < 5) { fprintf(stderr, "usage: %s <pa> <w> <h> <bpp>\n", argv[0]); return 2; }
	pa = strtoul(argv[1], NULL, 0); w = strtoul(argv[2], NULL, 0);
	h = strtoul(argv[3], NULL, 0);  bpp = strtoul(argv[4], NULL, 0);
	stride = w * bpp;

	fd = open("/dev/mem", O_RDWR);
	if (fd < 0) { perror("open"); return 1; }
	base = mmap(NULL, stride * h + 0x2000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, pa & ~0xfffUL);
	if (base == MAP_FAILED) { perror("mmap"); return 1; }
	p = base + (pa & 0xfffUL);

	/* clear to black first, so anything else on screen is not ours */
	{
		unsigned y;
		for (y = 0; y < h; y++) {
			volatile uint8_t *row = p + (size_t)y * stride;
			unsigned x;
			for (x = 0; x < w; x++) {
				if (bpp == 4)
					*(volatile uint32_t *)(row + (size_t)x * 4) = 0xFF000000;
				else
					*(volatile uint16_t *)(row + (size_t)x * 2) = 0x0000;
			}
		}
	}

	box(p, stride, bpp, 0, 0, bpp == 4 ? 0xFFFF0000 : 0xF800);			/* TL red */
	box(p, stride, bpp, w - SZ, 0, bpp == 4 ? 0xFF00FF00 : 0x07E0);		/* TR green */
	box(p, stride, bpp, 0, h - SZ, bpp == 4 ? 0xFF0000FF : 0x001F);		/* BL blue */
	box(p, stride, bpp, w - SZ, h - SZ, bpp == 4 ? 0xFFFFFFFF : 0xFFFF);	/* BR white */
	box(p, stride, bpp, w / 2 - SZ / 2, h / 2 - SZ / 2,
	    bpp == 4 ? 0xFFFFFF00 : 0xFFE0);					/* centre yellow */

	printf("corners drawn at 0x%lx (%lux%lu, %lubpp)\n", pa, w, h, bpp);
	return 0;
}
