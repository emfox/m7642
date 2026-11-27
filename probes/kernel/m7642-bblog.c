// SPDX-License-Identifier: GPL-2.0-only
/*
 * LOCAL BRING-UP AID -- the black box, kernel side.
 *
 * Why: a hard hang has no trigger.  Neither the DRAM report page nor the panic
 * log page helps when the kernel dies before userspace (they are ordinary RAM
 * for Android, which zeroes them while booting), and /init cannot log anything
 * before the eMMC has been probed.  eMMC writes are proven on this box, so the
 * kernel itself should say "I got this far" on the medium.
 *
 * This is deliberately dumb: one 512-byte record per event, written straight to
 * the dtb partition (blk 179:12, 1 MiB, the real DTB is ~23 KiB at offset 0),
 * then fsync'd.  It uses the same on-medium record format and the same partition
 * as the userspace logger in probes/initramfs-init.c, but its own header block
 * and its own ring, so the two cannot overwrite each other:
 *
 *   blk 504          userspace header (boot counter, ring cursor)
 *   blk 505          kernel header (same layout, independent counter)
 *   blk 520..1031    userspace ring  (512 x 512 B)
 *   blk 1032..1543   kernel ring     (512 x 512 B)
 *
 *   tools/host/bb-read.sh decodes both.
 *
 * Record (512 B, little endian):
 *   +0x00 u32 magic 0x3436374d "M764"   +0x04 u32 ver = 1
 *   +0x08 u32 tag 1=step 2=result 3=text +0x0c u32 boot
 *   +0x10 u32 seq                        +0x14 u32 ms since boot
 *   +0x18 u32 len                        +0x1c reserved
 *   +0x20 char text[480], not NUL terminated
 *
 *   m7642_bblog            arm (log one record at late_initcall)
 *   m7642_bblog=NNN        arm, and log every NNN ms from a delayed work
 *
 * The periodic mode exists for the WiFi work: a driver that hard-hangs while a
 * bulk URB is in flight leaves nothing in dmesg, but the last few lines already
 * on the medium name the step.
 */
#include <linux/blkdev.h>
#include <linux/delay.h>
#include <linux/errno.h>
#include <linux/fcntl.h>
#include <linux/fs.h>
#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/kmsg_dump.h>
#include <linux/mutex.h>
#include <linux/string.h>
#include <linux/workqueue.h>

#define BB_DEV		MKDEV(179, 12)		/* mmcblk0p12 = dtb, 1 MiB */
#define BB_MAGIC	0x3436374dU		/* "M764" */
#define BB_VER		1U
#define BB_HDR_BLK	505			/* kernel header block */
#define BB_HDR_MAGIC	0x42423634U		/* "6BB4" */
#define BB_RING_BLK	1032
#define BB_RING_N	512
#define BB_REC		512

#define BB_TAG_STEP	1U
#define BB_TAG_RESULT	2U
#define BB_TAG_TEXT	3U

struct bb_krec {
	u32 magic, ver, tag, boot, seq, ms, len, rsv;
	char text[480];
};

struct bb_khdr {
	u32 magic, ver, boot, next, rsv[4];
};

static DEFINE_MUTEX(bb_lock);
static struct file *bb_file;
static u32 bb_boot, bb_next;

static int bb_open_wait(int tries_200ms)
{
	int i;

	for (i = 0; i < tries_200ms; i++) {
		bb_file = bdev_file_open_by_dev(BB_DEV,
						BLK_OPEN_READ | BLK_OPEN_WRITE,
						NULL, NULL);
		if (!IS_ERR(bb_file))
			return i;
		bb_file = NULL;
		msleep(200);
	}
	return -1;
}

static void bb_klog_locked(u32 tag, const char *fmt, va_list ap)
{
	static struct bb_krec rec;
	struct bb_khdr h;
	loff_t pos;
	ssize_t n;
	int l;

	if (!bb_file)
		return;

	memset(&rec, 0, sizeof(rec));
	l = vsnprintf(rec.text, sizeof(rec.text), fmt, ap);
	if (l < 0)
		l = 0;
	if (l > (int)sizeof(rec.text))
		l = sizeof(rec.text);

	/* Re-read the header every time: it is one 512 B read, and it keeps the
	 * cursor right even if an earlier writer (or a panic) died mid-way. */
	pos = (loff_t)BB_HDR_BLK * BB_REC;
	if (kernel_read(bb_file, &h, sizeof(h), &pos) == sizeof(h) &&
	    h.magic == BB_HDR_MAGIC && h.ver == BB_VER) {
		bb_boot = h.boot;
		bb_next = h.next;
	}

	rec.magic = BB_MAGIC;
	rec.ver = BB_VER;
	rec.tag = tag;
	rec.boot = bb_boot;
	rec.seq = bb_next++;
	rec.ms = jiffies_to_msecs(jiffies);
	rec.len = (u32)l;

	pos = (loff_t)(BB_RING_BLK + (rec.seq % BB_RING_N)) * BB_REC;
	n = kernel_write(bb_file, &rec, sizeof(rec), &pos);

	memset(&h, 0, sizeof(h));
	h.magic = BB_HDR_MAGIC;
	h.ver = BB_VER;
	h.boot = bb_boot;
	h.next = bb_next;
	pos = (loff_t)BB_HDR_BLK * BB_REC;
	kernel_write(bb_file, &h, sizeof(h), &pos);

	/* Without the flush the record may still be in the page cache when the
	 * box dies -- and surviving exactly that is the whole point. */
	vfs_fsync(bb_file, 0);

	if (n != sizeof(rec))
		pr_warn("m7642: bblog: short write %zd\n", n);
}

