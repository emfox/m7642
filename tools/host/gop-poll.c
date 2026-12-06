/*
 * gop-poll -- poll a set of GOP registers at high rate and print changes.
 *
 * Why: GPA_4G_RDMA_HT (bank0 reg 0x0E, 0x1F240438) is documented in
 * mhal_gflip_reg.h and written by _HAL_GOP_SetStretchWin, but its read-back
 * behaviour is unknown.  If the GOP is really scanning DRAM, one of these
 * registers should move on its own; if nothing moves, the output stage is
 * static and no buffer/geometry change can ever show up.
 *
 *   gop-poll [seconds]        (default 3)
 *
 * Each sample is a handful of 16-bit reads; only changed values are printed,
 * with a CLOCK_MONOTONIC timestamp in microseconds and a running sample count.
 */
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <stdint.h>

#define PAGE 0x1000UL
#define GOP_PHYS 0x1f240400UL
#define SPAN 0x800

static const unsigned int regs[] = {
	0x000, /* CTRL0 (reg 0x00) */
	0x020, /* GOP_INT (reg 0x08): the VS status bit lives here.  The vendor
		* lays every named register out 4 bytes apart, so reg n is at
		* byte 4*n -- the old 0x008 here was reading reg 0x02 and made
		* every "vsync idle" measurement in these notes wrong. */
	0x030, /* reg 0x0c */
	0x038, /* RDMA_HT (reg 0x0e) */
	0x03c, /* HS_PIPE (reg 0x0f) */
	0x200, /* window0 CTRL */
	0x204, /* window0 addr lo */
	0x208, /* window0 addr hi */
	0x214, /* window0 HEND */
	0x220, /* window0 VEND */
	0x224, /* window0 pitch */
	0x2f8, /* GOP_MUX */
	0x2fc, /* BAK_SEL */
};
#define NREG (sizeof(regs) / sizeof(regs[0]))

static double now_us(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec * 1e6 + ts.tv_nsec / 1e3;
}

int main(int argc, char **argv)
{
	double secs = (argc > 1) ? atof(argv[1]) : 3.0;
	int fd = open("/dev/mem", O_RDONLY | O_SYNC);
	if (fd < 0) { perror("/dev/mem"); return 1; }
	void *map = mmap(NULL, PAGE * 2, PROT_READ, MAP_SHARED, fd, GOP_PHYS & ~(PAGE - 1));
	if (map == MAP_FAILED) { perror("mmap"); close(fd); return 1; }
	volatile uint16_t *base = (volatile uint16_t *)((char *)map + (GOP_PHYS & (PAGE - 1)));

	uint16_t prev[NREG];
	for (unsigned i = 0; i < NREG; i++) prev[i] = base[regs[i] / 2];

	double t0 = now_us(), t = t0;
	unsigned long samples = 0, changes = 0;

	while ((t = now_us()) - t0 < secs * 1e6) {
		for (unsigned i = 0; i < NREG; i++) {
			uint16_t v = base[regs[i] / 2];
			if (v != prev[i]) {
				printf("%8.1f us  samples=%-8lu reg 0x%03x: 0x%04x -> 0x%04x\n",
				       t - t0, samples, regs[i], prev[i], v);
				prev[i] = v;
				changes++;
			}
		}
		samples++;
	}
	printf("%.1f s, %lu samples, %lu changes\n", secs, samples, changes);
	munmap(map, PAGE * 2);
	close(fd);
	return 0;
}
