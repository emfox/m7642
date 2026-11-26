/* Baseline /init: dump our kernel's dmesg to PA 0x23082000, record the length in
 * the report page at 0x23081000 (offset 0x20), then SysRq-crash so the panic
 * probe hands over to the factory kernel.  Mirrors the 2026-11-25 05:23 image
 * (report ver=3) whose dmesg we read back on 2026-11-26. */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/syscall.h>
#include <unistd.h>

#define REPORT_PA 0x23081000UL
#define LOG_PA    0x23082000UL
#define LOG_MAX   0x10000

struct report {
	uint32_t magic, ver;
	uint8_t  pad[0x18];
	uint32_t len;		/* offset 0x20: dmesg length at LOG_PA */
};

static void *map_pa(unsigned long pa, size_t len)
{
	int fd = open("/dev/mem", O_RDWR | O_SYNC);
	if (fd < 0) return NULL;
	void *p = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, pa);
	close(fd);
	return p == MAP_FAILED ? NULL : p;
}

/* Load one module with init_module(2); log the result to the kernel log. */
static void load_mod_args(const char *path, const char *args);

static void load_mod(const char *path)
{
	load_mod_args(path, "");
}

static void load_mod_args(const char *path, const char *args)
{
	static char buf[4 << 20];
	struct { int rc; } r;
	int f = open(path, O_RDONLY);
	ssize_t n;

	if (f < 0) {
		{
			int k = open("/dev/kmsg", O_WRONLY);
			if (k >= 0) {
				char m[128];
				int l = 0;

				l += (int)strlen(path);
				(void)l;
				snprintf(m, sizeof(m), "m7642: insmod %s: open failed\n", path);
				if (write(k, m, strlen(m)) < 0) { }
				close(k);
			}
		}
		return;
	}
	n = read(f, buf, sizeof(buf));
	close(f);
	r.rc = (n > 0) ? (int)syscall(SYS_init_module, buf, (unsigned long)n, args) : -1;
	{
		int k = open("/dev/kmsg", O_WRONLY);
		if (k >= 0) {
			char m[160];
			int l = snprintf(m, sizeof(m), "m7642: insmod %s: %d\n", path, r.rc);
			if (write(k, m, l) < 0) { }
			close(k);
		}
	}
}

int main(void)
{
	static struct report r;
	static char buf[LOG_MAX];
	long n;

	mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
	mount("proc", "/proc", "proc", 0, NULL);
	mount("sysfs", "/sys", "sysfs", 0, NULL);

	/* EHCI enumeration (and the mt76x3 firmware load) happens after our own
	 * initcalls; without this the dumped log stops before the port is probed.
	 * 10 s, so that a stalled control transfer and its retries (each ~1 s)
	 * are in the log too.  Override with m7642_init_sleep=N on the kernel
	 * command line: a kernel that hangs later than that leaves nothing to
	 * read back, so a short window is the only way to catch it. */
	long sleep_ms = 10000;
	{
		int f = open("/proc/cmdline", O_RDONLY);
		char cb[512];
		ssize_t cn;

		if (f >= 0) {
			cn = read(f, cb, sizeof(cb) - 1);
			close(f);
			if (cn > 0) {
				char *p;

				cb[cn] = 0;
				p = strstr(cb, "m7642_init_sleep_ms=");
				if (p)
					sleep_ms = atol(p + 20);
			}
		}
	}
	/*
	 * m7642_paint: fill the whole scan-out buffer with a solid colour, then
	 * sit.  If the panel shows it, the framebuffer we write is the one being
	 * scanned (the bootloader's logo is not a separate layer); if not, the
	 * "read the screen" channel does not exist on this box.
	 */
	{
		int f = open("/proc/cmdline", O_RDONLY);
		char cb[512];
		ssize_t cn;

		if (f >= 0) {
			cn = read(f, cb, sizeof(cb) - 1);
			close(f);
			if (cn > 0 && strstr(cb, "m7642_load_mods")) {
				int limit = 99;
				char *q = cn > 0 ? strstr(cb, "m7642_mods=") : NULL;

				if (q)
					limit = atoi(q + 11);
				static const char *mods[] = {
					"/lib/modules/libarc4.ko",
					"/lib/modules/cfg80211.ko",
					"/lib/modules/mac80211.ko",
					"/lib/modules/mt76.ko",
					"/lib/modules/mt76-usb.ko",
					"/lib/modules/mt76-connac-lib.ko",
					"/lib/modules/mt7615-common.ko",
					"/lib/modules/mt7663-usb-sdio-common.ko",
					"/lib/modules/mt7663u.ko",
				};
				unsigned int i;

				int nm = (int)(sizeof(mods) / sizeof(mods[0]));
				int fork_last = strstr(cb, "m7642_fork_last") != NULL;

				if (limit > nm)
					limit = nm;
				for (i = 0; i < (unsigned int)(fork_last ? limit - 1 : limit); i++)
					load_mod(mods[i]);
				/*
				 * m7642_fork_last: load the last module from a child and
				 * give it a few seconds, so that a probe that hangs still
				 * leaves its prints in the log before we dump and panic.
				 */
				if (fork_last && limit > 0) {
					if (fork() == 0) {
						char *a = strstr(cb, "m7642_mod_args=");
						char abuf[128];

						abuf[0] = 0;
						if (a) {
							int j = 0;

							a += 15;
							while (*a && *a != ' ' && j < 120)
								abuf[j++] = *a++;
							abuf[j] = 0;
						}
						load_mod_args(mods[limit - 1], abuf);
						for (;;)
							pause();
					}
					usleep(4000 * 1000);
				}
			}
			if (cn > 0 && strstr(cb, "m7642_paint")) {
				void *fb = map_pa(0x2d100000UL, 0x7e9000UL);

				if (fb) {
					int i;

					for (i = 0; i < 0x7e9000 / 4; i++)
						((uint32_t *)fb)[i] = 0x0000ff00;
					msync(fb, 0x7e9000, MS_SYNC);
				}
			}
		}
	}
	if (sleep_ms > 0)
		usleep(sleep_ms * 1000);

	memset(&r, 0, sizeof(r));
	r.magic = 0x4d373634;	/* "M764" */
	r.ver = 3;

	n = syscall(SYS_syslog, 3 /* READ_ALL */, buf, sizeof(buf) - 1);
	if (n < 0) n = 0;
	r.len = n;

	void *logp = map_pa(LOG_PA, LOG_MAX);
	if (logp && n) { memcpy(logp, buf, n); msync(logp, LOG_MAX, MS_SYNC); }

	void *repp = map_pa(REPORT_PA, 0x1000);
	if (repp) { memcpy(repp, &r, sizeof(r)); msync(repp, 0x1000, MS_SYNC); }

	int k = open("/proc/sysrq-trigger", O_WRONLY);
	if (k >= 0) { if (write(k, "c", 1) < 0) {} close(k); }

	for (;;) pause();
}
