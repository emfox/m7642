/*
 * Minimal "kernel" for a loader + hand-over test.
 *
 * Does what the real container's hand-over stub does, but with no kernel at all:
 *   1. write "M764"/"BOOT" to 0x23080000 -- a marker probeRW can read afterwards
 *   2. copy the staged factory kernel (0x30000800 -> 0x20280000, 0x12d4a00 bytes)
 *   3. clear x3/x4 (ramdisk start/length) and enter it at 0x21220000
 *
 * If Android comes up after this, mboot did load and enter our container AND the
 * staging (env stagecmd) worked; the marker says our code ran.  If nothing
 * happens, the load path itself is broken.
 */
	.text
	.globl	_start
_start:
	movz	x9, #0x0000
	movk	x9, #0x2308, lsl #16		/* 0x23080000 */
	movz	w10, #0x3634
	movk	w10, #0x4d37			/* "M764" */
	str	w10, [x9]
	movz	w10, #0x4f42
	movk	w10, #0x544f			/* "BOOT" */
	str	w10, [x9, #4]
	mov	x11, #0xa5
	str	w11, [x9, #8]			/* third word: marker #2 */

	movz	x1, #0x0800
	movk	x1, #0x3000, lsl #16		/* src = 0x30000800 */
	movz	x2, #0x0000
	movk	x2, #0x2028, lsl #16		/* dst = 0x20280000 */
	movz	x3, #0x4a00
	movk	x3, #0x012d, lsl #16		/* len = 0x012d4a00 */
1:	ldp	x4, x5, [x1], #16
	stp	x4, x5, [x2], #16
	subs	x3, x3, #16
	b.gt	1b

	mov	x3, #0
	mov	x4, #0
	movz	x6, #0x0000
	movk	x6, #0x2122, lsl #16		/* 0x21220000 */
	br	x6
2:	b	2b
