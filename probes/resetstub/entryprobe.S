/*
 * Entry probe: the first thing that runs if mboot enters our container.
 *
 * Records "M764"/"BOOT" + x0 (FDT) + x30 into 0x23090000 -- the page that came
 * back intact across an AEON reset in both reset-survival runs -- then pulses
 * AEON_SW_RESET (the same sequence /init uses) and spins.
 *
 * Why: it separates "mboot never entered our image" from "our kernel dies early",
 * which is the question that has blocked every image since the factory rescue.  A
 * warm AEON reset keeps DRAM, so the record survives; mboot's self-healing
 * recoverycmd (mmc erase.p misc) then takes the next power-on to Android, where
 * probeRW can read the page.
 *
 * Position independent, physical addressing only (mboot enters with the MMU off).
 */
	.text
	.globl	_start
_start:
	movz	x9, #0x0000
	movk	x9, #0x2309, lsl #16		/* 0x23090000 */
	movz	w10, #0x3736
	movk	w10, #0x4d34			/* "M764" */
	str	w10, [x9]
	movz	w10, #0x4f42
	movk	w10, #0x544f			/* "BOOT" */
	str	w10, [x9, #4]
	str	x0, [x9, #8]			/* FDT pointer mboot passed */
	str	x30, [x9, #16]			/* return address (= entry+4) */
	str	x1, [x9, #24]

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
2:	b	2b
