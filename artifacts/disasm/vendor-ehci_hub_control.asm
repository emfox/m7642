
artifacts/disasm/ehci_hub_control.bin:     file format binary


Disassembly of section .data:

0000000000000000 <.data>:
   0:	a9b67bfd 	stp	x29, x30, [sp, #-160]!
   4:	910003fd 	mov	x29, sp
   8:	a90153f3 	stp	x19, x20, [sp, #16]
   c:	a9025bf5 	stp	x21, x22, [sp, #32]
  10:	a90363f7 	stp	x23, x24, [sp, #48]
  14:	a9046bf9 	stp	x25, x26, [sp, #64]
  18:	a90573fb 	stp	x27, x28, [sp, #80]
  1c:	aa0003f6 	mov	x22, x0
  20:	53003c74 	uxth	w20, w3
  24:	aa1e03e0 	mov	x0, x30
  28:	53003c37 	uxth	w23, w1
  2c:	53003c59 	uxth	w25, w2
  30:	aa0403f8 	mov	x24, x4
  34:	910b22db 	add	x27, x22, #0x2c8
  38:	d503201f 	nop
  3c:	53001e9c 	uxtb	w28, w20
  40:	910e92d3 	add	x19, x22, #0x3a4
  44:	6b1f039f 	cmp	w28, wzr
  48:	aa1303e0 	mov	x0, x19
  4c:	1a9f07e5 	cset	w5, ne	// ne = any
  50:	f9406761 	ldr	x1, [x27, #200]
  54:	4b050385 	sub	w5, w28, w5
  58:	b940db75 	ldr	w21, [x27, #216]
  5c:	910020ba 	add	x26, x5, #0x8
  60:	8b050825 	add	x5, x1, x5, lsl #2
  64:	12000eb5 	and	w21, w21, #0xf
  68:	8b1a083a 	add	x26, x1, x26, lsl #2
  6c:	910120a1 	add	x1, x5, #0x48
  70:	f9004fa1 	str	x1, [x29, #152]
  74:	9415822a 	bl	0x56091c
  78:	aa0003e7 	mov	x7, x0
  7c:	52846062 	mov	w2, #0x2303                	// #8963
  80:	6b0202ff 	cmp	w23, w2
  84:	54002080 	b.eq	0x494  // b.none
  88:	54000169 	b.ls	0xb4  // b.plast
  8c:	529400c0 	mov	w0, #0xa006                	// #40966
  90:	6b0002ff 	cmp	w23, w0
  94:	54001ba0 	b.eq	0x408  // b.none
  98:	52946000 	mov	w0, #0xa300                	// #41728
  9c:	6b0002ff 	cmp	w23, w0
  a0:	54000380 	b.eq	0x110  // b.none
  a4:	71402aff 	cmp	w23, #0xa, lsl #12
  a8:	54001660 	b.eq	0x374  // b.none
  ac:	128003f7 	mov	w23, #0xffffffe0            	// #-32
  b0:	1400000d 	b	0xe4
  b4:	52840060 	mov	w0, #0x2003                	// #8195
  b8:	6b0002ff 	cmp	w23, w0
  bc:	540000e0 	b.eq	0xd8  // b.none
  c0:	52846020 	mov	w0, #0x2301                	// #8961
  c4:	6b0002ff 	cmp	w23, w0
  c8:	54001240 	b.eq	0x310  // b.none
  cc:	52840020 	mov	w0, #0x2001                	// #8193
  d0:	6b0002ff 	cmp	w23, w0
  d4:	54fffec1 	b.ne	0xac  // b.any
  d8:	7100073f 	cmp	w25, #0x1
  dc:	128003f7 	mov	w23, #0xffffffe0            	// #-32
  e0:	1a9f82f7 	csel	w23, w23, wzr, hi	// hi = pmore
  e4:	aa1303e0 	mov	x0, x19
  e8:	aa0703e1 	mov	x1, x7
  ec:	94158298 	bl	0x560b4c
  f0:	2a1703e0 	mov	w0, w23
  f4:	a94153f3 	ldp	x19, x20, [sp, #16]
  f8:	a9425bf5 	ldp	x21, x22, [sp, #32]
  fc:	a94363f7 	ldp	x23, x24, [sp, #48]
 100:	a9446bf9 	ldp	x25, x26, [sp, #64]
 104:	a94573fb 	ldp	x27, x28, [sp, #80]
 108:	a8ca7bfd 	ldp	x29, x30, [sp], #160
 10c:	d65f03c0 	ret
 110:	34fffcf4 	cbz	w20, 0xac
 114:	6b1402bf 	cmp	w21, w20
 118:	54fffcab 	b.lt	0xac  // b.tstop
 11c:	51000694 	sub	w20, w20, #0x1
 120:	9278df43 	and	x3, x26, #0xffffffffffffff00
 124:	8b3a0479 	add	x25, x3, w26, uxtb #1
 128:	53003e94 	uxth	w20, w20
 12c:	b9400324 	ldr	w4, [x25]
 130:	d5033d9f 	dsb	ld
 134:	91001328 	add	x8, x25, #0x4
 138:	b9400117 	ldr	w23, [x8]
 13c:	d5033d9f 	dsb	ld
 140:	12003c84 	and	w4, w4, #0xffff
 144:	52a00035 	mov	w21, #0x10000               	// #65536
 148:	2a174097 	orr	w23, w4, w23, lsl #16
 14c:	121f02e5 	and	w5, w23, #0x2
 150:	121d02e4 	and	w4, w23, #0x8
 154:	6b1f00bf 	cmp	w5, wzr
 158:	1a9503f5 	csel	w21, wzr, w21, eq	// eq = none
 15c:	6b1f009f 	cmp	w4, wzr
 160:	320f02a4 	orr	w4, w21, #0x20000
 164:	1a951095 	csel	w21, w4, w21, ne	// ne = any
 168:	36280397 	tbz	w23, #5, 0x1d8
 16c:	900058e0 	adrp	x0, 0xb1c000
 170:	39778000 	ldrb	w0, [x0, #3552]
 174:	35000320 	cbnz	w0, 0x1d8
 178:	320d02b5 	orr	w21, w21, #0x80000
 17c:	37200077 	tbnz	w23, #4, 0x188
 180:	394af760 	ldrb	w0, [x27, #701]
 184:	362002a0 	tbz	w0, #4, 0x1d8
 188:	b940db60 	ldr	w0, [x27, #216]
 18c:	36200260 	tbz	w0, #4, 0x1d8
 190:	aa0703e1 	mov	x1, x7
 194:	aa1303e0 	mov	x0, x19
 198:	f9004ba8 	str	x8, [x29, #144]
 19c:	9415826c 	bl	0x560b4c
 1a0:	52800002 	mov	w2, #0x0                   	// #0
 1a4:	2a1403e1 	mov	w1, w20
 1a8:	aa1b03e0 	mov	x0, x27
 1ac:	97fff5d2 	bl	0xffffffffffffd8f4
 1b0:	aa1303e0 	mov	x0, x19
 1b4:	941581da 	bl	0x56091c
 1b8:	aa0003e7 	mov	x7, x0
 1bc:	b9400320 	ldr	w0, [x25]
 1c0:	d5033d9f 	dsb	ld
 1c4:	f9404ba8 	ldr	x8, [x29, #144]
 1c8:	b9400117 	ldr	w23, [x8]
 1cc:	d5033d9f 	dsb	ld
 1d0:	12003c00 	and	w0, w0, #0xffff
 1d4:	2a174017 	orr	w23, w0, w23, lsl #16
 1d8:	8b34ceca 	add	x10, x22, w20, sxtw #3
 1dc:	f9425144 	ldr	x4, [x10, #1184]
 1e0:	b5001904 	cbnz	x4, 0x500
 1e4:	37302637 	tbnz	w23, #6, 0x6a8
 1e8:	d3463e9c 	ubfx	x28, x20, #6, #10
 1ec:	9114c2cb 	add	x11, x22, #0x530
 1f0:	d37df39c 	lsl	x28, x28, #3
 1f4:	12001689 	and	w9, w20, #0x3f
 1f8:	360005b7 	tbz	w23, #0, 0x2ac
 1fc:	911482c0 	add	x0, x22, #0x520
 200:	f87c6800 	ldr	x0, [x0, x28]
 204:	9ac92400 	lsr	x0, x0, x9
 208:	36000240 	tbz	w0, #0, 0x250
 20c:	12800540 	mov	w0, #0xffffffd5            	// #-43
 210:	0a0002e0 	and	w0, w23, w0
 214:	d5033e9f 	dsb	st
 218:	529ffaa1 	mov	w1, #0xffd5                	// #65493
 21c:	0a0102f7 	and	w23, w23, w1
 220:	321302f7 	orr	w23, w23, #0x2000
 224:	b9000337 	str	w23, [x25]
 228:	d5033e9f 	dsb	st
 22c:	53107c00 	lsr	w0, w0, #16
 230:	b9000100 	str	w0, [x8]
 234:	b9400323 	ldr	w3, [x25]
 238:	d5033d9f 	dsb	ld
 23c:	b9400117 	ldr	w23, [x8]
 240:	d5033d9f 	dsb	ld
 244:	12003c63 	and	w3, w3, #0xffff
 248:	2a174077 	orr	w23, w3, w23, lsl #16
 24c:	36000317 	tbz	w23, #0, 0x2ac
 250:	394b2360 	ldrb	w0, [x27, #712]
 254:	320002b5 	orr	w21, w21, #0x1
 258:	370020e0 	tbnz	w0, #0, 0x674
 25c:	3944c2c1 	ldrb	w1, [x22, #304]
 260:	52808000 	mov	w0, #0x400                 	// #1024
 264:	36300221 	tbz	w1, #6, 0x2a8
 268:	f941cac0 	ldr	x0, [x22, #912]
 26c:	9100c000 	add	x0, x0, #0x30
 270:	9278dc01 	and	x1, x0, #0xffffffffffffff00
 274:	8b200420 	add	x0, x1, w0, uxtb #1
 278:	b9400001 	ldr	w1, [x0]
 27c:	d5033d9f 	dsb	ld
 280:	91001000 	add	x0, x0, #0x4
 284:	b9400000 	ldr	w0, [x0]
 288:	d5033d9f 	dsb	ld
 28c:	d3492820 	ubfx	x0, x1, #9, #2
 290:	7100041f 	cmp	w0, #0x1
 294:	540042c0 	b.eq	0xaec  // b.none
 298:	34000080 	cbz	w0, 0x2a8
 29c:	7100081f 	cmp	w0, #0x2
 2a0:	540042c1 	b.ne	0xaf8  // b.any
 2a4:	52808000 	mov	w0, #0x400                 	// #1024
 2a8:	2a150015 	orr	w21, w0, w21
 2ac:	721e02f9 	ands	w25, w23, #0x4
 2b0:	321f02a0 	orr	w0, w21, #0x2
 2b4:	1a951015 	csel	w21, w0, w21, ne	// ne = any
 2b8:	721a06ff 	tst	w23, #0xc0
 2bc:	54001a20 	b.eq	0x600  // b.none
 2c0:	321e02b5 	orr	w21, w21, #0x4
 2c4:	121c02e0 	and	w0, w23, #0x10
 2c8:	321d02a1 	orr	w1, w21, #0x8
 2cc:	6b1f001f 	cmp	w0, wzr
 2d0:	f87c6960 	ldr	x0, [x11, x28]
 2d4:	1a951035 	csel	w21, w1, w21, ne	// ne = any
 2d8:	121802e1 	and	w1, w23, #0x100
 2dc:	6b1f003f 	cmp	w1, wzr
 2e0:	321c02a1 	orr	w1, w21, #0x10
 2e4:	1a951035 	csel	w21, w1, w21, ne	// ne = any
 2e8:	121402f7 	and	w23, w23, #0x1000
 2ec:	9ac92400 	lsr	x0, x0, x9
 2f0:	6b1f02ff 	cmp	w23, wzr
 2f4:	321802a1 	orr	w1, w21, #0x100
 2f8:	12000000 	and	w0, w0, #0x1
 2fc:	1a951035 	csel	w21, w1, w21, ne	// ne = any
 300:	52800017 	mov	w23, #0x0                   	// #0
 304:	2a004ab5 	orr	w21, w21, w0, lsl #18
 308:	b9000315 	str	w21, [x24]
 30c:	17ffff76 	b	0xe4
 310:	34ffecf4 	cbz	w20, 0xac
 314:	6b1402bf 	cmp	w21, w20
 318:	54ffecab 	b.lt	0xac  // b.tstop
 31c:	51000694 	sub	w20, w20, #0x1
 320:	9278df40 	and	x0, x26, #0xffffffffffffff00
 324:	8b3a041a 	add	x26, x0, w26, uxtb #1
 328:	53003e94 	uxth	w20, w20
 32c:	b9400342 	ldr	w2, [x26]
 330:	d5033d9f 	dsb	ld
 334:	91001357 	add	x23, x26, #0x4
 338:	b94002f5 	ldr	w21, [x23]
 33c:	d5033d9f 	dsb	ld
 340:	51000739 	sub	w25, w25, #0x1
 344:	12003c42 	and	w2, w2, #0xffff
 348:	71004f3f 	cmp	w25, #0x13
 34c:	2a154055 	orr	w21, w2, w21, lsl #16
 350:	12800542 	mov	w2, #0xffffffd5            	// #-43
 354:	0a0202a2 	and	w2, w21, w2
 358:	54ffeaa8 	b.hi	0xac  // b.pmore
 35c:	b00030e3 	adrp	x3, 0x61d000
 360:	91208063 	add	x3, x3, #0x820
 364:	78795860 	ldrh	w0, [x3, w25, uxtw #1]
 368:	10000061 	adr	x1, 0x374
 36c:	8b20a820 	add	x0, x1, w0, sxth #2
 370:	d61f0000 	br	x0
 374:	b900031f 	str	wzr, [x24]
 378:	52800017 	mov	w23, #0x0                   	// #0
 37c:	17ffff5a 	b	0xe4
 380:	394af361 	ldrb	w1, [x27, #700]
 384:	370002e1 	tbnz	w1, #0, 0x3e0
 388:	52802081 	mov	w1, #0x104                 	// #260
 38c:	0a010001 	and	w1, w0, w1
 390:	7100103f 	cmp	w1, #0x4
 394:	54ffe8c1 	b.ne	0xac  // b.any
 398:	d5033e9f 	dsb	st
 39c:	529ffaa1 	mov	w1, #0xffd5                	// #65493
 3a0:	0a010002 	and	w2, w0, w1
 3a4:	32190042 	orr	w2, w2, #0x80
 3a8:	b9000342 	str	w2, [x26]
 3ac:	d5033e9f 	dsb	st
 3b0:	72bffde1 	movk	w1, #0xffef, lsl #16
 3b4:	0a010000 	and	w0, w0, w1
 3b8:	320b0400 	orr	w0, w0, #0x600000
 3bc:	53107c00 	lsr	w0, w0, #16
 3c0:	b9000300 	str	w0, [x24]
 3c4:	394b2360 	ldrb	w0, [x27, #712]
 3c8:	37083c80 	tbnz	w0, #1, 0xb58
 3cc:	9114e2c1 	add	x1, x22, #0x538
 3d0:	2a1c03e0 	mov	w0, w28
 3d4:	f9004fa7 	str	x7, [x29, #152]
 3d8:	97f8e580 	bl	0xffffffffffe399d8
 3dc:	f9404fa7 	ldr	x7, [x29, #152]
 3e0:	f9406760 	ldr	x0, [x27, #200]
 3e4:	9278dc01 	and	x1, x0, #0xffffffffffffff00
 3e8:	8b200420 	add	x0, x1, w0, uxtb #1
 3ec:	b9400001 	ldr	w1, [x0]
 3f0:	d5033d9f 	dsb	ld
 3f4:	91001000 	add	x0, x0, #0x4
 3f8:	b9400000 	ldr	w0, [x0]
 3fc:	d5033d9f 	dsb	ld
 400:	52800017 	mov	w23, #0x0                   	// #0
 404:	17ffff38 	b	0xe4
 408:	b943a2c1 	ldr	w1, [x22, #928]
 40c:	52800522 	mov	w2, #0x29                  	// #41
 410:	39000702 	strb	w2, [x24, #1]
 414:	aa1803e0 	mov	x0, x24
 418:	12000c21 	and	w1, w1, #0xf
 41c:	39001b1f 	strb	wzr, [x24, #6]
 420:	13037c22 	asr	w2, w1, #3
 424:	39000b01 	strb	w1, [x24, #2]
 428:	11000442 	add	w2, w2, #0x1
 42c:	52800141 	mov	w1, #0xa                   	// #10
 430:	39001701 	strb	w1, [x24, #5]
 434:	52800001 	mov	w1, #0x0                   	// #0
 438:	53003c55 	uxth	w21, w2
 43c:	f9004fa7 	str	x7, [x29, #152]
 440:	0b1502a2 	add	w2, w21, w21
 444:	52800017 	mov	w23, #0x0                   	// #0
 448:	11001c42 	add	w2, w2, #0x7
 44c:	53003eb4 	uxth	w20, w21
 450:	38007402 	strb	w2, [x0], #7
 454:	aa1403e2 	mov	x2, x20
 458:	97f8e9b8 	bl	0xffffffffffe3ab38
 45c:	52801fe1 	mov	w1, #0xff                  	// #255
 460:	8b35c300 	add	x0, x24, w21, sxtw
 464:	aa1403e2 	mov	x2, x20
 468:	91001c00 	add	x0, x0, #0x7
 46c:	97f8e9b3 	bl	0xffffffffffe3ab38
 470:	b943a2c0 	ldr	w0, [x22, #928]
 474:	52800141 	mov	w1, #0xa                   	// #10
 478:	f9404fa7 	ldr	x7, [x29, #152]
 47c:	121c0000 	and	w0, w0, #0x10
 480:	6b1f001f 	cmp	w0, wzr
 484:	52800120 	mov	w0, #0x9                   	// #9
 488:	1a811000 	csel	w0, w0, w1, ne	// ne = any
 48c:	78003300 	sturh	w0, [x24, #3]
 490:	17ffff15 	b	0xe4
 494:	f9406b60 	ldr	x0, [x27, #208]
 498:	b5001420 	cbnz	x0, 0x71c
 49c:	34ffe09c 	cbz	w28, 0xac
 4a0:	6b1c02bf 	cmp	w21, w28
 4a4:	54ffe04b 	b.lt	0xac  // b.tstop
 4a8:	9278df40 	and	x0, x26, #0xffffffffffffff00
 4ac:	8b3a041a 	add	x26, x0, w26, uxtb #1
 4b0:	b9400340 	ldr	w0, [x26]
 4b4:	d5033d9f 	dsb	ld
 4b8:	91001358 	add	x24, x26, #0x4
 4bc:	b9400301 	ldr	w1, [x24]
 4c0:	d5033d9f 	dsb	ld
 4c4:	12003c00 	and	w0, w0, #0xffff
 4c8:	52800017 	mov	w23, #0x0                   	// #0
 4cc:	2a014000 	orr	w0, w0, w1, lsl #16
 4d0:	376fe0a0 	tbnz	w0, #13, 0xe4
 4d4:	51000b39 	sub	w25, w25, #0x2
 4d8:	5100079c 	sub	w28, w28, #0x1
 4dc:	71004f3f 	cmp	w25, #0x13
 4e0:	53003f9c 	uxth	w28, w28
 4e4:	54ffde48 	b.hi	0xac  // b.pmore
 4e8:	b00030e1 	adrp	x1, 0x61d000
 4ec:	91212021 	add	x1, x1, #0x848
 4f0:	78795821 	ldrh	w1, [x1, w25, uxtw #1]
 4f4:	10000062 	adr	x2, 0x500
 4f8:	8b21a841 	add	x1, x2, w1, sxth #2
 4fc:	d61f0020 	br	x1
 500:	f00053e0 	adrp	x0, 0xa7f000
 504:	f9454000 	ldr	x0, [x0, #2688]
 508:	cb040004 	sub	x4, x0, x4
 50c:	b7ffe6e4 	tbnz	x4, #63, 0x1e8
 510:	13067e80 	asr	w0, w20, #6
 514:	911502c2 	add	x2, x22, #0x540
 518:	937d7c1c 	sbfiz	x28, x0, #3, #32
 51c:	12001689 	and	w9, w20, #0x3f
 520:	f860d840 	ldr	x0, [x2, w0, sxtw #3]
 524:	9ac92400 	lsr	x0, x0, x9
 528:	36002860 	tbz	w0, #0, 0xa34
 52c:	9114c2cb 	add	x11, x22, #0x530
 530:	9114e2c1 	add	x1, x22, #0x538
 534:	2a1403e0 	mov	w0, w20
 538:	f90047aa 	str	x10, [x29, #136]
 53c:	b90067a9 	str	w9, [x29, #100]
 540:	f90037a8 	str	x8, [x29, #104]
 544:	f9003ba2 	str	x2, [x29, #112]
 548:	f9003fa7 	str	x7, [x29, #120]
 54c:	f9004bab 	str	x11, [x29, #144]
 550:	97f8e516 	bl	0xffffffffffe399a8
 554:	f9404bab 	ldr	x11, [x29, #144]
 558:	2a1403e0 	mov	w0, w20
 55c:	f90043ab 	str	x11, [x29, #128]
 560:	aa0b03e1 	mov	x1, x11
 564:	97f8e51d 	bl	0xffffffffffe399d8
 568:	f94047aa 	ldr	x10, [x29, #136]
 56c:	2a1403e1 	mov	w1, w20
 570:	aa1603e0 	mov	x0, x22
 574:	f902515f 	str	xzr, [x10, #1184]
 578:	97ff80d3 	bl	0xfffffffffffe08c4
 57c:	d5033e9f 	dsb	st
 580:	529fe2a0 	mov	w0, #0xff15                	// #65301
 584:	0a0002e0 	and	w0, w23, w0
 588:	b9000320 	str	w0, [x25]
 58c:	d5033e9f 	dsb	st
 590:	53107ef7 	lsr	w23, w23, #16
 594:	f94037a8 	ldr	x8, [x29, #104]
 598:	b9000117 	str	w23, [x8]
 59c:	f9403ba2 	ldr	x2, [x29, #112]
 5a0:	2a1403e0 	mov	w0, w20
 5a4:	f9004ba8 	str	x8, [x29, #144]
 5a8:	aa0203e1 	mov	x1, x2
 5ac:	97f8e4ff 	bl	0xffffffffffe399a8
 5b0:	52800003 	mov	w3, #0x0                   	// #0
 5b4:	5280fa04 	mov	w4, #0x7d0                 	// #2000
 5b8:	52800802 	mov	w2, #0x40                  	// #64
 5bc:	aa1a03e1 	mov	x1, x26
 5c0:	aa1b03e0 	mov	x0, x27
 5c4:	97fff57a 	bl	0xffffffffffffdbac
 5c8:	2a0003e3 	mov	w3, w0
 5cc:	f9404ba8 	ldr	x8, [x29, #144]
 5d0:	f94047aa 	ldr	x10, [x29, #136]
 5d4:	f94043ab 	ldr	x11, [x29, #128]
 5d8:	f9403fa7 	ldr	x7, [x29, #120]
 5dc:	b94067a9 	ldr	w9, [x29, #100]
 5e0:	35003440 	cbnz	w0, 0xc68
 5e4:	b9400320 	ldr	w0, [x25]
 5e8:	d5033d9f 	dsb	ld
 5ec:	b9400117 	ldr	w23, [x8]
 5f0:	d5033d9f 	dsb	ld
 5f4:	12003c00 	and	w0, w0, #0xffff
 5f8:	2a174017 	orr	w23, w0, w23, lsl #16
 5fc:	17fffeff 	b	0x1f8
 600:	9114e2c1 	add	x1, x22, #0x538
 604:	f87c6820 	ldr	x0, [x1, x28]
 608:	9ac92400 	lsr	x0, x0, x9
 60c:	3607e5c0 	tbz	w0, #0, 0x2c4
 610:	2a1403e0 	mov	w0, w20
 614:	f90043ab 	str	x11, [x29, #128]
 618:	f90047aa 	str	x10, [x29, #136]
 61c:	b90093a9 	str	w9, [x29, #144]
 620:	f9004fa7 	str	x7, [x29, #152]
 624:	97f8e4e1 	bl	0xffffffffffe399a8
 628:	911502c1 	add	x1, x22, #0x540
 62c:	2a1403e0 	mov	w0, w20
 630:	97f8e4de 	bl	0xffffffffffe399a8
 634:	f94047aa 	ldr	x10, [x29, #136]
 638:	f9404fa7 	ldr	x7, [x29, #152]
 63c:	b94093a9 	ldr	w9, [x29, #144]
 640:	f902515f 	str	xzr, [x10, #1184]
 644:	f94043ab 	ldr	x11, [x29, #128]
 648:	35002759 	cbnz	w25, 0xb30
 64c:	2a1403e1 	mov	w1, w20
 650:	aa1603e0 	mov	x0, x22
 654:	f90047ab 	str	x11, [x29, #136]
 658:	b90093a9 	str	w9, [x29, #144]
 65c:	f9004fa7 	str	x7, [x29, #152]
 660:	97ff8099 	bl	0xfffffffffffe08c4
 664:	f94047ab 	ldr	x11, [x29, #136]
 668:	b94093a9 	ldr	w9, [x29, #144]
 66c:	f9404fa7 	ldr	x7, [x29, #152]
 670:	17ffff15 	b	0x2c4
 674:	f9404fa0 	ldr	x0, [x29, #152]
 678:	9278dc05 	and	x5, x0, #0xffffffffffffff00
 67c:	8b2004a5 	add	x5, x5, w0, uxtb #1
 680:	b94000a0 	ldr	w0, [x5]
 684:	d5033d9f 	dsb	ld
 688:	910010a5 	add	x5, x5, #0x4
 68c:	b94000a5 	ldr	w5, [x5]
 690:	d5033d9f 	dsb	ld
 694:	3944c2c1 	ldrb	w1, [x22, #304]
 698:	52808000 	mov	w0, #0x400                 	// #1024
 69c:	3737de61 	tbnz	w1, #6, 0x268
 6a0:	2a150015 	orr	w21, w0, w21
 6a4:	17ffff02 	b	0x2ac
 6a8:	f00053e2 	adrp	x2, 0xa7f000
 6ac:	9114c2cb 	add	x11, x22, #0x530
 6b0:	12001689 	and	w9, w20, #0x3f
 6b4:	2a1403e1 	mov	w1, w20
 6b8:	aa1603e0 	mov	x0, x22
 6bc:	f9003ba8 	str	x8, [x29, #112]
 6c0:	f9454042 	ldr	x2, [x2, #2688]
 6c4:	d3463e9c 	ubfx	x28, x20, #6, #10
 6c8:	f9003fa7 	str	x7, [x29, #120]
 6cc:	d37df39c 	lsl	x28, x28, #3
 6d0:	91001442 	add	x2, x2, #0x5
 6d4:	f9025142 	str	x2, [x10, #1184]
 6d8:	f90043ab 	str	x11, [x29, #128]
 6dc:	b9008ba9 	str	w9, [x29, #136]
 6e0:	f9004baa 	str	x10, [x29, #144]
 6e4:	97ff805f 	bl	0xfffffffffffe0860
 6e8:	911502c1 	add	x1, x22, #0x540
 6ec:	2a1403e0 	mov	w0, w20
 6f0:	97f8e4ba 	bl	0xffffffffffe399d8
 6f4:	f9404baa 	ldr	x10, [x29, #144]
 6f8:	9102e2c0 	add	x0, x22, #0xb8
 6fc:	f9425141 	ldr	x1, [x10, #1184]
 700:	97e8233c 	bl	0xffffffffffa093f0
 704:	f9404baa 	ldr	x10, [x29, #144]
 708:	b9408ba9 	ldr	w9, [x29, #136]
 70c:	f94043ab 	ldr	x11, [x29, #128]
 710:	f9403fa7 	ldr	x7, [x29, #120]
 714:	f9403ba8 	ldr	x8, [x29, #112]
 718:	17fffeb8 	b	0x1f8
 71c:	b940db61 	ldr	w1, [x27, #216]
 720:	d3545c21 	ubfx	x1, x1, #20, #4
 724:	6b01039f 	cmp	w28, w1
 728:	54ffeba1 	b.ne	0x49c  // b.any
 72c:	b9400000 	ldr	w0, [x0]
 730:	d5033d9f 	dsb	ld
 734:	36e7eb40 	tbz	w0, #28, 0x49c
 738:	12800257 	mov	w23, #0xffffffed            	// #-19
 73c:	17fffe6a 	b	0xe4
 740:	53087e94 	lsr	w20, w20, #8
 744:	51000680 	sub	w0, w20, #0x1
 748:	7100101f 	cmp	w0, #0x4
 74c:	54ffcb08 	b.hi	0xac  // b.pmore
 750:	aa1303e0 	mov	x0, x19
 754:	aa0703e1 	mov	x1, x7
 758:	941580fd 	bl	0x560b4c
 75c:	b940e360 	ldr	w0, [x27, #224]
 760:	7100081f 	cmp	w0, #0x2
 764:	54002360 	b.eq	0xbd0  // b.none
 768:	aa1303e0 	mov	x0, x19
 76c:	9415806c 	bl	0x56091c
 770:	529ffaa7 	mov	w7, #0xffd5                	// #65493
 774:	510006b5 	sub	w21, w21, #0x1
 778:	310006bf 	cmn	w21, #0x1
 77c:	54000320 	b.eq	0x7e0  // b.none
 780:	93407ea2 	sxtw	x2, w21
 784:	f9406763 	ldr	x3, [x27, #200]
 788:	91002042 	add	x2, x2, #0x8
 78c:	8b020862 	add	x2, x3, x2, lsl #2
 790:	9278dc43 	and	x3, x2, #0xffffffffffffff00
 794:	8b220462 	add	x2, x3, w2, uxtb #1
 798:	b9400043 	ldr	w3, [x2]
 79c:	d5033d9f 	dsb	ld
 7a0:	91001045 	add	x5, x2, #0x4
 7a4:	b94000a4 	ldr	w4, [x5]
 7a8:	d5033d9f 	dsb	ld
 7ac:	12003c63 	and	w3, w3, #0xffff
 7b0:	2a044063 	orr	w3, w3, w4, lsl #16
 7b4:	3617fe03 	tbz	w3, #2, 0x774
 7b8:	d5033e9f 	dsb	st
 7bc:	0a070064 	and	w4, w3, w7
 7c0:	32190084 	orr	w4, w4, #0x80
 7c4:	b9000044 	str	w4, [x2]
 7c8:	d5033e9f 	dsb	st
 7cc:	53107c63 	lsr	w3, w3, #16
 7d0:	b90000a3 	str	w3, [x5]
 7d4:	510006b5 	sub	w21, w21, #0x1
 7d8:	310006bf 	cmn	w21, #0x1
 7dc:	54fffd21 	b.ne	0x780  // b.any
 7e0:	aa0003e1 	mov	x1, x0
 7e4:	aa1303e0 	mov	x0, x19
 7e8:	941580d9 	bl	0x560b4c
 7ec:	aa1b03e0 	mov	x0, x27
 7f0:	97fff607 	bl	0xffffffffffffe00c
 7f4:	aa1303e0 	mov	x0, x19
 7f8:	94158049 	bl	0x56091c
 7fc:	aa0003e7 	mov	x7, x0
 800:	b9400340 	ldr	w0, [x26]
 804:	d5033d9f 	dsb	ld
 808:	b9400301 	ldr	w1, [x24]
 80c:	d5033d9f 	dsb	ld
 810:	12003c00 	and	w0, w0, #0xffff
 814:	2a014000 	orr	w0, w0, w1, lsl #16
 818:	2a144014 	orr	w20, w0, w20, lsl #16
 81c:	d5033e9f 	dsb	st
 820:	12003e80 	and	w0, w20, #0xffff
 824:	b9000340 	str	w0, [x26]
 828:	d5033e9f 	dsb	st
 82c:	53107e94 	lsr	w20, w20, #16
 830:	b9000314 	str	w20, [x24]
 834:	17fffeeb 	b	0x3e0
 838:	b940db60 	ldr	w0, [x27, #216]
 83c:	3627dd20 	tbz	w0, #4, 0x3e0
 840:	aa0703e1 	mov	x1, x7
 844:	aa1303e0 	mov	x0, x19
 848:	941580c1 	bl	0x560b4c
 84c:	52800022 	mov	w2, #0x1                   	// #1
 850:	2a1c03e1 	mov	w1, w28
 854:	aa1b03e0 	mov	x0, x27
 858:	97fff427 	bl	0xffffffffffffd8f4
 85c:	aa1303e0 	mov	x0, x19
 860:	9415802f 	bl	0x56091c
 864:	aa0003e7 	mov	x7, x0
 868:	17fffede 	b	0x3e0
 86c:	721a041f 	tst	w0, #0xc0
 870:	54ffc1e1 	b.ne	0xac  // b.any
 874:	360020c0 	tbz	w0, #0, 0xc8c
 878:	f00053e1 	adrp	x1, 0xa7f000
 87c:	128005c2 	mov	w2, #0xffffffd1            	// #-47
 880:	8b3ccf7c 	add	x28, x27, w28, sxtw #3
 884:	0a020002 	and	w2, w0, w2
 888:	f9454021 	ldr	x1, [x1, #2688]
 88c:	91003421 	add	x1, x1, #0xd
 890:	f900ef81 	str	x1, [x28, #472]
 894:	d5033e9f 	dsb	st
 898:	529ffa21 	mov	w1, #0xffd1                	// #65489
 89c:	0a010000 	and	w0, w0, w1
 8a0:	32180000 	orr	w0, w0, #0x100
 8a4:	b9000340 	str	w0, [x26]
 8a8:	d5033e9f 	dsb	st
 8ac:	53107c40 	lsr	w0, w2, #16
 8b0:	b9000300 	str	w0, [x24]
 8b4:	17fffecb 	b	0x3e0
 8b8:	9114c2c1 	add	x1, x22, #0x530
 8bc:	2a1403e0 	mov	w0, w20
 8c0:	f9004fa7 	str	x7, [x29, #152]
 8c4:	97f8e439 	bl	0xffffffffffe399a8
 8c8:	f9404fa7 	ldr	x7, [x29, #152]
 8cc:	17fffec5 	b	0x3e0
 8d0:	d5033e9f 	dsb	st
 8d4:	529ffaa0 	mov	w0, #0xffd5                	// #65493
 8d8:	0a0002b5 	and	w21, w21, w0
 8dc:	321f02b5 	orr	w21, w21, #0x2
 8e0:	b9000355 	str	w21, [x26]
 8e4:	d5033e9f 	dsb	st
 8e8:	53107c42 	lsr	w2, w2, #16
 8ec:	b90002e2 	str	w2, [x23]
 8f0:	17fffebc 	b	0x3e0
 8f4:	b940db62 	ldr	w2, [x27, #216]
 8f8:	3627d742 	tbz	w2, #4, 0x3e0
 8fc:	aa0703e1 	mov	x1, x7
 900:	aa1303e0 	mov	x0, x19
 904:	94158092 	bl	0x560b4c
 908:	52800002 	mov	w2, #0x0                   	// #0
 90c:	2a1403e1 	mov	w1, w20
 910:	17ffffd1 	b	0x854
 914:	d5033e9f 	dsb	st
 918:	529ffaa0 	mov	w0, #0xffd5                	// #65493
 91c:	0a0002b5 	and	w21, w21, w0
 920:	321d02b5 	orr	w21, w21, #0x8
 924:	b9000355 	str	w21, [x26]
 928:	d5033e9f 	dsb	st
 92c:	53107c42 	lsr	w2, w2, #16
 930:	b90002e2 	str	w2, [x23]
 934:	17fffeab 	b	0x3e0
 938:	d5033e9f 	dsb	st
 93c:	529ffaa0 	mov	w0, #0xffd5                	// #65493
 940:	0a0002b5 	and	w21, w21, w0
 944:	321b02b5 	orr	w21, w21, #0x20
 948:	b9000355 	str	w21, [x26]
 94c:	d5033e9f 	dsb	st
 950:	53107c42 	lsr	w2, w2, #16
 954:	b90002e2 	str	w2, [x23]
 958:	17fffea2 	b	0x3e0
 95c:	3747ba95 	tbnz	w21, #8, 0xac
 960:	394af362 	ldrb	w2, [x27, #700]
 964:	3707d3e2 	tbnz	w2, #0, 0x3e0
 968:	39406ac1 	ldrb	w1, [x22, #26]
 96c:	11000680 	add	w0, w20, #0x1
 970:	6b00003f 	cmp	w1, w0
 974:	540004a0 	b.eq	0xa08  // b.none
 978:	363fd355 	tbz	w21, #7, 0x3e0
 97c:	3617b995 	tbz	w21, #2, 0xac
 980:	394b2360 	ldrb	w0, [x27, #712]
 984:	370812c0 	tbnz	w0, #1, 0xbdc
 988:	f9004fa7 	str	x7, [x29, #152]
 98c:	d5033e9f 	dsb	st
 990:	529ffaa2 	mov	w2, #0xffd5                	// #65493
 994:	0a0202a0 	and	w0, w21, w2
 998:	321a0000 	orr	w0, w0, #0x40
 99c:	b9000340 	str	w0, [x26]
 9a0:	d5033e9f 	dsb	st
 9a4:	72bff1e2 	movk	w2, #0xff8f, lsl #16
 9a8:	0a0202a2 	and	w2, w21, w2
 9ac:	53107c42 	lsr	w2, w2, #16
 9b0:	b90002e2 	str	w2, [x23]
 9b4:	f00053e2 	adrp	x2, 0xa7f000
 9b8:	8b34cf63 	add	x3, x27, w20, sxtw #3
 9bc:	911502c1 	add	x1, x22, #0x540
 9c0:	2a1403e0 	mov	w0, w20
 9c4:	f9454042 	ldr	x2, [x2, #2688]
 9c8:	91002842 	add	x2, x2, #0xa
 9cc:	f900ec62 	str	x2, [x3, #472]
 9d0:	97f8e402 	bl	0xffffffffffe399d8
 9d4:	2a1403e1 	mov	w1, w20
 9d8:	aa1603e0 	mov	x0, x22
 9dc:	97ff7fa1 	bl	0xfffffffffffe0860
 9e0:	f9404fa7 	ldr	x7, [x29, #152]
 9e4:	17fffe7f 	b	0x3e0
 9e8:	d5033e9f 	dsb	st
 9ec:	529ffa20 	mov	w0, #0xffd1                	// #65489
 9f0:	0a0002a0 	and	w0, w21, w0
 9f4:	b9000340 	str	w0, [x26]
 9f8:	d5033e9f 	dsb	st
 9fc:	53107eb5 	lsr	w21, w21, #16
 a00:	b90002f5 	str	w21, [x23]
 a04:	17fffe77 	b	0x3e0
 a08:	39406ec0 	ldrb	w0, [x22, #27]
 a0c:	360ffb60 	tbz	w0, #1, 0x978
 a10:	f9408ec0 	ldr	x0, [x22, #280]
 a14:	f9401000 	ldr	x0, [x0, #32]
 a18:	b4ffce40 	cbz	x0, 0x3e0
 a1c:	f9402801 	ldr	x1, [x0, #80]
 a20:	b4ffce01 	cbz	x1, 0x3e0
 a24:	f9004fa7 	str	x7, [x29, #152]
 a28:	d63f0020 	blr	x1
 a2c:	f9404fa7 	ldr	x7, [x29, #152]
 a30:	17fffe6c 	b	0x3e0
 a34:	b9007ba9 	str	w9, [x29, #120]
 a38:	320c02b5 	orr	w21, w21, #0x100000
 a3c:	f90043a7 	str	x7, [x29, #128]
 a40:	f902515f 	str	xzr, [x10, #1184]
 a44:	f90047aa 	str	x10, [x29, #136]
 a48:	d5033e9f 	dsb	st
 a4c:	529fdaa0 	mov	w0, #0xfed5                	// #65237
 a50:	0a0002e0 	and	w0, w23, w0
 a54:	b9000320 	str	w0, [x25]
 a58:	d5033e9f 	dsb	st
 a5c:	53107ef7 	lsr	w23, w23, #16
 a60:	b9000117 	str	w23, [x8]
 a64:	52800003 	mov	w3, #0x0                   	// #0
 a68:	52807d04 	mov	w4, #0x3e8                 	// #1000
 a6c:	52802002 	mov	w2, #0x100                 	// #256
 a70:	aa1a03e1 	mov	x1, x26
 a74:	aa1b03e0 	mov	x0, x27
 a78:	f9004ba8 	str	x8, [x29, #144]
 a7c:	97fff44c 	bl	0xffffffffffffdbac
 a80:	2a0003e3 	mov	w3, w0
 a84:	f9404ba8 	ldr	x8, [x29, #144]
 a88:	f94047aa 	ldr	x10, [x29, #136]
 a8c:	f94043a7 	ldr	x7, [x29, #128]
 a90:	b9407ba9 	ldr	w9, [x29, #120]
 a94:	35000d80 	cbnz	w0, 0xc44
 a98:	b9400320 	ldr	w0, [x25]
 a9c:	d5033d9f 	dsb	ld
 aa0:	b9400117 	ldr	w23, [x8]
 aa4:	d5033d9f 	dsb	ld
 aa8:	12003c00 	and	w0, w0, #0xffff
 aac:	2a174017 	orr	w23, w0, w23, lsl #16
 ab0:	360001b7 	tbz	w23, #0, 0xae4
 ab4:	37100197 	tbnz	w23, #2, 0xae4
 ab8:	3944c2c0 	ldrb	w0, [x22, #304]
 abc:	37300140 	tbnz	w0, #6, 0xae4
 ac0:	12800540 	mov	w0, #0xffffffd5            	// #-43
 ac4:	0a0002f7 	and	w23, w23, w0
 ac8:	321302f7 	orr	w23, w23, #0x2000
 acc:	d5033e9f 	dsb	st
 ad0:	12003ee0 	and	w0, w23, #0xffff
 ad4:	b9000320 	str	w0, [x25]
 ad8:	d5033e9f 	dsb	st
 adc:	53107ee0 	lsr	w0, w23, #16
 ae0:	b9000100 	str	w0, [x8]
 ae4:	9114c2cb 	add	x11, x22, #0x530
 ae8:	17fffdc4 	b	0x1f8
 aec:	52804000 	mov	w0, #0x200                 	// #512
 af0:	2a150015 	orr	w21, w0, w21
 af4:	17fffdee 	b	0x2ac
 af8:	90003e00 	adrp	x0, 0x7c0000
 afc:	f90043ab 	str	x11, [x29, #128]
 b00:	913ae000 	add	x0, x0, #0xeb8
 b04:	f90047aa 	str	x10, [x29, #136]
 b08:	b90093a9 	str	w9, [x29, #144]
 b0c:	f9004fa7 	str	x7, [x29, #152]
 b10:	97ea8a18 	bl	0xffffffffffaa3370
 b14:	52808000 	mov	w0, #0x400                 	// #1024
 b18:	f94043ab 	ldr	x11, [x29, #128]
 b1c:	f94047aa 	ldr	x10, [x29, #136]
 b20:	2a150015 	orr	w21, w0, w21
 b24:	b94093a9 	ldr	w9, [x29, #144]
 b28:	f9404fa7 	ldr	x7, [x29, #152]
 b2c:	17fffde0 	b	0x2ac
 b30:	aa0b03e1 	mov	x1, x11
 b34:	2a1403e0 	mov	w0, w20
 b38:	b9008ba9 	str	w9, [x29, #136]
 b3c:	f9004ba7 	str	x7, [x29, #144]
 b40:	f9004fab 	str	x11, [x29, #152]
 b44:	97f8e3a5 	bl	0xffffffffffe399d8
 b48:	b9408ba9 	ldr	w9, [x29, #136]
 b4c:	f9404ba7 	ldr	x7, [x29, #144]
 b50:	f9404fab 	ldr	x11, [x29, #152]
 b54:	17fffebe 	b	0x64c
 b58:	aa0703e1 	mov	x1, x7
 b5c:	aa1303e0 	mov	x0, x19
 b60:	94157ffb 	bl	0x560b4c
 b64:	528000a0 	mov	w0, #0x5                   	// #5
 b68:	97e82396 	bl	0xffffffffffa099c0
 b6c:	aa1303e0 	mov	x0, x19
 b70:	94157f6b 	bl	0x56091c
 b74:	aa0003e7 	mov	x7, x0
 b78:	f9404fa0 	ldr	x0, [x29, #152]
 b7c:	9278dc05 	and	x5, x0, #0xffffffffffffff00
 b80:	8b2004a5 	add	x5, x5, w0, uxtb #1
 b84:	b94000a0 	ldr	w0, [x5]
 b88:	d5033d9f 	dsb	ld
 b8c:	910010a2 	add	x2, x5, #0x4
 b90:	b9400041 	ldr	w1, [x2]
 b94:	d5033d9f 	dsb	ld
 b98:	12003c00 	and	w0, w0, #0xffff
 b9c:	2a014000 	orr	w0, w0, w1, lsl #16
 ba0:	d5033e9f 	dsb	st
 ba4:	12003c01 	and	w1, w0, #0xffff
 ba8:	b90000a1 	str	w1, [x5]
 bac:	d5033e9f 	dsb	st
 bb0:	320a0000 	orr	w0, w0, #0x400000
 bb4:	53107c00 	lsr	w0, w0, #16
 bb8:	b9000040 	str	w0, [x2]
 bbc:	b94000a5 	ldr	w5, [x5]
 bc0:	d5033d9f 	dsb	ld
 bc4:	b9400042 	ldr	w2, [x2]
 bc8:	d5033d9f 	dsb	ld
 bcc:	17fffe00 	b	0x3cc
 bd0:	aa1b03e0 	mov	x0, x27
 bd4:	97fffb87 	bl	0xfffffffffffff9f0
 bd8:	17fffee4 	b	0x768
 bdc:	f9404fa0 	ldr	x0, [x29, #152]
 be0:	9278dc05 	and	x5, x0, #0xffffffffffffff00
 be4:	8b2004a5 	add	x5, x5, w0, uxtb #1
 be8:	b94000a0 	ldr	w0, [x5]
 bec:	d5033d9f 	dsb	ld
 bf0:	910010a2 	add	x2, x5, #0x4
 bf4:	b9400041 	ldr	w1, [x2]
 bf8:	d5033d9f 	dsb	ld
 bfc:	12003c00 	and	w0, w0, #0xffff
 c00:	2a014000 	orr	w0, w0, w1, lsl #16
 c04:	d5033e9f 	dsb	st
 c08:	12003c01 	and	w1, w0, #0xffff
 c0c:	b90000a1 	str	w1, [x5]
 c10:	d5033e9f 	dsb	st
 c14:	12097800 	and	w0, w0, #0xffbfffff
 c18:	53107c00 	lsr	w0, w0, #16
 c1c:	b9000040 	str	w0, [x2]
 c20:	aa0703e1 	mov	x1, x7
 c24:	aa1303e0 	mov	x0, x19
 c28:	94157fc9 	bl	0x560b4c
 c2c:	528000a0 	mov	w0, #0x5                   	// #5
 c30:	97e82364 	bl	0xffffffffffa099c0
 c34:	aa1303e0 	mov	x0, x19
 c38:	94157f39 	bl	0x56091c
 c3c:	aa0003e7 	mov	x7, x0
 c40:	17ffff52 	b	0x988
 c44:	f94002c0 	ldr	x0, [x22]
 c48:	f0003de1 	adrp	x1, 0x7bf000
 c4c:	11000682 	add	w2, w20, #0x1
 c50:	913a8021 	add	x1, x1, #0xea0
 c54:	f9004fa7 	str	x7, [x29, #152]
 c58:	128003f7 	mov	w23, #0xffffffe0            	// #-32
 c5c:	97fc5e8a 	bl	0xfffffffffff18684
 c60:	f9404fa7 	ldr	x7, [x29, #152]
 c64:	17fffd20 	b	0xe4
 c68:	f94002c0 	ldr	x0, [x22]
 c6c:	f0003de1 	adrp	x1, 0x7bf000
 c70:	11000682 	add	w2, w20, #0x1
 c74:	913a0021 	add	x1, x1, #0xe80
 c78:	f9004fa7 	str	x7, [x29, #152]
 c7c:	128003f7 	mov	w23, #0xffffffe0            	// #-32
 c80:	97fc5e81 	bl	0xfffffffffff18684
 c84:	f9404fa7 	ldr	x7, [x29, #152]
 c88:	17fffd17 	b	0xe4
 c8c:	f0003de0 	adrp	x0, 0x7bf000
 c90:	f9004fa7 	str	x7, [x29, #152]
 c94:	913b8000 	add	x0, x0, #0xee0
 c98:	12800257 	mov	w23, #0xffffffed            	// #-19
 c9c:	97ea89b5 	bl	0xffffffffffaa3370
 ca0:	f9404fa7 	ldr	x7, [x29, #152]
 ca4:	17fffd10 	b	0xe4
 ca8:	a9b97bfd 	stp	x29, x30, [sp, #-112]!
 cac:	910003fd 	mov	x29, sp
 cb0:	a90153f3 	stp	x19, x20, [sp, #16]
 cb4:	a9025bf5 	stp	x21, x22, [sp, #32]
 cb8:	a90363f7 	stp	x23, x24, [sp, #48]
 cbc:	a9046bf9 	stp	x25, x26, [sp, #64]
 cc0:	aa0003f4 	mov	x20, x0
 cc4:	aa1e03e0 	mov	x0, x30
 cc8:	90005413 	adrp	x19, 0xa80000
 ccc:	d00053f7 	adrp	x23, 0xa7e000
 cd0:	d503201f 	nop
 cd4:	910b2295 	add	x21, x20, #0x2c8
 cd8:	911c2260 	add	x0, x19, #0x708
 cdc:	f90033bf 	str	xzr, [x29, #96]
 ce0:	f9400001 	ldr	x1, [x0]
 ce4:	f90037a1 	str	x1, [x29, #104]
 ce8:	d2800001 	mov	x1, #0x0                   	// #0
 cec:	f94156a0 	ldr	x0, [x21, #680]
 cf0:	f94542e1 	ldr	x1, [x23, #2688]
 cf4:	cb000021 	sub	x1, x1, x0
 cf8:	b7f802c1 	tbnz	x1, #63, 0xd50
 cfc:	910e9296 	add	x22, x20, #0x3a4
 d00:	aa1603e0 	mov	x0, x22
 d04:	94157f21 	bl	0x560988
 d08:	f9409680 	ldr	x0, [x20, #296]
 d0c:	36000060 	tbz	w0, #0, 0xd18
 d10:	394392a0 	ldrb	w0, [x21, #228]
 d14:	36280240 	tbz	w0, #5, 0xd5c
 d18:	aa1603e0 	mov	x0, x22
 d1c:	94157fac 	bl	0x560bcc
 d20:	12800d60 	mov	w0, #0xffffff94            	// #-108
 d24:	911c2273 	add	x19, x19, #0x708
 d28:	f94037a1 	ldr	x1, [x29, #104]
 d2c:	f9400261 	ldr	x1, [x19]
 d30:	ca010021 	eor	x1, x1, x1
 d34:	b5001161 	cbnz	x1, 0xf60
 d38:	a94153f3 	ldp	x19, x20, [sp, #16]
 d3c:	a9425bf5 	ldp	x21, x22, [sp, #32]
 d40:	a94363f7 	ldp	x23, x24, [sp, #48]
 d44:	a9446bf9 	ldp	x25, x26, [sp, #64]
 d48:	a8c77bfd 	ldp	x29, x30, [sp], #112
 d4c:	d65f03c0 	ret
 d50:	528000a0 	mov	w0, #0x5                   	// #5
 d54:	97e8231b 	bl	0xffffffffffa099c0
 d58:	17ffffe9 	b	0xcfc
 d5c:	f94066a0 	ldr	x0, [x21, #200]
 d60:	91002000 	add	x0, x0, #0x8
 d64:	9278dc01 	and	x1, x0, #0xffffffffffffff00
 d68:	8b200420 	add	x0, x1, w0, uxtb #1
 d6c:	b9400001 	ldr	w1, [x0]
 d70:	d5033d9f 	dsb	ld
 d74:	91001000 	add	x0, x0, #0x4
 d78:	b9400000 	ldr	w0, [x0]
 d7c:	d5033d9f 	dsb	ld
 d80:	f0003de0 	adrp	x0, 0x7bf000
 d84:	b9422e81 	ldr	w1, [x20, #556]
 d88:	913c2000 	add	x0, x0, #0xf08
 d8c:	97ea8979 	bl	0xffffffffffaa3370
 d90:	f94066a0 	ldr	x0, [x21, #200]
 d94:	91002000 	add	x0, x0, #0x8
 d98:	9278dc01 	and	x1, x0, #0xffffffffffffff00
 d9c:	8b200420 	add	x0, x1, w0, uxtb #1
 da0:	d5033e9f 	dsb	st
 da4:	b900001f 	str	wzr, [x0]
 da8:	d5033e9f 	dsb	st
 dac:	91001000 	add	x0, x0, #0x4
 db0:	b900001f 	str	wzr, [x0]
 db4:	f94066a0 	ldr	x0, [x21, #200]
 db8:	91004000 	add	x0, x0, #0x10
 dbc:	9278dc01 	and	x1, x0, #0xffffffffffffff00
 dc0:	8b200420 	add	x0, x1, w0, uxtb #1
 dc4:	d5033e9f 	dsb	st
 dc8:	b900001f 	str	wzr, [x0]
 dcc:	d5033e9f 	dsb	st
 dd0:	91001000 	add	x0, x0, #0x4
 dd4:	b900001f 	str	wzr, [x0]
 dd8:	f94066a0 	ldr	x0, [x21, #200]
 ddc:	f940a2a1 	ldr	x1, [x21, #320]
 de0:	91005000 	add	x0, x0, #0x14
 de4:	9278dc02 	and	x2, x0, #0xffffffffffffff00
 de8:	8b200440 	add	x0, x2, w0, uxtb #1
 dec:	d5033e9f 	dsb	st
 df0:	12003c22 	and	w2, w1, #0xffff
 df4:	b9000002 	str	w2, [x0]
 df8:	d5033e9f 	dsb	st
 dfc:	53107c21 	lsr	w1, w1, #16
 e00:	91001000 	add	x0, x0, #0x4
 e04:	b9000001 	str	w1, [x0]
 e08:	f9407aa1 	ldr	x1, [x21, #240]
 e0c:	f94066a0 	ldr	x0, [x21, #200]
 e10:	91006000 	add	x0, x0, #0x18
 e14:	f9400421 	ldr	x1, [x1, #8]
 e18:	9278dc02 	and	x2, x0, #0xffffffffffffff00
 e1c:	8b200440 	add	x0, x2, w0, uxtb #1
 e20:	d5033e9f 	dsb	st
 e24:	12003c22 	and	w2, w1, #0xffff
 e28:	b9000002 	str	w2, [x0]
 e2c:	d5033e9f 	dsb	st
 e30:	53107c21 	lsr	w1, w1, #16
 e34:	91001000 	add	x0, x0, #0x4
 e38:	b9000001 	str	w1, [x0]
 e3c:	b942baa1 	ldr	w1, [x21, #696]
 e40:	f94066a0 	ldr	x0, [x21, #200]
 e44:	32000022 	orr	w2, w1, #0x1
 e48:	b902baa2 	str	w2, [x21, #696]
 e4c:	9278dc03 	and	x3, x0, #0xffffffffffffff00
 e50:	8b200460 	add	x0, x3, w0, uxtb #1
 e54:	d5033e9f 	dsb	st
 e58:	12003c21 	and	w1, w1, #0xffff
 e5c:	32000021 	orr	w1, w1, #0x1
 e60:	b9000001 	str	w1, [x0]
 e64:	d5033e9f 	dsb	st
 e68:	53107c42 	lsr	w2, w2, #16
 e6c:	91001000 	add	x0, x0, #0x4
 e70:	b9000002 	str	w2, [x0]
 e74:	b940daa2 	ldr	w2, [x21, #216]
 e78:	52800040 	mov	w0, #0x2                   	// #2
 e7c:	52801884 	mov	w4, #0xc4                  	// #196
 e80:	b900e2a0 	str	w0, [x21, #224]
 e84:	12000c42 	and	w2, w2, #0xf
 e88:	14000011 	b	0xecc
 e8c:	93407c40 	sxtw	x0, w2
 e90:	f94066a1 	ldr	x1, [x21, #200]
 e94:	91002000 	add	x0, x0, #0x8
 e98:	8b000820 	add	x0, x1, x0, lsl #2
 e9c:	9278dc01 	and	x1, x0, #0xffffffffffffff00
 ea0:	8b200420 	add	x0, x1, w0, uxtb #1
 ea4:	b9400003 	ldr	w3, [x0]
 ea8:	d5033d9f 	dsb	ld
 eac:	91001000 	add	x0, x0, #0x4
 eb0:	b9400001 	ldr	w1, [x0]
 eb4:	d5033d9f 	dsb	ld
 eb8:	12003c60 	and	w0, w3, #0xffff
 ebc:	2a014000 	orr	w0, w0, w1, lsl #16
 ec0:	0a040000 	and	w0, w0, w4
 ec4:	7100101f 	cmp	w0, #0x4
 ec8:	540014e0 	b.eq	0x1164  // b.none
 ecc:	51000442 	sub	w2, w2, #0x1
 ed0:	3100045f 	cmn	w2, #0x1
 ed4:	54fffdc1 	b.ne	0xe8c  // b.any
 ed8:	394392a0 	ldrb	w0, [x21, #228]
 edc:	372ff1e0 	tbnz	w0, #5, 0xd18
 ee0:	f9412aa0 	ldr	x0, [x21, #592]
 ee4:	b4000500 	cbz	x0, 0xf84
 ee8:	394b22a0 	ldrb	w0, [x21, #712]
 eec:	360804c0 	tbz	w0, #1, 0xf84
 ef0:	b940daa3 	ldr	w3, [x21, #216]
 ef4:	12000c63 	and	w3, w3, #0xf
 ef8:	51000463 	sub	w3, w3, #0x1
 efc:	3100047f 	cmn	w3, #0x1
 f00:	54000320 	b.eq	0xf64  // b.none
 f04:	f9428e80 	ldr	x0, [x20, #1304]
 f08:	9ac32400 	lsr	x0, x0, x3
 f0c:	3607ff60 	tbz	w0, #0, 0xef8
 f10:	f94066a0 	ldr	x0, [x21, #200]
 f14:	8b23c800 	add	x0, x0, w3, sxtw #2
 f18:	91012000 	add	x0, x0, #0x48
 f1c:	9278dc01 	and	x1, x0, #0xffffffffffffff00
 f20:	8b200420 	add	x0, x1, w0, uxtb #1
 f24:	b9400001 	ldr	w1, [x0]
 f28:	d5033d9f 	dsb	ld
 f2c:	91001004 	add	x4, x0, #0x4
 f30:	b9400082 	ldr	w2, [x4]
 f34:	d5033d9f 	dsb	ld
 f38:	12003c21 	and	w1, w1, #0xffff
 f3c:	2a024021 	orr	w1, w1, w2, lsl #16
 f40:	d5033e9f 	dsb	st
 f44:	12003c22 	and	w2, w1, #0xffff
 f48:	b9000002 	str	w2, [x0]
 f4c:	d5033e9f 	dsb	st
 f50:	12097821 	and	w1, w1, #0xffbfffff
 f54:	53107c21 	lsr	w1, w1, #16
 f58:	b9000081 	str	w1, [x4]
 f5c:	17ffffe7 	b	0xef8
 f60:	97e600e1 	bl	0xffffffffff9812e4
 f64:	aa1603e0 	mov	x0, x22
 f68:	94157f19 	bl	0x560bcc
 f6c:	528000a0 	mov	w0, #0x5                   	// #5
 f70:	97e82294 	bl	0xffffffffffa099c0
 f74:	aa1603e0 	mov	x0, x22
 f78:	94157e84 	bl	0x560988
 f7c:	394392a0 	ldrb	w0, [x21, #228]
 f80:	372fecc0 	tbnz	w0, #5, 0xd18
 f84:	b940daa0 	ldr	w0, [x21, #216]
 f88:	12000c00 	and	w0, w0, #0xf
 f8c:	5100041a 	sub	w26, w0, #0x1
 f90:	35000220 	cbnz	w0, 0xfd4
 f94:	14000029 	b	0x1038
 f98:	f94066a1 	ldr	x1, [x21, #200]
 f9c:	91002318 	add	x24, x24, #0x8
