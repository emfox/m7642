/* Baseline /init: dump our kernel's dmesg to PA 0x23082000, record the length in
 * the report page at 0x23081000 (offset 0x20), then SysRq-crash so the panic
 * probe hands over to the factory kernel.  Mirrors the 2026-11-25 05:23 image
 * (report ver=3) whose dmesg we read back on 2026-11-26. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <stdint.h>
#include <stdarg.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <sys/mount.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <time.h>
#include <sys/ioctl.h>
#include <net/if.h>
#include <signal.h>
#include <dirent.h>
#include <sys/stat.h>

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

/* Append one line to the kernel log, so a later dmesg read-back shows it. */
static void kmsg(const char *fmt, ...)
{
	char m[160];
	va_list ap;
	int l, k;

	va_start(ap, fmt);
	l = vsnprintf(m, sizeof(m), fmt, ap);
	va_end(ap);
	if (l <= 0)
		return;
	k = open("/dev/kmsg", O_WRONLY);
	if (k >= 0) {
		if (write(k, m, l) < 0) { }
		close(k);
	}
}


/*
 * Display bring-up capture (2026-12-05).
 *
 * mboot lights the panel and paints the boot logo on its bootcmd road, and the
 * display engine's destination address has to be somewhere in the RIU page it
 * programs at 0x1f204000 (mboot's own code writes 64-bit values there as four
 * 16-bit halves; see notes/display-init.md).
 *
 * Landed in a page, not in dmesg: the printk ring only holds the last ~12 s here
 * (measured 2026-12-05: `dmesg | head` started at 11.9 s), so anything printed
 * at /init time is evicted long before ssh can read it.  The tail page of the
 * DTS debug channel (PA 0x230b1000, inside m7642-channel's reserved range and
 * reserved-but-mapped) is durable and readable later through /dev/mem.
 *
 * Userspace, not an early initcall on purpose: an early_initcall that touched
 * this page hung the box hard enough that mboot powered it off 30 s later.
 */
#define GOPSNAP_PA	0x230b1000UL
#define GOPSNAP_SRC	0x1f204000UL
#define GOPSNAP_LEN	0x1ff0UL

static void gop_snapshot(void)
{
	/*
	 * Only run when this image was built for the bootcmd road: that build
	 * carries m7642_gopsnap=1 in the DTB bootargs.  The earlier "is there a
	 * DTB at 0x23000000" test is not usable -- that page keeps a stale DTB
	 * from any previous bootcmd boot, so it reads true on the recovery road
	 * too, and reading the RIU page there wedged the box (2026-12-05 19:0x:
	 * /init never reached switch_root and mboot powered it off).
	 */
	{
		int f = open("/proc/cmdline", O_RDONLY);
		char cl[1024];
		ssize_t n = f >= 0 ? read(f, cl, sizeof(cl) - 1) : -1;

		if (f >= 0)
			close(f);
		if (n <= 0 || !memmem(cl, (size_t)n, "m7642_gopsnap=1", 15)) {
			kmsg("m7642: gopsnap: not this build, skipped\n");
			return;
		}
	}

	void *src = map_pa(GOPSNAP_SRC, 0x2000);
	void *dst = map_pa(GOPSNAP_PA, 0x1000);

	if (!src || !dst) {
		kmsg("m7642: gopsnap: map failed (src %p dst %p)\n", src, dst);
		return;
	}
	((uint32_t *)dst)[0] = 0x31445047;	/* "GPD1" */
	((uint32_t *)dst)[1] = GOPSNAP_LEN;
	((uint32_t *)dst)[2] = (uint32_t)GOPSNAP_SRC;
	((uint32_t *)dst)[3] = 0;
	memcpy((char *)dst + 16, src, GOPSNAP_LEN);
	msync(dst, 0x1000, MS_SYNC);
	kmsg("m7642: gopsnap: %#lx -> %#lx ok\n", GOPSNAP_SRC, GOPSNAP_PA);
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


/* ---- m7642_reset_probe: which pages survive a warm SoC reset? -------------
 *
 * Channel question, 2026-11-27.  The dmesg read-back works because a *panic*
 * hands over to the factory kernel without resetting the SoC, so the two pages
 * at 0x23081000/0x23082000 are still there when Android comes up.  A hard hang
 * cannot panic, so the only way to get the box back is a reset -- and then the
 * pages have to survive (a) the reset and (b) mboot's own DRAM use, e.g. the
 * device tree load around 0x23000000.
 *
 * This plants one identifiable record into every candidate page and then makes
 * the SoC reset itself through AEON_SW_RESET, written straight from userspace
 * (the two kernel paths both hang, see sw_reset() below).  After Android is
 * back, tools/host/read-cands.sh reads the same pages with probeRW: whatever is
 * still intact is usable as a reset-surviving channel.
 *
 * If the reset does not take, the caller falls through to the ordinary
 * dmesg+panic path, so the round still answers "what happened" instead of
 * leaving another 80 W brick.
 */
static int reset_probe_done;

static const unsigned long reset_cand[] = {
	0x23081000UL,	/* current report page */
	0x23082000UL,	/* current log page */
	0x23090000UL,	/* suspect: mboot dtb area 0x23000000..0x230fffff */
	0x24000000UL,	/* plain System RAM, above the dtb window */
	0x28000000UL,
	0x3f000000UL,
	0x41700000UL,	/* last page of the first System RAM bank */
	0x54400000UL,	/* first page of the second bank */
	0x60000000UL,
	0x9d000000UL,	/* last page of the second bank */
	0x180000000UL,	/* third bank */
	0x1b0000000UL,
};


/*
 * Reset the SoC from userspace.
 *
 * Both kernel paths are known broken on this box (confirmed-facts.md sections
 * 34.98 / 35.01): reboot() hangs in device_shutdown -> FLUSH_CACHE, and
 * sysrq-b -> machine_restart() -> our restart handler leaves the box at 80 W
 * without resetting (re-tested 2026-11-27: same 80 W hang).  What was verified
 * (34.99, "rst1") is this register sequence written straight from userspace:
 * stop the AEON CPU, then pulse AEON_SW_RESET.
 *
 * Returns only if the reset did not take, so the caller can still dump and
 * panic -- a round that produces no data is worse than one that says "the
 * reset did not fire".
 */
static void sw_reset(void)
{
	volatile uint16_t *riu = map_pa(0x1f200000UL, 0x10000);

	kmsg("m7642: sw_reset: riu=%p", (void *)riu);
	if (!riu) {
		kmsg("m7642: sw_reset: cannot map the RIU window");
		return;
	}
	riu[0x1fcc / 2] = 1;				/* MHEG5_CPU_STOP */
	usleep(1000);
	riu[0x210c / 2] = riu[0x210c / 2] & ~1;	/* SW_RESET_CPU_AEON */
	riu[0x210c / 2] = 1;
	kmsg("m7642: sw_reset: registers written, waiting 1 s");
	sleep(1);
	kmsg("m7642: sw_reset: still alive -- the reset did not take");
}


/* ---- MStar watchdog: the reset trigger that needs no CPU cooperation ------
 *
 * Recovered on 2026-11-27 from the vendor's own driver, /vendor/lib/modules/
 * utpa2k.ko (MDrv_WDT_... and HAL_WDT_...), which is what Android's "[WdtHeartBeatTas]"
 * thread feeds.  Register block base = RIU base + 0x6000:
 *
 *   +0x0000  byte   kick ("clear"); the vendor feeder writes 1 here about
 *                   once a second
 *   +0x0008  byte   bit0 = "the last reset was a watchdog reset"; write 1 to
 *                   clear it
 *   +0x0010  u16    timeout, low half    \  ticks of 12 MHz: 12000 ticks = 1 ms
 *   +0x0014  u16    timeout, high half   /  (HAL_WDT_SetTimer_ms: ms*12000)
 *
 * "Enabled" is simply "timeout != 0" (HAL_WDT_IsEnable reads +0x10/+0x14 and
 * tests for non-zero); HAL_WDT_Start() is a stub that just returns 1.
 *
 * The old note in wdt-beacon.md ("wrote pm+0x6000 / pm+0x600C and it never bit")
 * used +0x600C, which is not the timeout register at all -- that is why it
 * never fired.  Live proof of the layout: on Android, +0x6010/+0x6014 read
 * 0x0e00/0x0727, i.e. 0x07270e00 ticks = 9999.7 ms, a 10 s watchdog.
 *
 * So: arm it here, never kick, and a hung kernel is reset by hardware.  That is
 * the missing "who presses the button" for the observation channel (CHANNEL.md).
 */
#define WDT_PA		0x1f006000UL
#define WDT_TICKS_PER_MS 12000u

static void wdt_arm_ms(uint32_t ms)
{
	volatile uint16_t *w = map_pa(WDT_PA, 0x1000);
	uint32_t ticks = ms * WDT_TICKS_PER_MS;

	if (!w) {
		kmsg("m7642: wdt: cannot map the watchdog window");
		return;
	}
	w[0x08 / 2] = 1;			/* clear "last reset was WDT" */
	w[0x10 / 2] = (uint16_t)(ticks & 0xffff);	/* timeout low  */
	w[0x14 / 2] = (uint16_t)(ticks >> 16);		/* timeout high */
	kmsg("m7642: wdt: timeout %u ms (%u ticks)", ms, ticks);
	w[0x00 / 2] = 1;			/* load the counter; no further kicks */
	kmsg("m7642: wdt: armed, nobody will kick it");
}

/* Disarm the kernel-armed deadline (m7642_kwdt_ms) before handing over, so the
 * watchdog does not fire under Android and reboot it out from under us. */
static void wdt_disarm(void)
{
	volatile uint16_t *w = map_pa(WDT_PA, 0x1000);

	if (!w)
		return;
	w[0x10 / 2] = 0;
	w[0x14 / 2] = 0;
}

static void reset_probe(void)
{
	unsigned int i;
	int k = open("/dev/kmsg", O_WRONLY);

	for (i = 0; i < sizeof(reset_cand) / sizeof(reset_cand[0]); i++) {
		void *p = map_pa(reset_cand[i], 0x1000);
		uint32_t *w;
		char m[96];
		int l;

		if (!p) {
			if (k >= 0) {
				l = snprintf(m, sizeof(m), "m7642: reset-probe %u map FAILED", i);
				if (write(k, m, l) < 0) { }
			}
			continue;
		}
		w = p;
		w[0] = 0x4d373634;			/* "M764" */
		w[1] = 0x5250524f;			/* marks a reset-probe record */
		w[2] = i;				/* candidate index */
		w[3] = (uint32_t)reset_cand[i];
		w[4] = (uint32_t)(reset_cand[i] >> 32);
		w[5] = 0xa5a5a5a5u + i * 0x01010101u;
		w[6] = 0xc0dec0de;			/* sentinel */
		w[7] = 0;
		msync(p, 0x1000, MS_SYNC);
		if (k >= 0) {
			l = snprintf(m, sizeof(m), "m7642: reset-probe %u planted at 0x%lx",
				     i, reset_cand[i]);
			if (write(k, m, l) < 0) { }
		}
	}
	if (k >= 0)
		close(k);

	/* Reset the SoC from *userspace*; see the comment in main(). */
	sw_reset();
}

/* ---- eMMC write liveness (m7642_reset_probe) ------------------------------
 *
 * The only storage on this board is the eMMC, so it is the only candidate for
 * a channel that survives a *power cut* (which is how a hard hang is recovered
 * today -- DRAM does not survive that, see wdt-beacon.md section 2).  An older
 * round reported "pwrite+sync lands nowhere"; this re-tests it against the
 * current kernel, which has the vendor mstar_mci port compiled in.
 *
 * Writes a 4 KiB pattern at 31 MiB into the recovery partition (we own that
 * slot: it holds our own image), reads it back in the same boot, and stores the
 * result words in the page at 0x2308f000 so that the read-back after the reset
 * shows both "did the driver accept it" and "did it reach the medium".
 */
#define EMMC_RESULT_PA 0x2308f000UL
/* One step per boot: the write path can hard-hang, and with maxcpus=1 the
 * parent never runs, so "did the box come back" is the only signal.
 *   m7642_emmc_probe=1 open only  2 +pwrite  3 +fsync  4 +sync  5 +pread/compare
 *   m7642_emmc_probe   (no digit) = all */
static int emmc_stage(void)
{
	char b[2048];
	int f = open("/proc/cmdline", O_RDONLY), r = 0, n = 9;
	const char *p;

	if (f >= 0) { r = read(f, b, sizeof(b) - 1); close(f); }
	if (r <= 0) return 9;
	b[r] = 0;
	p = strstr(b, "m7642_emmc_probe=");
	if (p && p[17] >= '1' && p[17] <= '5') n = p[17] - '0';
	return n;
}
/* Absolute byte offset on the WHOLE disk.  This kernel does not create
 * partition nodes at all (CONFIG_MMC_BLOCK_MINORS=8 vs 26 GPT partitions, and
 * disk_scan_partitions never prints a 'mmcblk0: p1 p2 ...' line), so p7 cannot
 * be opened: ENXIO.  Write inside the dtb partition instead (LBA 264832, 1 MiB,
 * of which only the first 23 KiB is the real DTB), at +64 KiB -- blank, and
 * restorable from backups/dtb.img. */
#define EMMC_PROBE_OFF (31UL * 1024 * 1024)
#define EMMC_MAGIC     0x4d373634U

static int r_probe_parts(uint32_t *res);

/*
 * The mount set Debian expects from an initramfs, mounted exactly once.
 *
 * A second mount("devtmpfs", "/dev") is a *new, empty* devtmpfs, so every node
 * the kernel had created (mmcblk0p12 and friends) disappears from view.  That
 * is what happened here: emmc_probe() mounted devtmpfs at line ~342 and
 * sh_early() mounted it again at ~2698, after which /dev/mmcblk0p12 was no
 * longer reachable and the userspace black box silently stopped writing
 * (measured: nothing on the medium since boot 588).  Mount each filesystem
 * once, through ensure_mount(), and mknod only in that one instance.
 */
static int mounted_as(const char *target, const char *fstype)
{
	int fd = open("/proc/mounts", O_RDONLY);
	char buf[4096];
	ssize_t n;
	char *line;
	int found = 0;

	if (fd < 0)
		return 0;
	n = read(fd, buf, sizeof(buf) - 1);
	close(fd);
	if (n <= 0)
		return 0;
	buf[n] = 0;

	line = buf;
	while (line && *line) {
		char *nl = strchr(line, '\n');
		char *sp1 = strchr(line, ' ');
		char *sp2 = sp1 ? strchr(sp1 + 1, ' ') : NULL;

		if (nl)
			*nl = 0;
		if (sp1 && sp2) {
			*sp2 = 0;
			if (!strcmp(line, fstype) && !strcmp(sp1 + 1, target))
				found = 1;
		}
		line = nl ? nl + 1 : NULL;
	}
	return found;
}

static int ensure_mount(const char *src, const char *target, const char *fstype,
			unsigned long flags, const char *data)
{
	if (mounted_as(target, fstype))
		return 0;
	return mount(src, target, fstype, flags, data);
}

/* devtmpfs, devpts, proc, sysfs and /run (tmpfs, 0755) -- one mount each. */
static void ensure_pseudo_fs(void)
{
	mkdir("/dev", 0755);
	mkdir("/dev/pts", 0755);
	mkdir("/proc", 0755);
	mkdir("/sys", 0755);
	mkdir("/run", 0755);
	mkdir("/tmp", 01777);

	ensure_mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
	ensure_mount("devpts", "/dev/pts", "devpts", 0, "mode=0620,gid=5");
	ensure_mount("proc", "/proc", "proc", 0, NULL);
	ensure_mount("sysfs", "/sys", "sysfs", 0, NULL);
	/* Debian: /run is tmpfs, mode 0755; subdirs come from tmpfiles normally. */
	ensure_mount("tmpfs", "/run", "tmpfs", MS_NOSUID | MS_NODEV, "mode=0755");

	mkdir("/run/lock", 0755);
	mkdir("/run/udev", 0755);
	mkdir("/dev/shm", 0755);
}

static void emmc_probe(void)
{
	uint32_t *res = map_pa(EMMC_RESULT_PA, 0x1000);
	static uint8_t wbuf[4096], rbuf[4096];
	ssize_t nw = -1, nr = -1;
	int fd = -1, i, diff = -1, e_open = 0, e_wr = 0, e_fs = 0;
	int stage = emmc_stage();
	unsigned e_dt = 0, e_pr = 0, e_sy = 0, maj = 0, min = 7;

	for (i = 0; i < (int)sizeof(wbuf); i++)
		wbuf[i] = (uint8_t)(0x40 + (i & 0x3f));

	/*
	 * Every reading so far (six rounds) said /dev, /proc and /sys are all
	 * empty by the time this runs, so record each mount's errno instead of
	 * guessing: 0 = mounted, EBUSY(16) = already mounted (fine), anything
	 * else = the mount really failed.
	 */
	ensure_pseudo_fs();
	e_dt = mounted_as("/dev", "devtmpfs") ? 0 : errno;
	e_pr = mounted_as("/proc", "proc") ? 0 : errno;
	e_sy = mounted_as("/sys", "sysfs") ? 0 : errno;

	/* Where is mmcblk0, according to sysfs? */
	if (res) {
		int sf = open("/sys/class/block/mmcblk0/dev", O_RDONLY);
		char nb[32];
		int r = 0;

		res[9] = (e_dt & 0xff) | ((e_pr & 0xff) << 8) | ((e_sy & 0xff) << 16);
		if (sf >= 0) {
			r = read(sf, nb, sizeof(nb) - 1);
			close(sf);
		}
		res[10] = (uint32_t)(r > 0 ? r : 0);
		if (r > 0) {
			nb[r] = 0;
			sscanf(nb, "%u:%u", &maj, &min);
			res[11] = (maj << 16) | min;
		}
		if (!maj)
			maj = 179;	/* MMC_BLOCK_MAJOR */
		/* Which block devices does sysfs actually have?  mmcblk0boot0/1
		 * and mmcblk0rpmb showed up in dmesg too, so comparing their
		 * presence against mmcblk0 tells "the gendisk was deleted" apart
		 * from "sysfs is not really mounted". */
		{
			static const char *const paths[] = {
				"/sys/class/block/mmcblk0/dev",
				"/sys/class/block/mmcblk0p7/dev",
				"/sys/class/block/mmcblk0boot0/dev",
				"/sys/class/block/mmcblk0rpmb/dev",
				"/proc/partitions",
				"/proc/devices",
			};
			int k;
			/* A plain proc file as a control: if /proc/version reads
			 * fine but /proc/partitions does not, procfs works and the
			 * block layer really has nothing to show. */
			{
				int v = open("/proc/version", O_RDONLY);
				int vr = 0;
				if (v >= 0) { vr = read(v, (void *)&res[32], 96); close(v); }
				res[23] = (uint32_t)(vr > 0 ? vr : (v < 0 ? -errno : 0));
			}
			for (k = 0; k < 6; k++) {
				int t = open(paths[k], O_RDONLY);
				res[17 + k] = (uint32_t)(t < 0 ? errno : 0);
				if (t >= 0)
					close(t);
			}
		}
	}

	/* Create the nodes ourselves: there is no udev here, and whether
	 * devtmpfs came up is exactly one of the things we are measuring. */
	mkdir("/dev", 0755);
	mknod("/dev/mmcblk0", S_IFBLK | 0600, makedev(maj, 0));
	mknod("/dev/mmcblk0p7", S_IFBLK | 0600, makedev(maj, 7));

	fd = open("/dev/mmcblk0p7", O_RDWR);
	if (fd < 0) {
		e_open = errno;
		fd = open("/dev/mmcblk0", O_RDWR);
		if (fd < 0)
			e_open = errno;
	}
	if (res) {
		res[10] = (uint32_t)(r_probe_parts(res));	/* /proc/partitions */
		res[12] = (uint32_t)fd;
		res[4] = (uint32_t)e_open;
		res[8] = 1;
		msync(res, 0x1000, MS_SYNC);
	}

	if (fd >= 0) {
		if (stage <= 1)
			goto out;
		nw = pwrite(fd, wbuf, sizeof(wbuf), EMMC_PROBE_OFF);
		if (nw < 0)
			e_wr = errno;
		if (res) { res[2] = (uint32_t)nw; res[13] = (uint32_t)e_wr; res[8] = 2; msync(res, 0x1000, MS_SYNC); }
		if (stage <= 2)
			goto out;
		if (fsync(fd) < 0)
			e_fs = errno;
		if (res) { res[14] = (uint32_t)e_fs; res[8] = 3; msync(res, 0x1000, MS_SYNC); }
		if (stage <= 3)
			goto out;
		sync();
		if (res) { res[8] = 4; msync(res, 0x1000, MS_SYNC); }
		if (stage <= 4)
			goto out;
		nr = pread(fd, rbuf, sizeof(rbuf), EMMC_PROBE_OFF);
		if (res) { res[3] = (uint32_t)nr; res[8] = 5; msync(res, 0x1000, MS_SYNC); }
		if (nr == (ssize_t)sizeof(rbuf)) {
			diff = 0;
			for (i = 0; i < (int)sizeof(rbuf); i++)
				if (rbuf[i] != wbuf[i]) { diff = i + 1; break; }
		}
	}
out:
	if (fd >= 0)
		close(fd);
	if (res) {
		res[0] = EMMC_MAGIC;
		res[1] = 0x454d4d43;
		res[5] = (uint32_t)(diff + 1);
		res[6] = (uint32_t)EMMC_PROBE_OFF;
		res[7] = 0;
		res[8] = 6;
		msync(res, 0x1000, MS_SYNC);
	}
}

/* Dump /proc/partitions -> res[16..] and /proc/devices -> res[112..].
 * Returns (len_parts) and stores errnos so a failed read cannot be mistaken
 * for an empty file. */
static int r_probe_parts(uint32_t *res)
{
	int pf, r = -1, e = 0, n = 0;

	pf = open("/proc/partitions", O_RDONLY);
	if (pf < 0) {
		res[64] = (uint32_t)(-errno);
	} else {
		r = read(pf, (void *)&res[16], 320);
		if (r < 0)
			e = errno;
		close(pf);
		res[64] = (uint32_t)(r < 0 ? -e : r);
		n = r > 0 ? r : 0;
	}
	pf = open("/proc/devices", O_RDONLY);
	if (pf < 0) {
		res[65] = (uint32_t)(-errno);
	} else {
		r = read(pf, (void *)&res[112], 320);
		if (r < 0)
			e = errno;
		close(pf);
		res[65] = (uint32_t)(r < 0 ? -e : r);
	}
	return n;
}

/* ======================================================================== *
 * 黑匣子（media log）：把"我走到哪一步"写进 eMMC 介质，而不是只写 DRAM。
 *
 * 为什么需要：硬挂（下面 mount 卡死那种）不会 panic，DRAM 通道要等 /init
 * 把日志 dump 完才可用，而卡死恰恰发生在 dump 之前 —— 2026-11-27 晚全部
 * "NO RETURN" 的 fs 实验就是这样一份证据都没留下。扇区写已在 emmc1 基线里
 * 验证过（4 KiB 写 + fsync + 读回逐字节一致，并由厂内核在介质上交叉验证），
 * 所以每条记录**先**落介质、**再**做那一步：卡死之后用厂内核 dd 读回来
 * （tools/host/bb-read.sh），最后一条记录就是死点。
 *
 * 落点 = dtb 分区（mmcblk0p12, 1 MiB）。真 DTB 只有约 23 KiB，尾部是死区，
 * 而且有 backups/dtb.img 可恢复；mboot 整块 1 MiB 读进 RAM 时只解析到
 * totalsize，尾部内容不会被看到（rdladder 已在这里写了很久，未出事）：
 *
 *   blk 112..119   4 KiB   本文件的 I/O 阶梯写目标（p12 自己的 scratch）
 *   blk 128..135   4 KiB   m7642_emmc_wtest 的 scratch（已有）
 *   blk 504        512 B   黑匣子头：magic / ver / boot 计数 / 环形游标
 *   blk 512..519   4 KiB   m7642_emmc_rdladder 的"最后一步"标记（已有）
 *   blk 520..1031  256 KiB 用户态环形日志：512 条 x 512 B
 *
 * 记录格式（512 B，小端）：
 *   +0x00 u32 magic 0x3436374d ("M764")   +0x04 u32 ver = 1
 *   +0x08 u32 tag (1=step 2=result 3=text) +0x0c u32 boot
 *   +0x10 u32 seq                         +0x14 u32 ms (开机毫秒)
 *   +0x18 u32 len                         +0x1c 保留
 *   +0x20 文本，最多 480 B，不要求 NUL
 * ======================================================================== */
#define BB_DEV		"/dev/mmcblk0p12"	/* dtb, 1 MiB, blk 179:12 */
#define BB_MAGIC	0x3436374dU		/* "M764" */
#define BB_VER		1U
#define BB_HDR_BLK	504
#define BB_HDR_MAGIC	0x42423634U		/* "6BB4" */
#define BB_RING_BLK	520
#define BB_RING_N	512
#define BB_REC		512

#define BB_TAG_STEP	1U	/* "now doing X" -- written BEFORE the act */
#define BB_TAG_RESULT	2U
#define BB_TAG_TEXT	3U

struct bb_rec {
	uint32_t magic, ver, tag, boot, seq, ms, len, rsv;
	char text[480];
};

struct bb_hdr {
	uint32_t magic, ver, boot, next, rsv[4];
};

static int bb_fd = -1;
/*
 * Bulk mode: used by the dmesg dump, which writes a few hundred records back to
 * back.  Each normal record costs a pread of the header, a /dev/kmsg mirror and
 * an fsync (~30 ms), so a 164-record dump parks the box in dense eMMC writes for
 * seconds -- and occasionally wedges it (measured 2026-11-29: boots 168..175 all
 * stop right where the dump starts, while boot 176 gets through).  In bulk mode
 * we skip the kmsg mirror (which also stops flooding the kernel ring we are
 * trying to capture) and fsync once at the end instead of per record.
 */
static int bb_bulk;
static uint32_t bb_boot, bb_next;

/* BLKBSZGET/BLKBSZSET come from <linux/fs.h>, which fights with <sys/mount.h>;
 * these are the two numbers _IOR/_IOW produce for them on any 32/64-bit arch. */
#define BB_BLKBSZGET	0x80041270UL
#define BB_BLKBSZSET	0x40141271UL

static uint32_t bb_ms(void)
{
	struct timespec ts;

	if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0)
		return 0;
	return (uint32_t)(ts.tv_sec * 1000u + ts.tv_nsec / 1000000u);
}

