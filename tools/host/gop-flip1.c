/*
 * gop-flip1.c -- one faithful vendor flip, from MHal_GFLIP_SetFlipToGop.
 *
 * Decoded from the vendor kernel ELF (0xffffff80088f14f8..0x15ac):
 *   BAK_SEL |= 0x200 (FWR), BAK_SEL &= ~0x200      <- pulse first
 *   window +0x00 = addr[15:0]
 *   window +0x02 = addr[31:16]
 *   window +0x03 = ((addr>>32) & 3) << 14, mask 0xC000
 *   Fire(1 << gop)  -> BAK_SEL |= 1<<gop
 * Repeat at `fps` for `secs`.
 *
 * usage: gop-flip1 <gop> <addr-hi32 e.g. 0x2D100000> <secs> [fps]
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
	unsigned gop, fps = 60;
	unsigned long long addr;
	double secs;
	int fd;
	volatile uint8_t *riu;
	unsigned long win, bak, frames, i;

	if (argc < 4) { fprintf(stderr, "usage: %s <gop> <addr> <secs> [fps]\n", argv[0]); return 2; }
	gop = strtoul(argv[1], NULL, 0);
	addr = strtoull(argv[2], NULL, 0);
	secs = atof(argv[3]);
	if (argc > 4) fps = atoi(argv[4]);

	win = 0x40600UL + gop * 0x600;      /* 0x1F240600 + gop*0x600, relative to RIU */
	bak = 0x405FCUL + gop * 0x600;      /* 0x1F2405FC + gop*0x600 */

	fd = open("/dev/mem", O_RDWR);
	if (fd < 0) { perror("open"); return 1; }
	riu = mmap(NULL, 0x80000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, RIU_PA);
	if (riu == MAP_FAILED) { perror("mmap"); return 1; }

	frames = (unsigned long)(secs * fps);
	for (i = 0; i < frames; i++) {
		uint16_t v = *(volatile uint16_t *)(riu + bak);
		*(volatile uint16_t *)(riu + bak) = v | 0x200;
		*(volatile uint16_t *)(riu + bak) = v & ~0x200;
		*(volatile uint16_t *)(riu + win + 0x04) = (uint16_t)(addr & 0xffff);
		*(volatile uint16_t *)(riu + win + 0x08) = (uint16_t)((addr >> 16) & 0xffff);
		*(volatile uint16_t *)(riu + win + 0x0C) =
			(uint16_t)((((addr >> 32) & 3) << 14) & 0xC000);
		*(volatile uint16_t *)(riu + bak) = v | (uint16_t)(1u << gop);
		usleep(1000000 / fps);
	}
	printf("flipped gop%u to 0x%08llx, %lu frames at %d fps\n", gop, addr, frames, fps);
	return 0;
}
