// SPDX-License-Identifier: GPL-2.0
/*
 * base005-ns -- the "no storage" baseline.
 *
 * Purpose: a boot that reaches an ssh shell WITHOUT any storage driver built in,
 * so storage-related code (a host driver, a filesystem, anything that depends on
 * one) can be insmod'ed and poked at from a network shell instead of from a
 * crash.  Nothing here mounts a root filesystem and nothing here talks to
 * mmcblk: CONFIG_MMC_MSTAR_MCI and CONFIG_MMC_MSTAR_FCIE are both off, so
 * /dev/mmcblk* does not exist and that is the point, not a regression.
 *
 * The chain this image proves, in order:
 *
 *   devtmpfs -> /dev/kmsg -> proc/sys/tmp/devpts -> eth0 netdev -> carrier
 *   -> default route -> dropbear on :22 -> idle
 *
 * Observation:
 *   - ssh + dmesg while it lives (the primary channel),
 *   - the kernel beacon's reset-surviving copy at 0x23090000 if it dies,
 *   - the hardware watchdog, armed from /init, to bring the box back by itself.
 *     The eMMC black box does NOT exist here (no driver to write it), so no
 *     ladder record survives a reset; that is why every step is also in dmesg.
 *
 * dropbear is a STATIC binary and the login files are baked in, so this
 * initramfs needs nothing from outside the image.
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <glob.h>
#include <net/if.h>
#include <net/route.h>
#include <netinet/in.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define DEFAULT_IP	"192.168.10.61"
#define DEFAULT_PREFIX	24
#define DEFAULT_GATEWAY	"192.168.10.1"

#define BB_DEV		"/dev/mmcblk0p12"	/* MCI's dtb partition */

/* ======================================================================== *
 * The black box: userspace speaks, the kernel writes the medium.
 *
 * /dev/kmsg does not exist until devtmpfs is mounted, so the very first
 * record is emitted right after that mount -- that is why "init up" is not the
 * literal first instruction.  Nothing here opens mmcblk0p12: two writers on
 * one partition is the arrangement that broke in 2026-12 (the kernel side
 * already trips "scheduling while atomic" in its own write path, and this side
 * had gone silent on the medium since boot 588 while its records were all in
 * dmesg).
 *
 * The kernel side keeps only lines that contain "m7642: bb[" and are not the
 * text class, so the format below is load-bearing, not cosmetic.
 * ======================================================================== */
static int bb_fd = -1;

static void bb_open(void)
{
	if (bb_fd >= 0)
		return;
	bb_fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);
}

static void bb_log(char tag, const char *fmt, ...)
{
	char m[480];
	va_list ap;
	int n, l;

	bb_open();
	if (bb_fd < 0)
		return;

	/* "bb[0/0]": in kmsg-only mode userspace has no boot counter; the kernel
	 * stamps every record it writes with its own. */
	n = snprintf(m, sizeof(m), "m7642: bb[0/0]%c: ", tag);
	if (n < 0 || n >= (int)sizeof(m))
		return;
	va_start(ap, fmt);
	l = vsnprintf(m + n, sizeof(m) - n, fmt, ap);
	va_end(ap);
	if (l < 0)
		return;
	n += l;
	if (n > (int)sizeof(m) - 2)
		n = (int)sizeof(m) - 2;
	m[n++] = '\n';
	if (write(bb_fd, m, (size_t)n) < 0) { }
}

#define BB_STEP(...)	bb_log('S', __VA_ARGS__)
#define BB_DONE(...)	bb_log('R', __VA_ARGS__)

/* ======================================================================== */

/*
 * wait_path: /init runs at ~0.72 s, the eMMC is not probed until ~1.8 s and the
 * emac netdev appears even later -- so both "is p12 there" and "is eth0 there"
 * have to be waited for.  A stat() on a devtmpfs/sysfs node is metadata only:
 * it touches no medium.
 */
static int wait_path(const char *path, int budget_ms)
{
	int waited;

	for (waited = 0; waited < budget_ms; waited += 100) {
		struct stat st;

		if (stat(path, &st) == 0)
			return waited;
		usleep(100 * 1000);
	}
	return -1;
}

static void ensure_mount(const char *src, const char *tgt, const char *type)
{
	if (mount(src, tgt, type, 0, NULL) != 0 && errno != EBUSY)
		bb_log('R', "mount %s: errno=%d", tgt, errno);
}