/*
 * /init runs at ~0.8 s, the eMMC is not probed until ~1.8 s (mmc0 comes up
 * after the USB/display probes).  Opening a partition before that returns
 * ENXIO, which is exactly what the first version of this ladder did -- it
 * "ran" 15 steps that were all open failures at 0.82 s and proved nothing.
 * Wait for the node, like m7642_emmc_wtest already does.
 */
static int wait_dev(const char *path, int secs, const char *who)
{
	int i;

	for (i = 0; i < secs * 5; i++) {
		struct stat st;

		if (stat(path, &st) == 0)
			break;
		usleep(200 * 1000);
	}
	/* kmsg, not bb_log: this is called from bb_open() itself, and bb_log
	 * would re-enter it.  The wait is visible in dmesg and, indirectly, in
	 * the timestamp of the first medium record. */
	if (i)
		kmsg("m7642: %s: %s appeared after %d ms", who, path, i * 200);
	return i < secs * 5 ? 0 : -1;
}

/*
 * Division of labour for the black box (base002+):
 *   userspace -> /dev/kmsg (always, tagged "m7642: bb[..]: "), and
 *   kernel    -> the eMMC ring (m7642-bblog.c picks the tag up and writes).
 *
 * Two writers on the same partition was the old arrangement, and the block
 * layer did not like it: the kernel side already trips "scheduling while
 * atomic" in its own write path, and this side has written nothing at all since
 * boot 588 -- all of its records were in dmesg, none on the medium.
 *
 * /etc/m7642-kmsg-only turns the medium half off here.  bb_fd then stays -1 and
 * bb_log() degrades to the /dev/kmsg mirror, which is exactly what the kernel
 * channel needs.
 */
static int bb_kmsg_only;
static int bb_kmsg_checked;

static void bb_open(void)
{
	struct bb_hdr h;
	ssize_t n;

	if (bb_fd >= 0)
		return;
	if (!bb_kmsg_checked) {
		bb_kmsg_checked = 1;
		if (access("/etc/m7642-kmsg-only", F_OK) == 0)
			bb_kmsg_only = 1;
	}
	if (bb_kmsg_only)
		return;
	/* devtmpfs normally has the node already; harmless if it does not */
	mknod(BB_DEV, S_IFBLK | 0600, makedev(179, 12));
	wait_dev(BB_DEV, 20, "bb");
	bb_fd = open(BB_DEV, O_RDWR);
	if (bb_fd < 0)
		return;

	memset(&h, 0, sizeof(h));
	n = pread(bb_fd, &h, sizeof(h), (off_t)BB_HDR_BLK * 512);
	if (n != (ssize_t)sizeof(h) || h.magic != BB_HDR_MAGIC || h.ver != BB_VER) {
		memset(&h, 0, sizeof(h));
		h.magic = BB_HDR_MAGIC;
		h.ver = BB_VER;
		h.boot = 0;
		h.next = 0;
	}
	h.boot++;
	bb_boot = h.boot;
	bb_next = h.next;
	pwrite(bb_fd, &h, sizeof(h), (off_t)BB_HDR_BLK * 512);
	fsync(bb_fd);
}

/* One record to the medium, then to dmesg.  The medium write is what
 * survives: dmesg only reaches DRAM if /init gets to run its dump. */
static void bb_log(uint32_t tag, const char *fmt, ...)
{
	static struct bb_rec rec;
	struct bb_hdr h;
	va_list ap;
	int l, k;

	memset(&rec, 0, sizeof(rec));
	va_start(ap, fmt);
	l = vsnprintf(rec.text, sizeof(rec.text), fmt, ap);
	va_end(ap);
	if (l < 0)
		l = 0;
	if (l > (int)sizeof(rec.text))
		l = sizeof(rec.text);

	bb_open();
	if (bb_fd >= 0) {
		/* Re-read the cursor: a forked child logs too, and its records
		 * advance the on-medium cursor.  One 512 B read is cheap. */
		if (pread(bb_fd, &h, sizeof(h), (off_t)BB_HDR_BLK * 512) ==
		    (ssize_t)sizeof(h) && h.magic == BB_HDR_MAGIC &&
		    h.ver == BB_VER) {
			bb_boot = h.boot;
			bb_next = h.next;
		}
	}

	/* dmesg half: same text, so the DRAM beacon has it too */
	k = bb_bulk ? -1 : open("/dev/kmsg", O_WRONLY);
	if (k >= 0) {
		char m[512];
		/*
		 * The tag goes into the mirror as well: "]S: " step, "]R: " result,
		 * "]T: " text.  The kernel side drops the text class, which is what
		 * keeps whole dmesg lines from crowding the narrative out.
		 */
		int ml = snprintf(m, sizeof(m), "m7642: bb[%u/%u]%c: %.*s\n",
				  bb_boot, bb_next,
				  tag == BB_TAG_STEP ? 'S' :
				  tag == BB_TAG_RESULT ? 'R' : 'T', l, rec.text);

		if (ml > 0 && write(k, m, ml) < 0) { }
		close(k);
	}

	if (bb_fd < 0)
		return;

	rec.magic = BB_MAGIC;
	rec.ver = BB_VER;
	rec.tag = tag;
	rec.boot = bb_boot;
	rec.seq = bb_next++;
	rec.ms = bb_ms();
	rec.len = (uint32_t)l;

	pwrite(bb_fd, &rec, sizeof(rec),
	       (off_t)(BB_RING_BLK + (rec.seq % BB_RING_N)) * 512);

	memset(&h, 0, sizeof(h));
	h.magic = BB_HDR_MAGIC;
	h.ver = BB_VER;
	h.boot = bb_boot;
	h.next = bb_next;
	pwrite(bb_fd, &h, sizeof(h), (off_t)BB_HDR_BLK * 512);

	/* One fsync covers both writes; without it a hang loses the page cache
	 * copy -- and the whole point is to survive a hang.  Bulk mode defers it. */
	if (!bb_bulk)
		fsync(bb_fd);
}

/* Convenience: a step announcement and its result are two records, so a reader
 * can tell "did not finish" from "failed". */
#define BB_STEP(...)	bb_log(BB_TAG_STEP, __VA_ARGS__)
#define BB_DONE(...)	bb_log(BB_TAG_RESULT, __VA_ARGS__)

/*
 * Put the kernel log on the medium.
 *
 * Everything the kernel printed (PSCI probing, EHCI messages, mmc warnings,
 * the driver's own dump_stack traces) otherwise only lives in DRAM, and Android
 * zeroes those pages while booting.  Chunked into 480-byte records it survives
 * a hang, a panic and a power cycle -- which is what the SMP and WiFi rounds
 * need, since their interesting output happens long before /init.
 *
 * Cost: ~90 records for a 40 KiB log, each one pwrite+fsync (~30 ms here), so
 * ~3 s.  Only call it at the end of a probe, never before a risky step.
 */
#define BB_TEXT_MAX	400	/* keeps "%d/%d " prefix inside text[480] */

/*
 * Reduce the dump to the lines that matter for the NIC work.
 *
 * On this board the kernel log is dominated by the eMMC driver's own tracing
 * (hundreds of "MMCDBG: __mmc_switch" lines), which pushed the driver messages we
 * actually need out of the ring and burnt ~90 records per probe.  Keeping only the
 * network-related lines makes one record say everything about the probe.
 */
static int keep_line(const char *l)
{
	static const char *const pat[] = {
		"macb", "ethernet", "eth0", "deferred", "mstar:", "pclk",
		"phylink", "mii", "probe", "dmamask", "DMA mask", "irq",
	};
	unsigned int i;

	for (i = 0; i < sizeof(pat) / sizeof(pat[0]); i++)
		if (strstr(l, pat[i]))
			return 1;
	return 0;
}

static long filter_dmesg(char *buf, long n)
{
	char *src = buf, *dst = buf, *end = buf + n;

	while (src < end) {
		char *nl = memchr(src, '\n', (size_t)(end - src));
		long len = nl ? (long)(nl - src) + 1 : (long)(end - src);

		if (keep_line(src)) {
			memmove(dst, src, (size_t)len);
			dst += len;
		}
		src += len;
	}
	return (long)(dst - buf);
}

static void bb_dump_dmesg(void)
{
	static char buf[LOG_MAX];
	long n, off;
	int chunk = 0;

	n = syscall(SYS_syslog, 3 /* READ_ALL */, buf, sizeof(buf) - 1);
	if (n <= 0) {
		BB_DONE("dmesg: nothing to dump (%ld)", n);
		return;
	}
	n = filter_dmesg(buf, n);
	BB_STEP("dmesg: dumping %ld filtered bytes to the medium", n);
	bb_bulk = 1;
	for (off = 0; off < n; off += BB_TEXT_MAX) {
		char line[BB_TEXT_MAX + 24];
		int l = (int)(n - off);

		if (l > BB_TEXT_MAX)
			l = BB_TEXT_MAX;
		/* the chunk index makes a truncated tail obvious */
		snprintf(line, sizeof(line), "dmesg %03d: %.*s", chunk++, l,
			 buf + off);
		bb_log(BB_TAG_TEXT, "%s", line);
		/* A marker every 32 chunks: if the dump ever wedges again, the medium
		 * says how far it got instead of showing nothing at all. */
		if ((chunk % 32) == 0)
			bb_log(BB_TAG_STEP, "dmesg: %d/%ld chunks",
			       chunk, (n + BB_TEXT_MAX - 1) / BB_TEXT_MAX);
	}
	bb_bulk = 0;
	fsync(bb_fd);
	BB_DONE("dmesg: %d chunks written", chunk);
}

static int cmdline_has(const char *key)
{
	char b[2048];
	int f = open("/proc/cmdline", O_RDONLY), r;

	if (f < 0)
		return 0;
	r = read(f, b, sizeof(b) - 1);
	close(f);
	if (r <= 0)
		return 0;
	b[r] = 0;
	return strstr(b, key) != NULL;
}

static void sw_reset(void);
static void wdt_disarm(void);
static void bb_dump_dmesg(void);

/*
 * A step that may never return.
 *
 * A hard hang inside mount()/write() takes the machine with it.  Running the
 * risky call in a child lets the parent survive: it writes the report page and
 * the dmesg into the reset-surviving DRAM page and resets the SoC (the AEON
 * reset keeps DRAM -- CHANNEL.md).  So a hang costs one round trip and still
 * produces the full log; the media record written just before it names the
 * step.  Without this a hang produces nothing at all, which is how the evening
 * of 2026-11-27 was spent.
 *
 * The parent must have written its bb record BEFORE calling run_step().
 */
#define LOG_MAX_X	0x10000

