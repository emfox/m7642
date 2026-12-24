/* bulk-test: drive the MT7663's bulk endpoint directly through usbfs.
 *
 * Why this exists: mt76's probe hangs this SoC on the *second* bulk URB handed
 * to the UHC, and every attempt to see why has been blocked because the box
 * dies with no output.  Bisecting inside mt76 means rebuilding a kernel module
 * for every guess.  usbfs gives the same hardware path -- claim the interface,
 * submit URBs, keep them pending -- from a userspace program, so a variant costs
 * a 2 s rebuild of this file instead of a kernel build.
 *
 * Scenarios ("bulk-test <n>", n from the kernel command line):
 *   1  one URB, reaped or still pending, then report
 *   2  two URBs on the same endpoint, back to back   <- mt76's failing case
 *   3  two URBs, 1 s apart
 *   4  two URBs with the buffers chosen to straddle a page boundary
 *   5  two URBs with 8 KiB buffers
 *   6  three URBs
 *
 * Everything is logged to /dev/kmsg, so the usual dmesg read-back carries the
 * result: if the box survives, the log says how far it got; if it hangs, the
 * watchdog (m7642_wdt_ms) resets it and we know the scenario kills the bus.
 *
 * Build: aarch64-buildroot-linux-gnu-gcc -static -O2 -o bulk-test bulk-test.c
 */
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <linux/usbdevice_fs.h>
#include <linux/usb/ch9.h>

#define VENDOR  0x0e8d
#define PRODUCT 0x7663

static int kfd = -1;
static int g_intf;
static int g_ep_out = -1;   /* interface number the bulk endpoint belongs to */

static void logmsg(const char *fmt, ...)
{
	char buf[256];
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vsnprintf(buf, sizeof(buf), fmt, ap);
	va_end(ap);
	if (n > 0) {
		/* stderr too: on Android /bulk.log is not writable and kmsg may be
		 * denied, but adb captures stderr. */
		if (write(2, buf, n) < 0) { }
	}
	if (n > 0 && kfd >= 0) {
		if (write(kfd, buf, n) < 0) { }
	}
	/* Also to a file: printk ratelimiting swallowed 13-16 of these lines
	 * exactly when they mattered (measured 2026-11-28), and /init copies
	 * this file onto the medium where nothing can drop it. */
	if (n > 0) {
		int f = open("/bulk.log", O_WRONLY | O_CREAT | O_APPEND, 0644);

		if (f >= 0) {
			if (write(f, buf, n) < 0) { }
			close(f);
		}
	}
}

/* sysfs prints USB ids in hex ("0e8d"), and strtol(..., 0) reads a leading 0
 * as "octal", so it parses "0e8d" as 0 and never matches.  That is why
 * find_device() always returned -1 and the bulk test never submitted a single
 * URB -- the "hang" reports from this path were the test bailing out, not the
 * controller falling over.  (Found 2026-11-28 by logging the child's own
 * /dev/kmsg lines to the medium.) */
static int read_sysfs_hex(const char *dir, const char *attr)
{
	char path[256], buf[64];
	int fd, n;

	snprintf(path, sizeof(path), "%s/%s", dir, attr);
	fd = open(path, O_RDONLY);
	if (fd < 0)
		return -1;
	n = read(fd, buf, sizeof(buf) - 1);
	close(fd);
	if (n <= 0)
		return -1;
	buf[n] = 0;
	return (int)strtol(buf, NULL, 16);
}

static int read_sysfs_int(const char *dir, const char *attr)
{
	char path[256], buf[64];
	int fd, n;

	snprintf(path, sizeof(path), "%s/%s", dir, attr);
	fd = open(path, O_RDONLY);
	if (fd < 0)
		return -1;
	n = read(fd, buf, sizeof(buf) - 1);
	close(fd);
	if (n <= 0)
		return -1;
	buf[n] = 0;
	return (int)strtol(buf, NULL, 0);
}

/* Find 0e8d:7663 in sysfs and return its /dev/bus/usb node plus the first bulk
 * IN endpoint address.  Returns the open fd, or -1. */
