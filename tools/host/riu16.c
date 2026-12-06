/*
 * riu16 -- 16-bit register read/write inside the RIU window, for bring-up.
 *
 * The registers on this SoC are 16-bit values sitting in 32-bit slots, and the
 * existing gop-show --poke only reaches 0x1F240000-0x1F24FFFF (its own mapping).
 * Several display blocks live outside that range (SC_REG 0x1F205E00, SC_BWP
 * 0x1F661E00, AFBC 0x1F241C00), so this tool exists to reach them with the
 * correct access width.
 *
 *   riu16 <addr>              read
 *   riu16 <addr> <val>        write, printing "old -> new"
 *   riu16 <addr> <val> --orb  set the bits of <val> (read-modify-write)
 *   riu16 <addr> <val> --andb clear the bits of <val>
 *
 * Refuses any address outside 0x1F000000-0x1F800000 so a typo cannot scribble on
 * DRAM or on the MIU/TZPC blocks by accident.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <stdint.h>

#define WINDOW_LO 0x1f000000UL
#define WINDOW_HI 0x1f800000UL
#define PAGE 0x1000UL

int main(int argc, char **argv)
{
	unsigned long addr, page, off;
	unsigned int val = 0;
	int do_write = 0, orb = 0, andb = 0, fd;
	volatile uint16_t *p;
	void *map;
	uint16_t old;

	if (argc < 2) {
		fprintf(stderr, "usage: %s <addr> [val] [--orb|--andb]\n", argv[0]);
		return 2;
	}
	addr = strtoul(argv[1], NULL, 0);
	if (argc >= 3) {
		val = (unsigned int)strtoul(argv[2], NULL, 0);
		do_write = 1;
	}
	for (int i = 3; i < argc; i++) {
		if (!strcmp(argv[i], "--orb")) orb = 1;
		else if (!strcmp(argv[i], "--andb")) andb = 1;
		else { fprintf(stderr, "bad arg %s\n", argv[i]); return 2; }
	}
	if (addr < WINDOW_LO || addr >= WINDOW_HI) {
		fprintf(stderr, "refusing 0x%lx: outside the RIU window 0x%lx-0x%lx\n",
			addr, WINDOW_LO, WINDOW_HI);
		return 2;
	}
	if (addr & 1) {
		fprintf(stderr, "refusing odd address 0x%lx\n", addr);
		return 2;
	}

	page = addr & ~(PAGE - 1);
	off = addr - page;

	fd = open("/dev/mem", do_write ? (O_RDWR | O_SYNC) : (O_RDONLY | O_SYNC));
	if (fd < 0) { perror("/dev/mem"); return 1; }
	map = mmap(NULL, PAGE, do_write ? (PROT_READ | PROT_WRITE) : PROT_READ,
		   MAP_SHARED, fd, page);
	if (map == MAP_FAILED) { perror("mmap"); close(fd); return 1; }

	p = (volatile uint16_t *)((char *)map + off);
	old = *p;

	if (!do_write) {
		printf("0x%08lx = 0x%04x\n", addr, old);
	} else {
		uint16_t nv = (uint16_t)val;
		if (orb) nv = old | (uint16_t)val;
		else if (andb) nv = old & (uint16_t)~val;
		*p = nv;
		usleep(2000);
		printf("0x%08lx: 0x%04x -> 0x%04x%s\n", addr, old, *p,
		       (orb || andb) ? " (rmw)" : "");
	}

	munmap(map, PAGE);
	close(fd);
	return 0;
}
