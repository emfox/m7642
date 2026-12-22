#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#define RIU_PA 0x1F200000UL
int main(int argc, char **argv)
{
	unsigned long start = argc > 1 ? strtoul(argv[1], NULL, 0) : 0x1f260000UL;
	unsigned long end = argc > 2 ? strtoul(argv[2], NULL, 0) : 0x1f268000UL;
	int fd = open("/dev/mem", O_RDONLY);
	volatile uint8_t *riu;
	unsigned long a;
	if (fd < 0) { perror("open /dev/mem"); return 1; }
	riu = mmap(NULL, 0x80000, PROT_READ, MAP_SHARED, fd, RIU_PA);
	if (riu == MAP_FAILED) { perror("mmap"); return 1; }
	for (a = start; a < end; a += 4) {
		uint16_t v = *(volatile uint16_t *)(riu + (a - RIU_PA));
		if (v) printf("0x%08lx  0x%04x\n", a, v);
	}
	return 0;
}