static void give_up(const char *name, int secs)
{
	static char buf[LOG_MAX_X];
	void *logp, *repp;
	struct report r;
	long n;

	kmsg("m7642: TIMEOUT: '%s' did not return in %d s -- dump + AEON reset",
	     name, secs);

	n = syscall(SYS_syslog, 3 /* READ_ALL */, buf, sizeof(buf) - 1);
	if (n < 0)
		n = 0;

	logp = map_pa(LOG_PA, LOG_MAX_X);
	if (logp && n) {
		memcpy(logp, buf, n);
		msync(logp, LOG_MAX_X, MS_SYNC);
	}
	memset(&r, 0, sizeof(r));
	r.magic = 0x4d373634;	/* "M764" */
	r.ver = 8;		/* 8: /init timeout watchdog fired */
	r.len = (uint32_t)n;
	repp = map_pa(REPORT_PA, 0x1000);
	if (repp) {
		memcpy(repp, &r, sizeof(r));
		msync(repp, 0x1000, MS_SYNC);
	}
	/* Now try the same log on the medium.  The parent is alive (it is the
	 * child that is stuck), so this usually works -- and unlike DRAM it
	 * survives the power cycle that follows.  If the stuck request also
	 * blocks this write, the step records above are already safe. */
	bb_dump_dmesg();

	wdt_disarm();
	sw_reset();
	/* sw_reset() returns only if the SoC did not reset.  Then the hardware
	 * watchdog is the last way out: it needs no CPU cooperation, and without
	 * it the box just sits there and the round has to be recovered by hand
	 * (power cycle), which also loses the reason we are here. */
	kmsg("m7642: TIMEOUT: sw_reset did not take, arming the hardware watchdog");
	wdt_arm_ms(10000);
	for (;;)
		pause();
}

struct step_res {
	int rc;
	int err;
	long n;
};

static struct step_res *sr;	/* MAP_SHARED: the child reports through this */

static int run_step(const char *name, int secs, void (*fn)(void))
{
	pid_t p;
	int i;

	if (sr)
		memset(sr, 0, sizeof(*sr));
	sr->rc = -1;
	p = fork();
	if (p == 0) {
		fn();
		_exit(0);
	}
	if (p < 0)
		return -1;
	for (i = 0; i < secs * 10; i++) {
		int st;

		if (waitpid(p, &st, WNOHANG) == p) {
			BB_DONE("step '%s': rc=%d err=%d n=%ld", name,
				sr->rc, sr->err, sr->n);
			return 0;
		}
		usleep(100 * 1000);
	}
	give_up(name, secs);
	return -1;
}

/*
 * The I/O ladder: which *shape* of request kills the machine?
 *
 * Everything known to work is 4 KiB-aligned and page sized: the kernel_read()
 * ladder (4 KiB..512 KiB) and the wtest write.  The first thing an ext4 mount
 * does is different in three ways -- it sets the block device's block size to
 * 1024, it reads 1024 bytes at byte offset 1024 (sb_bread, the superblock), and
 * its buffer is kmalloc'd rather than page aligned.  These steps reproduce
 * exactly that, without mounting anything.
 *
 * Reads go to p22 (system, the real target, read-only).  Writes go to p12's own
 * scratch at 56 KiB, which nothing else uses.
 */
#define LAD_DEV_R	"/dev/mmcblk0p22"	/* system: read-only ladder */

struct lad {
	const char *what;
	int wr;
	off_t off;
	size_t len;
	int misalign;		/* buffer offset inside a page */
};

static const struct lad ladder[] = {
	{ "read 512  @1024 (sb, 1 sector)",	0, 1024,	512,	0 },
	{ "read 1024 @1024 (sb_bread size)",	0, 1024,	1024,	0 },
	{ "read 1024 @1024 misaligned buf",	0, 1024,	1024,	64 },
	{ "read 2048 @1024",			0, 1024,	2048,	0 },
	{ "read 1024 @0",			0, 0,		1024,	0 },
	{ "read 4096 @0 (page, known good)",	0, 0,		4096,	0 },
	{ "read 4096 @1024 (odd len)",		0, 1024,	4096,	0 },
	{ "read 4096 @4096",			0, 4096,	4096,	0 },
	{ "read 8192 @4096",			0, 4096,	8192,	0 },
	{ "read 65536 @0",			0, 0,		65536,	0 },
	{ "write 512  @p12+56K",		1, 56 * 1024,	512,	0 },
	{ "write 1024 @p12+56K+512",		1, 56 * 1024 + 512, 1024, 0 },
	{ "write 1024 @p12+56K+256 (odd)",	1, 56 * 1024 + 256, 1024, 0 },
	{ "write 4096 @p12+56K (page)",		1, 56 * 1024,	4096,	0 },
	{ "write 8192 @p12+56K+4096",		1, 56 * 1024 + 4096, 8192, 0 },
};

static void fs_io_ladder(void)
{
	static uint8_t page[65536 + 4096] __attribute__((aligned(4096)));
	int fr = -1, fw = -1, i, n = (int)(sizeof(ladder) / sizeof(ladder[0]));

	mknod(LAD_DEV_R, S_IFBLK | 0600, makedev(179, 22));
	mknod(BB_DEV, S_IFBLK | 0600, makedev(179, 12));

	/* p22 needs a writable descriptor for BLKBSZSET below; a block device
	 * opened O_RDWR and never written touches nothing on the medium. */
	wait_dev(LAD_DEV_R, 20, "ladder");
	BB_STEP("ladder: opening %s and %s", LAD_DEV_R, BB_DEV);
	fr = open(LAD_DEV_R, O_RDWR);
	fw = open(BB_DEV, O_RDWR);
	BB_DONE("ladder: open r=%d(wr=%d) w=%d(wr=%d)", fr, fr < 0 ? errno : 0,
		fw, fw < 0 ? errno : 0);

	for (i = 0; i < n; i++) {
		const struct lad *s = &ladder[i];
		uint8_t *p = page + s->misalign;
		int fd = s->wr ? fw : fr;
		ssize_t got;

		if (fd < 0)
			break;
		/* this record is written BEFORE the request: if the request
		 * never returns, this line is the last thing on the medium */
		BB_STEP("ladder %d/%d: %s (off=%d len=%d)",
			i + 1, n, s->what, (int)s->off, (int)s->len);
		if (s->wr) {
			memset(p, 0xa5, s->len);
			got = pwrite(fd, p, s->len, s->off);
			if (got > 0 && fsync(fd) != 0)
				BB_DONE("ladder %d: fsync errno=%d", i + 1, errno);
		} else {
			memset(p, 0, s->len);
			got = pread(fd, p, s->len, s->off);
		}
		BB_DONE("ladder %d: %s -> %d (errno=%d)", i + 1,
			got < 0 ? "FAILED" : "ok", (int)got, got < 0 ? errno : 0);
	}

	/* --- what ext4 does before its first read ----------------------------
	 * ext4_fill_super() calls sb_min_blocksize(sb, 1024) -> set_blocksize()
	 * on the block device, and only then sb_bread()s the superblock.  A
	 * 1024-byte block size changes how the block layer chops and merges the
	 * request, so the ladder above (device left at its default block size)
	 * does not cover the real sequence.  Do it in the same order. */
	if (fr >= 0) {
		int bs = 1024, cur = 0, r;
		uint8_t *p = page;

		BB_STEP("bs: BLKBSZGET on p22");
		r = ioctl(fr, BB_BLKBSZGET, &cur);
		BB_DONE("bs: BLKBSZGET -> %d block size=%d errno=%d", r, cur,
			r ? errno : 0);

		BB_STEP("bs: BLKBSZSET 1024 (what ext4 does first)");
		r = ioctl(fr, BB_BLKBSZSET, &bs);
		BB_DONE("bs: BLKBSZSET -> %d errno=%d", r, r ? errno : 0);

		BB_STEP("bs: read 1024 @1024 at bs=1024 (the ext4 superblock)");
		memset(p, 0, 1024);
		r = (int)pread(fr, p, 1024, 1024);
		BB_DONE("bs: read 1024 @1024 -> %d errno=%d", r, r < 0 ? errno : 0);
		if (r == 1024)
			BB_DONE("bs: sb magic %02x%02x (ef53 = ext4)", p[56], p[57]);

		BB_STEP("bs: read 4096 @0 at bs=1024");
		memset(p, 0, 4096);
		r = (int)pread(fr, p, 4096, 0);
		BB_DONE("bs: read 4096 @0 -> %d errno=%d", r, r < 0 ? errno : 0);

		/* leave the device as we found it */
		cur = cur > 0 ? cur : 512;
		ioctl(fr, BB_BLKBSZSET, &cur);
	}
	if (fr >= 0)
		close(fr);
	if (fw >= 0)
		close(fw);
	BB_DONE("ladder: done, %d steps", i);
}

/*
 * File-level eMMC test: use the filesystems like a filesystem instead of poking
 * raw sectors, which is both safer and the substrate the black box needs.
 *
 * Timing is on our side here: we boot from the recovery slot, so Android is not
 * running and /data (userdata) is NOT mounted -- no coherency problem from
 * mounting it read-write, writing one small file, fsync-ing it, reading it back
 * and unlinking it.  The read-only half touches the system partition, which we
 * never write.
 *
 *   m7642_fs_probe=1..6   run from /init, stage N (9 = all stages)
 *   m7642_io_ladder       run ONLY the raw I/O ladder (no mount at all)
 *
 * Every step is written to the medium first, then run in a child with a
 * timeout, so neither a hang nor a failure can swallow the evidence.
 */
#define FS_MNT		"/mnt"
#define FS_FILE		FS_MNT "/local/tmp/m7642-fs-test.bin"

static int fs_stage(void)
{
	char b[2048];
	int f = open("/proc/cmdline", O_RDONLY), r = 0, n = 9;
	const char *p;

	if (f >= 0) { r = read(f, b, sizeof(b) - 1); close(f); }
	if (r <= 0) return 9;
	b[r] = 0;
	/* NB: "m7642_fs_probe=" is 15 characters, so the digit is p[15].
	 * This used to read p[16], which never matched -> n stayed 9 and every
	 * run silently did ALL stages, including the ones it was supposed to
	 * skip.  That is how "even tmpfs hangs" got into the notes: the run
	 * labelled stage 1 was not stage 1 at all. */
	p = strstr(b, "m7642_fs_probe=");
	if (p && p[15] >= '1' && p[15] <= '9') n = p[15] - '0';
	return n;
}

/* --- the individual steps ---------------------------------------------- */

static void s_mount_tmpfs(void)
{
	sr->rc = mount("none", FS_MNT, "tmpfs", 0, NULL);
	sr->err = sr->rc ? errno : 0;
	if (sr->rc == 0) {
		int f = open(FS_MNT "/hello", O_CREAT | O_RDWR, 0600);

		sr->n = f >= 0 ? write(f, "hello", 5) : -1;
		sr->err = f < 0 ? errno : sr->err;
		if (f >= 0)
			close(f);
		umount(FS_MNT);
	}
}

static void s_mount_sys_ro(void)
{
	sr->rc = mount("/dev/mmcblk0p22", FS_MNT, "ext4", MS_RDONLY, "noload");
	sr->err = sr->rc ? errno : 0;
}

static void s_read_prop(void)
{
	static char line[160];
	int f = open(FS_MNT "/build.prop", O_RDONLY);

	sr->rc = f;
	sr->err = f < 0 ? errno : 0;
	if (f >= 0) {
		sr->n = read(f, line, sizeof(line) - 1);
		if (sr->n > 0) {
			line[sr->n] = 0;
			BB_DONE("fs: build.prop: %.48s", line);
		}
		close(f);
	}
}

static void s_umount(void)
{
	sr->rc = umount(FS_MNT);
	sr->err = sr->rc ? errno : 0;
}

static void s_mount_userdata(void)
{
	sr->rc = mount("/dev/mmcblk0p26", FS_MNT, "ext4", 0, NULL);
	sr->err = sr->rc ? errno : 0;
	if (sr->rc == 0) {
		mkdir(FS_MNT "/local", 0755);
		mkdir(FS_MNT "/local/tmp", 0777);
	}
}

static void s_mount_ud_ro_noload(void)
{
	sr->rc = mount("/dev/mmcblk0p26", FS_MNT, "ext4", MS_RDONLY, "noload");
	sr->err = sr->rc ? errno : 0;
}

static void s_mount_ud_ro(void)
{
	sr->rc = mount("/dev/mmcblk0p26", FS_MNT, "ext4", MS_RDONLY, NULL);
	sr->err = sr->rc ? errno : 0;
}

static void s_mount_ud_rw_noload(void)
{
	sr->rc = mount("/dev/mmcblk0p26", FS_MNT, "ext4", 0, "noload");
	sr->err = sr->rc ? errno : 0;
}

/* What is actually at the mount point?  build.prop came back ENOENT even
 * though it sits at the root of the system partition, so stop guessing and
 * print a few names. */
static void s_list_root(void)
{
	DIR *d = opendir(FS_MNT);
	struct dirent *e;
	int n = 0;

	sr->rc = d ? 0 : -1;
	sr->err = d ? 0 : errno;
	if (!d)
		return;
	while ((e = readdir(d)) != NULL && n < 8) {
		BB_DONE("fs: [%s]", e->d_name);
		n++;
	}
	closedir(d);
	sr->n = n;
	if (!n)
		BB_DONE("fs: mount point is EMPTY");
}

static void s_write_file(void)
{
	static uint8_t wbuf[4096];
	int i, f;

	for (i = 0; i < (int)sizeof(wbuf); i++)
		wbuf[i] = (uint8_t)(0xa0 + (i & 0x3f));
	f = open(FS_FILE, O_CREAT | O_RDWR | O_TRUNC, 0644);
	sr->rc = f;
	sr->err = f < 0 ? errno : 0;
	if (f >= 0) {
		sr->n = write(f, wbuf, sizeof(wbuf));
		sr->err = sr->n < 0 ? errno : 0;
		close(f);
	}
}

static void s_fsync_file(void)
{
	int f = open(FS_FILE, O_RDWR);

	sr->err = -1;
	if (f >= 0) {
		sr->rc = fsync(f);
		sr->err = sr->rc ? errno : 0;
		close(f);
	}
}

static void s_read_back(void)
{
	static uint8_t wbuf[4096], rbuf[4096];
	int i, f;

	for (i = 0; i < (int)sizeof(wbuf); i++)
		wbuf[i] = (uint8_t)(0xa0 + (i & 0x3f));
	memset(rbuf, 0, sizeof(rbuf));
	f = open(FS_FILE, O_RDONLY);
	sr->err = f < 0 ? errno : 0;
	if (f < 0)
		return;
	sr->n = read(f, rbuf, sizeof(rbuf));
	close(f);
	sr->rc = 0;
	if (sr->n == (long)sizeof(rbuf)) {
		for (i = 0; i < (int)sizeof(rbuf); i++)
			if (rbuf[i] != wbuf[i]) {
				sr->rc = i + 1;
				break;
			}
	} else {
		sr->rc = -2;
	}
}

static void s_stat_file(void)
{
	struct stat st;

	sr->rc = stat(FS_FILE, &st);
	sr->err = sr->rc ? errno : 0;
	sr->n = sr->rc ? -1 : (long)st.st_size;
}

static void s_unlink(void)
{
	sr->rc = unlink(FS_FILE);
	sr->err = sr->rc ? errno : 0;
}

static void fs_probe(void)
{
	int stage = fs_stage();

	sr = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE,
		  MAP_SHARED | MAP_ANONYMOUS, -1, 0);
	if (sr == MAP_FAILED)
		return;

	/* The card is not ready when /init starts (0.72 s vs 1.83 s) and the
	 * mmc rescan is still running for a while after that.  Opening and
	 * writing the partition while the rescan holds the host hung the box on
	 * 2026-11-28 (bbl3/bbf3: no record at all reached the medium).  Give the
	 * probe a clear window: everything below runs at t >= 3 s. */
	sleep(3);

	bb_open();
	BB_STEP("fs: probe start stage=%d", stage);

	/* The ladder first: it is the instrument check, and if it stops we know
	 * which request shape stopped it (the record below is on the medium). */
	BB_STEP("fs: I/O ladder");
	run_step("io ladder", 90, fs_io_ladder);
	if (cmdline_has("m7642_io_ladder")) {
		BB_DONE("fs: ladder-only run finished");
		return;
	}

	mkdir(FS_MNT, 0755);
	mknod("/dev/mmcblk0p22", S_IFBLK | 0600, makedev(179, 22));	/* system  */
	mknod("/dev/mmcblk0p26", S_IFBLK | 0600, makedev(179, 26));	/* userdata */

	/* Control: if even tmpfs cannot be mounted here, the problem is the mount
	 * path itself, not ext4.  Stage 1 = this control only.
	 * (tmpfs is registered by mm/shmem.c even with CONFIG_TMPFS=n -- that
	 * option only gates the mount *options* -- so this control is real.) */
	BB_STEP("fs: CONTROL mount tmpfs on %s", FS_MNT);
	run_step("mount tmpfs", 20, s_mount_tmpfs);
	if (stage <= 1)
		return;

	/* --- 1) read-only mount of the system partition, then read a file --- */
	BB_STEP("fs: mount system(ro,noload) -- ext4 sb_bread comes next");
	run_step("mount system ro", 30, s_mount_sys_ro);
	if (sr->rc == 0) {
		BB_STEP("fs: open+read system/build.prop");
		run_step("read build.prop", 30, s_read_prop);
		BB_STEP("fs: umount system");
		run_step("umount system", 20, s_umount);
	}
	if (stage <= 2)
		return;

	/* --- 2) read-write mount of userdata: create/write/fsync/read/unlink --- */
	/*
	 * --- 2) userdata: a real read-write filesystem, then one file through it
	 *
	 * History (2026-11-28, bbf6..bbf10): every failure here had a mundane
	 * cause, and each one is now gone:
	 *   - rw + noload -> EINVAL: ext4 refuses to mount read-write without
	 *     replaying a journal that says "recovery required";
	 *   - ro (replay) took 30 s+ and looked like a hang: it was the driver's
	 *     per-request printk throttle (removed) plus a 30 s timeout (raised);
	 *   - rw (replay) -> EINVAL: "The kernel was not built with CONFIG_QUOTA
	 *     and CONFIG_QFMT_V2" -- the fs carries the quota feature (fixed by
	 *     --with-fs enabling QUOTA/QFMT_V2/QUOTA_TREE).
	 *
	 * So: try the honest rw mount first, fall back to rw+noload, and do the
	 * file test on whichever succeeds.
	 */
	/* ORDER MATTERS, and this is the order the reference /init used.  A rw mount
	 * of p26 first makes ext4 replay the journal, and that is where this
	 * controller wedges (measured 2026-12-04: rw for ever, ro+noload returns in
	 * ~15 s and the box goes on to boot Debian with / mounted
	 * "ext4 (ro,relatime,norecovery)").  The reference kernel's own strings prove
	 * the order: "mount /data: begin" then "mount /data: ro+noload ok".
	 *
	 * The card also needs a moment after its block device appears: mounting any
	 * earlier blocks inside ext4 and only returns much later. */
	(void)s_mount_userdata;
	BB_STEP("mount /data: begin");
	BB_STEP("fs: settle 15s before the first mount");
	sleep(15);
	/*
	 * base002 ORDER: read-write first.
	 *
	 * The old order tried ro+noload first and stopped there when it worked --
	 * and it always works, so /data (and with it the Debian root under
	 * /data/local/root) was never writable: "/ mounted ext4 (ro,relatime,
	 * norecovery)".  Anything that needs to write -- apt, ssh host keys, logs,
	 * /etc -- then fails in ways that look like a Debian bug.
	 *
	 * rw needs no journal replay in the normal case, because Android mounts this
	 * very partition read-write at every boot (by-name/userdata == mmcblk0p26),
	 * so the journal is already clean when this kernel runs.  The replay path is
	 * only entered after *our* kernel left it dirty, and that replay is the one
	 * the MStar controller wedges on (measured 2026-12-04); the run_step()
	 * timeout records it, and the ladder then falls back instead of dying there.
	 *
	 * Kernel requirement: the volume carries the quota feature, so CONFIG_QUOTA,
	 * CONFIG_QUOTA_TREE and CONFIG_QFMT_V2 must be on or ext4 refuses rw at all
	 * ("The kernel was not built with CONFIG_QUOTA and CONFIG_QFMT_V2").  base002
	 * has them.
	 */
	run_step("mount /data: rw", 60, s_mount_userdata);
	if (!sr->rc) {
		BB_STEP("mount /data: ok (rw%s)", " -- journal replayed if it was dirty");
	} else {
		BB_STEP("mount /data: rw FAILED (rc=%d err=%d), trying rw+noload",
			sr->rc, sr->err);
		run_step("mount /data: rw+noload", 300, s_mount_ud_rw_noload);
		if (!sr->rc) {
			BB_STEP("mount /data: ok (rw, journal NOT replayed -- fs stays dirty)");
		} else {
			BB_STEP("mount /data: rw+noload FAILED (rc=%d err=%d), falling back to ro+noload",
				sr->rc, sr->err);
			run_step("mount /data: ro+noload", 300, s_mount_ud_ro_noload);
			if (!sr->rc)
				BB_STEP("mount /data: ok but READ-ONLY -- expect Debian to be unable to write");
		}
	}
	if (sr->rc)
		goto bb_out;

	/* Load the macb stack.  macb is gated by its own m7642_enable parameter, so
	 * loading it here does NOT touch the hardware; the hand-over to it happens
	 * later from userspace via sysfs.  Loaded unconditionally because the
	 * m7642_load_mods cmdline switch depends on a DTB the kernel may not read. */
	BB_STEP("fs: list the root");
	run_step("list userdata", 20, s_list_root);

	BB_STEP("fs: create+write %s", FS_FILE);
	run_step("create+write", 60, s_write_file);
	if (stage <= 4)
		goto fs_out;

	BB_STEP("fs: fsync");
	run_step("fsync", 60, s_fsync_file);
	if (stage <= 5)
		goto fs_out;

	BB_STEP("fs: read back + compare");
	run_step("read back", 60, s_read_back);
	BB_DONE("fs: RESULT diff=%d (0 = identical, >0 = first bad byte, -2 = short read)",
		sr->rc);

	BB_STEP("fs: unlink");
	run_step("unlink", 30, s_unlink);
