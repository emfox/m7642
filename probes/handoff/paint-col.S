/*
 * Fill the boot-stage scanout buffer with a colour chosen at assembly time,
 * then return to the kernel.  Used as a pa checkpoint: the colour on screen
 * says which checkpoint was the last one reached, so a silent hang still has
 * a visible answer.
 */
#ifndef COLOUR
#define COLOUR 0x07e0			/* green */
#endif
	.equ	WORDS, 0x200000		/* 8 MiB of 32-bit words */

	.text
	.globl	_start
_start:
	movz	x6, #0x24e0
	lsl	x6, x6, #16			/* 0x24e00000 */
	movz	w7, #(COLOUR)
	movz	x8, #0x1000
	lsl	x8, x8, #9			/* 0x200000 words = 8 MiB */
1:
	str	w7, [x6], #4
	subs	x8, x8, #1
	b.ne	1b
	dsb	sy
	.word	0x14000000			/* patched to return */
