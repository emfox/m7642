/*
 * gop-toggle.c -- toggle one 16-bit register between two values at a fixed rate.
 *
 * Hypothesis (2026-12-07): the GOP takes a frame when the window's enable bit
 * goes 0 -> 1, not when the address changes.  Toggling CTRL0 bit0 every frame
 * should therefore refresh the panel from whatever the window points at.
 *
 * usage: gop-toggle <reg-offset-in-RIU> <valueA> <valueB> <seconds> [fps]
 *   e.g. gop-toggle 0x41200 0x0090 0x0091 30 60     (gop2 window0 CTRL0)
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>

#define RIU_PA 0x1F200000UL

int main(int argc, char **argv)
{
	unsigned long reg, va, vb;
	double secs;
	int fps = 60, fd;
	volatile uint8_t *riu;
	long frames, i;

	if (argc < 5) { fprintf(stderr, "usage: %s <reg> <A> <B> <secs> [fps]\n", argv[0]); return 2; }
	reg = strtoul(argv[1], NULL, 0);
	va  = strtoul(argv[2], NULL, 0);
	vb  = strtoul(argv[3], NULL, 0);
	secs = atof(argv[4]);
	if (argc > 5) fps = atoi(argv[5]);

	fd = open("/dev/mem", O_RDWR);
	if (fd < 0) { perror("open"); return 1; }
	riu = mmap(NULL, 0x80000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, RIU_PA);
	if (riu == MAP_FAILED) { perror("mmap"); return 1; }

	frames = (long)(secs * fps);
	for (i = 0; i < frames; i++) {
		*(volatile uint16_t *)(riu + reg) = (uint16_t)((i & 1) ? vb : va);
		usleep(1000000 / fps);
	}
	printf("toggled 0x%lx between 0x%lx and 0x%lx, %ld frames\n", reg, va, vb, frames);
	return 0;
}
