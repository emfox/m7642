// SPDX-License-Identifier: GPL-2.0
/*
 * gop-show -- point GOP window 4 at a buffer, latch it, and read the ack back.
 *
 * Everything here comes from the vendor's own register headers
 * (hal/m7322/gflip/mhal_gflip_reg.h and graphic/mhal_graphic_reg.h), not from
 * guesswork:
 *
 *   GOP_REG(off, bank) = RIU_BASE + 2*(2*off + 0x20200 + 256*bank)
 *                      = 0x1f240400 + bank*0x200 + off*4        (RIU at 0x1f200000)
 *
 *   per window (stride 0x20): 0x00 CTRL (bit0 enable, bits1-3 dst plane)
 *                             0x01/0x02 DRAM_RBLK_L/H  (address halves)
 *                             0x04/0x05 HSTR/HEND
 *                             0x06/0x08 VSTR/VEND
 *                             0x09      pitch (pixels)
 *                             0x10/0x11 size L/H (bytes)
 *   bank select 0x7f: bit9 GOP_FWR is the "frame write" strobe the vendor
 *   pulses (mhal_gflip.c), and bits 12-15 are per-GOP write acks.
 *
 * The write set is a whitelist: only the registers above, only bank 0.  Reads
 * of this block are harmless (we have done thousands); writes are confined to
 * the display window, and nothing here touches a clock, PLL or pad register.
 *
 * usage: gop-show [--dry] [--addr 0x2d100000] [--w 1920] [--h 1080]
 *                 [--pitch 1920] [--ctrl 0x0091] [--no-latch]
 */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define GOP_BASE 0x1f240000UL
#define GOP_LEN  0x2000UL
#define REG(off) (volatile uint32_t *)((char *)map + 0x400 + (off) * 4)

#define WIN4 4
#define W_OFF(w) ((w) * 0x20)

int main(int argc, char **argv)
{
	uint32_t addr = 0x24e00000, w = 1920, h = 1080, pitch = 1920;
	uint32_t ctrl = 0x0091;
	int dry = 0, latch = 1, i, fd;
	void *map;

	for (i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--dry")) dry = 1;
		else if (!strcmp(argv[i], "--no-latch")) latch = 0;
		else if (!strcmp(argv[i], "--addr") && i + 1 < argc) addr = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--w") && i + 1 < argc) w = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--h") && i + 1 < argc) h = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--pitch") && i + 1 < argc) pitch = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--ctrl") && i + 1 < argc) ctrl = strtoul(argv[++i], NULL, 0);
		else { fprintf(stderr, "bad arg %s\n", argv[i]); return 2; }
	}

	fd = open("/dev/mem", dry ? O_RDONLY : O_RDWR | O_SYNC);
	if (fd < 0) { perror("/dev/mem"); return 1; }
	map = mmap(NULL, GOP_LEN, dry ? PROT_READ : PROT_READ | PROT_WRITE,
		   MAP_SHARED, fd, GOP_BASE);
	if (map == MAP_FAILED) { perror("mmap"); return 1; }

	printf("before: WIN%d ctrl=%#x addr=%#x H=%u..%u V=%u..%u pitch=%u size=%#x\n", WIN4,
	       *REG(W_OFF(WIN4) + 0), (*REG(W_OFF(WIN4) + 2) << 16) | *REG(W_OFF(WIN4) + 1),
	       *REG(W_OFF(WIN4) + 4), *REG(W_OFF(WIN4) + 5),
	       *REG(W_OFF(WIN4) + 6), *REG(W_OFF(WIN4) + 8),
	       *REG(W_OFF(WIN4) + 9),
	       (*REG(W_OFF(WIN4) + 0x11) << 16) | *REG(W_OFF(WIN4) + 0x10));
	printf("bank0: BANK_SEL=%#x STRCH_HSZ=%#x STRCH_VSZ=%#x\n",
	       *REG(0x7f), *REG(0x30), *REG(0x31));

	if (dry) {
		printf("dry run: would set addr=%#x %ux%u pitch=%u ctrl=%#x%s\n", addr, w, h, pitch,
		       ctrl, latch ? " and pulse GOP_FWR" : "");
		return 0;
	}

	*REG(W_OFF(WIN4) + 1) = addr & 0xffff;
	*REG(W_OFF(WIN4) + 2) = (addr >> 16) & 0xffff;
	*REG(W_OFF(WIN4) + 4) = 0;
	*REG(W_OFF(WIN4) + 5) = w;
	*REG(W_OFF(WIN4) + 6) = 0;
	*REG(W_OFF(WIN4) + 8) = h;
	*REG(W_OFF(WIN4) + 9) = pitch;
	*REG(W_OFF(WIN4) + 0x10) = (w * h * 2) & 0xffff;
	*REG(W_OFF(WIN4) + 0x11) = ((uint32_t)(w * h * 2) >> 16) & 0xffff;
	*REG(W_OFF(WIN4) + 0) = ctrl;

	if (latch) {
		uint32_t sel = *REG(0x7f);
		*REG(0x7f) = sel | (1u << 9);	/* GOP_FWR */
		usleep(1000);
		*REG(0x7f) = sel & ~(1u << 9);
		usleep(1000);
	}

	printf("after : WIN%d ctrl=%#x addr=%#x H=%u..%u V=%u..%u pitch=%u size=%#x\n", WIN4,
	       *REG(W_OFF(WIN4) + 0), (*REG(W_OFF(WIN4) + 2) << 16) | *REG(W_OFF(WIN4) + 1),
	       *REG(W_OFF(WIN4) + 4), *REG(W_OFF(WIN4) + 5),
	       *REG(W_OFF(WIN4) + 6), *REG(W_OFF(WIN4) + 8),
	       *REG(W_OFF(WIN4) + 9),
	       (*REG(W_OFF(WIN4) + 0x11) << 16) | *REG(W_OFF(WIN4) + 0x10));
	printf("bank0: BANK_SEL=%#x  (bit9 FWR=%u, ack bits 15..12=%u%u%u%u)\n",
	       *REG(0x7f), (*REG(0x7f) >> 9) & 1,
	       (*REG(0x7f) >> 15) & 1, (*REG(0x7f) >> 14) & 1,
	       (*REG(0x7f) >> 13) & 1, (*REG(0x7f) >> 12) & 1);
	return 0;
}
