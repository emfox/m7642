/*
 * riu-read-and.c -- read a few RIU registers from Android userspace.
 *
 * Why: getting Android's runtime value for the SC source-select bytes requires
 * a channel, and the LD_PRELOAD one is broken (see DISPLAY-OPTIONS / flow 48.4).
 * /dev/miomap lets the vendor map physical addresses as VAs, so a plain static
 * binary running as root is enough -- no libutopia, no injection.
 *
 * Safety order: the documented-safe windows are read first, the two
 * "read it and the bus may hang" bytes last, so a hang still leaves the safe
 * data on stdout.
 */
#include <stdio.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>
#include <sys/mman.h>

#define PA_BASE   0x1F200000UL
#define PA_LEN    0x0100000UL        /* 1 MiB: covers 0x1F20xxxx .. 0x1F2FFFFF */

static volatile uint8_t *riu;

static void rd32(const char *what, unsigned long off)
{
	printf("%-34s [0x%08lx] = 0x%08x\n", what, PA_BASE + off,
	       *(volatile uint32_t *)(riu + off));
}

static void rd16(const char *what, unsigned long off)
{
	printf("%-34s [0x%08lx] = 0x%04x  (byte 0x%02x)\n", what, PA_BASE + off,
	       *(volatile uint16_t *)(riu + off), *(volatile uint8_t *)(riu + off));
}

int main(void)
{
	int fd = open("/dev/miomap", O_RDWR);

	if (fd < 0) {
		fprintf(stderr, "open /dev/miomap: %s\n", strerror(errno));
		return 1;
	}
	riu = mmap((void *)PA_BASE, PA_LEN, PROT_READ | PROT_WRITE,
		   MAP_SHARED | MAP_FIXED, fd, 0);
	if (riu == MAP_FAILED) {
		fprintf(stderr, "mmap fixed at 0x%lx: %s\n", PA_BASE,
			strerror(errno));
		return 1;
	}
	printf("mapped 0x%lx..0x%lx at %p\n", PA_BASE, PA_BASE + PA_LEN,
	       (void *)riu);

	/* Documented-safe windows first. */
	rd16("GOP_MUX (0x2405F8 word 0x7e)",   0x0405F8);
	rd16("BANK_SEL (0x2405FC word 0x7f)",  0x0405FC);
	rd16("MUX_TRIGGER/EX (0x2405F0)",      0x0405F0);
	rd32("gop0 win0 CTRL0+addr",           0x040600);
	rd32("gop2 win0 CTRL0+addr",           0x041200);
	rd16("OSD enable 0x1F260018",          0x060018);
	rd16("SC win enable 0x1F264040",       0x064040);

	/* The two that may hang the bus: last. */
	fflush(stdout);
	rd16("ipmux 0x1F201754",               0x001754);
	rd16("mainwin ipmux 0x1F205C04",       0x005C04);
	printf("done\n");
	return 0;
}
