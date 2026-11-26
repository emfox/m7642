// pmbase: ask the *vendor* kernel what mstar_pm_base really is, and read the USB
// windows through exactly the VA path its own EHCI driver uses
// (hcd->regs = ioremap(0x1f000000, 0xa00000) + offset).
// Work happens in module_exit and is triggered by rmmod, like probeRW.
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/io.h>
#include <linux/kallsyms.h>
#include <linux/fs.h>

#define BASE_LEN 0x40000

static char buf[8192];
static int len;

static void emit(const char *fmt, ...)
{
	va_list ap;
	int n;

	if (len >= sizeof(buf) - 1)
		return;
	va_start(ap, fmt);
	n = vscnprintf(buf + len, sizeof(buf) - len - 1, fmt, ap);
	va_end(ap);
	len += n;
}

static void put_file(const char *path, const char *data, int l)
{
	struct file *f = filp_open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);

	if (IS_ERR(f))
		return;
	kernel_write(f, data, (size_t)l, &(loff_t){0});
	filp_close(f, NULL);
}

static int __init pmbase_init(void) { return 0; }

/* mstar_pm_base, read out of the vendor kernel's own global (PA 0x21558048) and
 * confirmed against /proc/vmallocinfo: 0xffffff800a000000 == ioremap(0x1f000000, 0xa00000). */
#define MSTAR_PM_BASE 0xffffff800a000000UL

#define MSTAR_PM_BASE 0xffffff800a000000UL

/* Split vs flat: for offset 0 both conventions return readl(base)&0xffff, so the first
 * register cannot distinguish them.  CAPLENGTH/HCIVERSION (split: bytes 0/4, flat: 4 bytes
 * at 0) and HCSPARAMS (split: bytes 8/0xc, flat: byte 4) do. */
static void __exit pmbase_exit(void)
{
	void __iomem *b = (void __iomem *)MSTAR_PM_BASE;
	int i;

	for (i = 0; i < 8; i++)
		pr_info("pmbase: +0x226%02x = %08x\n", i * 4, readl(b + 0x22600 + i * 4));
	pr_info("pmbase: +0x204800=%08x +0x204804=%08x +0x204808=%08x +0x20480c=%08x\n",
		readl(b + 0x204800), readl(b + 0x204804),
		readl(b + 0x204808), readl(b + 0x20480c));
}

module_init(pmbase_init);
module_exit(pmbase_exit);
MODULE_LICENSE("GPL");