/*
 * Watchdog: "who presses the reset button" when this image wedges.
 *
 * Armed from userspace, not from bootargs (m7642_kwdt_ms) on purpose: that
 * would mean editing the board DTS, and this workspace is meant to differ from
 * base005 in exactly one file (/init) plus the bootargs-free dropbear payload.
 *
 * The gap that leaves is 0..0.72 s, before /init runs.  Everything that can
 * plausibly hang here -- MCI at ~1.8 s, the emac probe at ~20 s because
 * base005 sets m7642_emac_late, dropbear later -- happens after this call, so
 * it is covered.
 *
 * Register map is the vendor's (see vendor-wdt-xiu.md and base005 init.c):
 * RIU 0x1f006000, +0x10/+0x14 timeout low/high in 12 MHz ticks, +0x00 load.
 */
#define WDT_PA		0x1f006000UL
#define WDT_TICKS_PER_MS 12000u

static void *map_pa(unsigned long pa, size_t len)
{
	void *m;
	int f = open("/dev/mem", O_RDWR | O_SYNC);

	if (f < 0)
		return NULL;
	m = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, f, (off_t)pa);
	close(f);
	return m == MAP_FAILED ? NULL : m;
}

static void wdt_set(uint32_t ms)
{
	volatile uint16_t *w = map_pa(WDT_PA, 0x1000);
	uint32_t ticks = ms * WDT_TICKS_PER_MS;

	if (!w)
		return;
	if (!ms) {
		/* Disarm: zero the deadline and do NOT touch the load register --
		 * loading a counter with a zero timeout can fire immediately
		 * (base005 disarms the same way, init.c:231-238). */
		w[0x10 / 2] = 0;
		w[0x14 / 2] = 0;
		return;
	}
	w[0x08 / 2] = 1;			/* clear "last reset was the WDT" */
	w[0x10 / 2] = (uint16_t)(ticks & 0xffff);
	w[0x14 / 2] = (uint16_t)(ticks >> 16);
	w[0x00 / 2] = 1;			/* load the counter, never kick */
}

static char *cmdline_get(const char *key)
{
	static char line[1024];
	static char val[128];
	char *p;
	int fd;
	ssize_t n;
	size_t kl = strlen(key);

	fd = open("/proc/cmdline", O_RDONLY);
	if (fd < 0)
		return NULL;
	n = read(fd, line, sizeof(line) - 1);
	close(fd);
	if (n <= 0)
		return NULL;
	line[n] = 0;

	for (p = line; (p = strstr(p, key)); p++) {
		if (p != line && p[-1] != ' ')
			continue;
		if (p[kl] != '=')
			continue;
		p += kl + 1;
		n = strcspn(p, " \n");
		if ((size_t)n >= sizeof(val))
			n = sizeof(val) - 1;
		memcpy(val, p, n);
		val[n] = 0;
		return val;
	}
	return NULL;
}

static int if_carrier(const char *ifname)
{
	struct ifreq ifr;
	int fd, up = 0;

	fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0)
		return 0;
	memset(&ifr, 0, sizeof(ifr));
	strncpy(ifr.ifr_name, ifname, IFNAMSIZ - 1);
	if (ioctl(fd, SIOCGIFFLAGS, &ifr) == 0)
		up = !!(ifr.ifr_flags & IFF_RUNNING);
	close(fd);
	return up;
}

/* if_up: SIOCSIFADDR + SIOCSIFNETMASK + SIOCSIFFLAGS in one pass, then poll
 * carrier.  Returns 0 on success, and reports every ioctl that failed so the
 * record says which of the three died. */
static int if_up(const char *ifname, const char *addr, int prefix)
{
	struct ifreq ifr;
	struct sockaddr_in *sin;
	uint32_t mask;
	int fd, rc = 0;

	fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0) {
		BB_DONE("if_up: socket errno=%d", errno);
		return -1;
	}

	memset(&ifr, 0, sizeof(ifr));
	strncpy(ifr.ifr_name, ifname, IFNAMSIZ - 1);
	if (ioctl(fd, SIOCGIFINDEX, &ifr) != 0) {
		BB_DONE("if_up: %s absent errno=%d", ifname, errno);
		close(fd);
		return -1;
	}

	sin = (struct sockaddr_in *)&ifr.ifr_addr;
	sin->sin_family = AF_INET;
	if (inet_pton(AF_INET, addr, &sin->sin_addr) != 1) {
		BB_DONE("if_up: bad address %s", addr);
		close(fd);
		return -1;
	}
	if (ioctl(fd, SIOCSIFADDR, &ifr) != 0) {
		BB_DONE("if_up: SIOCSIFADDR errno=%d", errno);
		rc = -1;
	}

	if (prefix > 0 && prefix <= 32) {
		mask = prefix == 32 ? 0xffffffffu
				    : htonl(~((1u << (32 - prefix)) - 1));
		memset(&ifr.ifr_netmask, 0, sizeof(ifr.ifr_netmask));
		sin = (struct sockaddr_in *)&ifr.ifr_netmask;
		sin->sin_family = AF_INET;
		sin->sin_addr.s_addr = mask;
		if (ioctl(fd, SIOCSIFNETMASK, &ifr) != 0) {
			BB_DONE("if_up: SIOCSIFNETMASK errno=%d", errno);
			rc = -1;
		}
	}

	memset(&ifr, 0, sizeof(ifr));
	strncpy(ifr.ifr_name, ifname, IFNAMSIZ - 1);
	if (ioctl(fd, SIOCGIFFLAGS, &ifr) == 0) {
		ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
		if (ioctl(fd, SIOCSIFFLAGS, &ifr) != 0) {
			BB_DONE("if_up: SIOCSIFFLAGS errno=%d", errno);
			rc = -1;
		}
	} else {
		BB_DONE("if_up: SIOCGIFFLAGS errno=%d", errno);
		rc = -1;
	}
	close(fd);
	return rc;
}