fs_out:
	BB_STEP("fs: umount %s", FS_MNT);
	run_step("umount", 60, s_umount);

	/* And once more, from scratch: the file must be gone after unlink, and a
	 * second mount must still work (i.e. we left the fs clean). */
	BB_STEP("fs: re-mount to check the fs is still usable");
	run_step("re-mount userdata rw", 300, s_mount_userdata);
	if (sr->rc == 0) {
		BB_STEP("fs: stat the file that was unlinked");
		run_step("stat after unlink", 20, s_stat_file);
		BB_STEP("fs: umount again");
		run_step("umount again", 60, s_umount);
	}
bb_out:
	/* Last thing we do: the kernel log on the medium, so a later hang (or
	 * the next round's investigation) has the driver's own messages. */
	bb_dump_dmesg();
	BB_DONE("fs: done");
}

/*
 * EHCI + async-QH snapshot, straight through /dev/mem.
 *
 * The open question after §20.9 is whether the *host* controller stopped or the
 * *device* stopped answering: every bulk transfer times out, yet EP0 (control)
 * still works.  Two host-side states settle it without the driver's help:
 *   - USBSTS.HCHalted (bit 12): the HC is halted -> host side gave up;
 *   - the QH the HC is actually executing (ASYNCLISTADDR): its token's Active
 *     bit and next-qTD say whether the HC is still walking our descriptor or
 *     parked on one that the device never completes.
 * Works even when bulk is dead, because /dev/mem does not touch USB.
 */
static void ehci_snapshot(const char *when)
{
	/* mmap() needs a page-aligned offset: map the page and step 0x600 in. */
	volatile unsigned char *pg = map_pa(0x1f022600UL & ~0xfffUL, 0x2000);
	volatile unsigned char *e = pg ? pg + (0x1f022600UL & 0xfff) : NULL;
	uint32_t a[32], b[32];
	int i, k;

	if (!e) { BB_DONE("ehci[%s]: cannot map controller", when); return; }
	for (i = 0; i < 32; i++)
		a[i] = *(volatile uint32_t *)(e + i * 4);
	usleep(20000);
	for (i = 0; i < 32; i++)
		b[i] = *(volatile uint32_t *)(e + i * 4);
	/* Two sweeps 20 ms apart: the word that changes is FRINDEX, which also
	 * tells us where the operational block really is (CAPLENGTH is 0x10 here,
	 * yet the EHCI core may sit at a vendor-specific offset). */
	for (k = 0; k < 4; k++) {
		BB_DONE("ehci[%s] %02x: %08x %08x %08x %08x %08x %08x %08x %08x", when,
			k * 0x20, a[k*8+0], a[k*8+1], a[k*8+2], a[k*8+3],
			a[k*8+4], a[k*8+5], a[k*8+6], a[k*8+7]);
	}
	BB_DONE("ehci[%s] delta: %08x %08x %08x %08x %08x %08x %08x %08x", when,
		a[0] ^ b[0], a[1] ^ b[1], a[2] ^ b[2], a[3] ^ b[3],
		a[4] ^ b[4], a[5] ^ b[5], a[6] ^ b[6], a[7] ^ b[7]);
	BB_DONE("ehci[%s] delta2: %08x %08x %08x %08x %08x %08x %08x %08x", when,
		a[8] ^ b[8], a[9] ^ b[9], a[10] ^ b[10], a[11] ^ b[11],
		a[12] ^ b[12], a[13] ^ b[13], a[14] ^ b[14], a[15] ^ b[15]);
	BB_DONE("ehci[%s] delta3: %08x %08x %08x %08x %08x %08x %08x %08x", when,
		a[16] ^ b[16], a[17] ^ b[17], a[18] ^ b[18], a[19] ^ b[19],
		a[20] ^ b[20], a[21] ^ b[21], a[22] ^ b[22], a[23] ^ b[23]);
	BB_DONE("ehci[%s] delta4: %08x %08x %08x %08x %08x %08x %08x %08x", when,
		a[24] ^ b[24], a[25] ^ b[25], a[26] ^ b[26], a[27] ^ b[27],
		a[28] ^ b[28], a[29] ^ b[29], a[30] ^ b[30], a[31] ^ b[31]);
}

/* First wl* interface, or "wlan0" if there is none yet. */
static int wl_ifname(char *out, size_t n)
{
	DIR *d = opendir("/sys/class/net");
	struct dirent *de;

	if (d) {
		while ((de = readdir(d)) != NULL) {
			if (de->d_name[0] != 'w' || de->d_name[1] != 'l')
				continue;
			snprintf(out, n, "%s", de->d_name);
			closedir(d);
			return 1;
		}
		closedir(d);
	}
	snprintf(out, n, "wlan0");
	return 0;
}

/*
 * Force a fresh enumeration of the WiFi dongle.
 *
 * Measured 2026-11-28: the first instance stops completing bulk transfers a few
 * seconds after the firmware download (control transfers keep working), and a
 * deauthorise/re-authorise brings bulk back -- the next MCU command after the
 * re-probe returned 0.  So hand the chip a clean instance before touching RF.
 */
static int usb_reenum(void)
{
	static const char *auth = "/sys/bus/usb/devices/1-1/authorized";
	int af = open(auth, O_WRONLY);

	if (af < 0)
		return -1;
	if (write(af, "0", 1) != 1) { close(af); return -1; }
	close(af);
	usleep(500 * 1000);
	af = open(auth, O_WRONLY);
	if (af < 0)
		return -1;
	if (write(af, "1", 1) != 1) { close(af); return -1; }
	close(af);
	return 0;
}


/* One-line USB power state, read from sysfs (no driver involvement). */
static void usb_power(const char *tag)
{
	static const char *const f[] = {
		"/sys/bus/usb/devices/1-1/power/runtime_status",
		"/sys/bus/usb/devices/1-1/power/control",
		"/sys/bus/usb/devices/1-1/power/autosuspend_delay_ms",
	};
	char v[3][32];
	int i;

	for (i = 0; i < 3; i++) {
		int fd = open(f[i], O_RDONLY);
		ssize_t n = -1;

		v[i][0] = 0;
		if (fd >= 0) {
			n = read(fd, v[i], sizeof(v[i]) - 1);
			close(fd);
			if (n > 0) {
				v[i][n] = 0;
				if (strchr(v[i], '\n'))
					*strchr(v[i], '\n') = 0;
			}
		}
		if (n <= 0)
			snprintf(v[i], sizeof(v[i]), "(none)");
	}
	BB_DONE("usb[%s]: status=%s control=%s delay=%s", tag,
		v[0], v[1], v[2]);
}

/* Write a one-shot value to a sysfs file; returns 0 on success. */
static int sysfs_write(const char *path, const char *val)
{
	int fd = open(path, O_WRONLY);

	if (fd < 0)
		return -1;
	if (write(fd, val, strlen(val)) != (ssize_t)strlen(val)) {
		close(fd);
		return -1;
	}
	close(fd);
	return 0;
}


/* Read one '\n'-terminated line; returns length (0 at EOF). */
static int readline_fd(int fd, char *buf, int cap)
{
	int n = 0;

	while (n < cap - 1) {
		char c;
		ssize_t r = read(fd, &c, 1);

		if (r <= 0)
			break;
		if (c == '\n')
			break;
		buf[n++] = c;
	}
	buf[n] = 0;
	return n;
}


/*
 * Give a child a pty for stdout/stderr.
 *
 * wpa_supplicant logs with printf(); when stdout is a plain file or a pipe the
 * C library block-buffers it, so a short run leaves the log empty and we spent
 * several rounds reading "0 lines".  With a tty it is line-buffered and the text
 * is readable from the master as soon as it is written.
 * Returns the master fd, or -1 (slave path in *slave when it succeeds).
 */
static int pty_open(char *slave, size_t n)
{
	int mfd = posix_openpt(O_RDWR | O_NOCTTY);
	const char *sn;

	if (mfd < 0)
		return -1;
	if (grantpt(mfd) != 0 || unlockpt(mfd) != 0) {
		close(mfd);
		return -1;
	}
	sn = ptsname(mfd);
	if (!sn) {
		close(mfd);
		return -1;
	}
	snprintf(slave, n, "%s", sn);
	return mfd;
}

/* Copy whatever the child wrote to the pty onto the medium, line by line. */
static void dump_pty(int mfd, const char *tag, int max_lines)
{
	char buf[512], line[200];
	int n, i = 0, li = 0, ll = 0;
	int fl = fcntl(mfd, F_GETFL, 0);

	if (mfd < 0)
		return;
	fcntl(mfd, F_SETFL, fl | O_NONBLOCK);
	while (li < max_lines && (n = read(mfd, buf, sizeof(buf))) > 0) {
		for (i = 0; i < n && li < max_lines; i++) {
			if (buf[i] == '\n' || ll >= (int)sizeof(line) - 1) {
				line[ll] = 0;
				bb_log(BB_TAG_RESULT, "%s: %s", tag, line);
				li++;
				ll = 0;
			} else if (buf[i] != '\r') {
				line[ll++] = buf[i];
			}
		}
	}
	if (ll > 0 && li < max_lines) {
		line[ll] = 0;
		bb_log(BB_TAG_RESULT, "%s: %s", tag, line);
		li++;
	}
	BB_DONE("%s: %d lines", tag, li);
}


/*
 * Write only the tail of the kernel log to the medium.
 *
 * Needed while wpa_supplicant is running: the interesting driver prints happen
 * inside that window and the box can die before the full dump at the end (wifi48),
 * but a full dump every few seconds would cost hundreds of eMMC write+fsync
 * cycles -- which is itself what hung the box in wifi44.  Lines are prefixed "t: "
 * so they can be told apart from the full dumps.
 */
static void bb_dump_tail(size_t nbytes)
{
	static char buf[LOG_MAX];
	const char *p, *nl;
	long n;
	int cnt = 0;

	n = syscall(SYS_syslog, 3 /* READ_ALL */, buf, sizeof(buf) - 1);
	if (n <= 0)
		return;
	p = ((size_t)n > nbytes) ? buf + n - nbytes : buf;
	nl = memchr(p, '\n', buf + n - p);
	if (nl)
		p = nl + 1;
	while (p < buf + n && cnt < 80) {
		size_t len;
		char line[200];

		nl = memchr(p, '\n', buf + n - p);
		len = nl ? (size_t)(nl - p) : (size_t)(buf + n - p);
		if (len > sizeof(line) - 1)
			len = sizeof(line) - 1;
		memcpy(line, p, len);
		line[len] = 0;
		bb_log(BB_TAG_RESULT, "t: %s", line);
		cnt++;
		if (!nl)
			break;
		p = nl + 1;
	}
	BB_DONE("tail: %d lines", cnt);
}


/* Compact link state for every interface; used after the deferred drivers have
 * had time to probe (the ethernet one runs 20 s in). */
static void net_dump_links(const char *when)
{
	DIR *d = opendir("/sys/class/net");
	struct dirent *de;

	if (!d) {
		BB_DONE("links[%s]: /sys/class/net missing", when);
		return;
	}
	while ((de = readdir(d)) != NULL) {
		char p[128], mac[32] = "(none)", car[16] = "-", spd[16] = "-";
		int f;

		if (de->d_name[0] == '.')
			continue;
		snprintf(p, sizeof(p), "/sys/class/net/%s/address", de->d_name);
		f = open(p, O_RDONLY);
		if (f >= 0) {
			if (read(f, mac, sizeof(mac) - 1) > 0)
				mac[strcspn(mac, "\n")] = 0;
			close(f);
		}
		snprintf(p, sizeof(p), "/sys/class/net/%s/carrier", de->d_name);
		f = open(p, O_RDONLY);
		if (f >= 0) {
			if (read(f, car, sizeof(car) - 1) > 0)
				car[strcspn(car, "\n")] = 0;
			close(f);
		}
		snprintf(p, sizeof(p), "/sys/class/net/%s/speed", de->d_name);
		f = open(p, O_RDONLY);
		if (f >= 0) {
			if (read(f, spd, sizeof(spd) - 1) > 0)
				spd[strcspn(spd, "\n")] = 0;
			close(f);
		}
		BB_DONE("links[%s]: %s mac=%s carrier=%s speed=%s",
			when, de->d_name, mac, car, spd);
	}
	closedir(d);
}

/*
 * Configure a static IPv4 address on eth0 and send one ICMP echo to the gateway.
 * A reply proves the whole path at once: ARP out, frame TX, PHY/PHY-link, frame
 * RX and the interrupt.  Everything is hand-rolled because the initramfs has no
 * libc helpers beyond the syscalls.
 */
static void eth_ping_sz(const char *ifname, const char *addr, const char *mask,
			const char *gw, int payload);

static void eth_ping(const char *ifname, const char *addr, const char *mask,
		     const char *gw)
{
	/* 42-byte ARP frames work in both directions while ~98-byte ICMP frames do
	 * not, so probe the size dependence: 0/4/32 bytes of payload. */
	eth_ping_sz(ifname, addr, mask, gw, 0);
	eth_ping_sz(ifname, addr, mask, gw, 4);
	eth_ping_sz(ifname, addr, mask, gw, 32);
}

static void eth_ping_sz(const char *ifname, const char *addr, const char *mask,
			const char *gw, int payload)
{
	int sk = socket(AF_INET, SOCK_DGRAM, 0);
	struct ifreq ifr;
	struct sockaddr_in sin;

	if (sk < 0) {
		BB_DONE("ip: no socket errno=%d", errno);
		return;
	}
	memset(&ifr, 0, sizeof(ifr));
	strncpy(ifr.ifr_name, ifname, IFNAMSIZ - 1);
	sin.sin_family = AF_INET;
	inet_aton(addr, &sin.sin_addr);
	memcpy(&ifr.ifr_addr, &sin, sizeof(sin));
	if (ioctl(sk, SIOCSIFADDR, &ifr) != 0)
		BB_DONE("ip: SIOCSIFADDR failed errno=%d", errno);
	else
		BB_DONE("ip: %s address %s", ifname, addr);
	inet_aton(mask, &sin.sin_addr);
	memcpy(&ifr.ifr_addr, &sin, sizeof(sin));
	if (ioctl(sk, SIOCSIFNETMASK, &ifr) != 0)
		BB_DONE("ip: SIOCSIFNETMASK failed errno=%d", errno);
	else
		BB_DONE("ip: %s mask %s", ifname, mask);
	close(sk);

	/* ICMP echo through a raw socket: the kernel fills in the IP header. */
	{
		/* Prefer a ping socket: the kernel builds the ICMP header and its
		 * checksum (our hand-rolled raw echo arrived with a bad checksum --
		 * measured on the host as Icmp InCsumErrors +3, net62c), and the kernel
		 * also matches the reply for us. */
		/* A ping socket only works if this group may create one; the default
		 * ping_group_range excludes us, which silently fell back to a raw socket
		 * and our own (rejected) checksum.  Open the range first. */
		int r;
		int pf = open("/proc/sys/net/ipv4/ping_group_range", O_WRONLY);

		if (pf >= 0) {
			if (write(pf, "0 2147483647", 12) != 12)
				BB_DONE("ping: ping_group_range write failed errno=%d", errno);
			close(pf);
		}
		r = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP);
		if (r < 0) {
			BB_DONE("ping: ping socket refused errno=%d, using raw", errno);
			r = socket(AF_INET, SOCK_RAW, IPPROTO_ICMP);
		}
		struct {
			uint8_t type, code;
			uint16_t csum, id, seq;
			uint32_t magic;
			uint8_t pad[32];
		} __attribute__((packed)) pkt;
		struct sockaddr_in to;
		struct timeval tv = { .tv_sec = 2, .tv_usec = 0 };
		uint8_t buf[256];
		ssize_t n;

		if (r < 0) {
			BB_DONE("ping: raw socket failed errno=%d", errno);
			return;
		}
		memset(&pkt, 0, sizeof(pkt));
		pkt.type = 8;			/* echo request */
		pkt.id = 0x7642;
		pkt.seq = 1;
		pkt.magic = 0x4d373634;		/* "M764" */
		if (r >= 0 && 1) {
			/* ping socket path: leave the header fields to the kernel */
			pkt.type = 8;
			pkt.code = 0;
			pkt.csum = 0;
			goto send_it;
		}
		{
			/* Byte-wise so the packed struct never needs 2-byte alignment. */
			const uint8_t *b = (const uint8_t *)&pkt;
			uint32_t sum = 0;
			int i;

			for (i = 0; i < 8 + payload; i += 2)
				sum += ((uint32_t)b[i] << 8) | b[i + 1];
			while (sum >> 16)
				sum = (sum & 0xffff) + (sum >> 16);
			pkt.csum = (uint16_t)~sum;
		}
send_it:
		memset(&to, 0, sizeof(to));
		to.sin_family = AF_INET;
		inet_aton(gw, &to.sin_addr);
		n = sendto(r, &pkt, 8 + payload, 0, (struct sockaddr *)&to,
			   sizeof(to));
		BB_DONE("ping[pl=%d]: sendto(%s) -> %d", payload, gw, (int)n);
		setsockopt(r, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
		n = recv(r, buf, sizeof(buf), 0);
		if (n > 0) {
			/* buf[0..19] is the IP header, then ICMP */
			if ((size_t)n > 20 + 8)
				BB_DONE("ping: reply %d bytes, icmp type %u",
					(int)n, buf[20]);
			else
				BB_DONE("ping: short reply %d", (int)n);
		} else {
			BB_DONE("ping: no reply (%d, errno=%d)", (int)n, errno);
		}
		close(r);
	}
}

