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

static void __exit pmbase_exit(void)
{
	void __iomem *b = (void __iomem *)MSTAR_PM_BASE;

	/* Control: the hardware-verified EHCI at PA 0x1f204800. */
	pr_info("pmbase: control pm+0x204800 caps=%08x (expect 01000010 split)\n",
		readl(b + 0x204800));
	/* Port 3, exactly as ehci_mstar_probe computes it: pm + 0x22600. */
	pr_info("pmbase: port3 pm+0x22600 caps=%08x hcs=%08x usbcmd=%08x portsc=%08x\n",
		readl(b + 0x22600), readl(b + 0x22608),
		readl(b + 0x22620), readl(b + 0x22688));
	/* Its sibling windows, same path. */
	pr_info("pmbase: pm+0x22400=%08x pm+0x22900=%08x pm+0x22000=%08x\n",
		readl(b + 0x22400), readl(b + 0x22900), readl(b + 0x22000));
}

module_init(pmbase_init);
module_exit(pmbase_exit);
MODULE_LICENSE("GPL");
