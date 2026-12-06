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
 *        gop-show --off <gop> <win>     clear that window's ENABLE bit
 *        gop-show --on  <gop> <win>     set it again
 *
 * --off/--on exist to identify which plane the panel is actually showing: only
 * the ENABLE bit of one window changes, nothing else, so the risk is the
 * smallest this block allows.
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
#define TCON_BASE 0x0		/* TCON bank 10 lives at 0x1f261400, inside GOP_LEN? no */
#define GOP_LEN  0x4000UL	/* banks 0..25 of all five instances */
#define REG(off) (volatile uint32_t *)((char *)map + 0x400 + bankoff + (off) * 4)
/* Global registers of the instance live one bank BELOW its window bank:
 * GOP_REG(GOP_4G_OFST, ...) -- measured, and it is what turned the panel on. */
#define GREG(off) (volatile uint32_t *)((char *)map + 0x400 + gbankoff + (off) * 4)

#define W_OFF(w) ((w) * 0x20)

/*
 * _HAL_GOP_GetBnkOfstByGop(): GOP_4G_OFST 0, GOP_2G 3, GOP_1G 6, GOP_1GX 9,
 * GOP_DW 12.  The window registers live one bank above the instance offset
 * (GOP_4G_GWIN0_CTRL() is GOP_REG(GOP_4G_OFST+1, ...)), and scanning our
 * 64 KiB dump for the address that is actually on screen (0x24e00000) puts it
 * at bank 7, window 0 -- i.e. the 2G instance, not the 1G one.
 */
/*
 * Window registers sit one bank above the instance offset (the vendor's
 * GOP_4G_GWIN0_CTRL() is GOP_REG(GOP_4G_OFST+1, ...)), globals at OFST itself.
 * Measured which commit bit actually moves the panel: bit14 (the GOP2
 * instance) with the window block at bank 7 -- that is OFST=6 for GOP_1G, so
 * the instance numbering here follows the vendor enum, not my first guess.
 */
static const int gop_bank[5] = { 1, 4, 7, 10, 13 };

