/*
 * Entry stub, placed at container offset 0x1400000 (PA 0x21680000).
 *
 * Why here: a stub at this exact offset is *proven* to execute (ep4: it armed a
 * 20 s hardware watchdog and the box came back at exactly +20 s).  The same
 * logic placed in the tramp slot (Image+0x380cc0) has never been shown to run,
 * and two kernel images that use it hang with no watchdog bite.  So: keep the
 * entry where it demonstrably runs, and jump into the kernel from there.
 *
 * Record + arm a 30 s dog + jump to primary_entry.  If the box comes back at
 * ~30 s, the entry chain works and the kernel dies somewhere after
 * primary_entry; if it never comes back, the entry chain is still the problem.
 */
#ifndef PRIMARY_ENTRY_PA
#define PRIMARY_ENTRY_PA 0x2067c038
#endif
#ifndef DOG_LO
#define DOG_LO 0x2a00			/* 30000 ms * 12000 = 0x15752A00 */
#endif
#ifndef DOG_HI
#define DOG_HI 0x1575
#endif

	.text
	.globl	_start
_start:
	movz	x9, #0x0000
	movk	x9, #0x2309, lsl #16		/* 0x23090000 */
	movz	w10, #0x3634
	movk	w10, #0x4d37			/* 0x4d373634 ("34 36 37 4d") */
	str	w10, [x9]
	movz	w10, #0x4f42
	movk	w10, #0x544f			/* "BOOT" */
	str	w10, [x9, #4]
	movz	w10, #0x3145
	movk	w10, #0x2024			/* "$ E1" */
	str	w10, [x9, #0x28]
	str	x0, [x9, #8]
	str	x30, [x9, #16]
	dsb	sy

	movz	x11, #0x6000
	movk	x11, #0x1f00, lsl #16		/* 0x1F006000 */
	mov	w12, #1
	strh	w12, [x11, #0x08]
	movz	w12, #DOG_LO
	strh	w12, [x11, #0x10]
	movz	w12, #DOG_HI
	strh	w12, [x11, #0x14]
	mov	w12, #1
	strh	w12, [x11, #0x00]
	dsb	sy

	movz	x6, #(PRIMARY_ENTRY_PA & 0xffff)
	movk	x6, #((PRIMARY_ENTRY_PA >> 16) & 0xffff), lsl #16
	br	x6
