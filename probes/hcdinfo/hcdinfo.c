// hcdinfo: ask the *vendor* kernel what its own EHCI driver is really using.
//
// Everything we know about port 3's register block comes from a disassembly of
// ehci_hcd_mstar_drv_probe, and the resulting addresses do answer (CAPLENGTH
// 0x10, HCIVERSION 0x0100, HCSPARAMS 1, HCCPARAMS 6).  What does not add up is
// PORTSC: the same value (0x20) comes back on all four controllers, with and
// without a device attached, while the factory kernel happily enumerates the
// MT7663 on port 3.  So the driver's own pointers and its own view of PORTSC
// need to be read out, not inferred.
//
// Triggered by rmmod, like probeRW/pmbase.
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/io.h>
#include <linux/fs.h>
#include <linux/platform_device.h>
#include <linux/usb.h>
#include <linux/usb/hcd.h>

/* Print to dmesg: the file-based channel came out empty on this kernel. */
#define emit(fmt, ...) pr_info("hcdinfo: " fmt, ##__VA_ARGS__)

/* The vendor's ehci_readl(): low half at twice the byte offset, high half 4
 * bytes above it.  Reproduced here so we see exactly what the driver sees. */
static u32 split_readl(void __iomem *addr)
{
	unsigned long a = (unsigned long)addr;

	a = (a & ~0xffUL) + ((a & 0xffUL) << 1);
	return (readl((void __iomem *)a) & 0xffff) |
	       (readl((void __iomem *)(a + 4)) << 16);
}

static void walk(void)
{
	/* The platform device carries no drvdata in this kernel, so go through the
	 * root hub instead: its usb_bus is embedded in the usb_hcd. */
	struct device *d = bus_find_device_by_name(&usb_bus_type, NULL, "usb3");
	struct usb_device *udev;
	struct usb_hcd *hcd;
	void __iomem *regs;
	int i;

	if (!d) {
		emit("no usb3 root hub device\n");
		return;
	}
	udev = to_usb_device(d);
	hcd = bus_to_hcd(udev->bus);
	if (!hcd) {
		emit("usb3 has no hcd\n");
		return;
	}
	emit("controller=%s drvdata=%p speed=%d devnum=%d\n",
	     hcd->self.controller ? dev_name(hcd->self.controller) : "?",
	     hcd->self.controller ? dev_get_drvdata(hcd->self.controller) : NULL,
	     udev->speed, udev->devnum);

	emit("hcd=%p rsrc_start=%pa rsrc_len=%u regs=%p irq=%d busnum=%d\n",
	     hcd, &hcd->rsrc_start, hcd->rsrc_len, hcd->regs, hcd->irq,
	     hcd->self.busnum);

	regs = hcd->regs;
	emit("caps: caps_base=%08x caplen=%u hciver=%04x hcsparams=%08x hccparams=%08x\n",
	     readl(regs) & 0xffff, readl(regs) & 0xff,
	     split_readl(regs) >> 16, split_readl(regs + 4), split_readl(regs + 8));

	/* operational base the driver computes: caps + HC_LENGTH(caplen) */
	{
		void __iomem *op = regs + (readl(regs) & 0xff);
		u32 psc_split = split_readl(op + 0x44);
		u32 psc_flat = readl(op + 0x44);

		emit("ops=%p usbcmd=%08x usbsts=%08x usbintr=%08x frindex=%08x\n",
		     op, split_readl(op), split_readl(op + 4),
		     split_readl(op + 8), split_readl(op + 0xc));
		emit("configflag=%08x portsc_split=%08x portsc_flat=%08x\n",
		     split_readl(op + 0x40), psc_split, psc_flat);
	}

	/* raw 4-byte stride dump of the whole first 0x100 bytes */
	for (i = 0; i < 0x100; i += 0x10)
		emit("%04x: %08x %08x %08x %08x\n", i,
		     readl(regs + i), readl(regs + i + 4),
		     readl(regs + i + 8), readl(regs + i + 0xc));
}

static int __init hcdinfo_init(void) { return 0; }

static void __exit hcdinfo_exit(void)
{
	walk();
}

module_init(hcdinfo_init);
module_exit(hcdinfo_exit);
MODULE_LICENSE("GPL");