/* One-line counter snapshot for an interface (proves whether frames moved). */
static void eth_stats(const char *ifname, const char *when)
{
	static const char *const f[] = { "tx_packets", "rx_packets",
					 "tx_bytes", "rx_bytes", "tx_errors", "rx_errors" };
	unsigned long v[6] = { 0 };
	int i;

	for (i = 0; i < 6; i++) {
		char p[128];
		int fd;

		snprintf(p, sizeof(p), "/sys/class/net/%s/statistics/%s",
			 ifname, f[i]);
		fd = open(p, O_RDONLY);
		if (fd >= 0) {
			char b[32];
			ssize_t n = read(fd, b, sizeof(b) - 1);

			if (n > 0) {
				b[n] = 0;
				v[i] = strtoul(b, NULL, 10);
			}
			close(fd);
		}
	}
	BB_DONE("stats[%s]: tx_pkt=%lu rx_pkt=%lu tx_b=%lu rx_b=%lu tx_err=%lu rx_err=%lu",
		when, v[0], v[1], v[2], v[3], v[4], v[5]);
}


/*
 * Look at the EMAC's RX descriptor ring through /dev/mem.
 *
 * net16 showed the MAC's own good-frame counter rising while MDev_EMAC_rx() never
 * ran, so either the MAC never marks a descriptor done (RX DMA pointed elsewhere or
 * disabled) or it does and the driver's read path is broken.  Descriptors live at
 * PA 0x21100000 (RX_DESC_TABLE_SIZE = 32 * 8 bytes), the buffers at 0x21100100;
 * bit 0 of .addr is EMAC_DESC_DONE.  This also self-tests /dev/mem: the first line
 * says whether the mapping worked at all, so "no data" can never be misread.
 */
static void emac_desc_probe(const char *when)
{
	volatile uint32_t *d = map_pa(0x21100000UL, 0x1000);
	int i, done = 0;

	if (!d) {
		BB_DONE("devmem[%s]: mmap 0x21100000 failed errno=%d", when, errno);
		return;
	}
	BB_DONE("devmem[%s]: mapped 0x21100000 ok", when);
	for (i = 0; i < 32; i++) {
		uint32_t a = d[i * 2], sz = d[i * 2 + 1];

		if (a & 1)
			done++;
		if (i < 6)
			BB_DONE("desc[%d]: addr=%08x size=%08x done=%d",
				i, a, sz, !!(a & 1));
	}
	BB_DONE("desc[%s]: %d/32 DONE set", when, done);
	/* Canary: a marker in the same page but past the ring.  The driver prints the
	 * same word from its own mapping; equal means "same physical page, so the
	 * disagreement is cache maintenance", different means "not the same page". */
	d[0xF00 / 4] = 0x4d373634UL;
	BB_DONE("canary[%s]: wrote 0x4d373634 at 0x21100f00 -> %#x",
		when, d[0xF00 / 4]);
		/* The driver parks the first received frame here (0x21100f10..) plus its
		 * length (0x21100f30), so the bytes reach us without printk. */
		{
			volatile uint8_t *fh = (volatile uint8_t *)d + 0xF10;

			BB_DONE("framehdr[%s]: %02x%02x%02x%02x%02x%02x|%02x%02x%02x%02x%02x%02x|%02x%02x|%02x%02x%02x%02x%02x%02x len=%u",
				when, fh[0], fh[1], fh[2], fh[3], fh[4], fh[5],
				fh[6], fh[7], fh[8], fh[9], fh[10], fh[11],
				fh[12], fh[13], fh[14], fh[15], fh[16], fh[17],
				d[0xF30 / 4]);
			{
				volatile uint8_t *f2 = (volatile uint8_t *)d + 0xF60;

				BB_DONE("frame2hdr[%s]: %02x%02x%02x%02x%02x%02x|%02x%02x%02x%02x%02x%02x|%02x%02x idx=%u buf_off=%#x rxbuf_off=%#x",
					when, f2[0], f2[1], f2[2], f2[3], f2[4], f2[5],
					f2[6], f2[7], f2[8], f2[9], f2[10], f2[11],
					f2[12], f2[13], d[0xF34 / 4], d[0xF40 / 4],
					d[0xF44 / 4]);
			}
		}

	{
		/* mmap needs a page-aligned offset: map the page, step over the
		 * descriptor table by hand (0x100 = 32 * 8 bytes). */
		volatile uint8_t *page = map_pa(0x21100000UL, 0x20000);
		volatile uint8_t *b0, *b1;

		if (!page) {
			BB_DONE("devmem[%s]: rx page map failed errno=%d",
				when, errno);
			return;
		}
		b0 = page + 0x100;		/* RX_BUFFER_BASE */
		b1 = page + 0x900;		/* second RX buffer (entry size 0x800) */
		BB_DONE("rxbuf0[%s]: %02x%02x%02x%02x%02x%02x|%02x%02x%02x%02x%02x%02x|%02x%02x %02x%02x",
			when, b0[0], b0[1], b0[2], b0[3], b0[4], b0[5],
			b0[6], b0[7], b0[8], b0[9], b0[10], b0[11],
			b0[12], b0[13], b0[14], b0[15]);
		BB_DONE("rxbuf1[%s]: %02x%02x%02x%02x%02x%02x|%02x%02x%02x%02x%02x%02x|%02x%02x %02x%02x",
			when, b1[0], b1[1], b1[2], b1[3], b1[4], b1[5],
			b1[6], b1[7], b1[8], b1[9], b1[10], b1[11],
			b1[12], b1[13], b1[14], b1[15]);
	}
}


/*
 * Dump /proc/interrupts: shows which Linux irq the emac actually got, whether the
 * GIC line we expected (SPI 9 -> virq 41) exists, and how many times our handler
 * fired.  net17 proved the MAC fills RX descriptors while nothing processes them,
 * so the interrupt is the next suspect.
 */
static void dump_interrupts(const char *when)
{
	int f = open("/proc/interrupts", O_RDONLY);
	char buf[1200];
	ssize_t n;
	int off = 0, lines = 0;

	if (f < 0) {
		BB_DONE("irqs[%s]: /proc/interrupts missing errno=%d", when, errno);
		return;
	}
	n = read(f, buf, sizeof(buf) - 1);
	close(f);
	if (n <= 0) {
		BB_DONE("irqs[%s]: empty", when);
		return;
	}
	buf[n] = 0;
	while (off < n && lines < 14) {
		char *nl = strchr(buf + off, '\n');
		int len = nl ? (int)(nl - (buf + off)) : (int)(n - off);

		if (len > 110)
			len = 110;
		if (len > 0) {
			buf[off + len] = 0;
			bb_log(BB_TAG_RESULT, "irq[%s]: %s", when, buf + off);
			lines++;
		}
		if (!nl)
			break;
		off = (int)(nl - buf) + 1;
	}
	BB_DONE("irqs[%s]: %d lines", when, lines);
}


/*
 * Read the EMAC interrupt trio through /dev/mem: ISR (0x24), IER (0x28), IMR (0x30)
 * at the block base 0x1F204000.  net18 showed descriptors going DONE while
 * /proc/interrupts kept the handler at zero, and MDev_EMAC_open() does write IER,
 * so either IMR masks the source, IER did not land, or SPI 9 is the wrong line.
 */
static void emac_irq_probe(const char *when)
{
	volatile uint32_t *e = map_pa(0x1f204000UL, 0x1000);

	if (!e) {
		BB_DONE("emacreg[%s]: map failed errno=%d", when, errno);
		return;
	}
	/*
	 * Indexed addressing: MStar register N lives at byte 2N (the HAL does
	 * "base + (reg << 1) - (reg & 1)").  The earlier raw-offset reads were
	 * landing on the neighbouring register, which is why "IER" looked stuck.
	 */
	{
		volatile uint8_t *b = (volatile uint8_t *)e;

		BB_DONE("emacidx[%s]: RBQP=%04x ISR=%04x IER=%04x IMR=%04x INTCLR=%04x",
			when,
			*(volatile uint16_t *)(b + 2 * 0x18),
			*(volatile uint16_t *)(b + 2 * 0x24),
			*(volatile uint16_t *)(b + 2 * 0x28),
			*(volatile uint16_t *)(b + 2 * 0x30),
			*(volatile uint16_t *)(b + 2 * 0x2c));
	}
	BB_DONE("emacreg[%s]: ISR=%08x IER=%08x IMR=%08x RBQP=%08x",
		when, e[0x24 / 4], e[0x28 / 4], e[0x30 / 4], e[0x18 / 4]);
	/* Dump the whole low register block so we can see which offset actually holds
	 * the ring pointer (RBQP reads 0, which is suspicious: the write may be going
	 * to the wrong offset on this chip).  Look for 0x01100000 / 0x21100000. */
	BB_DONE("emacrw[%s]: %08x %08x %08x %08x %08x %08x %08x %08x",
		when, e[0], e[1], e[2], e[3], e[4], e[5], e[6], e[7]);
	BB_DONE("emacrw[%s]: %08x %08x %08x %08x %08x %08x %08x %08x",
		when, e[8], e[9], e[10], e[11], e[12], e[13], e[14], e[15]);
	BB_DONE("emacrw[%s]: %08x %08x %08x %08x %08x %08x %08x %08x",
		when, e[16], e[17], e[18], e[19], e[20], e[21], e[22], e[23]);
}


/* Dump the first few lines of a /proc file (ARP table, dev stats). */
static void dump_proc(const char *path, const char *tag, int maxl)
{
	int f = open(path, O_RDONLY);
	char buf[800];
	ssize_t n;
	int off = 0, lines = 0;

	if (f < 0) {
		BB_DONE("%s: missing errno=%d", tag, errno);
		return;
	}
	n = read(f, buf, sizeof(buf) - 1);
	close(f);
	if (n <= 0) {
		BB_DONE("%s: empty", tag);
		return;
	}
	buf[n] = 0;
	while (off < n && lines < maxl) {
		char *nl = strchr(buf + off, '\n');
		int len = nl ? (int)(nl - (buf + off)) : (int)(n - off);

		if (len > 120)
			len = 120;
		if (len > 0) {
			buf[off + len] = 0;
			bb_log(BB_TAG_RESULT, "%s: %s", tag, buf + off);
			lines++;
		}
		if (!nl)
			break;
		off = (int)(nl - buf) + 1;
	}
}


/*
 * Find where the MAC actually puts received frames: scan the 64 KiB window that
 * holds the RX ring and buffers for a broadcast destination MAC (ff:ff:..) or for
 * our own address as the source.  Prints the offset and the first 14 bytes, which
 * tells us the true buffer base instead of guessing new ones.
 */
static void emac_scan_frames(const char *when)
{
	static const uint8_t our_mac[6] = { 0x2c, 0xe0, 0x32, 0x54, 0xeb, 0xa8 };
	volatile uint8_t *p = map_pa(0x21100000UL, 0x10000);
	int i, hits = 0;

	if (!p) {
		BB_DONE("scan[%s]: map failed errno=%d", when, errno);
		return;
	}
	for (i = 0; i + 20 < 0x10000 && hits < 8; i++) {
		int bcast = p[i] == 0xff && p[i+1] == 0xff && p[i+2] == 0xff &&
			    p[i+3] == 0xff && p[i+4] == 0xff && p[i+5] == 0xff;
		int src_us = !memcmp((const void *)(p + i + 6), our_mac, 6);

		if (!bcast && !src_us)
			continue;
		BB_DONE("scan[%s]: %s @+%#x %02x%02x%02x%02x%02x%02x|%02x%02x%02x%02x%02x%02x|%02x%02x",
			when, bcast ? "bcast-dst" : "our-src", i,
			p[i], p[i+1], p[i+2], p[i+3], p[i+4], p[i+5],
			p[i+6], p[i+7], p[i+8], p[i+9], p[i+10], p[i+11],
			p[i+12], p[i+13]);
		hits++;
		i += 40;		/* skip past this frame */
	}
	BB_DONE("scan[%s]: %d hits", when, hits);
}


/*
 * Hunt for the RX ring base register: scan a register window for a word that looks
 * like a pointer into our descriptor region (bus form 0x0110_xxxx, CPU form
 * 0x2110_xxxx) or exactly one of the values we programme.  The m7322 HAL's RBQP
 * offset (0x18) reads back 0 on this chip, so the real one has to be found.
 */
static void emac_ptr_scan(const char *when, unsigned long base, unsigned long len)
{
	volatile uint32_t *r = map_pa(base & ~0xfffUL, len + 0x1000);
	unsigned long off;
	int hits = 0;

	if (!r) {
		BB_DONE("ptrscan[%s]: map %#lx failed errno=%d", when, base, errno);
		return;
	}
	for (off = 0; off + 4 <= len; off += 4) {
		uint32_t v = *(volatile uint32_t *)((volatile uint8_t *)r +
						    ((base & 0xfffUL) + off));
		if ((v >= 0x01100000UL && v < 0x01200000UL) ||
		    (v >= 0x21100000UL && v < 0x21200000UL) ||
		    v == 0x01100100UL || v == 0x21100100UL) {
			BB_DONE("ptrscan[%s]: +%#lx = %#x", when, off, v);
			if (++hits >= 12)
				break;
		}
	}
	BB_DONE("ptrscan[%s]: %d hits in %#lx..%#lx", when, hits, base, base + len);
}


/*
 * Snapshot the MAC's own view: the ring pointer lives in the XIU32 window at
 * 0x1F3A4200 + 0x30 (found by scanning, net49: 0x01100088 = descriptor #17).
 * Print the pointer, that descriptor, and the first bytes of the matching buffer
 * so we can see whether descriptor i really corresponds to buffer i.
 */
static void emac_ring_snapshot(const char *when)
{
	volatile uint32_t *x = map_pa(0x1f3a4000UL, 0x1000);
	volatile uint32_t *d = map_pa(0x21100000UL, 0x1000);
	unsigned long page = 0x21100000UL;
	uint32_t ptr, idx, a, sz, len;
	volatile uint8_t *fr;

	if (!x || !d) {
		BB_DONE("ring[%s]: map failed errno=%d", when, errno);
		return;
	}
	ptr = *(volatile uint32_t *)((volatile uint8_t *)x + 0x230);
	idx = ((ptr & ~7UL) - 0x1100000UL) / 8;
	BB_DONE("ring[%s]: ptr=%#x idx=%u", when, ptr, idx);
	if (idx >= 32) {
		BB_DONE("ring[%s]: idx out of range", when);
		return;
	}
	a = d[idx * 2];
	sz = d[idx * 2 + 1];
	len = sz & 0x7ffUL;
	BB_DONE("ring[%s]: desc[%u] addr=%#x size=%#x len=%u", when, idx, a, sz, len);
	{
		volatile uint8_t *pagep = map_pa(page, 0x20000);

		if (!pagep) {
			BB_DONE("ring[%s]: buffer page map failed errno=%d", when, errno);
			return;
		}
		fr = pagep + 0x100 + 0x800 * idx;
		BB_DONE("ring[%s]: buf[%u] %02x%02x%02x%02x%02x%02x|%02x%02x%02x%02x%02x%02x|%02x%02x",
			when, idx, fr[0], fr[1], fr[2], fr[3], fr[4], fr[5],
			fr[6], fr[7], fr[8], fr[9], fr[10], fr[11], fr[12], fr[13]);
	}
}


/* Send one UDP datagram with a kernel-built IP header: separates "our ICMP is
 * malformed" from "outbound IP does not work at all". */
static void eth_udp(const char *dst, int port, const char *tag)
{
	int s = socket(AF_INET, SOCK_DGRAM, 0);
	struct sockaddr_in to;

	if (s < 0) {
		BB_DONE("udp[%s]: socket errno=%d", tag, errno);
		return;
	}
	memset(&to, 0, sizeof(to));
	to.sin_family = AF_INET;
	to.sin_port = htons(port);
	inet_aton(dst, &to.sin_addr);
	{
		const char *msg = "M7642-PROBE";
		ssize_t n = sendto(s, msg, strlen(msg), 0, (struct sockaddr *)&to,
				   sizeof(to));

		BB_DONE("udp[%s]: sendto(%s:%d) -> %d errno=%d", tag, dst, port,
			(int)n, n < 0 ? errno : 0);
	}
	close(s);
}


/*
 * Which interrupt register is actually writable on this chip?
 *
 * The m7322 HAL says IER lives at 0x28, but writing the RX bits there changes
 * nothing (read back 0x1fb8 forever, net66/net67).  Walk the low block and, for
 * every 32-bit slot, save it, write 0xFFFF, read back, restore.  A slot that
 * reads back 0xFFFF is writable -- that is where an enable mask can live.
 */
