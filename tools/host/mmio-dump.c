// SPDX-License-Identifier: GPL-2.0
/*
 * mmio-dump -- read physical addresses from userspace through /dev/mem.
 *
 * Written for the display work: the vendor kernel has no symbolic register
 * accessors we can call from mainline, but CONFIG_STRICT_DEVMEM is off in
 * base003, so /dev/mem is enough to answer "is the display chain still
 * programmed the way the bootloader left it, and what is in that buffer".
 *
 * Two access paths, and the choice is not cosmetic (both measured 2026-12-05):
 *
 *   pread()  -- read_mem() -> xlate_dev_mem_ptr() -> copy_from_kernel_nofault().
 *               Works for pages that are in the linear map, i.e. System RAM.
 *               Fails with EFAULT for MMIO and for reserved "no-map" regions.
 *               Fast: the kernel copies through a bounce page.
 *   mmap()   -- remap_pfn_range(), so it works for MMIO and no-map too, but the
 *               mapping is uncached/WC: reading e.g. 8 MB of DRAM through it
 *               wedged this box hard enough that sshd stopped answering
 *               (measured twice).  So mmap is only used as a fallback, and the
 *               caller should keep windows small.
 *
 * Strictly read-only: O_RDONLY / PROT_READ, no write path exists.
 *
 * The output format is the one probeRW produced, so a dump can be diffed
 * against artifacts/gop-1f240000.txt with plain diff:
 *
 *   000000001f240000: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
 *
 * usage: mmio-dump <phys-addr> <length> [outfile] [--mmap|--pread] [--raw]
 *        mmio-dump --scan <start> <end> <step> [sample-bytes]
 *
 * --scan walks a range in <step> strides, reads one sample per stride and
 * prints "<addr> <distinct-u32> <top-value>" so that a big region can be
 * searched for image-like content without shovelling gigabytes over ssh.
 *
 * --raw writes the bytes themselves instead of a hexdump, which is what the
 * framebuffer dumps want: 1920x1080x32 of a candidate buffer is a 8 MB PNG
 * waiting to happen, and pulling hex text over ssh for that is silly.
 */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define PAGE 4096
#define CHUNK (1024 * 1024)

static int use_mmap = -1;	/* -1 = decide automatically */

static int read_pread(int fd, unsigned long addr, unsigned long len,
		      unsigned char *buf, FILE *out)
{
	unsigned long done = 0;

	while (done < len) {
		size_t want = len - done > CHUNK ? CHUNK : len - done;
		ssize_t n = pread(fd, buf + done, want, (off_t)(addr + done));

		if (n <= 0)
			return -1;
		done += (unsigned long)n;
	}
	return 0;
}

static int dump(unsigned char *buf, unsigned long addr, unsigned long len, FILE *out)
{
	unsigned long done;

	for (done = 0; done < len; done += 16) {
		char line[16 * 3 + 1];
		unsigned long j, k = 0, m = len - done > 16 ? 16 : len - done;

		for (j = 0; j < m; j++)
			k += snprintf(line + k, sizeof(line) - k, " %02x", buf[done + j]);
		fprintf(out, "%016lx:%s\n", addr + done, line);
	}
	return 0;
}

static int scan(unsigned long start, unsigned long end, unsigned long step,
		unsigned long splen, FILE *out)
{
	unsigned char buf[65536];
	int fd = open("/dev/mem", O_RDONLY | O_SYNC);
	unsigned long a;

	if (fd < 0) { perror("/dev/mem"); return 1; }
	if (splen > sizeof(buf)) splen = sizeof(buf);

	for (a = start; a + splen <= end; a += step) {
		ssize_t n = pread(fd, buf, splen, (off_t)a);
		unsigned long i, j, ndistinct = 0, total;
		unsigned int top = 0, topn = 0;
		int ok = 0;

		if (n != (ssize_t)splen) {
			unsigned long pg = a & ~(unsigned long)(PAGE - 1);
			unsigned long off = a - pg, span = splen + off;
			unsigned char *map = mmap(NULL, span, PROT_READ, MAP_SHARED, fd, (off_t)pg);

			if (map == MAP_FAILED) {
				fprintf(out, "%016lx - -" "\n", a);
				continue;
			}
			memcpy(buf, map + off, splen);
			munmap(map, span);
		}
		/* distinctness over at most the first 256 words, plus the mode */
		total = splen / 4;
		for (i = 0; i < splen; i += 4) {
			unsigned int v = (unsigned int)buf[i] | (buf[i+1] << 8) |
					 (buf[i+2] << 16) | ((unsigned int)buf[i+3] << 24);
			unsigned long count = 0;
			for (j = 0; j < splen; j += 4) {
				unsigned int w = (unsigned int)buf[j] | (buf[j+1] << 8) |
						 (buf[j+2] << 16) | ((unsigned int)buf[j+3] << 24);
				if (w == v) count++;
			}
			if (count > topn) { topn = (unsigned int)count; top = v; }
			if (count == 1) ndistinct++;
		}
		if (total && ndistinct) ok = 1;
		fprintf(out, "%016lx %lu %#010x%s\n", a, ndistinct, top, ok ? "" : " (uniform)");
	}
	close(fd);
	return 0;
}