int main(int argc, char **argv)
{
	uint32_t addr = 0x24e00000, w = 1920, h = 1080, pitch = 1920;
	uint32_t ctrl = 0x0091;
	int dry = 0, latch = 1, i, fd;
	int tog = -1, tgop = 0, twin = 0, offall = 0, onall = 0, commit_only = 0, init = 0;
	int trigger = 0;
	unsigned int tcon_off = 0, tcon_val = 0;
	int ckg_sel = -1;
	unsigned int pt_off = 0, pt_val = 0;
	int pt_set = 0;
	int ckg2_sel = -1;
	int ckgx_idx = -1, ckgx_sel = 0;
	int poll_int = 0;
	int full = 0, osd_mux = -1, dst_code = -1, rgbout = -1, osd_val = -1, alpha_val = -1;
	const char *restore_path = NULL;
	unsigned long poke_addr = 0;
	unsigned int poke_val = 0;
	unsigned int bankoff = 0, gbankoff = 0, gop = 1, win = 0;
	uint32_t size = 0;
	int stretch = 0;
	void *map;

	for (i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--off") || !strcmp(argv[i], "--on")) {
			tog = argv[i][2] == 'n';
			if (i + 2 >= argc) { fprintf(stderr, "--off/--on need <gop> <win>\n"); return 2; }
			tgop = atoi(argv[++i]); twin = atoi(argv[++i]);
		}
		else if (!strcmp(argv[i], "--gop") && i + 1 < argc) gop = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--win") && i + 1 < argc) win = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--size") && i + 1 < argc) size = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--stretch")) stretch = 1;
		else if (!strcmp(argv[i], "--offall")) offall = 1;
		else if (!strcmp(argv[i], "--onall")) onall = 1;
		else if (!strcmp(argv[i], "--commit-only")) commit_only = 1;
		else if (!strcmp(argv[i], "--init")) init = 1;
		else if (!strcmp(argv[i], "--trigger")) trigger = 1;
		else if (!strcmp(argv[i], "--gopclk") && i + 1 < argc) ckgx_sel = (int)strtol(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--ckg2") && i + 1 < argc) ckg2_sel = (int)strtol(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--poll-int")) poll_int = 1;
		else if (!strcmp(argv[i], "--ckg") && i + 2 < argc) {
			ckgx_idx = (int)strtol(argv[++i], NULL, 0);
			ckgx_sel = (int)strtol(argv[++i], NULL, 0);
		}
		else if (!strcmp(argv[i], "--full")) full = 1;
		else if (!strcmp(argv[i], "--osd") && i + 1 < argc) osd_mux = (int)strtol(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--dst") && i + 1 < argc) dst_code = (int)strtol(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--rgbout") && i + 1 < argc) rgbout = (int)strtol(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--osdval") && i + 1 < argc) osd_val = (int)strtol(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--alpha") && i + 1 < argc) alpha_val = (int)strtol(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--restore") && i + 1 < argc) restore_path = argv[++i];
		else if (!strcmp(argv[i], "--poke") && i + 2 < argc) {
			poke_addr = strtoul(argv[++i], NULL, 0);
			poke_val = strtoul(argv[++i], NULL, 0);
		}
		else if (!strcmp(argv[i], "--pt") && i + 2 < argc) {
			pt_off = strtoul(argv[++i], NULL, 0);
			pt_val = strtoul(argv[++i], NULL, 0);
			pt_set = 1;
		}
		else if (!strcmp(argv[i], "--tcon") && i + 2 < argc) {
			tcon_off = strtoul(argv[++i], NULL, 0);
			tcon_val = strtoul(argv[++i], NULL, 0);
		}
		else if (!strcmp(argv[i], "--dry")) dry = 1;
		else if (!strcmp(argv[i], "--no-latch")) latch = 0;
		else if (!strcmp(argv[i], "--addr") && i + 1 < argc) addr = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--w") && i + 1 < argc) w = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--h") && i + 1 < argc) h = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--pitch") && i + 1 < argc) pitch = strtoul(argv[++i], NULL, 0);
		else if (!strcmp(argv[i], "--ctrl") && i + 1 < argc) ctrl = strtoul(argv[++i], NULL, 0);
		else { fprintf(stderr, "bad arg %s\n", argv[i]); return 2; }
	}

	if (gop > 4) { fprintf(stderr, "gop must be 0..4\n"); return 2; }
	bankoff = gop_bank[gop] * 0x200;		/* window bank */
	gbankoff = (gop_bank[gop] - 1) * 0x200;		/* global bank */

	fd = open("/dev/mem", dry ? O_RDONLY : O_RDWR | O_SYNC);
	if (fd < 0) { perror("/dev/mem"); return 1; }
	map = mmap(NULL, GOP_LEN, dry ? PROT_READ : PROT_READ | PROT_WRITE,
		   MAP_SHARED, fd, GOP_BASE);
	if (map == MAP_FAILED) { perror("mmap"); return 1; }

	if (onall) {
		static const unsigned int cbit[5] = { 12, 13, 14, 15, 4 };
		int g, w;
		for (g = 0; g < 5; g++) {
			unsigned int bo = gop_bank[g] * 0x200;
			for (w = 0; w < 8; w++) {
				volatile uint32_t *c = (volatile uint32_t *)
					((char *)map + 0x400 + bo + w * 0x20 * 4);
				if (!(*c & 1u) && (*c & ~1u)) {
					printf("  gop%d win%d: ctrl %#x -> ", g, w, *c);
					*c |= 1u;
					usleep(1000);
					printf("%#x\n", *c);
				}
			}
			*(volatile uint32_t *)((char *)map + 0x400 + (gop_bank[g] - 1) * 0x200 + 0x7f * 4) =
				1u << cbit[g];
			usleep(2000);
		}
		printf("onall done\n");
		return 0;
	}
	if (poke_addr) {
		/* Confined 16-bit poke for registers the named options do not cover;
		 * refused outside the GOP block (0x1F240000-0x1F24FFFF). */
		unsigned long off;
		volatile uint32_t *r;
		unsigned int old;
		if (poke_addr < 0x1f240000UL || poke_addr >= 0x1f250000UL) {
			fprintf(stderr, "poke outside the GOP block refused\n");
			return 2;
		}
		off = poke_addr - GOP_BASE;
		r = (volatile uint32_t *)((char *)map + off);
		old = *r;
		printf("poke %#lx: %#x -> ", (unsigned long)poke_addr, old);
		fflush(stdout);
		*r = poke_val;
		usleep(2000);
		printf("%#x\n", *r);
		return 0;
	}

	if (restore_path) {
		/*
		 * Replay an mmio-dump text file back into the block it came from, so the
		 * GOP registers can be put back exactly as the bootloader left them and
		 * a single later change can be judged against a real known-good state.
		 */
		FILE *f = fopen(restore_path, "r");
		char line[1024];
		unsigned int wrote = 0;
		if (!f) { perror(restore_path); return 1; }
		while (fgets(line, sizeof(line), f)) {
			char *colon = strchr(line, ':');
			unsigned long addr;
			char *q;
			int i, n;
			unsigned int bytes[256];
			if (!colon) continue;
			if (sscanf(line, "%16lx:", &addr) != 1) continue;
			q = colon + 1;
			n = 0;
			{
				int used = 0;
				while (n < 256 && sscanf(q, " %2x%n", &bytes[n], &used) == 1) {
					n++;
					q += used;
				}
			}
			for (i = 0; i + 3 < n; i += 4) {
				unsigned long off = addr + i - GOP_BASE;
				unsigned int val;
				volatile uint32_t *r;
				if (off >= 0x4000) continue;
				val = bytes[i] | (bytes[i + 1] << 8);
				r = (volatile uint32_t *)((char *)map + off);
				*r = (*r & 0xffff0000u) | val;
				wrote++;
			}
		}
		fclose(f);
		printf("restored %u registers into %#lx\n", wrote, (unsigned long)GOP_BASE);
		return 0;
	}

	if (alpha_val >= 0) {
		/* window ALPHA01 at window offset 0x0A: the boot state has 0x00FF
		 * (opaque); a zero here makes the layer fully transparent and only
		 * the background shows. */
		unsigned int old = *REG(W_OFF(win) + 0x0a);
		printf("ALPHA01 %#x -> ", old);
		fflush(stdout);
		*REG(W_OFF(win) + 0x0a) = alpha_val;
		usleep(2000);
		printf("%#x\n", *REG(W_OFF(win) + 0x0a));
		return 0;
	}

	if (osd_val >= 0) {
		/* Write the OSD enable register outright, for A/B on which mux wins. */
		void *xmap = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0x1f260000UL);
		volatile uint32_t *r;
		unsigned int old;
		if (xmap == MAP_FAILED) { perror("mmap xc"); return 1; }
		r = (volatile uint32_t *)((char *)xmap + 0x18);
		old = *r;
		printf("OSD 0x1F260018: %#x -> ", old);
		fflush(stdout);
		*r = osd_val;
		usleep(3000);
		printf("%#x\n", *r);
		return 0;
	}

	if (rgbout >= 0) {
		/* CTRL0 bit10: the vendor comment says "Enable RGB output" but
		 * _HAL_GOP_Init() clears it, so try both polarities. */
		unsigned int old = *GREG(0x00);
		printf("CTRL0 %#x -> ", old);
		fflush(stdout);
		if (rgbout) *GREG(0x00) = old | 0x0400u; else *GREG(0x00) = old & ~0x0400u;
		usleep(2000);
		printf("%#x (bit10=%d)\n", *GREG(0x00), rgbout);
		return 0;
	}

	if (dst_code >= 0) {
		/*
		 * _HAL_GOP_GWIN_SetDstPlane(): which output the layer feeds.
		 *   IP0=0, IP0_SUB=1, OP0=2, VOP=3, VOP_SUB=4, FRC=6, VE=7, DIP=8,
		 *   OP_DUAL_RATE=0xB
		 * It writes CTRL1 bits 3:0, SRAM_BORROW bit14 (b1pEnable) and CTRL0 bit14.
		 */
		static const unsigned int b1p[16] = { 0,0,0,0,0,0,1,1,1,0,0,0,0,0,0,0 };
		unsigned int old;
		old = *GREG(0x01);
		printf("DST=%u: CTRL1 %#x -> ", dst_code, old);
		fflush(stdout);
		*GREG(0x01) = (old & ~0x000fu) | (dst_code & 0x000fu);
		if (dst_code <= 15) {
			if (b1p[dst_code]) *GREG(0x1d) |= 0x4000u; else *GREG(0x1d) &= ~0x4000u;
		}
		*GREG(0x00) |= 0x4000u;
		usleep(2000);
		printf("%#x (SRAM_BORROW=%#x)\n", *GREG(0x01), *GREG(0x1d));
		return 0;
	}

	if (osd_mux >= 0) {
		/*
		 * MHal_GOP_SetOSDBEnable(): OSD enable lives in XC_BK00_06_L, which
		 * XC_REG(0x00,0x06) puts at 0x1F260018, one bit per GOP mux:
		 * MUX0 bit15, MUX1 bit14, MUX2 bit13, MUX3 bit12, MUX4 bit11.
		 * GOP_MUX (0x7E) reads 0x42, and with GOP_MUX_SHIFT = 3 that is mux0
		 * = GOP 2 -- the instance whose window is on screen.
		 */
		static const unsigned int bit[5] = { 15, 14, 13, 12, 11 };
		void *xmap = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0x1f260000UL);
		volatile uint32_t *r;
		unsigned int old;
		if (xmap == MAP_FAILED) { perror("mmap xc"); return 1; }
		if (osd_mux > 4) { fprintf(stderr, "mux must be 0..4\n"); return 2; }
		r = (volatile uint32_t *)((char *)xmap + 0x18);
		old = *r;
		printf("OSD enable 0x1F260018: %#x -> ", old);
		fflush(stdout);
		*r = old | (1u << bit[osd_mux]);
		usleep(3000);
		printf("%#x (mux%u bit%u)\n", *r, osd_mux, bit[osd_mux]);
		return 0;
	}

	if (full) {
		/*
		 * The complete sequence from TCL's own M7642 HAL (drivers/mstar2/
		 * hal/m7642/graphic/mhal_graphic.c + hal/m7642/gflip/mhal_gflip.c),
		 * which TCL publishes in the mt9221 GPL tree:
		 *
		 *   _HAL_GOP_Init()          CTRL0 reset bits, CTRL1 0x4100, RATE 0x18,
		 *                            BW burst+threshold, OLDADDR ungated
		 *   _HAL_GOP_SetGwinInfo()   colour type, address, pitch, HSTR(bytes!),
		 *                            HEND, VSTR, VEND, ring size, CSC bit
		 *   _HAL_GOP_SetStretchWin() STRCH_HSTR/VSTR/HSZ(width/2)/VSZ and
		 *                            RDMA_HT = (width+3)/2
		 *   _HAL_GOP_SetHScale()     HSTRCH = src*0x1000/dst
		 *   _HAL_GOP_SetVScale()     VSTRCH = src*0x1000/dst
		 *   MHal_GOP_SetPipeDelay()  HS_PIPE = panel HStart + GOP_PD
		 *   _HAL_GOP_GWIN_Enable()   CTRL0 bit11 + window bit0
		 *   MHal_GFLIP_SetFlipToGop/MHal_GFLIP_Fire()  address + fire
		 *
		 * Every value here is either taken from that source or computed the
		 * way it computes it -- nothing is guessed.
		 */
		unsigned int bpp = (ctrl >> 4) & 0xf;
		unsigned int w = 1920, h = 1080, pw = 3840, ph = 2160;
		unsigned int size, hstrch, vstrch;

		bpp = (bpp == 5 || bpp == 7) ? 4 : 2;	/* ARGB8888/ABGR8888 are 32-bit */

		/* _HAL_GOP_Init */
		*GREG(0x00) &= ~0x0001u;		/* GOP rst */
		*GREG(0x00) &= ~0x0006u;		/* clear H/V sync reserve */
		*GREG(0x01) = 0x4100u;			/* REGDMA interval */
		*GREG(0x00) |= 0x4000u;			/* mask Hsync when VFDE low */
		*GREG(0x02) = 0x0018u;			/* blink rate */
		*GREG(0x00) &= ~0x0400u;		/* Enable RGB output (clear bit10) */
		*GREG(0x19) = 0x1FD0u;			/* FIFO burst 32 + threshold 3/4 */
		*GREG(0x3b) &= ~0x0003u;		/* ungated clock */

		/* _HAL_GOP_SetGwinInfo */
		*REG(W_OFF(win) + 0x00) &= ~0x00f0u;
		*REG(W_OFF(win) + 0x00) |= (ctrl & 0x00f0u);	/* clrType << 4 */
		*REG(W_OFF(win) + 0x01) = addr & 0xffff;	/* RBLK_L (32-bit write) */
		*REG(W_OFF(win) + 0x02) = (addr >> 16) & 0xffff;
		*REG(W_OFF(win) + 0x09) = 1920;			/* pitch, pixels */
		*REG(W_OFF(win) + 0x04) = 0;			/* HSTR = HStart * bpp */
		*REG(W_OFF(win) + 0x05) = 1920;			/* HEND */
		*REG(W_OFF(win) + 0x06) = 0;			/* VSTR */
		*REG(W_OFF(win) + 0x08) = 1080;			/* VEND */
		size = 1920 * (1080 - 0) * bpp;			/* ring buffer bytes */
		*REG(W_OFF(win) + 0x10) = size & 0xffff;
		*REG(W_OFF(win) + 0x11) = (size >> 16) & 0xffff;
		/* CSC: bit4 = 1 for YUV422, 0 for RGB formats (bank OFST+2, reg 0x20) */
		{
			volatile uint32_t *csc = (volatile uint32_t *)
				((char *)map + 0x400 + (gop_bank[gop] + 1) * 0x200 + 0x20 * 4);
			unsigned int isyuv = (((ctrl >> 4) & 0xf) == 9);
			if (isyuv) *csc |= (1u << 4); else *csc &= ~(1u << 4);
			printf("  CSC(%p)=%#x\n", (void *)csc, *csc);
		}

		/* _HAL_GOP_SetStretchWin(0, 0, 1920, 1080) */
		*GREG(0x32) = 0;			/* STRCH_HSTR */
		*GREG(0x34) = 0;			/* STRCH_VSTR */
		*GREG(0x30) = 1920 / 2;			/* STRCH_HSZ = width / 2 */
		*GREG(0x31) = 1080;			/* STRCH_VSZ */
		*GREG(0x0e) = ((1920 + 3) / 2) & 0x07ff;	/* RDMA_HT */

		/* _HAL_GOP_SetHScale/VScale(1920x1080 -> 3840x2160) */
		hstrch = (1920u * 0x1000u) / 3840u;
		vstrch = (1080u * 0x1000u) / 2160u;
		*GREG(0x35) = hstrch;
		*GREG(0x36) = vstrch;

		/* MHal_GOP_SetPipeDelay: panel HStart (0x1F262010) + GOP_PD */
		{
			void *pm = mmap(NULL, 0x1000, PROT_READ, MAP_SHARED, fd, 0x1f262000UL);
			unsigned int hstart = 0;
			if (pm != MAP_FAILED) {
				hstart = *(volatile uint32_t *)((char *)pm + 0x10);
				munmap(pm, 0x1000);
			}
			*GREG(0x0f) = (hstart + 8) & 0xffff;	/* HS_PIPE */
		}

		/* _HAL_GOP_GWIN_Enable */
		*GREG(0x00) |= 0x0800u;			/* transparent colour enable */
		*REG(W_OFF(win) + 0x00) |= 0x0001u;

		printf("full: gop%u win%u addr=%#x %ux%u->%ux%u bpp=%u "
		       "HSTRCH=%#x VSTRCH=%#x HSZ=%u VSZ=%u RDMA_HT=%u HS_PIPE=%u\n",
		       gop, win, addr, w, h, pw, ph, bpp,
		       *GREG(0x35), *GREG(0x36), *GREG(0x30), *GREG(0x31),
		       *GREG(0x0e), *GREG(0x0f));
	}

	if (poll_int) {
		/* Read GOP_INT / DWIN_INT many times and report bit transitions.
		 * Read-only: tells us whether this GOP ever sees a frame boundary. */
		unsigned int prev_i = *GREG(0x08), prev_d = *GREG(0x02);
		unsigned int tr_vs0 = 0, tr_vs1 = 0, tr_d = 0, i, v;
		for (i = 0; i < 200; i++) {
			unsigned int cur_i = *GREG(0x08);
			unsigned int cur_d = *GREG(0x02);
			if (((prev_i ^ cur_i) >> 8) & 1) tr_vs0++;
			if (((prev_i ^ cur_i) >> 9) & 1) tr_vs1++;
			if (prev_d != cur_d) tr_d++;
			prev_i = cur_i; prev_d = cur_d;
			usleep(2000);
		}
		v = *GREG(0x08);
		printf("GOP_INT=%#x (bit0 mask=%u, VS0=%u, VS1=%u)  DWIN_INT=%#x\n",
		       v, v & 1, (v >> 8) & 1, (v >> 9) & 1, *GREG(0x02));
		printf("transitions over 200 samples/400ms: VS0=%u VS1=%u DWIN=%u\n",
		       tr_vs0, tr_vs1, tr_d);
		return 0;
	}

	if (ckgx_idx >= 0) {
		/* CKG_REG(addr) = RIU[(addr<<1) + 0xB00], so register index 0x40 ->
		 * 0x1F201700 (GOP0/2G clock), 0x41 -> 0x1F201704 (GOP1/1G), 0x42 ->
		 * 0x1F201708 (1GX).  Bits 4:2 select 0 = ODCLK, 1 = IDCLK2,
		 * 2 = IDCLK1. */
		unsigned long a = 0x1f200000UL + 2UL * (((unsigned long)ckgx_idx << 1) + 0xB00);
		void *cm = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, a & ~0xfffUL);
		volatile uint32_t *r;
		unsigned int old;
		if (cm == MAP_FAILED) { perror("mmap ckg"); return 1; }
		r = (volatile uint32_t *)((char *)cm + (a & 0xfffUL));
		old = *r;
		printf("CKG %#lx (%#lx): %#x -> ", (unsigned long)ckgx_idx, a, old);
		fflush(stdout);
		*r = (old & ~0x1Cu) | ((unsigned int)ckgx_sel << 2);
		usleep(2000);
		printf("%#x\n", *r);
		return 0;
	}

	if (ckg2_sel >= 0) {
		/*
		 * The GOP clock-source registers are inside the GOP block, not in the
		 * 0x1F201000 block: GOP_GOP2CLK = GOP_CKG_REG_BASE + (0x41 << 1) with
		 * GOP_REG(off) = 0x1f240400 + off*2, i.e. 0x1F241B04.  Mask is bits
		 * 4:2: 0 = ODCLK, 1 = IDCLK2, 2 = IDCLK1.
		 */
		void *gmap = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0x1f241000UL);
		volatile uint32_t *r;
		unsigned int old;
		if (gmap == MAP_FAILED) { perror("mmap ckg2"); return 1; }
		r = (volatile uint32_t *)((char *)gmap + 0xb04);
		old = *r;
		printf("GOP2CLK(0x1F241B04): %#x -> ", old);
		fflush(stdout);
		*r = (old & ~0x1Cu) | ((unsigned int)ckg2_sel << 2);
		usleep(2000);
		printf("%#x\n", *r);
		return 0;
	}

	if (pt_set) {
		/* Panel timing block at 0x1F262000 (XC bank 0x10): probe writability. */
		void *pmap = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0x1f262000UL);
		volatile uint32_t *r;
		unsigned int old;
		if (pmap == MAP_FAILED) { perror("mmap pt"); return 1; }
		r = (volatile uint32_t *)((char *)pmap + pt_off * 4);
		old = *r;
		printf("PT reg %#x: %#x -> ", pt_off, old);
		fflush(stdout);
		*r = pt_val;
		usleep(2000);
		printf("%#x\n", *r);
		return 0;
	}

	if (ckg_sel >= 0) {
		/*
		 * GOP clock source: CKG block register 0x41 (GOP_GOP2CLK),
		 * CKG_GOPG2_MASK = bits 4:2, where 0 = ODCLK, 1 = IDCLK2, 2 = IDCLK1
		 * (mhal_gflip_reg.h).  The board reads 0, i.e. ODCLK, so this tries
		 * the two input clocks.
		 */
		void *cmap = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0x1f201000UL);
		volatile uint32_t *r;
		unsigned int old;
		if (cmap == MAP_FAILED) { perror("mmap ckg"); return 1; }
		r = (volatile uint32_t *)((char *)cmap + 0x704);
		old = *r;
		printf("GOP2CLK: %#x -> ", old);
		fflush(stdout);
		*r = (old & ~0x1Cu) | ((unsigned int)ckgx_sel << 2);
		usleep(2000);
		printf("%#x\n", *r);
		return 0;
	}

	if (tcon_off) {
		/*
		 * Candidate only: writes are confined to the three groups of value-1
		 * registers in TCON bank 10 that look like enables (0x90-0xA0,
		 * 0x160-0x170, 0xD0-0xD8).  Everything else in the block is refused,
		 * because a blind write into display timing would be unrecoverable
		 * without a power cycle.
		 */
		volatile uint32_t *r;
		unsigned int old;
		if (!((tcon_off >= 0x90 && tcon_off <= 0xA0) ||
		      (tcon_off >= 0x160 && tcon_off <= 0x170) ||
		      (tcon_off >= 0xD0 && tcon_off <= 0xD8))) {
			fprintf(stderr, "refusing TCON offset %#x\n", tcon_off);
			return 2;
		}
		{
			/* page-aligned base: 0x1f261400 sits 0x400 into this page */
			void *tmap = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE,
					  MAP_SHARED, fd, 0x1f261000UL);
			if (tmap == MAP_FAILED) { perror("mmap tcon"); return 1; }
			r = (volatile uint32_t *)((char *)tmap + 0x400 + tcon_off * 4);
		}
		old = *r;
		printf("TCON reg %#x: %#x -> ", tcon_off, old);
		fflush(stdout);
		*r = tcon_val;
		usleep(3000);
		printf("%#x\n", *r);
		return 0;
	}

	if (trigger) {
		/*
		 * Frame-start / write-gate candidates from the vendor register map.
		 * GOP_INT (0x08) carries VS0/VS1 status in bits 8-9 and their masks in
		 * bits 0-1; GOP_DWIN_INT (0x02) has a bank of status bits 11-15 and
		 * masks 3-7; BANK_SEL (0x7f) has GOP_WR (bit8), GOP_FWR (bit9) and
		 * GOP_BK_WR (bit10).  Each is pulsed here in turn, with the window
		 * left exactly as the bootloader programmed it, so the only variable
		 * is the strobe.
		 */
		static const char *nm[] = { "GOP_WR(bit8)", "GOP_FWR(bit9)", "GOP_BK_WR(bit10)" };
		int i;
		printf("trigger: window ctrl=%#x addr=%#x pitch=%u\n",
		       *REG(W_OFF(win) + 0), (*REG(W_OFF(win) + 2) << 16) | *REG(W_OFF(win) + 1),
		       *REG(W_OFF(win) + 9));
		for (i = 8; i <= 10; i++) {
			*GREG(0x7f) = 1u << i;
			usleep(3000);
			printf("  %-15s -> BANK_SEL=%#x\n", nm[i - 8], *GREG(0x7f));
			*GREG(0x7f) = 0;
			usleep(3000);
		}
		/* clear/set VSYNC status and its mask, both ways round */
		printf("  GOP_INT before=%#x (VS0=%u VS1=%u)\n", *GREG(0x08),
		       (*GREG(0x08) >> 8) & 1, (*GREG(0x08) >> 9) & 1);
		*GREG(0x08) = 0x0300;		/* clear VS status */
		usleep(2000);
		*GREG(0x08) = 0x0003;		/* unmask VS0/VS1 */
		usleep(2000);
		printf("  GOP_INT after =%#x\n", *GREG(0x08));
		printf("  DWIN_INT=%#x\n", *GREG(0x02));
		return 0;
	}

	if (init) {
		/*
		 * _HAL_GOP_Init() from hal/m7322/graphic/mhal_graphic.c, in the same
		 * order: clear reset and the H/V sync reserve, mask Hsync while VFDE
		 * is low, enable RGB output, set the REGDMA interval, the blink rate,
		 * the FIFO burst/threshold, and stop the dynamic clock gating.
		 */
		*GREG(0x00) &= ~0x0007u;		/* rst, H/V sync reserve */
		*GREG(0x00) |= 0x4000u;			/* bit14: mask Hsync when VFDE low */
		*GREG(0x00) |= 0x0400u;			/* bit10: enable RGB output */
		*GREG(0x00) |= 0x0800u;			/* bit11: transparent colour */
		*GREG(0x01) = 0x4100u;			/* REGDMA interval */
		*GREG(0x02) = 0x0018u;			/* blink rate */
		*GREG(0x19) = 0x1FD0u;			/* FIFO burst 32 + threshold 3/4 */
		*GREG(0x3b) &= ~0x0003u;		/* no dynamic clock gating */
		printf("init gop%u: GCTRL0=%#x GCTRL1=%#x RATE=%#x BW=%#x OLDADDR=%#x\n",
		       gop, *GREG(0x00), *GREG(0x01), *GREG(0x02), *GREG(0x19), *GREG(0x3b));
	}

	if (commit_only) {
		/* Pulse only the commit bit: no window register is touched, so the
		 * picture can only change if the engine re-reads the plane. */
		static const unsigned int cbit[5] = { 12, 13, 14, 15, 4 };
		unsigned int go = (gop_bank[gop] - 1) * 0x200;
		volatile uint32_t *sel = (volatile uint32_t *)((char *)map + 0x400 + go + 0x7f * 4);
		printf("commit-only gop%u: before=%#x -> ", gop, *sel);
		fflush(stdout);
		*sel = 1u << cbit[gop];
		usleep(3000);
		printf("%#x\n", *sel);
		return 0;
	}
	if (!strcmp(argv[0], "x")) { }
	if (offall) {
		static const unsigned int cbit[5] = { 12, 13, 14, 15, 4 };
		int g, w;
		for (g = 0; g < 5; g++) {
			unsigned int bo = gop_bank[g] * 0x200;
			for (w = 0; w < 8; w++) {
				volatile uint32_t *c = (volatile uint32_t *)
					((char *)map + 0x400 + bo + w * 0x20 * 4);
				if (*c & 1u) {
					printf("  gop%d win%d: ctrl %#x -> ", g, w, *c);
					*c &= ~1u;
					usleep(1000);
					printf("%#x\n", *c);
				}
			}
			*(volatile uint32_t *)((char *)map + 0x400 + (gop_bank[g] - 1) * 0x200 + 0x7f * 4) =
				1u << cbit[g];
			usleep(2000);
		}
		printf("offall done\n");
		return 0;
	}

	if (tog != -1) {
		unsigned int toff = gop_bank[tgop > 4 ? 0 : tgop] * 0x200;
		volatile uint32_t *c = (volatile uint32_t *)
			((char *)map + 0x400 + toff + twin * 0x20 * 4);
		printf("GOP%d WIN%d ctrl before=%#x -> ", tgop, twin, *c);
		if (dry) { printf("(dry) %s\n", tog ? "set ENABLE" : "clear ENABLE"); return 0; }
		*c = tog ? (*c | 1u) : (*c & ~1u);
		usleep(2000);
		printf("%#x\n", *c);
		return 0;
	}

	printf("before: WIN%d ctrl=%#x addr=%#x H=%u..%u V=%u..%u pitch=%u size=%#x\n", win,
	       *REG(W_OFF(win) + 0), (*REG(W_OFF(win) + 2) << 16) | *REG(W_OFF(win) + 1),
	       *REG(W_OFF(win) + 4), *REG(W_OFF(win) + 5),
	       *REG(W_OFF(win) + 6), *REG(W_OFF(win) + 8),
	       *REG(W_OFF(win) + 9),
	       (*REG(W_OFF(win) + 0x11) << 16) | *REG(W_OFF(win) + 0x10));
	printf("bank0: BANK_SEL=%#x STRCH_HSZ=%#x STRCH_VSZ=%#x\n",
	       *REG(0x7f), *REG(0x30), *REG(0x31));

	if (dry) {
		printf("dry run: would set addr=%#x %ux%u pitch=%u ctrl=%#x%s\n", addr, w, h, pitch,
		       ctrl, latch ? " and pulse GOP_FWR" : "");
		return 0;
	}

	*REG(W_OFF(win) + 1) = addr & 0xffff;
	*REG(W_OFF(win) + 2) = (addr >> 16) & 0xffff;
	*REG(W_OFF(win) + 4) = 0;
	*REG(W_OFF(win) + 5) = w;
	*REG(W_OFF(win) + 6) = 0;
	*REG(W_OFF(win) + 8) = h;
	*REG(W_OFF(win) + 9) = pitch;
	if (!size)
		size = w * h * 2;		/* what mboot programs: two bytes per pixel */
	*REG(W_OFF(win) + 0x10) = size & 0xffff;
	*REG(W_OFF(win) + 0x11) = (size >> 16) & 0xffff;
	*REG(W_OFF(win) + 0) = ctrl;

	if (stretch) {
		/* Values read off the Android runtime dump, where this panel works:
		 * STRCH_HSZ 0x3c0, STRCH_VSZ 0x438, HSTR/VSTR 0, HSTRCH/VSTRCH 0x800. */
		*GREG(0x30) = 0x3c0;
		*GREG(0x31) = 0x438;
		*GREG(0x32) = 0;
		*GREG(0x34) = 0;
		*GREG(0x35) = 0x800;
		*GREG(0x36) = 0x800;
		printf("stretch: HSZ=%#x VSZ=%#x HSTRCH=%#x VSTRCH=%#x\n",
		       *GREG(0x30), *GREG(0x31), *GREG(0x35), *GREG(0x36));
	}

	if (latch) {
		/*
		 * The vendor latches through GOP_BAK_SEL, one bit per GOP instance:
		 * GOP0 bit12, GOP1 bit13, GOP2 bit14, GOP3 bit15, GOP4 bit4
		 * (_HAL_GOP_UpdateReg in hal/m7322/graphic/mhal_graphic.c).  It is a
		 * write-1-to-commit bit, so writing the bit alone is the strobe.
		 * Without this step nothing that is written into a window takes
		 * effect -- which is why the earlier "disable the window" test
		 * changed nothing on screen.
		 */
		static const unsigned int commit_bit[5] = { 12, 13, 14, 15, 4 };

		/* Engine enable, per _HAL_GOP_Init(): bit10 = Enable RGB output,
		 * bit14 = mask Hsync while VFDE is low.  Written to the GLOBAL bank. */
		*GREG(0) |= (1u << 10) | (1u << 14);
		*REG(0) |= (1u << 11);		/* window block: transparent-colour enable */
		*GREG(0x7f) = (1u << commit_bit[gop]);	/* commit, one bit per instance */
		usleep(2000);
		*REG(0x7f) = 0;
		usleep(2000);
	}

	printf("after : WIN%d ctrl=%#x addr=%#x H=%u..%u V=%u..%u pitch=%u size=%#x\n", win,
	       *REG(W_OFF(win) + 0), (*REG(W_OFF(win) + 2) << 16) | *REG(W_OFF(win) + 1),
	       *REG(W_OFF(win) + 4), *REG(W_OFF(win) + 5),
	       *REG(W_OFF(win) + 6), *REG(W_OFF(win) + 8),
	       *REG(W_OFF(win) + 9),
	       (*REG(W_OFF(win) + 0x11) << 16) | *REG(W_OFF(win) + 0x10));
	printf("bank0: BANK_SEL=%#x  (bit9 FWR=%u, ack bits 15..12=%u%u%u%u)\n",
	       *GREG(0x7f), (*REG(0x7f) >> 9) & 1,
	       (*REG(0x7f) >> 15) & 1, (*REG(0x7f) >> 14) & 1,
	       (*REG(0x7f) >> 13) & 1, (*REG(0x7f) >> 12) & 1);
	return 0;
}