static void emac_regw_probe(const char *when)
{
	volatile uint8_t *e = map_pa(0x1f204000UL, 0x1000);
	int idx;

	if (!e) {
		BB_DONE("regprobe[%s]: map failed errno=%d", when, errno);
		return;
	}
	/*
	 * MStar register blocks are indexed, not byte-addressed: the HAL computes
	 * "base + (reg << 1) - (reg & 1)", i.e. register N lives at byte 2N.  Reading
	 * raw offsets (the earlier mistake) lands on the neighbouring register, so
	 * everything below goes through 2*index and 16-bit accesses.
	 */
	BB_DONE("regprobe[%s]: idx  @byte  old     write-ffff->rb", when);
	for (idx = 0; idx <= 0x40; idx++) {
		volatile uint16_t *r = (volatile uint16_t *)(e + 2 * idx);
		uint16_t old = *r, rb;

		*r = 0xffff;
		rb = *r;
		*r = old;
		if (idx == 0x18 || idx == 0x24 || idx == 0x28 || idx == 0x30 ||
		    idx == 0x34 || (rb == 0xffff))
			BB_DONE("reg[%#04x] @%#04x %#06x -> %#06x%s", idx, 2 * idx,
				old, rb, rb == 0xffff ? "  WRITABLE" : "");
	}
}


/*
 * Is the MAC a standard Cadence GEM?  Upstream macb decides with
 * hw_is_gem(): read MACB_MID (0xFC) and check IDNUM = (id >> 16) & 0xfff >= 2.
 * Our aperture may or may not double the byte offset (the HAL does reg<<1), so
 * read both conventions and report both.
 */
static void emac_mid_probe(const char *when)
{
	volatile uint8_t *e = map_pa(0x1f204000UL, 0x1000);
	uint32_t raw, dbl;
	uint16_t lo, hi;

	if (!e) {
		BB_DONE("mid[%s]: map failed errno=%d", when, errno);
		return;
	}
	raw = *(volatile uint32_t *)(e + 0xfc);
	dbl = *(volatile uint32_t *)(e + 0x1f8);
	lo = *(volatile uint16_t *)(e + 0x1f8);
	hi = *(volatile uint16_t *)(e + 0x1fa);
	BB_DONE("mid[%s]: @0xfc=%#x (idnum=%u rev=%#x)", when, raw,
		(raw >> 16) & 0xfff, raw & 0xffff);
	BB_DONE("mid[%s]: @0x1f8=%#x (idnum=%u rev=%#x) 16lo=%#x 16hi=%#x",
		when, dbl, (dbl >> 16) & 0xfff, dbl & 0xffff, lo, hi);
	BB_DONE("mid[%s]: ncr@0x00=%#x ncfgr@0x04=%#x ncfgr@0x08=%#x buff@0x1c=%#x buff@0x38=%#x",
		when,
		*(volatile uint32_t *)(e + 0x00), *(volatile uint32_t *)(e + 0x04),
		*(volatile uint32_t *)(e + 0x08), *(volatile uint32_t *)(e + 0x1c),
		*(volatile uint32_t *)(e + 0x38));
}


/*
 * Why did macb not bind?  A driver stuck on -EPROBE_DEFER is silent, so ask the
 * kernel directly: the deferred list plus the platform device's bound driver.
 */
static void macb_probe_state(const char *when)
{
	struct stat st;
	int f;

	if (stat("/sys/bus/platform/devices", &st) != 0) {
		BB_DONE("macb[%s]: no sysfs platform devices", when);
		return;
	}
	mkdir("/sys/kernel/debug", 0755);
	if (mount("none", "/sys/kernel/debug", "debugfs", 0, NULL) != 0) {
		/* already mounted is fine */
	}
	f = open("/sys/kernel/debug/devices_deferred", O_RDONLY);
	BB_STEP("macb[%s]: deferred list:", when);
	if (f >= 0) {
		char b[512];
		int n = read(f, b, sizeof(b) - 1);

		close(f);
		if (n > 0) {
			char *p = b, *q;

			b[n] = 0;
			while (p && *p) {
				q = strchr(p, '\n');
				if (q) *q = 0;
				BB_DONE("macb[%s]: deferred: %s", when, p);
				p = q ? q + 1 : NULL;
			}
		} else {
			BB_DONE("macb[%s]: deferred list empty", when);
		}
	} else {
		BB_DONE("macb[%s]: cannot read devices_deferred errno=%d", when, errno);
	}
	/* Which platform devices exist, and does ours carry an of_node? */
	{
		DIR *dp = opendir("/sys/bus/platform/devices");
		struct dirent *de;
		int shown = 0;

		if (dp) {
			while ((de = readdir(dp)) && shown < 40) {
				if (de->d_name[0] == '.')
					continue;
				if (strstr(de->d_name, "ethernet") ||
				    strstr(de->d_name, "macb") ||
				    strstr(de->d_name, "1f204000")) {
					BB_DONE("macb[%s]: dev %s", when, de->d_name);
					shown++;
				}
			}
			closedir(dp);
		}
		if (!shown)
			BB_DONE("macb[%s]: no ethernet-ish platform device at all", when);
	}
	{
		static const char *const ue[] = {
			"/sys/bus/platform/devices/1f204000.ethernet/uevent",
			"/sys/bus/platform/devices/1f204000.ethernet/of_node/name",
		};
		int k;

		for (k = 0; k < 2; k++) {
			int fd = open(ue[k], O_RDONLY);
			char b[512];

			if (fd >= 0) {
				int n = read(fd, b, sizeof(b) - 1);

				close(fd);
				if (n > 0) {
					int j;

					for (j = 0; j < n; j++)
						if (b[j] == 0 || b[j] == '\n') b[j] = ' ';
					b[n] = 0;
					BB_DONE("macb[%s]: %s: %s", when,
						k ? "of_node/name" : "uevent", b);
				}
			} else {
				BB_DONE("macb[%s]: %s errno=%d", when,
					k ? "of_node/name" : "uevent", errno);
			}
		}
	}
	/* what the kernel actually sees for this node */
	{
		static const char *const files[] = {
			"/sys/bus/platform/devices/1f204000.ethernet/of_node/compatible",
			"/sys/bus/platform/devices/1f204000.ethernet/modalias",
		};
		int k;

		for (k = 0; k < 2; k++) {
			int fd = open(files[k], O_RDONLY);
			char b[256];

			if (fd >= 0) {
				int n = read(fd, b, sizeof(b) - 1);

				close(fd);
				if (n > 0) {
					int j;

					for (j = 0; j < n; j++)
						if (b[j] == 0) b[j] = ' ';
					b[n] = 0;
					BB_DONE("macb[%s]: %s = %s", when,
						k ? "modalias" : "compatible", b);
				}
			} else {
				BB_DONE("macb[%s]: cannot read %s errno=%d", when,
					files[k], errno);
			}
		}
	}
	/* and what the node itself looks like */
	f = open("/sys/bus/platform/devices/1f204000.ethernet/driver/uevent", O_RDONLY);
	BB_DONE("macb[%s]: 1f204000.ethernet driver=%s", when,
		f >= 0 ? "BOUND" : "unbound");
	if (f >= 0) close(f);
}


/*
 * Probe-stage breadcrumbs left by the macb glue in DRAM (0x2308f000): [0] magic,
 * [1] last stage reached, [2] write count.  A crashed boot never reaches /init,
 * so the *next* boot is the one that reports it (the gate in the driver stays
 * closed while the magic is set).  Clear the magic afterwards so the boot after
 * that tries the probe again.
 */
static void macb_stage_report(void)
{
	volatile uint32_t *p = map_pa(0x230b0000UL, 0x1000);

	if (!p) {
		BB_DONE("stage: map failed errno=%d", errno);
		return;
	}
	if (p[0] == 0x4d37364dU) {
		BB_DONE("stage: previous macb probe died at stage %#x (%u writes)",
			p[1], p[2]);
		/* Left in place on purpose: the driver's parity gate flips the counter
		 * itself (kernel writes to DRAM persist, userspace ones do not). */
	} else {
		BB_DONE("stage: no breadcrumb (previous probe did not die)");
	}
}


/*
 * Resident debug shell.
 *
 * Everything the shell needs is BusyBox, a fully static binary pulled from the
 * device's /vendor/bin (no mount involved: /system's ext4 wedges this port, but we
 * never need to mount it -- the binary is simply carried in this initramfs).
 *
 * /init forks it as a daemon and then waits, so this kernel stays resident instead
 * of handing over; typing "exit" in the shell ends it and the normal hand-over
 * continues.
 */
#define SHELL_PORT "2323"

/*
 * One shell is not enough while debugging a driver that can wedge a process: a
 * second, independent session lets us "kill -9" the stuck command and read dmesg.
 * So /init starts two supervisors on two ports; each respawns its own listener
 * (inittab "respawn"), and each session is a separate process tree.
 */
static void sh_run_port(const char *port)
{
	static char cmd[96];
	pid_t p;
	int st;

	/* A command that never returns (e.g. an MCU wait that blocks) used to wedge the
	 * shell forever: every later connection got no output.  Cap each session. */
	snprintf(cmd, sizeof(cmd),
		 "/bin/busybox timeout 60 /bin/busybox nc -l -p %s -e /bin/sh", port);
	for (;;) {
		p = fork();
		if (p < 0)
			_exit(1);
		if (p == 0) {
			execl("/bin/sh", "sh", "-c", cmd, (char *)NULL);
			_exit(127);
		}
		if (waitpid(p, &st, 0) < 0)
			_exit(1);
	}
}

static void sh_early(void)
{
	static const char *const ports[] = { "2323", "2324" };
	pid_t p;
	unsigned int i;

	if (access("/etc/m7642-shell", F_OK) != 0 &&
	    !cmdline_has("m7642_shell=1"))
		return;

	wdt_disarm();

	/* The kernel ring holds only a few seconds on this board, so every boot-time
	 * trace is gone by the time anyone looks.  Dump it to a file the shell can
	 * read instead. */
	{
		pid_t dp = fork();

		if (dp == 0) {
			/* First snapshot early, then again after the WiFi stack has been
			 * loaded and probed -- the ring is far too small to keep it. */
			execl("/bin/sh", "sh", "-c",
			      "dmesg > /tmp/boot-dmesg.txt 2>/dev/null; "
			      "sleep 25; dmesg > /tmp/boot-late.txt 2>/dev/null",
			      (char *)NULL);
			_exit(127);
		}
	}

	/* Keep feeding it.  The box used to reset a few minutes into shell mode, which
	 * truncated every multi-step experiment (associate -> dhcp -> ping).  Whether
	 * the reset comes from our own watchdog or the SoC one, disarming on a short
	 * period keeps the session alive. */
	{
		pid_t k = fork();

		if (k == 0) {
			for (;;) {
				wdt_disarm();
				sleep(5);
			}
		}
	}

	/* Bring the WiFi stack up as modules (see etc/load-wifi.sh).  Done here so the
	 * driver is available without a per-experiment flash: replace a .ko over the
	 * shell and rmmod/insmod it. */
	{
		pid_t lp = fork();

		if (lp == 0) {
			execl("/bin/sh", "sh", "/etc/load-wifi.sh", (char *)NULL);
			_exit(127);
		}
		/* Wait for it synchronously.  In switch_root mode the root changes
		 * underneath this child, and it then looks for /lib/modules inside the
		 * Debian tree, where there is no such directory: measured 2026-12-01,
		 * a boot where all 19 modules were reported "MISSING" while the very
		 * same files were demonstrably present in the initramfs.  A few seconds
		 * of boot time is cheaper than a flaky race. */
		if (lp > 0)
			waitpid(lp, NULL, 0);
	}

	/* The module probe prints happen after boot-dmesg/boot-late were taken, and the
	 * 8 s ring buffer drops them quickly.  Capture them separately, once the load
	 * script has had time to finish. */
	{
		pid_t dp = fork();

		if (dp == 0) {
			sleep(12);
			execl("/bin/sh", "sh", "-c",
			      "dmesg > /tmp/wifi-load.txt 2>/dev/null", (char *)NULL);
			_exit(127);
		}
	}

	bb_log(BB_TAG_STEP, "shell: starting two supervisors (tcp/2323 and tcp/2324), watchdog disarmed");

	/* Wipe the stale "boot-recovery" command in misc.  `adb reboot recovery` sets it,
	 * and because our kernel hands over to the vendor kernel, mboot never runs again
	 * and the flag survives -- every later cold boot then lands in the recovery slot,
	 * which is the lockup that needed a rescue stick twice.  Clearing it here makes
	 * the next power-on go back to Android.  misc is mmcblk0p6; the command lives at
	 * offset 0 (see Documentation/mstar/m7642/misc-bcb-readout.md). */
	{
		int fd = -1, t;

		/* The partition nodes appear ~1.8 s in; /init runs at 0.7 s (RULES 7). */
		for (t = 0; t < 30 && fd < 0; t++) {
			fd = open("/dev/mmcblk0p6", O_WRONLY);
			if (fd < 0)
				sleep(1);
		}
		if (fd >= 0) {
			static const char zero[32];

			if (pwrite(fd, zero, sizeof(zero), 0) == sizeof(zero))
				bb_log(BB_TAG_STEP, "cleared the boot-recovery command in misc");
			close(fd);
		}
	}

	/* Opt-in (m7642_debian_root=1): probe the Debian userland on the data partition
	 * *without* giving up PID 1.  A child chroots in, runs a few commands and writes
	 * the result to /trace-debian, so even a broken userland cannot take the
	 * instrument down (RULES §7: /init is the instrument). */
	/* Gate on the userland being present rather than on a bootarg: setting bootargs
	 * means editing mboot's env, and this probe is safe anyway (it forks, chroots in
	 * a child and never gives up PID 1).  Still opt-in in the sense that nothing
	 * happens unless /data/local/root actually holds a Debian tree. */
	/* Mount first: the gate below tests a path inside the mounted filesystem, and
	 * /init runs long before the partition nodes exist (RULES 7). */
	{
		int mt = -1, tries;

		mkdir("/data", 0755);
		/* 2026-12-01 (see the archived /init.c this was recovered from): every
		 * boot died right here.  The tree is mounted rw by Android when we reboot,
		 * so our kernel has to replay the journal -- a burst of writes through the
		 * (slow, max_segs=1) mci path.  Mount read-only and without journal replay
		 * first: if the machine now survives, the burst is what kills it. */
		for (tries = 0; tries < 30 && mt < 0; tries++) {
			/* rw without noload, with the three quota options the volume needs.
			 * 2026-11-28 01:5x (bbf11): mount rw returned EINVAL with the message
			 * "The kernel was not built with CONFIG_QUOTA and CONFIG_QFMT_V2" --
			 * the volume carries the quota feature, so a rw mount needs QUOTA,
			 * QFMT_V2 and QUOTA_TREE.  With them the same mount returned rc=0,
			 * "recovery complete ... r/w with ordered data mode. Quota mode:
			 * journalled.", then write/fsync/read-back diff=0/umount/remount. */
			mt = mount("/dev/mmcblk0p26", "/data", "ext4", 0, NULL);
			if (mt < 0 && errno == EBUSY)
				mt = 0;
			if (mt < 0)
				sleep(1);
		}
	}

	/* Ladder step 8: become the Debian tree instead of resetting into Android.
	 *
	 * Opt-in by a *marker file*, not by a bootarg: the bootargs live in the
	 * built DTB, so a bootarg would mean a rebuild for every retry, while a
	 * marker can be armed from the running system -- and, more importantly,
	 * removed from Android (`su -c rm`) when an attempt wedges the box.
	 * With the marker absent this is a no-op, so the image still behaves
	 * exactly like wifi118 (RULES 7: /init is the instrument). */
	if (access("/data/local/root/.m7642-switch-root", F_OK) == 0 &&
	    access("/data/local/root/sbin/init.m7642", X_OK) == 0) {
		mkdir("/newroot", 0755);
		if (mount("/data/local/root", "/newroot", NULL, MS_BIND, NULL) == 0) {
			/*
			 * Disarm the watchdog we left armed as a fallback.  It is the right
			 * thing while /init is still the instrument, but once PID 1 belongs
			 * to sysvinit it resets a perfectly healthy Debian about a minute
			 * after it boots (measured 2026-12-05 13:58: Debian 13.8 up,
			 * / rw, ssh answering -- gone within two minutes).
			 */
			wdt_disarm();
			bb_log(BB_TAG_STEP, "step8: switch_root into /data/local/root (watchdog disarmed)");
			execl("/bin/busybox", "busybox", "switch_root",
			      "/newroot", "/sbin/init.m7642", (char *)NULL);
			/* Only reached if exec failed. */
			bb_log(BB_TAG_STEP, "step8: switch_root exec failed");
		} else {
			bb_log(BB_TAG_STEP, "step8: bind mount of /data/local/root failed");
		}
	}

	if (access("/data/local/root/bin/sh", X_OK) == 0 ||
	    cmdline_has("m7642_debian_root=1")) {
		pid_t dp = fork();

		if (dp == 0) {
			int fd;
			mkdir("/data/local/root/proc", 0755);
			mkdir("/data/local/root/sys", 0755);
			mkdir("/data/local/root/dev", 0755);
			mount("proc", "/data/local/root/proc", "proc", 0, NULL);
			mount("sysfs", "/data/local/root/sys", "sysfs", 0, NULL);
			mount("/dev", "/data/local/root/dev", NULL, MS_BIND, NULL);

			fd = open("/trace-debian", O_WRONLY | O_CREAT | O_TRUNC, 0644);
			if (fd >= 0) {
				dup2(fd, 1);
				dup2(fd, 2);
				close(fd);
			}
			if (chroot("/data/local/root") == 0 && chdir("/") == 0) {
				execl("/bin/sh", "sh", "-c",
				      "PATH=/usr/sbin:/usr/bin:/sbin:/bin;"
				      " echo CHROOT_OK; cat /etc/debian_version;"
				      " uname -m; dpkg --print-architecture;"
				      " ls -l /usr/sbin/iw /sbin/wpa_supplicant /bin/nc /sbin/init 2>&1",
				      (char *)NULL);
			}
			_exit(127);
		}
	}

	for (i = 0; i < sizeof(ports) / sizeof(ports[0]); i++) {
		p = fork();
		if (p == 0) {
			sh_run_port(ports[i]);
			_exit(1);
		}
	}
	/* Stay resident: the hand-over destroys this kernel (and both shells). */
	for (;;)
		if (waitpid(-1, NULL, 0) < 0)
			pause();
}

/*
 * Mount the Debian root the way an initramfs is supposed to, and switch to it if
 * the marker asks for it.  Returns only when the marker is absent or something
 * failed -- on success execl() never returns.
 */