int main(int argc, char **argv)
{
	unsigned long addr, len, i;
	unsigned char *buf;
	FILE *out = stdout;
	int fd, rc;

	if (argc >= 6 && !strcmp(argv[1], "--scan"))
		return scan(strtoul(argv[2], NULL, 0), strtoul(argv[3], NULL, 0),
			    strtoul(argv[4], NULL, 0),
			    argc > 5 && argv[5][0] != '-' ? strtoul(argv[5], NULL, 0) : 1024,
			    stdout);

	if (argc < 3) {
		fprintf(stderr, "usage: %s <phys-addr> <length> [outfile] [--mmap|--pread|--raw]\n"
			"       %s --scan <start> <end> <step> [sample-bytes]\n",
			argv[0], argv[0]);
		return 2;
	}
	addr = strtoul(argv[1], NULL, 0);
	len = strtoul(argv[2], NULL, 0);
	for (i = 3; i < (unsigned long)argc; i++) {
		if (!strcmp(argv[i], "--mmap"))
			use_mmap = 1;
		else if (!strcmp(argv[i], "--pread"))
			use_mmap = 0;
		else if (strcmp(argv[i], "-") != 0) {
			out = fopen(argv[i], "w");
			if (!out) {
				perror(argv[i]);
				return 1;
			}
		}
	}

	int raw = 0;

	for (i = 3; i < (unsigned long)argc; i++)
		if (!strcmp(argv[i], "--raw"))
			raw = 1;

	fd = open("/dev/mem", O_RDONLY | O_SYNC);
	if (fd < 0) {
		perror("/dev/mem");
		return 1;
	}
	buf = malloc(len);
	if (!buf) {
		fprintf(stderr, "out of memory for %lu bytes\n", len);
		return 1;
	}

	fprintf(out, "mmio-dump addr=0x%lx len=%lu\n", addr, len);

	if (raw && use_mmap != 1) {
		unsigned long done = 0;
		int ok = 1;

		while (done < len) {
			size_t want = len - done > CHUNK ? CHUNK : len - done;
			ssize_t n = pread(fd, buf + done, want, (off_t)(addr + done));

			if (n <= 0) { ok = 0; break; }
			done += (unsigned long)n;
		}
		if (ok) {
			fwrite(buf, 1, len, out);
			goto done;
		}
	}

	if (use_mmap != 1) {
		rc = read_pread(fd, addr, len, buf, out);
		if (rc == 0) {
			dump(buf, addr, len, out);
			goto done;
		}
		if (use_mmap == 0) {
			fprintf(out, "%016lx: <pread failed: %s>\n", addr, strerror(errno));
			goto done;
		}
		/* EFAULT here means "not in the linear map"; fall through to mmap. */
	}

	{
		unsigned long page_addr = addr & ~(unsigned long)(PAGE - 1);
		unsigned long off = addr - page_addr, span = len + off;
		unsigned char *map;

		map = mmap(NULL, span, PROT_READ, MAP_SHARED, fd, (off_t)page_addr);
		if (map == MAP_FAILED) {
			fprintf(out, "%016lx: <mmap failed: %s>\n", addr, strerror(errno));
			goto done;
		}
		memcpy(buf, map + off, len);
		munmap(map, span);
		if (raw)
			fwrite(buf, 1, len, out);
		else
			dump(buf, addr, len, out);
	}

done:
	free(buf);
	close(fd);
	if (out != stdout)
		fclose(out);
	return 0;
}