/* A listener on :22 is the difference between "dropbear never started" and
 * "dropbear is fine, the network above IP is not". */
/* add_default_route: install the default route for outbound traffic.  The
 * connected /24 route comes from SIOCSIFADDR; without this, only local-subnet
 * peers are reachable and remote/NAT paths that need a reply to another
 * network time out.  m7642_gw= overrides the default gateway. */
static int add_default_route(const char *ifname, const char *gw)
{
	struct rtentry rt;
	struct sockaddr_in *sin;
	int fd, rc = 0;

	fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0) {
		BB_DONE("route: socket errno=%d", errno);
		return -1;
	}
	memset(&rt, 0, sizeof(rt));
	sin = (struct sockaddr_in *)&rt.rt_dst;
	sin->sin_family = AF_INET;
	sin->sin_addr.s_addr = htonl(INADDR_ANY);
	sin = (struct sockaddr_in *)&rt.rt_genmask;
	sin->sin_family = AF_INET;
	sin->sin_addr.s_addr = htonl(INADDR_ANY);
	sin = (struct sockaddr_in *)&rt.rt_gateway;
	sin->sin_family = AF_INET;
	if (inet_pton(AF_INET, gw, &sin->sin_addr) != 1) {
		BB_DONE("route: bad gateway %s", gw);
		close(fd);
		return -1;
	}
	rt.rt_flags = RTF_UP | RTF_GATEWAY;
	rt.rt_dev = (char *)ifname;
	if (ioctl(fd, SIOCADDRT, &rt) != 0 && errno != EEXIST) {
		BB_DONE("route: SIOCADDRT via %s errno=%d", gw, errno);
		rc = -1;
	}
	close(fd);
	return rc;
}

static uint32_t now_ms(void)
{
	struct timespec ts;

	if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0)
		return 0;
	return (uint32_t)(ts.tv_sec * 1000u + ts.tv_nsec / 1000000u);
}

/* sys_read: read a one-value sysfs/procfs file, strip the trailing newline.
 * Returns the value length, or -1.  Used for mac/carrier/speed, which is the
 * same source the Debian bring-up reads -- the ioctl flags are not enough. */
static int sys_read(const char *path, char *buf, size_t n)
{
	int f = open(path, O_RDONLY);
	ssize_t l;

	if (f < 0)
		return -1;
	l = read(f, buf, n - 1);
	close(f);
	if (l <= 0) {
		buf[0] = 0;
		return -1;
	}
	while (l > 0 && (buf[l - 1] == '\n' || buf[l - 1] == '\r'))
		buf[--l] = 0;
	return (int)l;
}

static int if_is_up(const char *ifname)
{
	struct ifreq ifr;
	int fd, up = 0;

	fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0)
		return 0;
	memset(&ifr, 0, sizeof(ifr));
	strncpy(ifr.ifr_name, ifname, IFNAMSIZ - 1);
	if (ioctl(fd, SIOCGIFFLAGS, &ifr) == 0)
		up = !!(ifr.ifr_flags & IFF_UP);
	close(fd);
	return up;
}

static int listening_22(void)
{
	static const char *const files[] = { "/proc/net/tcp", "/proc/net/tcp6" };
	unsigned int i;

	for (i = 0; i < sizeof(files) / sizeof(files[0]); i++) {
		char buf[8192];
		ssize_t n;
		int f = open(files[i], O_RDONLY);
		char *p;

		if (f < 0)
			continue;
		n = read(f, buf, sizeof(buf) - 1);
		close(f);
		if (n <= 0)
			continue;
		buf[n] = 0;
		for (p = buf; (p = strstr(p, ":0016")); p += 5)
			if (strstr(p, " 0A"))
				return 1;
	}
	return 0;
}

