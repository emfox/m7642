/*
 * Minimal "kernel" for a loader test.
 *
 * mboot jumps into a boot image's kernel with the MMU off (the vendor entry at
 * +0xFA0000 does el2_setup first), so everything here is plain physical
 * addressing and needs no stack.
 *
 * It does exactly one thing: pulse AEON_SW_RESET the way /init's sw_reset()
 * does (MHEG5_CPU_STOP = 1, then SW_RESET_CPU_AEON clear-then-set), then spin.
 * If the box resets ~2 s after power-on, mboot really did load and enter our
 * container; if nothing happens, the load/bootm path is what is broken -- and
 * that decides whether the fault is in our kernel's early boot or in mboot.
 *
 *	0x1F201FCC  MHEG5_CPU_STOP
 *	0x1F20210C  REG_SW_RESET_CPU_AEON  (bit0)
 */
	.text
	.globl	_start
_start:
	movz	x1, #0x1FCC
	movk	x1, #0x1F20, lsl #16		/* x1 = 0x1F201FCC */
	mov	w2, #1
	strh	w2, [x1]			/* MHEG5_CPU_STOP = 1 */

	mov	x3, #0x200000
1:	subs	x3, x3, #1
	b.ne	1b

	movz	x4, #0x210C
	movk	x4, #0x1F20, lsl #16		/* x4 = 0x1F20210C */
	ldrh	w5, [x4]
	and	w5, w5, #0xFFFE
	strh	w5, [x4]
	strh	w2, [x4]			/* AEON_SW_RESET = 1 */

2:	b	2b					/* never return */