/* Usable from any process context, including driver code under test. */
void m7642_bb_log(const char *fmt, ...)
{
	va_list ap;

	mutex_lock(&bb_lock);
	if (!bb_file && bb_open_wait(1) >= 0) {
		struct bb_khdr h;
		loff_t pos = (loff_t)BB_HDR_BLK * BB_REC;

		if (kernel_read(bb_file, &h, sizeof(h), &pos) != sizeof(h) ||
		    h.magic != BB_HDR_MAGIC || h.ver != BB_VER) {
			memset(&h, 0, sizeof(h));
			h.magic = BB_HDR_MAGIC;
			h.ver = BB_VER;
			h.boot = 0;
			h.next = 0;
			pos = (loff_t)BB_HDR_BLK * BB_REC;
			kernel_write(bb_file, &h, sizeof(h), &pos);
			vfs_fsync(bb_file, 0);
		}
	}
	va_start(ap, fmt);
	bb_klog_locked(BB_TAG_TEXT, fmt, ap);
	va_end(ap);
	mutex_unlock(&bb_lock);
}
EXPORT_SYMBOL_GPL(m7642_bb_log);

static unsigned int bb_period_ms;

static int __init bb_period_setup(char *str)
{
	unsigned int v = 0;

	/* "m7642_bblog" (no value) => one record; "m7642_bblog=1000" => a tick
	 * every second.  A failed parse just means "no value". */
	kstrtouint(str, 0, &v);
	bb_period_ms = v;
	return 1;
}
early_param("m7642_bblog", bb_period_setup);

static void bb_tick(struct work_struct *w);

static DECLARE_DELAYED_WORK(bb_work, bb_tick);

static void bb_tick(struct work_struct *w)
{
	m7642_bb_log("tick %u ms: %u/%u", jiffies_to_msecs(jiffies),
		     bb_boot, bb_next);
	schedule_delayed_work(&bb_work, msecs_to_jiffies(bb_period_ms));
}

/*
 * late_initcall, not earlier: the card is probed asynchronously and does not
 * show up until ~1.8 s on this board (/init runs at 0.7 s, which is why the
 * userspace logger has to wait for the node too).
 */
static int __init m7642_bblog_init(void)
{
	int tries;
	struct bb_khdr h;
	loff_t pos;

	if (!strstr(saved_command_line, "m7642_bblog"))
		return 0;

	mutex_lock(&bb_lock);
	tries = bb_open_wait(125);		/* up to 25 s */
	if (tries < 0) {
		mutex_unlock(&bb_lock);
		pr_err("m7642: bblog: %u:%u never appeared\n",
		       MAJOR(BB_DEV), MINOR(BB_DEV));
		return 0;
	}

	/* A fresh header means a fresh boot counter. */
	pos = (loff_t)BB_HDR_BLK * BB_REC;
	if (kernel_read(bb_file, &h, sizeof(h), &pos) != sizeof(h) ||
	    h.magic != BB_HDR_MAGIC || h.ver != BB_VER) {
		memset(&h, 0, sizeof(h));
		h.magic = BB_HDR_MAGIC;
		h.ver = BB_VER;
	} else {
		h.boot++;
	}
	bb_boot = h.boot ? h.boot : 1;
	bb_next = 0;
	h.boot = bb_boot;
	h.next = 0;
	pos = (loff_t)BB_HDR_BLK * BB_REC;
	kernel_write(bb_file, &h, sizeof(h), &pos);
	vfs_fsync(bb_file, 0);

	pr_info("m7642: bblog: boot %u, eMMC ready after %d ms\n", bb_boot,
		tries * 200);
	mutex_unlock(&bb_lock);

	m7642_bb_log("kernel: reached late_initcall, eMMC ready after %d ms",
		     tries * 200);

	pr_info("m7642: bblog: logging to mmcblk0p12 blk %d..%d\n",
		BB_RING_BLK, BB_RING_BLK + BB_RING_N - 1);

	if (bb_period_ms)
		schedule_delayed_work(&bb_work, msecs_to_jiffies(bb_period_ms));
	return 0;
}
late_initcall(m7642_bblog_init);