/*
 * Endpoints are not children of the device directory: they hang off the
 * *interface* directories (/sys/bus/usb/devices/1-1:1.0/ep_81), and sysfs does
 * not print them the way this code first assumed:
 *   - "type" is a *string* ("Bulk"), not a number, and
 *   - bEndpointAddress is printed in hex without a 0x prefix ("83").
 * Both were being read with strtol(), which turned "Bulk" into 0 and "83" into
 * 0x53, so no bulk endpoint was ever selected.  Take the address from the
 * directory name instead -- it is authoritative -- and compare "type" as a
 * string.
 */
static int scan_eps(const char *dir, int *ep)
{
	DIR *d = opendir(dir);
	struct dirent *de;

	if (!d)
		return 0;
	while ((de = readdir(d))) {
		char sub[320];

		if (!strncmp(de->d_name, "ep_", 3)) {
			char type[32] = "";
			int addr;
			int fd;

			snprintf(sub, sizeof(sub), "%s/%s", dir, de->d_name);
			fd = open(sub, O_RDONLY);
			if (fd >= 0) {
				char tp[64];
				int n;

				snprintf(tp, sizeof(tp), "%s/type", sub);
				close(fd);
				fd = open(tp, O_RDONLY);
				if (fd >= 0) {
					n = read(fd, type, sizeof(type) - 1);
					close(fd);
					if (n > 0) {
						type[n] = 0;
						if (strchr(type, '\n'))
							*strchr(type, '\n') = 0;
					}
				}
			}
			/* ep_83 -> 0x83 */
			addr = (int)strtol(de->d_name + 3, NULL, 16);
			logmsg("bulk-test: ep %s addr=0x%02x type=\"%s\"\n",
			       de->d_name, addr, type);
			if (!strcasecmp(type, "Bulk") && !(addr & 0x80) && g_ep_out < 0)
				g_ep_out = addr;
			if (!strcasecmp(type, "Bulk") && (addr & 0x80) && *ep < 0) {
				*ep = addr;
				/* remember which interface it belongs to */
				/* "1-1:1.2" -> interface 2 (atoi("1.2")
				 * would give 1, which is the wrong one) */
				{
					const char *c = strrchr(dir, ':');
					const char *dot = c ? strrchr(c, '.') : NULL;

					g_intf = dot ? atoi(dot + 1) : 0;
				}
			}
		} else if (strchr(de->d_name, ':') && *ep < 0) {
			snprintf(sub, sizeof(sub), "%s/%s", dir, de->d_name);
			scan_eps(sub, ep);
		}
	}
	closedir(d);
	return 0;
}

static int find_device(char *node, size_t nodesz, int *ep)
{
	DIR *d = opendir("/sys/bus/usb/devices");
	struct dirent *de;

	if (!d) {
		logmsg("bulk-test: opendir(/sys/bus/usb/devices) failed: errno=%d\n",
		       errno);
		return -1;
	}
	{
		int seen = 0;

		while ((de = readdir(d)))
			if (de->d_name[0] != '.')
				seen++;
		logmsg("bulk-test: %d entries under /sys/bus/usb/devices\n", seen);
		rewinddir(d);
	}
	while ((de = readdir(d))) {
		char dir[256], epdir[320];
		int vid, pid, bus, dev;
		DIR *ed;
		struct dirent *ee;

		if (de->d_name[0] == '.')
			continue;
		snprintf(dir, sizeof(dir), "/sys/bus/usb/devices/%s", de->d_name);
		vid = read_sysfs_hex(dir, "idVendor");
		pid = read_sysfs_hex(dir, "idProduct");
		if (vid != VENDOR || pid != PRODUCT) {
			if (strncmp(de->d_name, "usb", 3))
				logmsg("bulk-test: [%s] vid=%#x pid=%#x\n",
				       de->d_name, vid, pid);
			continue;
		}

		bus = read_sysfs_int(dir, "busnum");
		dev = read_sysfs_int(dir, "devnum");
		if (bus < 0 || dev < 0)
			break;
		snprintf(node, nodesz, "/dev/bus/usb/%03d/%03d", bus, dev);
		logmsg("bulk-test: found 0e8d:7663 at %s (bus %d dev %d)\n",
		       node, bus, dev);

		*ep = -1;
		scan_eps(dir, ep);
		closedir(d);
		return open(node, O_RDWR);
	}
	closedir(d);
	return -1;
}

