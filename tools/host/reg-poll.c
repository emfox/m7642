/*
 * reg-poll.c -- read one 16-bit RIU register as fast as possible and report how
 * its value changed, to find out whether a status bit is toggling at frame rate.
 *
 * usage: reg-poll <reg-addr> <samples>
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <time.h>

#define RIU_PA 0x1F200000UL

int main(int argc, char **argv)
{
	unsigned long addr, n, i, changes = 0;
	int fd;
	volatile uint8_t *riu;
	uint16_t prev, first;
	struct timespec t0, t1;

	if (argc < 3) { fprintf(stderr, "usage: %s <addr> <samples>\n", argv[0]); return 2; }
	addr = strtoul(argv[1], NULL, 0);
	n = strtoul(argv[2], NULL, 0);

	fd = open("/dev/mem", O_RDWR);
	if (fd < 0) { perror("open"); return 1; }
	riu = mmap(NULL, 0x80000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, RIU_PA);
	if (riu == MAP_FAILED) { perror("mmap"); return 1; }

	first = prev = *(volatile uint16_t *)(riu + (addr - RIU_PA));
	clock_gettime(CLOCK_MONOTONIC, &t0);
	for (i = 0; i < n; i++) {
		uint16_t v = *(volatile uint16_t *)(riu + (addr - RIU_PA));
		if (v != prev) {
			changes++;
			if (changes <= 8)
				printf("  change %lu: 0x%04x -> 0x%04x\n", changes, prev, v);
			prev = v;
		}
	}
	clock_gettime(CLOCK_MONOTONIC, &t1);
	{
		double secs = (t1.tv_sec - t0.tv_sec) +
			      (t1.tv_nsec - t0.tv_nsec) / 1e9;
		printf("0x%lx: %lu samples, first 0x%04x, last 0x%04x, %lu changes, %.3f Msamples/s, %.2f Hz\n",
		       addr, n, first, prev, changes, n / secs / 1e6,
		       changes / secs);
	}
	return 0;
}
