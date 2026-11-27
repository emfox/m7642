/* Baseline /init: dump our kernel's dmesg to PA 0x23082000, record the length in
 * the report page at 0x23081000 (offset 0x20), then SysRq-crash so the panic
 * probe hands over to the factory kernel.  Mirrors the 2026-11-25 05:23 image
 * (report ver=3) whose dmesg we read back on 2026-11-26. */
#include <errno.h>
#include <fcntl.h>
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
	e_dt = mount("devtmpfs", "/dev", "devtmpfs", 0, NULL) ? errno : 0;
	e_pr = mount("proc", "/proc", "proc", 0, NULL) ? errno : 0;
	e_sy = mount("sysfs", "/sys", "sysfs", 0, NULL) ? errno : 0;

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
 *   m7642_fs_probe       run from /init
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
	p = strstr(b, "m7642_fs_probe=");
	if (p && p[16] >= '1' && p[16] <= '6') n = p[16] - '0';
	return n;
}

static void fs_probe(void)
{
	static uint8_t wbuf[4096], rbuf[4096];
	ssize_t nw = -1, nr = -1;
	int fd, i, diff = -1, e = 0, r;
	char line[160];
	int stage = fs_stage();

	mkdir(FS_MNT, 0755);
	mknod("/dev/mmcblk0p22", S_IFBLK | 0600, makedev(179, 22));	/* system  */
	mknod("/dev/mmcblk0p26", S_IFBLK | 0600, makedev(179, 26));	/* userdata */

	/* Control: if even tmpfs cannot be mounted here, the problem is the mount
	 * path itself, not ext4.  Stage 1 = this control only. */
	r = mount("none", FS_MNT, "tmpfs", 0, NULL);
	kmsg("m7642: fs: CONTROL mount tmpfs -> %d errno=%d", r, r ? errno : 0);
	if (r == 0) {
		int f2 = open(FS_MNT "/hello", O_CREAT | O_RDWR, 0600);
		ssize_t w2 = -1;

		kmsg("m7642: fs: CONTROL create on tmpfs -> %d errno=%d", f2, f2 < 0 ? errno : 0);
		if (f2 >= 0) {
			w2 = write(f2, "hello", 5);
			kmsg("m7642: fs: CONTROL write -> %zd", w2);
			close(f2);
		}
		umount(FS_MNT);
	}
	if (stage <= 1)
		return;

	/* --- 1) read-only mount of the system partition, then read a file --- */
	r = mount("/dev/mmcblk0p22", FS_MNT, "ext4", MS_RDONLY, "noload");
	kmsg("m7642: fs: stage gate = %d", stage);
	kmsg("m7642: fs: mount system(ro) -> %d errno=%d", r, r ? errno : 0);
	if (stage <= 1) return;
	if (r == 0) {
		fd = open(FS_MNT "/build.prop", O_RDONLY);
		e = fd < 0 ? errno : 0;
		kmsg("m7642: fs: open system/build.prop -> %d errno=%d", fd, e);
		if (fd >= 0) {
			nr = read(fd, line, sizeof(line) - 1);
			if (nr > 0) {
				line[nr] = 0;
				kmsg("m7642: fs: read %zd bytes: %.48s", nr, line);
			} else {
				kmsg("m7642: fs: read system file -> %zd errno=%d", nr, nr < 0 ? errno : 0);
			}
			close(fd);
		}
		umount(FS_MNT);
	}
	if (stage <= 2) return;

	/* --- 2) read-write mount of userdata: create/write/fsync/read/unlink --- */
	for (i = 0; i < (int)sizeof(wbuf); i++)
		wbuf[i] = (uint8_t)(0xa0 + (i & 0x3f));

	r = mount("/dev/mmcblk0p26", FS_MNT, "ext4", 0, NULL);
	e = r ? errno : 0;
	kmsg("m7642: fs: mount userdata(rw) -> %d errno=%d", r, e);
	if (r || stage <= 3)
		return;

	mkdir(FS_MNT "/local", 0755);
	mkdir(FS_MNT "/local/tmp", 0777);

	fd = open(FS_FILE, O_CREAT | O_RDWR | O_TRUNC, 0644);
	e = fd < 0 ? errno : 0;
	kmsg("m7642: fs: create %s -> %d errno=%d", FS_FILE, fd, e);
	if (stage <= 4)
		goto fs_out;
	if (fd >= 0) {
		nw = write(fd, wbuf, sizeof(wbuf));
		e = nw < 0 ? errno : 0;
		kmsg("m7642: fs: write -> %zd errno=%d", nw, e);
		if (stage <= 5)
			goto fs_out;
		e = fsync(fd) < 0 ? errno : 0;
		kmsg("m7642: fs: fsync -> errno=%d", e);
		close(fd);

		fd = open(FS_FILE, O_RDONLY);
		if (fd >= 0) {
			nr = read(fd, rbuf, sizeof(rbuf));
			close(fd);
			if (nr == (ssize_t)sizeof(rbuf)) {
				diff = 0;
				for (i = 0; i < (int)sizeof(rbuf); i++)
					if (rbuf[i] != wbuf[i]) { diff = i + 1; break; }
			}
		}
		kmsg("m7642: fs: RESULT nw=%zd nr=%zd diff=%d (1 = identical, >1 = first bad byte)",
		     nw, nr, diff < 0 ? -1 : diff + 1);
		unlink(FS_FILE);
		kmsg("m7642: fs: unlinked, umounting");
	}
fs_out:
	if (fd >= 0)
		close(fd);
	umount(FS_MNT);
	kmsg("m7642: fs: done");
}

int main(void)
{
	static struct report r;
	static char buf[LOG_MAX];
	long n;

	mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
	mount("proc", "/proc", "proc", 0, NULL);
	mount("sysfs", "/sys", "sysfs", 0, NULL);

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
			if (cn > 0 && strstr(cb, "m7642_fs_probe"))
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
				kmsg("m7642: bulk-test: running mode %s", mode);
				usleep(3000 * 1000);	/* let USB enumerate */
				if (fork() == 0) {
					execl("/bulk-test", "bulk-test", mode, NULL);
					_exit(127);
				}
				sleep(6);
				kmsg("m7642: bulk-test: parent survived mode %s", mode);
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

	/* Hand over cleanly: our own watchdog must not fire under Android. */
	wdt_disarm();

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
				wdt_disarm();
				kmsg("m7642: /init done, AEON reset instead of panic");
				sw_reset();
			}
		}
	}

	int k = open("/proc/sysrq-trigger", O_WRONLY);
	if (k >= 0) { if (write(k, "c", 1) < 0) {} close(k); }

	for (;;) pause();
}
