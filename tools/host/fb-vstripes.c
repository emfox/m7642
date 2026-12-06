/*
 * fb-vstripes.c -- fill a framebuffer with N vertical stripes, one 32-bit word
 * pattern each.  Used to identify the pixel encoding in one look instead of one
 * look per candidate.
 *
 * usage: fb-vstripes <phys> <width> <height> <bytes-per-px> <word0> [word1 ...]
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>

int main(int argc, char **argv)
{
	unsigned long pa, w, h, bpp, stride, i, n;
	uint32_t pat[64];
	int fd;
	volatile uint8_t *p;

	if (argc < 6) { fprintf(stderr, "usage: %s <pa> <w> <h> <bpp> <word>...\n", argv[0]); return 2; }
	pa = strtoul(argv[1], NULL, 0); w = strtoul(argv[2], NULL, 0);
	h = strtoul(argv[3], NULL, 0);  bpp = strtoul(argv[4], NULL, 0);
	n = argc - 5; if (n > 64) n = 64;
	for (i = 0; i < n; i++) pat[i] = (uint32_t)strtoul(argv[5 + i], NULL, 0);
	stride = w * bpp;

	fd = open("/dev/mem", O_RDWR);
	if (fd < 0) { perror("open"); return 1; }
	p = mmap(NULL, stride * h + 0x2000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, pa & ~0xfffUL);
	if (p == MAP_FAILED) { perror("mmap"); return 1; }
	p += pa & 0xfffUL;

	for (i = 0; i < h; i++) {
		unsigned long x;
		for (x = 0; x < w; x++) {
			unsigned long s = x * n / w;
			unsigned long off = i * stride + x * bpp;
			/* device mappings reject unaligned 32-bit stores: match the
			 * pixel width, and use the low half for 16 bpp. */
			if (bpp == 2)
				*(volatile uint16_t *)(p + off) = (uint16_t)pat[s];
			else if (bpp == 4)
				*(volatile uint32_t *)(p + off) = pat[s];
			else
				*(volatile uint8_t *)(p + off) = (uint8_t)pat[s];
		}
	}
	printf("stripes: %lu colours over %lux%lu %lubpp at 0x%lx\n", n, w, h, bpp, pa);
	return 0;
}
