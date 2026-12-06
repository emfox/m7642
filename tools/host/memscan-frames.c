/*
 * memscan-frames.c -- find framebuffer-shaped regions in physical memory.
 *
 * A boot logo frame is a large mostly-black buffer with a small picture in the
 * middle: hundreds of all-zero pages, a handful of partial pages, hundreds of
 * all-zero pages again, repeating per frame.  Classify every 4 KB page as
 * Z (all zero) / F (one repeated non-zero word) / P (anything else) and print
 * run-length summaries, so a frame shows up as Z...P...Z.
 *
 * usage: memscan-frames <start> <end>
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>

#define PAGE 4096

static int classify(const uint8_t *b, uint32_t *dominant)
{
	uint32_t first, i;
	int nonzero = 0, partial = 0;

	first = *(const uint32_t *)b;
	for (i = 0; i < PAGE; i += 4) {
		uint32_t w = *(const uint32_t *)(b + i);
		if (w) nonzero++;
		if (w != first) partial = 1;
	}
	*dominant = first;
	if (!nonzero) return 'Z';
	if (!partial) return 'F';
	return 'P';
}

int main(int argc, char **argv)
{
	unsigned long start, end, a, run_start = 0;
	char cur = 0;
	int run = 0, fd, part_in_run = 0;
	uint8_t buf[PAGE];
	uint32_t dom;

	if (argc < 3) { fprintf(stderr, "usage: %s <start> <end>\n", argv[0]); return 2; }
	start = strtoul(argv[1], NULL, 0) & ~(PAGE - 1UL);
	end   = strtoul(argv[2], NULL, 0);
	fd = open("/dev/mem", O_RDONLY);
	if (fd < 0) { perror("open"); return 1; }

	for (a = start; a + PAGE <= end; a += PAGE) {
		char c;
		if (pread(fd, buf, PAGE, (off_t)a) != PAGE) { c = '?'; }
		else c = classify(buf, &dom);

		if (c != cur) {
			if (run && (cur == 'P' || cur == 'F' || run >= 64))
				printf("%c x%u from 0x%08lx to 0x%08lx\n", cur, run,
				       run_start, run_start + (unsigned long)run * PAGE);
			cur = c; run = 1; run_start = a; part_in_run = (c == 'P');
		} else {
			run++;
			if (c == 'P') part_in_run++;
		}
	}
	if (run && (cur == 'P' || cur == 'F' || run >= 64))
		printf("%c x%u from 0x%08lx to 0x%08lx\n", cur, run, run_start,
		       run_start + (unsigned long)run * PAGE);
	close(fd);
	return 0;
}
