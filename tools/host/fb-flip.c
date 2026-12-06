/*
 * fb-flip.c -- keep the GOP fetching, the way the vendor does it.
 *
 * Measured 2026-12-07: writing the window *address* makes the engine re-fetch,
 * writing only the content does not, and even address writes are not always
 * honoured.  The vendor solves this by flipping every frame from a vsync IRQ.
 * This is the same loop from userspace: nudge the address by one pixel and
 * raise gop2's commit bit (BAK_SEL bit 14) sixty times a second.
 *
 * usage: fb-flip <phys-addr-high-word> <seconds> [fps]
 *   e.g. fb-flip 0x2D10 10          (address 0x2D100000, ten seconds)
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>

#define RIU_PA   0x1F200000UL
#define REG_WIN_LO  0x41204              /* 0x1F241204 (gop2) */
#define REG_BAK_SEL 0x411FC              /* 0x1F2411FC (gop2) */
#define ACK_GOP2    0x4000

int main(int argc, char **argv)
{
	unsigned long hi, hi2 = 0, lo2 = 0;
	unsigned long reg_lo = REG_WIN_LO, reg_bak = REG_BAK_SEL, reg_hi = 0x41208;
	unsigned ack = ACK_GOP2;
	double secs;
	int fps = 60, fd;
	volatile uint8_t *riu;
	long frames, i;

	if (argc < 3) { fprintf(stderr, "usage: %s <addr-hi-word e.g. 0x2D10> <seconds> [fps]\n", argv[0]); return 2; }
	hi = strtoul(argv[1], NULL, 0);
	secs = atof(argv[2]);
	if (argc > 4) { hi2 = strtoul(argv[4], NULL, 0); lo2 = strtoul(argv[5], NULL, 0); }
	/* optional: lo_reg bak_reg ack  (decimal/hex offsets within the RIU window) */
	if (argc > 8) {
		reg_lo = strtoul(argv[6], NULL, 0);
		reg_bak = strtoul(argv[7], NULL, 0);
		ack = (uint16_t)strtoul(argv[8], NULL, 0);
	}
	if (argc > 9) reg_hi = strtoul(argv[9], NULL, 0);
	if (argc > 3) fps = atoi(argv[3]);

	fd = open("/dev/mem", O_RDWR);
	if (fd < 0) { perror("open"); return 1; }
	riu = mmap(NULL, 0x80000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, RIU_PA);
	if (riu == MAP_FAILED) { perror("mmap"); return 1; }

	/* address high word, then flip the low word by one pixel every frame */
	*(volatile uint16_t *)(riu + reg_hi) = (uint16_t)hi;
	frames = (long)(secs * fps);
	for (i = 0; i < frames; i++) {
		if (hi2) {			/* two-buffer flip */
			unsigned long h = (i & 1) ? hi2 : hi;
			unsigned long l = (i & 1) ? lo2 : 0;
			*(volatile uint16_t *)(riu + reg_hi) = (uint16_t)h;
			*(volatile uint16_t *)(riu + reg_lo) = (uint16_t)l;
		} else {
			*(volatile uint16_t *)(riu + reg_lo) = (uint16_t)((i & 1) ? 2 : 0);
		}
		*(volatile uint16_t *)(riu + reg_bak) = (uint16_t)ack;
		usleep(1000000 / fps);
	}
	printf("flipped %ld frames at %d fps, addr hi 0x%lx\n", frames, fps, hi);
	return 0;
}
