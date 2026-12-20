/*
 * Copy the "keep" page (0x28000000, written by /init before it mounts the root
 * filesystem) to the page the tools already read (0x23090000).  Physical
 * addresses only, so it works from the pa entry with the MMU state the stub
 * inherits.
 */
	.equ	SRC, 0x28000000
	.equ	DST, 0x23090000
	.equ	WORDS, 16			/* 64 bytes */

	.text
	.globl	_start
_start:
	movz	x6, #(SRC >> 16)
	lsl	x6, x6, #16
	movz	x7, #(DST >> 16)
	lsl	x7, x7, #16
	movz	x8, #WORDS
1:
	ldr	w9, [x6], #4
	str	w9, [x7], #4
	subs	x8, x8, #1
	b.ne	1b
	dsb	sy
	.word	0x14000000			/* patched to return to the kernel */
