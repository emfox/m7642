/*
 * Watchdog-backed entry probe: "did mboot enter our container?" with a return
 * path that does NOT depend on the AEON software reset.
 *
 * Why this exists: ep3 (entryprobe.S) records and then pulses AEON_SW_RESET.
 * The AEON sequence is only *proven* from userspace (/init, via /dev/mem, 2/2).
 * If it does not take from bare metal, the stub spins at `b 2b` forever, the box
 * hangs, and the next power-on loses DRAM -- so "no return" cannot be told apart
 * from "mboot never entered us".  That ambiguity has now blocked two rounds
 * (bl1 and ep3 both NO RETURN, 2026-11-27 18:2x/18:3x).
 *
 * So: arm the hardware watchdog first (utpa2k.ko HAL_WDT_*, RIU+0x6000), then
 * try AEON.  Three outcomes, and every one of them is an answer:
 *
 *   back in ~2 s, DRAM intact      -> entered, and AEON reset works from bare metal
 *   back in ~20-30 s, DRAM gone    -> entered, AEON did not take; the WDT did it
 *                                     (confirm with RIU+0x6008 bit0)
 *   needs a power cycle            -> mboot did not enter the container
 *
 * 20 s is not a guess: mt76wdt armed exactly this dog for 20000 ms from /init and
 * the box came back to a fully booted Android twice (2026-11-27 09:1x).  Android
 * restarts its own heartbeat thread long before that, so there is no boot loop.
 *
 * Registers (vendor-wdt-xiu.md, from utpa2k.ko):
 *   +0x00 u8  kick / load            +0x08 u8  bit0 = "last reset was the WDT"
 *   +0x10 u16 timeout low            +0x14 u16 timeout high   (12 MHz ticks)
 *   "enabled" is simply timeout != 0.
 *
 * Position independent, physical addressing only (mboot enters with the MMU off).
 */
	.text
	.globl	_start
_start:
	/* ---- 1. record: this proves the stub ran, if we ever get to read it ---- */
	movz	x9, #0x0000
	movk	x9, #0x2309, lsl #16		/* 0x23090000 */
	movz	w10, #0x3634
	movk	w10, #0x4d37			/* 0x4d373634 = bytes "34 36 37 4d" */
	str	w10, [x9]
	movz	w10, #0x4f42
	movk	w10, #0x544f			/* "BOOT" */
	str	w10, [x9, #4]
	movz	w10, #0x374d
	movk	w10, #0x3436			/* 0x3436374d = bytes "M764" (both conventions) */
	str	w10, [x9, #0x20]
	str	x0, [x9, #8]			/* FDT pointer mboot passed */
	str	x30, [x9, #16]
	str	x1, [x9, #24]
	/* tag this run so a stale record cannot masquerade as a fresh one */
	movz	w10, #0x4457
	movk	w10, #0x2054			/* "TWD " */
	str	w10, [x9, #0x28]
	dsb	sy

	/* ---- 2. arm the watchdog: 20000 ms * 12000 ticks/ms = 0x0E4E1C00 ---- */
	movz	x11, #0x6000
	movk	x11, #0x1f00, lsl #16		/* 0x1F006000 */
	mov	w12, #1
	strh	w12, [x11, #0x08]		/* clear "last reset was the WDT" */
	movz	w12, #WDT_LO
	strh	w12, [x11, #0x10]		/* timeout low  */
	movz	w12, #WDT_HI
	strh	w12, [x11, #0x14]		/* timeout high */
	mov	w12, #1
	strh	w12, [x11, #0x00]		/* load the counter; never kick again */
	dsb	sy

	/* ---- 3. and still try the AEON reset: if it works we keep DRAM ---- */
	movz	x1, #0x1FCC
	movk	x1, #0x1F20, lsl #16		/* 0x1F201FCC MHEG5_CPU_STOP */
	mov	w2, #1
	strh	w2, [x1]
	mov	x3, #0x400000
1:	subs	x3, x3, #1
	b.ne	1b
	movz	x4, #0x210C
	movk	x4, #0x1F20, lsl #16		/* 0x1F20210C AEON_SW_RESET */
	ldrh	w5, [x4]
	and	w5, w5, #0xFFFE
	strh	w5, [x4]
	strh	w2, [x4]
	/* ---- 4. if AEON did not take, spin until the watchdog picks it up ---- */
2:	b	2b
