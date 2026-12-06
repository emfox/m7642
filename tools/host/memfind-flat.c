/*
 * memfind-flat.c -- find pages of physical memory that are almost entirely one
 * value.  A framebuffer that is being scanned while its content is a solid
 * colour shows up as thousands of such pages, and the address of that run is
 * the address the display engine actually reads -- which is the thing that has
 * been missing all along.
 *
 * usage: memfind-flat <start> <end> [min-fraction]
 * prints: addr, the dominant 32-bit word, and how much of the page it covers.
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>

#define PAGE 4096

int main(int argc, char **argv)
{
	unsigned long start, end, a;
	double frac = 0.80;
	int fd;
	uint32_t buf[PAGE / 4];

	if (argc < 3) { fprintf(stderr, "usage: %s <start> <end> [frac]\n", argv[0]); return 2; }
	start = strtoul(argv[1], NULL, 0) & ~(PAGE - 1UL);
	end   = strtoul(argv[2], NULL, 0);
	if (argc > 3) frac = atof(argv[3]);

	fd = open("/dev/mem", O_RDONLY);
	if (fd < 0) { perror("open /dev/mem"); return 1; }

	for (a = start; a + PAGE <= end; a += PAGE) {
		ssize_t n = pread(fd, buf, PAGE, (off_t)a);
		uint32_t best = 0; int bestc = 0; int i, j;
		if (n != PAGE) continue;
		/* sample: count the first word and compare */
		for (i = 0; i < PAGE / 4; i += 8) {
			int c = 0;
			for (j = 0; j < PAGE / 4; j += 8) if (buf[j] == buf[i]) c++;
			if (c > bestc) { bestc = c; best = buf[i]; }
		}
		if (bestc * 8 >= frac * (PAGE / 4))
			printf("0x%08lx  word 0x%08x  ~%d%%\n", a, best,
			       (bestc * 8 * 100) / (PAGE / 4));
	}
	close(fd);
	return 0;
}
