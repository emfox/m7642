/*
 * gop-kick -- toggle one GOP 16-bit register at a given rate.
 *
 * gop-poll showed that nothing in the GOP block moves on its own (1.9 M
 * samples, 0 changes), i.e. the output stage only produces a frame when a
 * register is written.  This tool lets us trigger frames from software at
 * the panel rate, to test whether that makes the pipeline live.
 *
 *   gop-kick <addr> <valA> <valB> <hz> <secs>
 */
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <stdint.h>
#include <time.h>

#define PAGE 0x1000UL

static double now_us(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec * 1e6 + ts.tv_nsec / 1e3;
}

int main(int argc, char **argv)
{
	if (argc < 6) {
		fprintf(stderr, "usage: %s <addr> <valA> <valB> <hz> <secs>\n", argv[0]);
		return 2;
	}
	unsigned long addr = strtoul(argv[1], NULL, 0);
	uint16_t a = (uint16_t)strtoul(argv[2], NULL, 0);
	uint16_t b = (uint16_t)strtoul(argv[3], NULL, 0);
	double hz = atof(argv[4]);
	double secs = atof(argv[5]);
	if (addr < 0x1f000000UL || addr >= 0x1f800000UL) {
		fprintf(stderr, "refusing 0x%lx: outside the RIU window\n", addr);
		return 2;
	}
	unsigned long page = addr & ~(PAGE - 1);
	int fd = open("/dev/mem", O_RDWR | O_SYNC);
	if (fd < 0) { perror("/dev/mem"); return 1; }
	void *map = mmap(NULL, PAGE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, page);
	if (map == MAP_FAILED) { perror("mmap"); close(fd); return 1; }
	volatile uint16_t *p = (volatile uint16_t *)((char *)map + (addr - page));

	double period = 1e6 / hz, t0 = now_us(), next = t0;
	unsigned long n = 0;
	int f = 0;
	while ((next = now_us()) - t0 < secs * 1e6) {
		*p = f ? b : a;
		f = !f;
		n++;
		double target = t0 + n * period;
		double d = target - now_us();
		if (d > 100) usleep((useconds_t)d);
	}
	printf("kicked 0x%lx %lu times in %.1fs (%.1f Hz)\n", addr, n, secs, n / secs);
	munmap(map, PAGE);
	close(fd);
	return 0;
}
