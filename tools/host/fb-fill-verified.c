/*
 * fb-fill-verified.c -- fill physical memory with a pattern and prove it landed.
 *
 * Why: 0x24e00000 is not uniformly memory.  1 MB-granularity probes pass on both
 * candidate framebuffers, yet a page at 0x24e0232800 always reads 0xdeadbeef and
 * ignores writes, and reading 0x24e00400000 kills the reader.  So "I filled the
 * frame" is not evidence; a fill has to be verified page by page before anything
 * on screen can be attributed to its content.
 *
 * usage: fb-fill-verified <phys> <len> <u32-pattern>
 * prints: pages good/bad, the largest contiguous good run, and the first few bad pages.
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>

#define PAGE 4096UL

int main(int argc, char **argv)
{
	unsigned long phys, len, base, total, off;
	uint32_t pat, i;
	int fd;
	volatile uint32_t *p;
	unsigned long pages, good = 0, run = 0, best_run = 0, best_start = 0, bad[8], nbad = 0;

	if (argc < 4) { fprintf(stderr, "usage: %s <phys> <len> <u32-pattern>\n", argv[0]); return 2; }
	phys = strtoul(argv[1], NULL, 0);
	len  = strtoul(argv[2], NULL, 0);
	pat  = (uint32_t)strtoul(argv[3], NULL, 0);
	base = phys & ~(PAGE - 1);
	total = ((phys - base) + len + PAGE - 1) & ~(PAGE - 1);

	fd = open("/dev/mem", O_RDWR | O_SYNC);
	if (fd < 0) { perror("open /dev/mem"); return 1; }
	p = mmap(NULL, total, PROT_READ | PROT_WRITE, MAP_SHARED, fd, base);
	if (p == MAP_FAILED) { perror("mmap"); return 1; }

	pages = len / PAGE;
	printf("fill 0x%lx..0x%lx with 0x%08x, %lu pages\n", phys, phys + len, pat, pages);

	for (off = 0; off + PAGE <= len; off += PAGE) {
		uint32_t *q = (uint32_t *)((char *)p + (phys - base) + off);
		unsigned long words = PAGE / 4, w;
		for (w = 0; w < words; w++) q[w] = pat;
		for (w = 0; w < words; w++) if (q[w] != pat) break;
		if (w == words) {
			good++;
			run++;
			if (run > best_run) { best_run = run; best_start = phys + off - (run - 1) * PAGE; }
		} else {
			if (nbad < 8) bad[nbad++] = phys + off;
			run = 0;
		}
	}
	printf("pages good: %lu / %lu\n", good, pages);
	printf("largest contiguous good run: %lu pages from 0x%lx\n", best_run, best_start);
	for (i = 0; i < nbad; i++) printf("  bad page: 0x%lx\n", bad[i]);
	munmap((void *)p, total);
	close(fd);
	return 0;
}