static int switch_root_if_armed(void)
{
	int tries;

	mkdir("/data", 0755);
	for (tries = 0; tries < 30; tries++) {
		if (mount("/dev/mmcblk0p26", "/data", "ext4", 0, NULL) == 0 ||
		    errno == EBUSY)
			break;
		sleep(1);
	}
	if (tries >= 30) {
		bb_log(BB_TAG_STEP, "root: /data never mounted");
		return -1;
	}

	if (access("/data/local/root/.m7642-switch-root", F_OK) != 0 ||
	    access("/data/local/root/sbin/init.m7642", X_OK) != 0)
		return -1;

	mkdir("/newroot", 0755);
	if (mount("/data/local/root", "/newroot", NULL, MS_BIND, NULL) != 0) {
		bb_log(BB_TAG_STEP, "root: bind mount of /data/local/root failed");
		return -1;
	}

	/* Nothing below is our job any more: no probe, no dump, no sw_reset(). */
	wdt_disarm();
	bb_log(BB_TAG_STEP, "root: mounted, switch_root into /data/local/root");
	execl("/bin/busybox", "busybox", "switch_root",
	      "/newroot", "/sbin/init.m7642", (char *)NULL);
	bb_log(BB_TAG_STEP, "root: switch_root exec failed");
	return -1;
}