static void *alloc_buf(size_t len, int straddle)
{
	void *p = mmap(NULL, len + 8192, PROT_READ | PROT_WRITE,
		       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);

	if (p == MAP_FAILED)
		return NULL;
	if (!straddle)
		return p;
	/* Place the buffer so that a 2 KiB transfer crosses a 4 KiB boundary,
	 * which forces qTD page-split handling in the HCD. */
	return (char *)p + 4096 - 1024;
}

static int submit(int fd, int ep, void *buf, size_t len, struct usbdevfs_urb *u,
		  int tag)
{
	int rc;

	memset(u, 0, sizeof(*u));
	u->type = USBDEVFS_URB_TYPE_BULK;
	u->endpoint = ep;
	u->buffer = buf;
	u->buffer_length = (unsigned int)len;
	u->usercontext = (void *)(intptr_t)tag;
	rc = ioctl(fd, USBDEVFS_SUBMITURB, u);
	logmsg("bulk-test: submit #%d ep=0x%02x len=%zu -> rc=%d errno=%d\n",
	       tag, ep, len, rc, rc ? errno : 0);
	return rc;
}

int main(int argc, char **argv)
{
	char node[64];
	int mode = argc > 1 ? atoi(argv[1]) : 2;
	int ep = -1, fd, rc;
	size_t len = 2048;
	int straddle = 0;
	void *buf;
	struct usbdevfs_urb u1, u2, u3;

	kfd = open("/dev/kmsg", O_WRONLY);
	logmsg("bulk-test: start mode %d\n", mode);

	fd = find_device(node, sizeof(node), &ep);
	if (fd < 0 || ep < 0) {
		/* Fall back to what this board always enumerates as: bus 1,
		 * device 2, bulk IN on endpoint 0x81.  The sysfs scan above is
		 * the fragile part (it depends on sysfs being populated and on
		 * parsing ids), and being unable to scan must not hide the
		 * experiment itself. */
		int bus, dev;

		logmsg("bulk-test: sysfs scan incomplete (fd=%d ep=%d)\n", fd, ep);
		if (ep < 0)
			ep = 0x81;
		if (fd < 0 && node[0] == '/') {
			fd = open(node, O_RDWR);
			logmsg("bulk-test: open %s -> fd=%d errno=%d\n",
			       node, fd, fd < 0 ? errno : 0);
		}
		{
			int bus, dev;

			for (bus = 1; bus <= 2 && fd < 0; bus++) {
				for (dev = 1; dev <= 8 && fd < 0; dev++) {
					snprintf(node, sizeof(node),
						 "/dev/bus/usb/%03d/%03d", bus, dev);
					fd = open(node, O_RDWR);
					logmsg("bulk-test: open %s -> fd=%d errno=%d\n",
					       node, fd, fd < 0 ? errno : 0);
				}
			}
		}
		if (fd < 0)
			return 1;
		logmsg("bulk-test: using %s ep=0x%02x\n", node, ep);
	}

	rc = ioctl(fd, USBDEVFS_CLAIMINTERFACE, &(int){ g_intf });
	logmsg("bulk-test: claim interface %d -> rc=%d errno=%d\n",
	       g_intf, rc, rc ? errno : 0);

	switch (mode) {
	case 3: len = 2048; break;
	case 4: straddle = 1; break;
	case 5: len = 8192; break;
	default: break;
	}
	buf = alloc_buf(len, straddle);
	if (!buf) {
		logmsg("bulk-test: no buffer\n");
		return 1;
	}
	logmsg("bulk-test: buffer %p len %zu straddle %d\n", buf, len, straddle);

	/*
	 * Direction test (mode 7 = bulk OUT, mode 8 = bulk IN).
	 *
	 * The firmware download that mt7663u does is bulk OUT, and bulk IN never
	 * completed either (reap -> EAGAIN).  If OUT also never completes, the
	 * problem is direction-independent and points at descriptor visibility
	 * (the MIU write-pipe hypothesis); if only IN hangs, it points at qTD
	 * token/PID handling instead.
	 */
	/*
	 * mode 9: staircase.  Bulk OUT of 512 already completes (status 0,
	 * actual 512), bulk IN never completes.  The firmware download that
	 * stalls uses far bigger buffers, so sweep sizes in both directions:
	 *   OUT 512 / 4096 / 16384, then IN 64 / 512.
	 */
	if (mode == 9) {
		/*
		 * Order matters: run the IN test *first* (nothing else has
		 * failed yet), then an ascending OUT sweep, then 1024 again.
		 * If the second 1024 fails, one failure poisons the endpoint and
		 * every later result is about the poison, not about the size.
		 */
		static const struct { int in; int out; size_t len; } step[] = {
			{ 1, 0, 64 },   { 0, 1, 1024 }, { 0, 1, 1536 },
			{ 0, 1, 2048 }, { 0, 1, 1024 }, { 1, 0, 512 },
		};
		int i;

		for (i = 0; i < (int)(sizeof(step) / sizeof(step[0])); i++) {
			struct usbdevfs_urb *done = NULL;
			size_t sz = step[i].len;
			void *b = alloc_buf(sz, 0);
			int ep_use = step[i].in ? ep : (g_ep_out >= 0 ? g_ep_out : 0x04);
			int r;

			if (!b)
				break;
			memset(b, 0x5a, sz);
			submit(fd, ep_use, b, sz, &u1, 1);
			usleep(3000 * 1000);
			r = ioctl(fd, USBDEVFS_REAPURBNDELAY, &done);
			logmsg("bulk-test: #%d %s %zu -> reap rc=%d errno=%d status=%d actual=%d\n",
			       i, step[i].in ? "IN " : "OUT", sz, r,
			       r < 0 ? errno : 0, done ? done->status : -999,
			       done ? (int)done->actual_length : -1);
		}
		return 0;
	}

	if (mode == 7 || mode == 8) {
		struct usbdevfs_urb *done = NULL;
		int use_ep = (mode == 7) ? (g_ep_out >= 0 ? g_ep_out : 0x04) : ep;
		int i;

		len = 512;
		buf = alloc_buf(len, 0);
		logmsg("bulk-test: dir test mode %d ep=0x%02x len=%zu\n",
		       mode, use_ep, len);
		if (!buf)
			return 1;
		submit(fd, use_ep, buf, len, &u1, 1);
		sleep(2);
		for (i = 0; i < 3; i++) {
			int r = ioctl(fd, USBDEVFS_REAPURBNDELAY, &done);

			if (r < 0) {
				logmsg("bulk-test: dir test reap %d -> errno=%d\n",
				       i, errno);
				break;
			}
			logmsg("bulk-test: dir test reap %d status=%d actual=%d\n",
			       i, done ? done->status : -999,
			       done ? (int)done->actual_length : -1);
			done = NULL;
		}
		logmsg("bulk-test: dir test done mode %d\n", mode);
		return 0;
	}

	if (mode == 1) {
		submit(fd, ep, buf, len, &u1, 1);
		sleep(2);
		logmsg("bulk-test: mode 1 done, survived one URB\n");
		return 0;
	}

	if (mode == 6) {
		submit(fd, ep, buf, len, &u1, 1);
		submit(fd, ep, buf, len, &u2, 2);
		submit(fd, ep, buf, len, &u3, 3);
		sleep(2);
		logmsg("bulk-test: mode 6 done, survived three URBs\n");
		return 0;
	}

	submit(fd, ep, buf, len, &u1, 1);
	if (mode == 3) {
		logmsg("bulk-test: sleeping 1 s before the second URB\n");
		sleep(1);
	}
	submit(fd, ep, buf, len, &u2, 2);
	logmsg("bulk-test: two URBs submitted, mode %d survived the submit\n", mode);

	sleep(2);
	logmsg("bulk-test: still alive 2 s after the second submit\n");

	/* Did they actually complete?  Submission succeeding proves almost
	 * nothing (the HCD can accept a URB into a queue that never moves);
	 * this is the part that says whether bulk transfers work. */
	{
		int i;

		for (i = 0; i < 2; i++) {
			struct usbdevfs_urb *done = NULL;
			int r = ioctl(fd, USBDEVFS_REAPURBNDELAY, &done);

			if (r < 0) {
				logmsg("bulk-test: reap %d -> errno=%d\n", i, errno);
				break;
			}
			logmsg("bulk-test: reap %d tag=%d status=%d actual=%d\n",
			       i, (int)(intptr_t)(done ? done->usercontext : 0),
			       done ? done->status : -999,
			       done ? (int)done->actual_length : -1);
		}
	}
	return 0;
}
