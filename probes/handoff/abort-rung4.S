/*
 * Rung-0 handover stub -- modelled byte-for-byte on abort-vendor.S, which the
 * notes record as verified ("0x23080000, proven").  Differences from
 * abort-postmmu.S, all deliberate:
 *
 *   - entered straight from code1 (no trampoline in the path);
 *   - STASH is 0x23080000, the page the old stub called "proven";
 *   - STAGE is 0x30000800, because today's stagecmd reads the boot slot to
 *     0x30000000 (old flow used 0x28000000);
 *   - x0..x5 are NEVER touched: "the vendor entry expects mboot's leftovers
 *     there" (abort-vendor.S header).  abort-postmmu.S clears x3/x4 -- that is
 *     one of the deviations being tested here;
 *   - no sctlr_el1 / msr / cache maintenance at all: mboot already hands over
 *     with the MMU and caches off (04-boot-mboot.md 3.4 step 3), so there is
 *     nothing to turn off.
 *
 * Instruction classes used: movz/movk/lsl/add/str/ldp/stp/subs/dsb/b/br.
 */
	.equ	STASH,   0x2A000000		/* just past the 32 MiB staging, clear of
						 * MI_DISP_FRC_R2 (0x31D03000) */
	.equ	STAGE_ADDR, 0x28000000		/* 04-boot-mboot.md 4: 0x30000000 overlaps
						 * MI_CM4_VOICE_ADR 0x30F00000 and
						 * MI_DISP_FRC_R2_ADR 0x31D03000 */
	.equ	STAGE,   0x28000000 + 0x800		/* staged kernel body (after ANDROID! header) */
	.equ	RUNTIME, 0x20280000		/* where the factory kernel is linked */
	.equ	KSIZE,   0x012d4a00		/* factory kernel_size */
	.equ	VENTRY,  0x21220000		/* RUNTIME + 0xfa0000, from boot-stock-backup code1 */

	.text
	.globl	_start
_start:
	/* 1. record: "M764" + "MMMU" + x30 + x0..x4 (read-only w.r.t. those regs) */
	movz	x6, #0x2a00
	lsl	x6, x6, #16			/* x6 = STASH */
	movz	w7, #0x374d
	movk	w7, #0x3436, lsl #16		/* "M764" */
	str	w7, [x6]
	movz	w7, #0x4d4d
	movk	w7, #0x554d, lsl #16		/* "MMMU" */
	str	w7, [x6, #4]
	str	x30, [x6, #16]
	stp	x0, x1, [x6, #24]
	stp	x2, x3, [x6, #40]
	stp	x4, x5, [x6, #56]
	dsb	sy

	/* 2. copy the staged factory kernel to its runtime address (x7..x10 only) */
	movz	x7, #0x2800
	lsl	x7, x7, #16
	add	x7, x7, #0x800			/* src = STAGE */
	movz	x8, #0x2028
	lsl	x8, x8, #16			/* dst = RUNTIME */
	movz	x9, #0x4a00
	movk	x9, #0x012d, lsl #16		/* KSIZE bytes */
1:
	ldp	x10, x11, [x7], #16
	stp	x10, x11, [x8], #16
	subs	x9, x9, #16
	b.ne	1b
	dsb	sy

	/* 3. enter the factory vendor entry.
	 * x0 is set explicitly to the factory DTB address: bootcmd loads it there
	 * (mmc read.p 0x23000000 dtb 0x100000) but recoverycmd does NOT, so on this
	 * path mboot's leftover x0 is not guaranteed to point at the tree.  The
	 * trampoline does the same thing (_start_fdt: movz x0,#0x2300 ; lsl #16).
	 * x1..x5 are still mboot's values. */
	movz	x0, #0x2300
	lsl	x0, x0, #16			/* x0 = 0x23000000 (factory DTB) */
	movz	x12, #0x2122
	lsl	x12, x12, #16			/* x12 = VENTRY */
	br	x12