int main(void)
{
	/* Load the macb stack as early as possible: the kernel has already mounted the
	 * initramfs, so nothing needs mounting first.  macb is gated by its own
	 * m7642_enable parameter, so loading it does NOT touch the hardware; the
	 * hand-over happens later from userspace via sysfs.  Dependency order matters --
	 * macb first just gives "Unknown symbol". */
	load_mod("/lib/modules/7.3.5+/libphy.ko");
	load_mod("/lib/modules/7.3.5+/mdio_bus.ko");
	load_mod("/lib/modules/7.3.5+/mdio_devres.ko");
	load_mod("/lib/modules/7.3.5+/of_mdio.ko");
	load_mod("/lib/modules/7.3.5+/fwnode_mdio.ko");
	load_mod("/lib/modules/7.3.5+/fixed_phy.ko");
	load_mod("/lib/modules/7.3.5+/phylink.ko");
	load_mod("/lib/modules/7.3.5+/macb.ko");

	static struct report r;

	/* Boot marker: prove /init started even if every medium write fails.
	 * Without this, a run where bb_open() cannot reach the eMMC looks
	 * exactly like "the kernel died before userspace" (see
	 * static/N-wifi-miu.md 16.16). */
	{
		void *m = map_pa(REPORT_PA, 0x1000);

		if (m) {
			uint32_t *w = m;

			w[0] = 0x4d373634;	/* "M764" */
			w[1] = 9;		/* ver 9: /init started */
			w[8] = 1;		/* non-zero so a reader does not call it empty */
			msync(m, 0x1000, MS_SYNC);
		}
	}
	static char buf[LOG_MAX];
	long n;

	/* NOT a second mount: a stacked devtmpfs hides /dev/mmcblk0p12. */
	ensure_pseudo_fs();

	/* mboot's display registers, as soon as /dev exists and before anything
	 * else can touch them (both /dev/mem and /dev/kmsg need /dev, which is
	 * why this cannot sit any earlier than the mount above). */
	gop_snapshot();

	/*
	 * STANDARD ORDER, and the reason for it being here rather than later.
	 *
	 * Every Debian initramfs mounts the root and hands it to init before doing
	 * anything else; nothing user-space-looking happens in front of it.  This
	 * /init used to do the opposite: the ethernet probe (and, on failure, the
	 * handover path with sw_reset()) ran first, at 17.7-18.3 s, when /data did
	 * not exist yet -- so a switch-root guard could not see its marker, sw_reset
	 * fired, and the Debian session ended about two minutes later.
	 *
	 * Mount the root first.  If the switch-root marker is there, hand over
	 * immediately and never reach the probe/reset machinery below.
	 */
	/* Returns only when we are staying in probe mode; on success execl() never
	 * comes back.  Everything below is bring-up instrumentation. */
	(void)switch_root_if_armed();
	/* Ratelimiting swallowed 13-16 of the bulk-test lines at exactly the
	 * moment they mattered. */
	{
		int r = open("/proc/sys/kernel/printk_ratelimit", O_WRONLY);

		if (r >= 0) { if (write(r, "0", 1) < 0) { } close(r); }
		r = open("/proc/sys/kernel/printk_ratelimit_burst", O_WRONLY);
		if (r >= 0) { if (write(r, "0", 1) < 0) { } close(r); }
	}

	/*
	 * /dev/bus/usb/BBB/DDD for the bulk test.
	 *
	 * There is no "usbfs" *filesystem* to mount in a current kernel --
	 * drivers/usb/core/devio.c only registers a char device (major 189);
	 * mount("usbfs") therefore fails with ENODEV, and nothing creates the
	 * nodes because there is no udev here.  Make them ourselves: the minor
	 * is busnum*128 + devnum, so bus 1 device 2 is (189, 130).
	 */
	{
		int bus, dev;

		mkdir("/dev/bus", 0755);
		mkdir("/dev/bus/usb", 0755);
		for (bus = 1; bus <= 2; bus++) {
			char d[32];

			snprintf(d, sizeof(d), "/dev/bus/usb/%03d", bus);
			mkdir(d, 0755);
			for (dev = 1; dev <= 4; dev++) {
				char n[48];
				char nn[8];

				snprintf(nn, sizeof(nn), "%03d", dev);
				snprintf(n, sizeof(n), "%s/%s", d, nn);
				/* drivers/usb/core/hub.c:2691:
				 *   minor = (busnum - 1) * 128 + (devnum - 1)
				 * both one-based, so bus 1 device 2 is minor 1.
				 * Using bus*128+dev (130) made open() return ENODEV
				 * for every node, which is what kept the bulk test
				 * from ever submitting a URB. */
				if (mknod(n, S_IFCHR | 0666,
					  makedev(189, (bus - 1) * 128 + (dev - 1))) != 0 &&
				    errno != EEXIST)
					kmsg("m7642: mknod %s: errno=%d", n, errno);
			}
		}
	}

	/* m7642_wdt_ms=N: arm the hardware watchdog for N ms and never kick it. */
	{
		int f = open("/proc/cmdline", O_RDONLY);
		char cb[512];
		ssize_t cn = -1;

		if (f >= 0) {
			cn = read(f, cb, sizeof(cb) - 1);
			close(f);
		}
		if (cn > 0) {
			char *p2;

			cb[cn] = 0;
			p2 = strstr(cb, "m7642_wdt_ms=");
			if (p2) {
				uint32_t ms = (uint32_t)strtoul(p2 + 13, NULL, 0);

				if (ms) {
					/* Also plant a record where it can be read
					 * back afterwards: the point of this run is
					 * (a) does the dog bite at all and (b) does
					 * DRAM survive a watchdog reset (the AEON
					 * reset does, see CHANNEL.md). */
					void *r = map_pa(0x23090000UL, 0x1000);

					if (r) {
						uint32_t *w = r;

						w[0] = 0x4d373634;
						w[1] = 0x5444574d;	/* "MWDT" */
						w[2] = ms;
						w[3] = 0xc0dec0de;
						msync(r, 0x1000, MS_SYNC);
					}
					wdt_arm_ms(ms);
					/* m7642_wdt_wait: for testing the
					 * watchdog itself -- if it bites we never
					 * reach the message below. */
					if (strstr(cb, "m7642_wdt_wait")) {
						sleep(ms / 1000 + 3);
						kmsg("m7642: wdt: still alive %u ms after arming -- it did NOT bite",
						     ms + 3000);
					}
				}
			}
		}
	}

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
	 * m7642_fs_probe: file-level eMMC test (mount system read-only, mount
	 * userdata read-write, create/write/fsync/read/unlink one small file).
	 */
	{
		int f = open("/proc/cmdline", O_RDONLY);
		char cb[512];
		ssize_t cn;

		if (f >= 0) {
			cn = read(f, cb, sizeof(cb) - 1);
			close(f);
			if (cn > 0 && (strstr(cb, "m7642_fs_probe") ||
				   strstr(cb, "m7642_io_ladder")))
				fs_probe();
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
					/* macb (upstream cadence driver) for eth0: loaded FIRST so
					 * a probe/register result is visible in the kernel log even
					 * if the WiFi path later misbehaves.  Both are modules, so
					 * CONFIG_MODULES=y is required; phylink must come before macb. */
					"/lib/modules/phylink.ko",
					"/lib/modules/macb.ko",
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
			/*
			 * m7642_bulk_test=N: drive the MT7663's bulk endpoint from
			 * userspace through usbfs (see bulk-test.c).  No mt76 module
			 * must be loaded in this round, otherwise it claims the
			 * interface first -- leave m7642_load_mods out.
			 */
			if (cn > 0 && strstr(cb, "m7642_bulk_test=")) {
				char *q = strstr(cb, "m7642_bulk_test=");
				char mode[8];
				int j = 0;

				q += 16;
				while (*q && *q != ' ' && j < 7)
					mode[j++] = *q++;
				mode[j] = 0;
				pid_t bp;
				int waited = 0;

				/* On the medium, not just in dmesg: a bulk URB that
				 * wedges the controller takes the whole box with it,
				 * and then only the medium is left. */
				/* A built-in mt7663u claims the dongle's interfaces
				 * at probe time, so usbfs cannot claim them (EBUSY).
				 * Unbind it for the duration: that is exactly the
				 * "no mt76 in the way" condition this test needs. */
				{
					int i;

					for (i = 0; i < 4; i++) {
						char nm[32];
						char ub[80] = "/sys/bus/usb/drivers/mt7663u/unbind";
						int uf;

						uf = open(ub, O_WRONLY);
						if (uf < 0)
							break;
						snprintf(nm, sizeof(nm), "1-1:1.%d", i);
						if (write(uf, nm, strlen(nm)) > 0)
							kmsg("m7642: unbound %s from mt7663u", nm);
						close(uf);
					}
				}
				BB_STEP("bulk-test: mode %s, letting USB enumerate", mode);
				usleep(3000 * 1000);
				BB_STEP("bulk-test: mode %s, submitting now", mode);
				bp = fork();
				if (bp == 0) {
					execl("/bulk-test", "bulk-test", mode, NULL);
					_exit(127);
				}
				/* Wait, but not forever: if the child never returns the
				 * box is wedged, and the parent's only useful move is
				 * to get the kernel log onto the medium and reset.
				 * give_up() does exactly that (it is what made the
				 * journal-replay diagnosis possible). */
				while (waited < 60 && bp > 0) {
					int st;

					if (waitpid(bp, &st, WNOHANG) == bp)
						break;
					usleep(500 * 1000);
					waited++;
				}
				if (bp > 0 && waited >= 60) {
					BB_DONE("bulk-test: mode %s STILL RUNNING after 60 s",
						mode);
					give_up("bulk-test", 60);
				}
				BB_DONE("bulk-test: parent survived mode %s (after %d s)",
					mode, waited / 2);
				/* The child also writes /bulk.log; put it on the
				 * medium line by line so nothing (ratelimiting,
				 * a later hang) can drop it. */
				{
					int bf = open("/bulk.log", O_RDONLY);

					if (bf >= 0) {
						static char bl[2048];
						ssize_t bn = read(bf, bl, sizeof(bl) - 1);
						char *p2, *nl;

						close(bf);
						if (bn > 0) {
							bl[bn] = 0;
							p2 = bl;
							while (*p2) {
								nl = strchr(p2, '\n');
								if (nl) *nl = 0;
								BB_DONE("bulk| %s", p2);
								if (!nl) break;
								p2 = nl + 1;
							}
						}
					}
				}
				bb_dump_dmesg();
			}
			if (cn > 0 && strstr(cb, "m7642_reset_probe")) {
				/* eMMC first, in a child: if the write hangs (the
				 * documented FLUSH_CACHE symptom) the parent still
				 * gets to reset the box, so one round answers both
				 * "does eMMC accept writes" and "which DRAM pages
				 * survive a reset". */
				if (strstr(cb, "m7642_emmc_probe") && fork() == 0) {
					emmc_probe();
					for (;;) pause();
				}
				if (strstr(cb, "m7642_emmc_probe"))
					/* Keep this early: the eMMC probe path oopses at
				 * ~1.8 s on this kernel, and a panic there would
				 * pre-empt the reset (rp4 lost its answer that way). */
				if (strstr(cb, "m7642_emmc_probe"))
					sleep(12);
				reset_probe();
				reset_probe_done = 1;
				sleep_ms = 100;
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


	/* Association test with real wpa_supplicant (cross-built, static):
	 * bring the link up with the credentials the factory Android uses and
	 * report what the kernel/nl80211 says.
	 *
	 * Off unless m7642_wpa is on the command line: the WiFi phase takes 90 s and
	 * can wedge the box (the MCU endpoint), which would hide the result of an
	 * unrelated experiment such as the ethernet one. */
	if (cmdline_has("m7642_wpa")) {
		pid_t sp;
		int wmaster = -1;
		char wslave[64] = "";

		/* The tools live on /data (userdata), not in the initramfs: the
		 * kernel image stays small, and the binaries are the same files
		 * pushed from Android.  Read-write ext4 mount of p26 is proven. */
		mkdir("/mnt", 0755);
		BB_STEP("assoc: mounting userdata for the tools");
		/* read-only + noload: no journal replay, no quota support needed */
		if (mount("/dev/mmcblk0p26", "/mnt", "ext4", MS_RDONLY, "noload") != 0)
			BB_DONE("assoc: mount userdata failed errno=%d", errno);
		else
			BB_DONE("assoc: userdata mounted");

		mkdir("/var", 0755);
		mkdir("/var/run", 0755);
		mkdir("/var/run/wpa_supplicant", 0755);
		mkdir("/run/wpa_supplicant", 0755);	/* where Debian puts it */
		/* Bisect: does simply bringing wlan0 up wedge the box, or is it
		 * the scan/assoc that does?  Say so before and after. */
		{
			int sk = socket(AF_INET, SOCK_DGRAM, 0);
			struct ifreq ifr;

			memset(&ifr, 0, sizeof(ifr));
			strncpy(ifr.ifr_name, "wlan0", IFNAMSIZ - 1);
			BB_STEP("up: bringing wlan0 up");
			if (sk >= 0 && ioctl(sk, SIOCGIFFLAGS, &ifr) == 0) {
				ifr.ifr_flags |= IFF_UP;
				if (ioctl(sk, SIOCSIFFLAGS, &ifr) != 0)
					BB_DONE("up: SIOCSIFFLAGS failed errno=%d", errno);
				else
					BB_DONE("up: wlan0 is UP");
			} else {
				BB_DONE("up: cannot query wlan0 errno=%d", errno);
			}
			if (sk >= 0)
				close(sk);
		}

		bb_dump_dmesg();
		BB_STEP("assoc: starting wpa_supplicant on wlan0");
		wmaster = pty_open(wslave, sizeof(wslave));
		if (wmaster < 0)
			BB_DONE("wpa: no pty errno=%d", errno);
		sp = fork();
		if (sp == 0) {
			/* Send wpa_supplicant's own trace to the kernel log, not to a
			 * file: if its first nl80211 call wedges the box, a file never
			 * reaches the medium but the printk ring does (give_up() dumps
			 * it, and the watchdog panics into the hand-over). */
			/* Plain file: wpa's stdout is block-buffered, so nothing is
			 * readable while it runs -- it is flushed when the process exits,
			 * and /init terminates it with SIGTERM and waits before reading. */
			int o = open("/wpa.log", O_WRONLY | O_CREAT | O_TRUNC, 0644);

			if (o >= 0) { dup2(o, 1); dup2(o, 2); close(o); }
			execl("/mnt/local/tmp/wifi/wpa_supplicant",
			      "wpa_supplicant", "-Dnl80211", "-iwlan0",
			      "-c/mnt/local/tmp/wifi/wpa_supplicant.conf",
			      /* -f: this build logs to syslog otherwise, and the
			       * initramfs has no /dev/log -- which is why the log
			       * stayed empty while wpa itself was running fine. */
			      "-f/wpa.log", "-dd", "-t", NULL);
			/* If execve fails the child used to die silently, which cost
			 * several rounds ("wpa never logs anything").  Say why. */
			{
				char m[96];
				int l = snprintf(m, sizeof(m),
						 "exec failed errno=%d (%s)\n",
						 errno, strerror(errno));

				if (l > 0)
					write(2, m, l);
			}
			_exit(127);
		}
		if (sp > 0) {
			int i;

			/* 90 s, not 30: wpa needs a scan plus the auth exchange, and
			 * the old window killed it ~200 ms after it issued
			 * NL80211_CMD_AUTHENTICATE (measured 2026-11-28). */
			for (i = 0; i < 180; i++) {
				if (i && i % 20 == 0)
					bb_dump_tail(6000);
				char st[256];
				int c = -1;
				ssize_t n2 = -1;

				usleep(500 * 1000);
				c = fork();
				if (c == 0) {
					int o = open("/wpa-status.txt", O_WRONLY |
						     O_CREAT | O_TRUNC, 0644);

					if (o >= 0) { dup2(o, 1); dup2(o, 2); close(o); }
					execl("/wpa_cli", "wpa_cli", "-iwlan0",
					      "status", NULL);
					_exit(127);
				}
				if (c > 0) {
					int stt;

					waitpid(c, &stt, 0);
				}
				c = open("/wpa-status.txt", O_RDONLY);
				if (c >= 0) {
					n2 = read(c, st, sizeof(st) - 1);
					close(c);
					if (n2 > 0) {
						st[n2] = 0;
						if (strstr(st, "wpa_state=COMPLETED")) {
							BB_DONE("assoc: COMPLETED after %d ms",
								(i + 1) * 500);
							break;
						}
					}
				}
			}
			{
				int lf = open("/wpa.log", O_RDONLY);
				static char lb[3072];

				if (lf >= 0) {
					ssize_t ln2 = read(lf, lb, sizeof(lb) - 1);

					close(lf);
					if (ln2 > 0) {
						char *q, *nl3;
						int cnt = 0;

						lb[ln2] = 0;
						q = lb;
						while (*q && cnt < 14) {
							nl3 = strchr(q, '\n');
							if (nl3) *nl3 = 0;
							BB_DONE("wpa| %s", q);
							cnt++;
							if (!nl3) break;
							q = nl3 + 1;
						}
					}
				}
			}
			{
				int st = -1;
				pid_t w = waitpid(sp, &st, WNOHANG);

				BB_DONE("wpa: waitpid=%d exited=%d status=%#x",
					(int)w, w == sp, w == sp ? st : 0);
			}
			/* Get wpa_supplicant's own view onto the medium: line by line, so a
			 * truncated tail still tells us how far it got. */
			}


			/* SIGTERM, not SIGKILL: wpa exits through its eloop and glibc
			 * flushes the block-buffered log on the way out. */
			/* The driver prints from this window must reach the medium
			 * before anything else writes: get them out first. */
			bb_dump_dmesg();
			kill(sp, SIGTERM);
			{
				int st = -1;

				if (waitpid(sp, &st, 0) == sp)
					BB_DONE("wpa: exit status=%d", st);
			}
			{
				int wf = open("/wpa.log", O_RDONLY);
				static char ring[40][200];
				char line[200];
				int li = 0, total = 0, ln = 0, k;

				if (wf < 0) {
					BB_DONE("wpa.log: absent errno=%d", errno);
				} else {
					/* Keep only the tail: each record costs an eMMC
					 * write + fsync, and copying 239 of them is what the
					 * box was doing when it hung on 2026-11-28. */
					while ((ln = readline_fd(wf, line, sizeof(line))) > 0) {
						ln = (int)strlen(line);
						if (ln >= (int)sizeof(ring[0]))
							ln = sizeof(ring[0]) - 1;
						memcpy(ring[total % 40], line, ln + 1);
						total++;
					}
					close(wf);
					li = total < 40 ? total : 40;
					for (k = 0; k < li; k++) {
						int idx = (total - li + k) % 40;

						bb_log(BB_TAG_RESULT, "wpa: %s", ring[idx]);
					}
					BB_DONE("wpa.log: %d lines total, last %d kept",
						total, li);
				}

		}
	}

	/* Run the nl80211 scanner and put its output on the medium.  A scan
	 * touches the radio for the first time, so log before it and give up
	 * through give_up(): if the trigger wedges the box, the parent still
	 * gets the kernel log onto the medium and resets.
	 *
	 * Off unless m7642_wscan is on the command line: this stage is what
	 * wedgeed the box on 2026-11-28 while wpa_supplicant's own scan was the
	 * thing under test, and it hid the result. */
	if (cmdline_has("m7642_wscan")) {
		pid_t wp;

		BB_STEP("scan: launching wscan on wlan0");
		wp = fork();

		if (wp == 0) {
			int o = open("/wscan.log", O_WRONLY | O_CREAT | O_TRUNC, 0644);

			if (o >= 0) { dup2(o, 1); dup2(o, 2); close(o); }
			execl("/wscan", "wscan", "wlan0", NULL);
			_exit(127);
		}
		if (wp > 0) {
			int waited = 0;

			while (waited < 50) {
				int st;

				if (waitpid(wp, &st, WNOHANG) == wp)
					break;
				usleep(500 * 1000);
				waited++;
			}
			if (waited >= 50) {
				BB_DONE("scan: wscan did not return in 25 s");
				give_up("wscan", 25);
			}
		}
		{
			int lf = open("/wscan.log", O_RDONLY);
			static char wb[4096];

			if (lf >= 0) {
				ssize_t wn = read(lf, wb, sizeof(wb) - 1);
				char *q, *nl2;

				close(lf);
				if (wn > 0) {
					wb[wn] = 0;
					q = wb;
					while (*q) {
						nl2 = strchr(q, '\n');
						if (nl2) *nl2 = 0;
						BB_DONE("scan| %s", q);
						if (!nl2) break;
						q = nl2 + 1;
					}
				}
			} else {
				BB_DONE("scan| no output file");
			}
		}
	}

	/* Is the wireless interface there?  This is the "does WiFi work" check
	 * that matters: the driver registers phy0 before the firmware loads, so
	 * only the presence of wlan0 (and a MAC) after init_work has finished
	 * means the chip came up. */
	{
		DIR *nd = opendir("/sys/class/net");

		if (!nd) {
			BB_DONE("net: /sys/class/net missing errno=%d", errno);
		} else {
			struct dirent *ne;

			while ((ne = readdir(nd)) != NULL) {
				char p2[128], mac[32];
				int mf = -1;
				ssize_t mn = -1;

				if (ne->d_name[0] == '.')
					continue;
				snprintf(p2, sizeof(p2), "/sys/class/net/%s/address",
					 ne->d_name);
				mf = open(p2, O_RDONLY);
				if (mf >= 0) {
					mn = read(mf, mac, sizeof(mac) - 1);
					close(mf);
					if (mn > 0) {
						mac[mn] = 0;
						if (strchr(mac, '\n'))
							*strchr(mac, '\n') = 0;
					}
				}
				{
					/* Link state for the wired port: carrier/speed
					 * only exist for interfaces that have them. */
					char cbuf[16] = "-", sbuf[16] = "-";
					char p3[128];
					int cf, sf;

					snprintf(p3, sizeof(p3),
						 "/sys/class/net/%s/carrier", ne->d_name);
					cf = open(p3, O_RDONLY);
					if (cf >= 0) {
						if (read(cf, cbuf, sizeof(cbuf) - 1) > 0) {
							cbuf[strcspn(cbuf, "\n")] = 0;
						}
						close(cf);
					}
					snprintf(p3, sizeof(p3),
						 "/sys/class/net/%s/speed", ne->d_name);
					sf = open(p3, O_RDONLY);
					if (sf >= 0) {
						if (read(sf, sbuf, sizeof(sbuf) - 1) > 0)
							sbuf[strcspn(sbuf, "\n")] = 0;
						close(sf);
					}
					BB_DONE("net: %s mac=%s carrier=%s speed=%s",
						ne->d_name, mn > 0 ? mac : "(none)",
						cbuf, sbuf);
				}
			}
			closedir(nd);
		}
	}


	/* Always put the kernel log on the medium, not only inside a probe:
	 * the interesting part of a WiFi round (mt7663u probing, firmware
	 * loading, a hang) happens without any probe switch on the command
	 * line, and wf18 produced nothing at all because of exactly that. */
	/* Watchdog-style tail dumps: the deferred EMAC probe touches hardware 20 s
	 * after boot and can wedge the machine, so keep the last few KB on the
	 * medium up to that moment (a hang then still leaves the evidence). */
	{
		int k;

	macb_stage_report();
		/* 3 x 4 s, not 7: the ethernet probe lands 20 s after boot (i.e. ~21 s),
		 * and the ping plus its prints have to happen well before the run's
		 * end-of-run hang (~59 s) or they never reach the medium (net21..net23). */
		for (k = 0; k < 3; k++) {
			usleep(4 * 1000 * 1000);
			bb_dump_tail(4000);
		}
	}
	/* By now the deferred drivers (ethernet) have probed.  Bring the wired port
	 * up first: carrier and speed are only meaningful on a running interface
	 * (measured 2026-11-28, net11: eth0 present with the right MAC but both
	 * files unreadable while it was still down). */
	{
		int sk = socket(AF_INET, SOCK_DGRAM, 0);
		struct ifreq ifr;

		memset(&ifr, 0, sizeof(ifr));
		strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
		if (sk < 0) {
			BB_DONE("eth0: no socket errno=%d", errno);
		} else if (ioctl(sk, SIOCGIFFLAGS, &ifr) != 0) {
			BB_DONE("eth0: absent (errno=%d)", errno);
			/*
			 * No interface: dump the kernel log *now*.  macb's probe message (or
			 * the reason it never ran) lives in the first 20 s of dmesg and gets
			 * pushed out by our own records within a second or two, so waiting
			 * for the final dump loses exactly the line we need.  Then skip the
			 * rest of the ethernet work and hand over, which also makes each
			 * iteration ~30 s instead of ~60 s.
			 */
			bb_dump_dmesg();
			bb_dump_tail(8000);
			goto handover;
		} else if (cmdline_has("m7642_nonet=1")) {
			/*
			 * Experiment switch: the interface exists but is left DOWN, so the
			 * driver's ndo_open() (ring allocation, RBQP/TBQP programming, MAC
			 * enable) never runs.  Booting with this but hanging without it means
			 * the hang is in the open path, not in probe.
			 */
			BB_DONE("eth0: present, left DOWN on purpose (m7642_nonet=1)");
			bb_dump_dmesg();
			bb_dump_tail(8000);
			goto handover;
		} else {
			ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
			if (ioctl(sk, SIOCSIFFLAGS, &ifr) != 0)
				BB_DONE("eth0: up failed errno=%d", errno);
			else
				BB_DONE("eth0: brought up");
			/* let the link come out of reset and the PHY finish autoneg */
			usleep(3 * 1000 * 1000);
		}
		if (sk >= 0)
			close(sk);
	}

	net_dump_links("late");
	/* Physical link is up (carrier=1): prove the rest of the path with a ping. */
	dump_interrupts("late");
	{
		/* The driver parks (idx, len, first 6 bytes, ethertype) for its first 8
		 * deliveries at 0x21100f80. */
		volatile uint8_t *r = map_pa(0x21100000UL, 0x20000);
		int k;

		if (r) {
			for (k = 0; k < 8; k++) {
				volatile uint8_t *e = r + 0xF80 + k * 12;

				if (!e[0] && !e[1] && !e[2])
					continue;
				BB_DONE("deliv[%d]: idx=%u len=%u %02x%02x%02x%02x%02x%02x et=%02x%02x",
					k, e[0], e[1], e[2], e[3], e[4], e[5], e[6], e[7],
					e[8], e[9]);
			}
		}
	}
	{
		volatile uint8_t *r = map_pa(0x21100000UL, 0x20000);

		if (r) {
			volatile uint8_t *f = r + 0xF90;
			int k;

			BB_DONE("icmpframe: len=%u", *(volatile uint32_t *)(r + 0xF88));
			for (k = 0; k < 3; k++)
				BB_DONE("icmpframe: %02x%02x%02x%02x%02x%02x%02x%02x|%02x%02x%02x%02x%02x%02x%02x%02x|%02x%02x%02x%02x%02x%02x",
					f[k*14+0], f[k*14+1], f[k*14+2], f[k*14+3],
					f[k*14+4], f[k*14+5], f[k*14+6], f[k*14+7],
					f[k*14+8], f[k*14+9], f[k*14+10], f[k*14+11],
					f[k*14+12], f[k*14+13], f[k*14+14], f[k*14+15],
					f[k*14+16], f[k*14+17], f[k*14+18], f[k*14+19],
					f[k*14+20], f[k*14+21]);
		}
	}
	{
		volatile uint8_t *r = map_pa(0x21100000UL, 0x10000);
		/* 0x211FFFC0 is 0xF0000 into the region: map the second 64 KiB too */
		volatile uint8_t *t = map_pa(0x211F0000UL, 0x10000);

		(void)r;
		if (t) {
			volatile uint8_t *f = t + 0xFFC0;
			int k;

			BB_DONE("txframe: len=%u", *(volatile uint32_t *)(t + 0xFFF0));
			for (k = 0; k < 3; k++)
				BB_DONE("txframe: %02x%02x%02x%02x%02x%02x%02x%02x %02x%02x%02x%02x%02x%02x%02x%02x %02x%02x%02x%02x%02x%02x%02x%02x %02x%02x%02x%02x%02x%02x",
					f[k*14+0], f[k*14+1], f[k*14+2], f[k*14+3],
					f[k*14+4], f[k*14+5], f[k*14+6], f[k*14+7],
					f[k*14+8], f[k*14+9], f[k*14+10], f[k*14+11],
					f[k*14+12], f[k*14+13], f[k*14+14], f[k*14+15],
					f[k*14+16], f[k*14+17], f[k*14+18], f[k*14+19],
					f[k*14+20], f[k*14+21], f[k*14+22], f[k*14+23],
					f[k*14+24], f[k*14+25], f[k*14+26], f[k*14+27],
					f[k*14+28], f[k*14+29]);
		}
	}
	{
		/* Driver parks its IER write test at 0x211fff80. */
		volatile uint8_t *t = map_pa(0x211f0000UL, 0x10000);

		if (t) {
			volatile uint32_t *w = (volatile uint32_t *)(t + 0xFF80);

			BB_DONE("paths: irq_entries=%u irq_rx=%u timer_rx=%u IER=%#x ISR=%#x",
				w[0], w[1], w[2], w[3], w[4]);
		}
	}
	emac_ring_snapshot("before-ping");
	emac_ptr_scan("emac0", 0x1f204000UL, 0x2000UL);
	emac_ptr_scan("xiu32", 0x1f3a4200UL, 0x1000UL);
	emac_scan_frames("before-ping");
	macb_probe_state("before-ping");
	emac_mid_probe("before-ping");
	emac_irq_probe("before-ping");
	emac_desc_probe("before-ping");
	/* The address has to exist before anything can be sent: the earlier UDP probe
	 * returned -1 because it ran before SIOCSIFADDR (net61). */
	eth_ping_sz("eth0", "192.168.10.61", "255.255.255.0", "192.168.10.1", 0);
	eth_udp("192.168.10.255", 9999, "bcast");
	eth_udp("192.168.10.100", 9999, "unicast");
	eth_udp("192.168.10.1", 9999, "gw");
	eth_stats("eth0", "before-ping");
	eth_ping("eth0", "192.168.10.61", "255.255.255.0", "192.168.10.1");
	eth_stats("eth0", "after-gw");
	eth_ping("eth0", "192.168.10.61", "255.255.255.0", "192.168.10.100");
	eth_stats("eth0", "after-host");
	/* The ping window is when the interrupt/poll prints appear; get them out
	 * before anything else writes (the final full dump gets truncated if the
	 * box hangs, which it does at the end of most of these runs). */
	dump_proc("/proc/net/arp", "arp", 6);
	/* A second round: the first one populates the ARP cache (if ARP works at
	 * all), so this one only fails if ICMP itself is the problem. */
	eth_ping("eth0", "192.168.10.61", "255.255.255.0", "192.168.10.1");
	dump_proc("/proc/net/arp", "arp2", 6);
	/* Did the ICMP reach the stack at all?  Icmp InEchos/OutEchos tell us whether
	 * the frames are dropped before ICMP (InEchos 0) or the reply path fails. */
	dump_proc("/proc/net/snmp", "snmp", 12);
	/* Is our address actually installed in the IP layer? */
	dump_proc("/proc/net/route", "route", 6);
	dump_proc("/proc/net/fib_trie", "trie", 14);
	bb_dump_tail(6000);
	emac_desc_probe("after-ping");
	emac_irq_probe("after-ping");

	/*
	 * DRAM first, medium second.
	 *
	 * The medium dump writes a few hundred records; on this box that burst
	 * occasionally wedges the machine (measured 2026-11-29: boots 168..175 stop
	 * exactly where the dump starts, while 176 gets through).  The report page
	 * and LOG_PA cost no eMMC at all, so fill them *before* risking the burst --
	 * then a wedge in the dump can no longer lose the verdict, only the dmesg.
	 */

handover:
	memset(&r, 0, sizeof(r));
	r.magic = 0x4d373634;	/* "M764" */
	r.ver = reset_probe_done ? 5 : 3;

	n = syscall(SYS_syslog, 3 /* READ_ALL */, buf, sizeof(buf) - 1);
	if (n < 0) n = 0;
	r.len = n;

	void *logp = map_pa(LOG_PA, LOG_MAX);
	if (logp && n) { memcpy(logp, buf, n); msync(logp, LOG_MAX, MS_SYNC); }

	void *repp = map_pa(REPORT_PA, 0x1000);
	if (repp) { memcpy(repp, &r, sizeof(r)); msync(repp, 0x1000, MS_SYNC); }

	emac_regw_probe("main");
	bb_dump_dmesg();
	/* After the full dump, not before: the full dump is ~164 records and it used
	 * to overwrite the tail records that carry the interesting window prints
	 * (measured 2026-11-28, net21/net22). */
	bb_dump_tail(8000);

	/*
	 * Do NOT disarm the watchdog here.
	 *
	 * sw_reset() (AEON) is the clean hand-over, but it sometimes does not take,
	 * and then the box just sits in our kernel: that is every "NO RETURN" in the
	 * macb1..macb5 runs.  With the watchdog still armed (m7642_wdg=60) a failed
	 * reset turns into a reboot 60 s later instead of a manual power cycle.  A
	 * successful reset clears the watchdog anyway, so nothing leaks into Android.
	 */
	/*
	 * If we are about to become Debian, do NOT reset: sw_reset() sometimes
	 * "does not take" and fires asynchronously later, which is what ended
	 * every Debian session about two minutes in (measured 2026-12-05 14:0x:
	 * boot 653 shows the shim handing PID 1 to sysvinit at 32.5 s and the
	 * session gone before 3 min; 18.5 s had called sw_reset()).  The
	 * switch-root branch disarms the watchdog itself, so nothing needs this
	 * fallback here.
	 */
	if (access("/data/local/root/.m7642-switch-root", F_OK) == 0) {
		bb_log(BB_TAG_STEP, "handover: switch-root armed -- NOT resetting, staying alive");
	} else {
		bb_log(BB_TAG_STEP, "handover: sw_reset now, watchdog left armed as fallback");
		sw_reset();
	}

	/*
	 * Optional: put the same dump where an AEON reset cannot lose it, and use
	 * that reset instead of panic->trampoline.  The trampoline is the part
	 * that keeps failing on this box; an AEON reset only needs a live kernel,
	 * and mboot's self-healing recoverycmd (mmc erase.p misc) makes the next
	 * power-on boot Android so the page can be read with probeRW.
	 */
	{
		int f = open("/proc/cmdline", O_RDONLY);
		char cb2[512];
		ssize_t cn2 = f >= 0 ? read(f, cb2, sizeof(cb2) - 1) : -1;

		if (f >= 0)
			close(f);
		if (cn2 > 0) {
			cb2[cn2] = 0;
			if (strstr(cb2, "m7642_dump_to_keep") && logp && n) {
				/* header: magic, ver=7, len at +0x20; text at +64 */
				uint32_t *kp = map_pa(0x23090000UL, 0x1000);

				if (kp) {
					uint32_t want = (uint32_t)(n > 0x1f00 ? 0x1f00 : n);
					void *kt = map_pa(0x23090040UL, 0x2000);

					if (kt) {
						memcpy(kt, buf, want);
						msync(kt, 0x2000, MS_SYNC);
					}
					kp[0] = 0x4d373634;	/* M764 */
					kp[1] = 7;		/* ver 7: /init, reset-surviving */
					kp[8] = want;
					msync(kp, 0x1000, MS_SYNC);
				}
			}
			if (strstr(cb2, "m7642_reset_after_dump")) {
				/* Shell mode: everything net93 does has happened by now
				 * (records, eth0 address, ping), so this is the first place
				 * where staying resident leaves a working network. */
				sh_early();
				wdt_disarm();
				kmsg("m7642: /init done, AEON reset instead of panic");
				sw_reset();
				/* sw_reset() returning means the SoC did not reset:
				 * let the hardware watchdog finish the job instead
				 * of sitting there (a manual power cycle would also
				 * lose the DRAM pages we just filled). */
				kmsg("m7642: /init: sw_reset did not take, arming the watchdog");
				wdt_arm_ms(15000);
			}
		}
	}

	int k = open("/proc/sysrq-trigger", O_WRONLY);
	if (k >= 0) { if (write(k, "c", 1) < 0) {} close(k); }

	for (;;) pause();
}