int main(void)
{
	char *ip;
	const char *gw;
	int prefix = DEFAULT_PREFIX, ms, rc, pid, listen, waited, r;
	uint32_t t0;
	char mac[32] = "?", carrier_txt[16] = "?", spd[16] = "?";
	const char *ifname = "eth0";

	/* devtmpfs first: /dev/kmsg is the black box, nothing can be logged
	 * before it exists -- and NOT a second mount later (a stacked devtmpfs
	 * would hide /dev/mmcblk0p12, see base005 init.c:327). */
	ensure_mount("devtmpfs", "/dev", "devtmpfs");
	bb_open();

	BB_STEP("init up, pid=%d", (int)getpid());
	wdt_set(120000);
	BB_DONE("watchdog armed 120 s (disarmed once a listener exists)");

	ensure_mount("proc", "/proc", "proc");
	ensure_mount("sysfs", "/sys", "sysfs");
	ensure_mount("tmpfs", "/tmp", "tmpfs");
	mkdir("/dev/pts", 0755);
	mkdir("/run", 0755);
	ensure_mount("devpts", "/dev/pts", "devpts");
	BB_DONE("mounts ok: devtmpfs proc sys tmp devpts");

	/*
	 * 1. Storage is absent BY DESIGN in this baseline: no MCI, no FCIE, so no
	 * /dev/mmcblk*.  Record it once so nobody reads the later absence of block
	 * devices as a fault, and so a log from this image is self-describing.
	 */
	if (access("/dev/mmcblk0", F_OK) == 0)
		BB_DONE("no-storage image, but /dev/mmcblk0 exists -- unexpected");
	else
		BB_DONE("no-storage baseline: /dev/mmcblk* absent by design (MCI=n, FCIE=n)");

	/* 2. emac netdev -- the vendor driver is built in (CONFIG_MSTAR_EMAC=y),
	 * but base005's bootargs carry m7642_emac_late, which DEFERS the probe by
	 * 20 s (mdrv_emac_v3.c:5166-5171).  Expected arrival ~20 000 ms. */
	t0 = now_ms();
	ms = wait_path("/sys/class/net/eth0", 40000);
	BB_DONE("eth0 netdev after %d ms (rc=%d)", ms < 0 ? -1 : ms, ms >= 0);
	if (ms < 0) {
		BB_STEP("idle without eth0, waiting for ssh (which cannot work)");
		for (;;)
			sleep(60);
	}
	sys_read("/sys/class/net/eth0/address", mac, sizeof(mac));
	BB_DONE("eth0 mac=%s", mac);

	/* 3. Settle BEFORE touching the interface.
	 *
	 * This is not a guess: the Debian bring-up that works
	 * (baseline/base005/rootfs-overlay/etc/init.d/m7642-net) says in so many
	 * words that bringing the netdev up the instant it appeared left
	 * NO-CARRIER for 30 s and *never recovered* (their boot 660), while
	 * touching it ~10 s later got LOWER_UP straight away.  The vendor emac's
	 * own link setup races ours.  This run's predecessor did exactly the
	 * forbidden thing and measured carrier=0 for 15 s -- that was the bug. */
	BB_STEP("settle 10 s before touching %s", ifname);
	sleep(10);

	ip = cmdline_get("m7642_ip");
	if (!ip)
		ip = DEFAULT_IP;
	prefix = DEFAULT_PREFIX;
	{
		char *pfx = cmdline_get("m7642_prefix");

		if (pfx)
			prefix = atoi(pfx);
	}

	BB_STEP("before if_up %s %s/%d", ifname, ip, prefix);
	t0 = now_ms();
	rc = if_up(ifname, ip, prefix);
	/* `ip link set up` alone once left the interface DOWN; the SIOCSIFFLAGS
	 * path is the one that works, but retry until IFF_UP really sticks. */
	for (r = 0; r < 50 && !if_is_up(ifname); r++) {
		usleep(200 * 1000);
		if_up(ifname, NULL, 0);
	}
	BB_DONE("if_up rc=%d after %d ms, IFF_UP=%d (retries=%d)",
		rc, (int)(now_ms() - t0), if_is_up(ifname), r);

	/* 4. carrier: autoneg has to finish after the link is up; the Debian
	 * script allows 30 s for exactly this. */
	t0 = now_ms();
	for (waited = 0; waited < 30000 && !if_carrier(ifname); waited += 100)
		usleep(100 * 1000);
	sys_read("/sys/class/net/eth0/carrier", carrier_txt, sizeof(carrier_txt));
	sys_read("/sys/class/net/eth0/speed", spd, sizeof(spd));
	BB_DONE("carrier=%d after %d ms (carrier file=%s speed=%s)",
		if_carrier(ifname), (int)(now_ms() - t0),
		carrier_txt, spd);

	gw = cmdline_get("m7642_gw");
	if (!gw)
		gw = DEFAULT_GATEWAY;
	BB_STEP("before default route via %s", gw);
	rc = add_default_route(ifname, gw);
	BB_DONE("default route via %s rc=%d", gw, rc);

	/* 5. dropbear.  Its own diagnostics go to /dev/kmsg through sshd.sh, so a
	 * bind failure is visible in the same two channels as these records. */
	BB_STEP("before sshd");
	pid = fork();
	if (pid == 0) {
		execl("/bin/sh", "sh", "/etc/m7642/sshd.sh", (char *)NULL);
		BB_DONE("sshd: execl failed errno=%d", errno);
		_exit(127);
	}
	if (pid < 0) {
		BB_DONE("sshd: fork failed errno=%d", errno);
	} else {
		BB_DONE("sshd forked pid=%d", pid);
	}

	sleep(1);
	listen = listening_22();
	BB_DONE("sshd listening=%d (1 = :22 bound)", listen);
	if (listen) {
		/* Someone can log in: keep the box alive so the session is usable. */
		wdt_set(0);
		BB_DONE("watchdog disarmed (ssh is reachable)");
	} else {
		/* Nobody can log in: let the dog bring the box back by itself, so the
		 * p12 ring and the DRAM page can be read without a power cycle. */
		BB_DONE("no listener: watchdog still armed 120 s from init up, expect a reset");
	}

	BB_DONE("ladder complete: carrier=%d listen=%d", if_carrier(ifname), listen);

	/* What a human is going to insmod: glob it rather than hardcoding the
	 * kernel release, which changes with every build. */
	{
		glob_t g;
		char pat[] = "/lib/modules/*/*.ko";
		unsigned int i;

		if (glob(pat, 0, NULL, &g) == 0) {
			BB_DONE("modules shipped: %d", (int)g.gl_pathc);
			for (i = 0; i < g.gl_pathc && i < 8; i++)
				BB_STEP("module: %s", g.gl_pathv[i]);
			globfree(&g);
		} else {
			BB_DONE("modules shipped: NONE (glob failed)");
		}
	}

	/*
	 * Bring up the boot-visible GOP automatically.  The driver selects
	 * GOP0 on the recovery path and GOP2 on the normal path.  With
	 * console=tty0 in the DTB this turns the simplefb into a standard
	 * framebuffer console on both paths.
	 */
	if (access("/dev/dri/card0", F_OK) == 0) {
		BB_DONE("DRM card present; skipping mstar-gflip insmod");
	} else {
		glob_t g;

		if (glob("/lib/modules/*/mstar-gflip.ko", 0, NULL, &g) == 0) {
			if (g.gl_pathc > 0) {
				pid = fork();
				if (pid == 0) {
					execl("/bin/busybox", "busybox", "insmod",
					      g.gl_pathv[0], "enable=1",
					      "flips_per_sec=0", (char *)NULL);
					_exit(127);
				}
				if (pid > 0) {
					int status;

					if (waitpid(pid, &status, 0) == pid)
						BB_DONE("mstar-gflip loaded status=%d",
							WIFEXITED(status) ?
							WEXITSTATUS(status) : -1);
					else
						BB_DONE("waitpid(mstar-gflip) failed errno=%d",
							errno);
				} else {
					BB_DONE("fork(mstar-gflip) failed errno=%d",
						errno);
				}
			} else {
				BB_DONE("mstar-gflip module not found");
			}
			globfree(&g);
		} else {
			BB_DONE("mstar-gflip glob failed");
		}
	}

	/* Give fbcon a deterministic marker on the TV, independent of wherever
	 * the kernel printk console ends up. */
	{
		int fd = open("/dev/tty1", O_WRONLY | O_NOCTTY);

		if (fd >= 0) {
			static const char banner[] =
				"\r\nM7642 fbcon display ready\r\n";
			ssize_t wr = write(fd, banner, sizeof(banner) - 1);

			(void)wr;
			close(fd);
		}
	}

	/* Nothing may print after this: the DRAM page only keeps the last 8 KiB
	 * of dmesg, and those lines are the ones worth keeping. */
	BB_STEP("idle, waiting for ssh");
	for (;;)
		sleep(60);
	return 0;
}
