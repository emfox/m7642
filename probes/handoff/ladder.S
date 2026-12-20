/*
 * Checkpoint ladder: leave a tag on the 8 pages at 0x23080000, then jump back
 * to the vendor kernel entry 0xFA0000.  confirmed-facts 49/300 and
 * 07-display-gop:358 say this keeps the same boot: Android comes up and the
 * record is readable without any reset.
 */
	.equ	REC_PA, 0x23080000
	.equ	VENDOR_ENTRY, 0xFA0000
#ifndef TAG
#define TAG 0x4d4b
#endif

	.text
	.globl	_start
_start:
	movz	x6, #0x2308
	lsl	x6, x6, #16			/* 0x23080000 */
	movz	x7, #(TAG)
	movk	x7, #0x4d4b, lsl #16
	movk	x7, #0x374b, lsl #32
	movk	x7, #0x4d, lsl #48
	str	x7, [x6]
	dsb	sy
	movz	x8, #(VENDOR_ENTRY >> 16)
	lsl	x8, x8, #16
	movz	x9, #(VENDOR_ENTRY & 0xffff)
	orr	x8, x8, x9
	br	x8
