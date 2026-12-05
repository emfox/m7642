// SPDX-License-Identifier: GPL-2.0
/*
 * mem-search -- find byte patterns anywhere in RAM through /dev/mem.
 *
 * The question this answers: the panel keeps showing the bootloader's logo, so
 * the decoded image lives in RAM somewhere; paint the wrong buffer and nothing
 * happens.  Rather than guessing addresses, decode the logo JPEG on the host,
 * take a 64-pixel run that appears exactly once in the image, and look for it
 * in RAM.  Whatever address it turns up at is the buffer the display engine is
 * scanning out of.
 *
 * RAM only, and read only: both are enforced, not assumed.  Below 0x20000000 is
 * MMIO on this SoC and reading an unknown MMIO window was measured to hang the
 * box (notes/09-pitfalls.md #121), so anything under 0x20200000 is refused.
 *
 * usage: mem-search <start> <end> <hex-pattern> [more hex patterns...]
 */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define PAGE 4096
#define CHUNK (4 * 1024 * 1024)
#define MIN_RAM 0x20200000UL

struct pat {
	unsigned char *bytes;
	size_t len;
};

static int hexval(int c)
{
	if (c >= '0' && c <= '9') return c - '0';
	if (c >= 'a' && c <= 'f') return c - 'a' + 10;
	if (c >= 'A' && c <= 'F') return c - 'A' + 10;
	return -1;
}

int main(int argc, char **argv)
{
	unsigned long start, end, addr;
	struct pat pats[8];
	int npat = 0, i, fd;
	unsigned char *buf, *tail = NULL;
	size_t taillen = 0;

	if (argc < 4) {
		fprintf(stderr, "usage: %s <start> <end> <hex-pattern> [more...]\n", argv[0]);
		return 2;
	}
	start = strtoul(argv[1], NULL, 0);
	end = strtoul(argv[2], NULL, 0);
	if (start < MIN_RAM) {
		fprintf(stderr, "refusing: %#lx is below %#lx (MMIO)\n", start, MIN_RAM);
		return 3;
	}

	for (i = 3; i < argc && npat < 8; i++) {
		size_t n = strlen(argv[i]) / 2, k;
		unsigned char *b = malloc(n);

		if (!b || n < 8) { fprintf(stderr, "bad pattern %s\n", argv[i]); return 2; }
		for (k = 0; k < n; k++) {
			int hi = hexval(argv[i][2 * k]), lo = hexval(argv[i][2 * k + 1]);
			if (hi < 0 || lo < 0) { fprintf(stderr, "bad hex\n"); return 2; }
			b[k] = (unsigned char)((hi << 4) | lo);
		}
		pats[npat].bytes = b;
		pats[npat].len = n;
		npat++;
	}

	fd = open("/dev/mem", O_RDONLY | O_SYNC);
	if (fd < 0) { perror("/dev/mem"); return 1; }
	buf = malloc(CHUNK + 4096);
	if (!buf) { fprintf(stderr, "oom\n"); return 1; }

	for (addr = start; addr < end; addr += CHUNK) {
		size_t want = end - addr > CHUNK ? CHUNK : (size_t)(end - addr);
		ssize_t n = pread(fd, buf, want, (off_t)addr);

		if (n <= 0) {
			/* Not in the linear map (reserved no-map): map it instead. */
			unsigned long pg = addr & ~(unsigned long)(PAGE - 1);
			unsigned long off = addr - pg, span = want + off;
			unsigned char *m = mmap(NULL, span, PROT_READ, MAP_SHARED, fd, (off_t)pg);

			if (m == MAP_FAILED) {
				fprintf(stderr, "skip %#lx: %s\n", addr, strerror(errno));
				continue;
			}
			memcpy(buf, m + off, want);
			munmap(m, span);
			n = (ssize_t)want;
		}
		for (i = 0; i < npat; i++) {
			unsigned char *p = buf;
			size_t left = (size_t)n, plen = pats[i].len;

			while (left >= plen) {
				unsigned char *hit = memmem(p, left, pats[i].bytes, plen);

				if (!hit)
					break;
				printf("HIT pat%d @ %#lx\n", i, addr + (unsigned long)(hit - buf));
				p = hit + 1;
				left = (size_t)n - (size_t)(p - buf);
			}
			if (taillen) {
				unsigned char *hit = memmem(tail, taillen + plen - 1,
							    pats[i].bytes, plen);
				if (hit)
					printf("HIT pat%d @ %#lx (spanning)\n", i,
					       addr - (unsigned long)taillen +
					       (unsigned long)(hit - tail));
			}
		}
		/* carry the last (max patlen - 1) bytes so hits across chunks are seen */
		{
			size_t keep = 0;

			for (i = 0; i < npat; i++)
				if (pats[i].len > keep)
					keep = pats[i].len;
			keep -= 1;
			if (!tail) {
				tail = malloc(keep + 8);
				if (!tail) return 1;
			}
			taillen = keep < (size_t)n ? keep : (size_t)n;
			memcpy(tail, buf + n - taillen, taillen);
		}
	}

	printf("done: scanned %#lx..%#lx with %d pattern(s)\n", start, end, npat);
	close(fd);
	return 0;
}
