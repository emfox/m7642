#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/ioctl.h>
#include <linux/fb.h>
int main(int argc, char **argv)
{
	unsigned int val = argc > 1 ? strtoul(argv[1], NULL, 0) : 0xffffffff;
	int fd = open("/dev/fb0", O_RDWR);
	struct fb_fix_screeninfo fi; struct fb_var_screeninfo vi;
	void *map; size_t n; unsigned int *p; size_t i;
	if (fd < 0) { perror("/dev/fb0"); return 1; }
	if (ioctl(fd, FBIOGET_FSCREENINFO, &fi) || ioctl(fd, FBIOGET_VSCREENINFO, &vi)) { perror("ioctl"); return 1; }
	n = fi.smem_len;
	map = mmap(NULL, n, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (map == MAP_FAILED) { perror("mmap"); return 1; }
	printf("fb0 %ux%u bpp=%u stride=%u smem_len=%zu val=%08x\n", vi.xres, vi.yres, vi.bits_per_pixel, fi.line_length, n, val);
	p = map;
	for (i = 0; i < n / 4; i++) p[i] = val;
	msync(map, n, MS_SYNC);
	return 0;
}
