/* Flip GOP2 window RBLK to a candidate address and fire bank0 BAK_SEL bit14. */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#define RIU_PA 0x1F200000UL
int main(int argc, char **argv)
{
	unsigned long long addr; double secs; int fps=30; long i, n;
	volatile uint8_t *riu; int fd;
	if (argc < 3) { fprintf(stderr, "usage: %s <addr> <secs> [fps]\n", argv[0]); return 2; }
	addr = strtoull(argv[1], NULL, 0); secs = atof(argv[2]); if (argc > 3) fps = atoi(argv[3]);
	fd = open("/dev/mem", O_RDWR); if (fd < 0) { perror("open"); return 1; }
	riu = mmap(NULL, 0x80000, PROT_READ|PROT_WRITE, MAP_SHARED, fd, RIU_PA);
	if (riu == MAP_FAILED) { perror("mmap"); return 1; }
	*(volatile uint16_t *)(riu + 0x41208) = (uint16_t)(addr >> 16);
	n = (long)(secs * fps);
	for (i = 0; i < n; i++) {
		*(volatile uint16_t *)(riu + 0x41204) = (i & 1) ? 2 : 0;
		*(volatile uint16_t *)(riu + 0x405FC) = 0x4000; /* gop2 WR_ACK in bank0 */
		usleep(1000000 / fps);
	}
	printf("flipped gop2 to %#llx for %.1fs at %d fps\n", addr, secs, fps);
	return 0;
}
