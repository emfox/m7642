/*
 * riu-read-one.c -- read exactly one RIU register from Android, safely.
 *
 * The 0x1F200000 bank has addresses that hang the bus when read (flow 53.2),
 * so: map only the page that holds the target, print a marker before and after
 * the read with line buffering, and let the caller decide the address.
 *
 *   riu-read-one <addr-hex> [width:16|32]
 *
 * If "before" appears and "after" does not, that single address is the one that
 * hangs -- which is itself the answer.
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>
#include <sys/mman.h>

int main(int argc, char **argv)
{
	unsigned long pa, page;
	int width = 32, fd;
	volatile void *p;

	setvbuf(stdout, NULL, _IOLBF, 0);
	if (argc < 2) { fprintf(stderr, "usage: %s <addr> [16|32]\n", argv[0]); return 2; }
	pa = strtoul(argv[1], NULL, 16);
	if (argc > 2) width = atoi(argv[2]);
	page = pa & ~0xfffUL;

	printf("target 0x%08lx width %d page 0x%08lx\n", pa, width, page);
	fflush(stdout);

	fd = open("/dev/miomap", O_RDWR);
	if (fd < 0) { fprintf(stderr, "open: %s\n", strerror(errno)); return 1; }
	p = mmap((void *)page, 0x1000, PROT_READ | PROT_WRITE,
		 MAP_SHARED | MAP_FIXED, fd, 0);
	if (p == MAP_FAILED) {
		fprintf(stderr, "mmap 0x%lx: %s\n", page, strerror(errno));
		return 1;
	}
	printf("mapped, reading now\n");
	fflush(stdout);

	if (width == 16)
		printf("value 0x%04x\n", *(volatile uint16_t *)((char *)p + (pa - page)));
	else if (width == 8)
		printf("value 0x%02x\n", *(volatile uint8_t *)((char *)p + (pa - page)));
	else
		printf("value 0x%08x\n", *(volatile uint32_t *)((char *)p + (pa - page)));
	printf("after\n");
	return 0;
}
