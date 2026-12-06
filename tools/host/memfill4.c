/*
 * memfill4 -- fill a physical range with a repeating 32-bit pattern, via mmap.
 *
 * pwrite() to /dev/mem returns EFAULT on this kernel (strict devmem), while
 * mmap-based writes work, so this tool exists to put ARGB8888 colours into a
 * GOP buffer without going through the kernel's write path.
 *
 *   memfill4 <phys> <len> <u32-pattern>
 */
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <stdint.h>
#include <string.h>

#define PAGE 0x1000UL

int main(int argc, char **argv)
{
	if (argc < 4) {
		fprintf(stderr, "usage: %s <phys> <len> <u32-pattern>\n", argv[0]);
		return 2;
	}
	unsigned long phys = strtoul(argv[1], NULL, 0);
	size_t len = strtoul(argv[2], NULL, 0);
	uint32_t pat = (uint32_t)strtoul(argv[3], NULL, 0);

	unsigned long base = phys & ~(PAGE - 1);
	size_t off = phys - base;
	size_t total = ((off + len + PAGE - 1) & ~(PAGE - 1));

	int fd = open("/dev/mem", O_RDWR | O_SYNC);
	if (fd < 0) { perror("/dev/mem"); return 1; }
	void *map = mmap(NULL, total, PROT_READ | PROT_WRITE, MAP_SHARED, fd, base);
	if (map == MAP_FAILED) { perror("mmap"); close(fd); return 1; }

	uint32_t *p = (uint32_t *)((char *)map + off);
	size_t words = len / 4;
	for (size_t i = 0; i < words; i++) p[i] = pat;
	/* tail bytes */
	size_t tail = len - words * 4;
	if (tail) memcpy((char *)p + words * 4, &pat, tail);

	msync(map, total, MS_SYNC);
	printf("filled 0x%lx..0x%lx with 0x%08x\n", phys, phys + len, pat);
	munmap(map, total);
	close(fd);
	return 0;
}
