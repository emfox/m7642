/*
 * vsync-flip.c -- commit one GOP frame per hardware frame.
 *
 * 0x1F262148 bit 9 toggles once per frame (measured: 13 transitions in 2,000,000
 * back-to-back reads, i.e. about 60 Hz).  The vendor flips from a vsync interrupt;
 * this is the same thing from userspace: wait for the bit to change, then pulse
 * BAK_SEL bit 9 (FWR), which starts a new frame on a frame boundary instead of in
 * the middle of one -- the difference between a clean picture and the tearing we
 * saw when pulsing blindly.
 *
 * usage: vsync-flip <frames> [fwr-reg]
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>

#define RIU_PA 0x1F200000UL
#define VS_REG 0x62148		/* 0x1F262148 - 0x1F200000 */
#define VS_BIT 9
#define FWR_REG 0x411FC			/* 0x1F2411FC (gop2 BAK_SEL) */
#define FWR_BIT 9

int main(int argc, char **argv)
{
	unsigned long frames, fwr = FWR_REG;
	int fd;
	volatile uint8_t *riu;
	unsigned long n = 0;
	int last;

	if (argc < 2) { fprintf(stderr, "usage: %s <frames> [fwr-reg-offset]\n", argv[0]); return 2; }
	frames = strtoul(argv[1], NULL, 0);
	if (argc > 2) fwr = strtoul(argv[2], NULL, 0);

	fd = open("/dev/mem", O_RDWR);
	if (fd < 0) { perror("open"); return 1; }
	riu = mmap(NULL, 0x100000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, RIU_PA);
	if (riu == MAP_FAILED) { perror("mmap"); return 1; }

	last = (*(volatile uint16_t *)(riu + VS_REG) >> VS_BIT) & 1;
	while (n < frames) {
		int now = (*(volatile uint16_t *)(riu + VS_REG) >> VS_BIT) & 1;
		if (now != last) {
			uint16_t sel;

			last = now;
			sel = *(volatile uint16_t *)(riu + fwr);
			*(volatile uint16_t *)(riu + fwr) = sel | (1 << FWR_BIT);
			*(volatile uint16_t *)(riu + fwr) = sel & ~(1 << FWR_BIT);
			n++;
		}
	}
	printf("committed %lu frames on vsync\n", n);
	return 0;
}
