
vendor-ehci_urb_enqueue.bin:     file format binary


Disassembly of section .data:

0000000000000000 <.data>:
   0:	a9b67bfd 	stp	x29, x30, [sp, #-160]!
   4:	910003fd 	mov	x29, sp
   8:	a90153f3 	stp	x19, x20, [sp, #16]
   c:	a9025bf5 	stp	x21, x22, [sp, #32]
  10:	a90363f7 	stp	x23, x24, [sp, #48]
  14:	a9046bf9 	stp	x25, x26, [sp, #64]
  18:	a90573fb 	stp	x27, x28, [sp, #80]
  1c:	aa0103f3 	mov	x19, x1
  20:	aa0003f5 	mov	x21, x0
  24:	aa1e03e0 	mov	x0, x30
  28:	2a0203fc 	mov	w28, w2
  2c:	f00053d4 	adrp	x20, 0xa7b000
  30:	9101e3b7 	add	x23, x29, #0x78
  34:	d503201f 	nop
  38:	f90043b7 	str	x23, [x29, #128]
  3c:	b9405a60 	ldr	w0, [x19, #88]
  40:	911c2281 	add	x1, x20, #0x708
  44:	f9400022 	ldr	x2, [x1]
  48:	f9004fa2 	str	x2, [x29, #152]
  4c:	d2800002 	mov	x2, #0x0                   	// #0
  50:	910b22b6 	add	x22, x21, #0x2c8
  54:	531e7c00 	lsr	w0, w0, #30
  58:	f9003fb7 	str	x23, [x29, #120]
  5c:	7100041f 	cmp	w0, #0x1
  60:	54000960 	b.eq	0x18c  // b.none
  64:	34000740 	cbz	w0, 0x14c
  68:	7100081f 	cmp	w0, #0x2
  6c:	54000660 	b.eq	0x138  // b.none
  70:	2a1c03e3 	mov	w3, w28
  74:	aa1703e2 	mov	x2, x23
  78:	aa1303e1 	mov	x1, x19
  7c:	aa1603e0 	mov	x0, x22
  80:	97fff6f7 	bl	0xffffffffffffdc5c
  84:	b4002940 	cbz	x0, 0x5ac
  88:	f9402a61 	ldr	x1, [x19, #80]
  8c:	910e92b9 	add	x25, x21, #0x3a4
  90:	aa1903e0 	mov	x0, x25
  94:	3940083b 	ldrb	w27, [x1, #2]
  98:	94156b1c 	bl	0x55ad08
  9c:	aa0003fa 	mov	x26, x0
  a0:	f94096a0 	ldr	x0, [x21, #296]
  a4:	36001160 	tbz	w0, #0, 0x2d0
  a8:	aa1303e1 	mov	x1, x19
  ac:	aa1503e0 	mov	x0, x21
  b0:	97ff6ccc 	bl	0xfffffffffffdb3e0
  b4:	2a0003f8 	mov	w24, w0
  b8:	350010e0 	cbnz	w0, 0x2d4
  bc:	f9402a64 	ldr	x4, [x19, #80]
  c0:	aa1303e1 	mov	x1, x19
  c4:	2a1b03e3 	mov	w3, w27
  c8:	aa1703e2 	mov	x2, x23
  cc:	9100a084 	add	x4, x4, #0x28
  d0:	aa1603e0 	mov	x0, x22
  d4:	97fffaf7 	bl	0xffffffffffffecb0
  d8:	aa0003e1 	mov	x1, x0
  dc:	b4001860 	cbz	x0, 0x3e8
  e0:	39421000 	ldrb	w0, [x0, #132]
  e4:	71000c1f 	cmp	w0, #0x3
  e8:	54000061 	b.ne	0xf4  // b.any
  ec:	aa1603e0 	mov	x0, x22
  f0:	97fff432 	bl	0xffffffffffffd1b8
  f4:	97e4d579 	bl	0xffffffffff9356d8
  f8:	aa1903e0 	mov	x0, x25
  fc:	aa1a03e1 	mov	x1, x26
 100:	94156b8e 	bl	0x55af38
 104:	52800000 	mov	w0, #0x0                   	// #0
 108:	911c2294 	add	x20, x20, #0x708
 10c:	f9404fa1 	ldr	x1, [x29, #152]
 110:	f9400281 	ldr	x1, [x20]
 114:	ca010021 	eor	x1, x1, x1
 118:	b5003961 	cbnz	x1, 0x844
 11c:	a94153f3 	ldp	x19, x20, [sp, #16]
 120:	a9425bf5 	ldp	x21, x22, [sp, #32]
 124:	a94363f7 	ldp	x23, x24, [sp, #48]
 128:	a9446bf9 	ldp	x25, x26, [sp, #64]
 12c:	a94573fb 	ldp	x27, x28, [sp, #80]
 130:	a8ca7bfd 	ldp	x29, x30, [sp], #160
 134:	d65f03c0 	ret
 138:	b9408a60 	ldr	w0, [x19, #136]
 13c:	7140101f 	cmp	w0, #0x4, lsl #12
 140:	54fff989 	b.ls	0x70  // b.plast
 144:	12800b20 	mov	w0, #0xffffffa6            	// #-90
 148:	17fffff0 	b	0x108
 14c:	f9402660 	ldr	x0, [x19, #72]
 150:	b9401c01 	ldr	w1, [x0, #28]
 154:	71000c3f 	cmp	w1, #0x3
 158:	54000b00 	b.eq	0x2b8  // b.none
 15c:	b4000b80 	cbz	x0, 0x2cc
 160:	f9402001 	ldr	x1, [x0, #64]
 164:	f9401c00 	ldr	x0, [x0, #56]
 168:	f9403422 	ldr	x2, [x1, #104]
 16c:	eb02001f 	cmp	x0, x2
 170:	54000a40 	b.eq	0x2b8  // b.none
 174:	b4000ac0 	cbz	x0, 0x2cc
 178:	f9401c01 	ldr	x1, [x0, #56]
 17c:	eb01005f 	cmp	x2, x1
 180:	54000960 	b.eq	0x2ac  // b.none
 184:	aa0103e0 	mov	x0, x1
 188:	17fffffb 	b	0x174
 18c:	2a1c03e3 	mov	w3, w28
 190:	aa1703e2 	mov	x2, x23
 194:	aa1303e1 	mov	x1, x19
 198:	aa1603e0 	mov	x0, x22
 19c:	97fff6b0 	bl	0xffffffffffffdc5c
 1a0:	b4002060 	cbz	x0, 0x5ac
 1a4:	f9402a61 	ldr	x1, [x19, #80]
 1a8:	910e92b9 	add	x25, x21, #0x3a4
 1ac:	aa1903e0 	mov	x0, x25
 1b0:	3940083a 	ldrb	w26, [x1, #2]
 1b4:	94156ad5 	bl	0x55ad08
 1b8:	aa0003fb 	mov	x27, x0
 1bc:	f94096a0 	ldr	x0, [x21, #296]
 1c0:	360012c0 	tbz	w0, #0, 0x418
 1c4:	aa1303e1 	mov	x1, x19
 1c8:	aa1503e0 	mov	x0, x21
 1cc:	97ff6c85 	bl	0xfffffffffffdb3e0
 1d0:	2a0003f8 	mov	w24, w0
 1d4:	350005c0 	cbnz	w0, 0x28c
 1d8:	f9402a64 	ldr	x4, [x19, #80]
 1dc:	910223a5 	add	x5, x29, #0x88
 1e0:	2a1a03e3 	mov	w3, w26
 1e4:	aa0503e2 	mov	x2, x5
 1e8:	9100a084 	add	x4, x4, #0x28
 1ec:	aa1303e1 	mov	x1, x19
 1f0:	aa1603e0 	mov	x0, x22
 1f4:	f90047a5 	str	x5, [x29, #136]
 1f8:	f9004ba5 	str	x5, [x29, #144]
 1fc:	97fffaad 	bl	0xffffffffffffecb0
 200:	b4001000 	cbz	x0, 0x400
 204:	39421001 	ldrb	w1, [x0, #132]
 208:	71000c3f 	cmp	w1, #0x3
 20c:	54000300 	b.eq	0x26c  // b.none
 210:	f9402a64 	ldr	x4, [x19, #80]
 214:	aa1303e1 	mov	x1, x19
 218:	2a1a03e3 	mov	w3, w26
 21c:	aa1703e2 	mov	x2, x23
 220:	9100a084 	add	x4, x4, #0x28
 224:	aa1603e0 	mov	x0, x22
 228:	97fffaa2 	bl	0xffffffffffffecb0
 22c:	aa0003f3 	mov	x19, x0
 230:	b4001d80 	cbz	x0, 0x5e0
 234:	39421000 	ldrb	w0, [x0, #132]
 238:	71000c1f 	cmp	w0, #0x3
 23c:	54000f20 	b.eq	0x420  // b.none
 240:	7100041f 	cmp	w0, #0x1
 244:	54001b80 	b.eq	0x5b4  // b.none
 248:	b9407ea0 	ldr	w0, [x21, #124]
 24c:	11000400 	add	w0, w0, #0x1
 250:	b9007ea0 	str	w0, [x21, #124]
 254:	97e4d521 	bl	0xffffffffff9356d8
 258:	aa1903e0 	mov	x0, x25
 25c:	aa1b03e1 	mov	x1, x27
 260:	94156b36 	bl	0x55af38
 264:	2a1803e0 	mov	w0, w24
 268:	17ffffa8 	b	0x108
 26c:	aa0003e1 	mov	x1, x0
 270:	aa1603e0 	mov	x0, x22
 274:	97fffc84 	bl	0xfffffffffffff484
 278:	34fffcc0 	cbz	w0, 0x210
 27c:	2a0003f8 	mov	w24, w0
 280:	aa1303e1 	mov	x1, x19
 284:	aa1503e0 	mov	x0, x21
 288:	97ff6c3f 	bl	0xfffffffffffdb384
 28c:	aa1b03e1 	mov	x1, x27
 290:	aa1903e0 	mov	x0, x25
 294:	94156b29 	bl	0x55af38
 298:	aa1603e0 	mov	x0, x22
 29c:	aa1703e1 	mov	x1, x23
 2a0:	97ffe631 	bl	0xffffffffffff9b64
 2a4:	2a1803e0 	mov	w0, w24
 2a8:	17ffff98 	b	0x108
 2ac:	b9401c00 	ldr	w0, [x0, #28]
 2b0:	71000c1f 	cmp	w0, #0x3
 2b4:	54000140 	b.eq	0x2dc  // b.none
 2b8:	2a1c03e2 	mov	w2, w28
 2bc:	aa1303e1 	mov	x1, x19
 2c0:	aa1603e0 	mov	x0, x22
 2c4:	97fffd4a 	bl	0xfffffffffffff7ec
 2c8:	17ffff90 	b	0x108
 2cc:	d4210000 	brk	#0x800
 2d0:	12800d78 	mov	w24, #0xffffff94            	// #-108
 2d4:	aa1a03e1 	mov	x1, x26
 2d8:	17ffffee 	b	0x290
 2dc:	aa1303e1 	mov	x1, x19
 2e0:	aa1603e0 	mov	x0, x22
 2e4:	97fff7d0 	bl	0xffffffffffffe224
 2e8:	aa0003fb 	mov	x27, x0
 2ec:	b4001600 	cbz	x0, 0x5ac
 2f0:	7940a801 	ldrh	w1, [x0, #84]
 2f4:	128002a0 	mov	w0, #0xffffffea            	// #-22
 2f8:	b940aa62 	ldr	w2, [x19, #168]
 2fc:	6b01005f 	cmp	w2, w1
 300:	54fff041 	b.ne	0x108  // b.any
 304:	b940a660 	ldr	w0, [x19, #164]
 308:	2a1c03e1 	mov	w1, w28
 30c:	97ffe1e2 	bl	0xffffffffffff8a94
 310:	aa0003f9 	mov	x25, x0
 314:	b40014c0 	cbz	x0, 0x5ac
 318:	7940ab62 	ldrh	w2, [x27, #84]
 31c:	52800000 	mov	w0, #0x0                   	// #0
 320:	b940a661 	ldr	w1, [x19, #164]
 324:	5280002a 	mov	w10, #0x1                   	// #1
 328:	f9403a69 	ldr	x9, [x19, #112]
 32c:	1b027c21 	mul	w1, w1, w2
 330:	b9001321 	str	w1, [x25, #16]
 334:	b940a661 	ldr	w1, [x19, #164]
 338:	6b01001f 	cmp	w0, w1
 33c:	54000802 	b.cs	0x43c  // b.hs, b.nlast
 340:	2a0003e8 	mov	w8, w0
 344:	11000405 	add	w5, w0, #0x1
 348:	6b0100bf 	cmp	w5, w1
 34c:	5280100b 	mov	w11, #0x80                  	// #128
 350:	8b081260 	add	x0, x19, x8, lsl #4
 354:	b940c404 	ldr	w4, [x0, #196]
 358:	b940c002 	ldr	w2, [x0, #192]
 35c:	12002484 	and	w4, w4, #0x3ff
 360:	8b090042 	add	x2, x2, x9
 364:	54000520 	b.eq	0x408  // b.none
 368:	d37ef500 	lsl	x0, x8, #2
 36c:	0b020081 	add	w1, w4, w2
 370:	cb080000 	sub	x0, x0, x8
 374:	12144c2e 	and	w14, w1, #0xfffff000
 378:	9274cc4d 	and	x13, x2, #0xfffffffffffff000
 37c:	2a04416b 	orr	w11, w11, w4, lsl #16
 380:	8b000f20 	add	x0, x25, x0, lsl #3
 384:	eb0d01df 	cmp	x14, x13
 388:	b900200b 	str	w11, [x0, #32]
 38c:	f9000c02 	str	x2, [x0, #24]
 390:	b900280e 	str	w14, [x0, #40]
 394:	54000040 	b.eq	0x39c  // b.none
 398:	3900900a 	strb	w10, [x0, #36]
 39c:	39c02360 	ldrsb	w0, [x27, #8]
 3a0:	37f80200 	tbnz	w0, #31, 0x3e0
 3a4:	52882ba0 	mov	w0, #0x415d                	// #16733
 3a8:	d37ef501 	lsl	x1, x8, #2
 3ac:	72b5c980 	movk	w0, #0xae4c, lsl #16
 3b0:	1102ec84 	add	w4, w4, #0xbb
 3b4:	cb080021 	sub	x1, x1, x8
 3b8:	9ba07c84 	umull	x4, w4, w0
 3bc:	8b010f21 	add	x1, x25, x1, lsl #3
 3c0:	d360fc84 	lsr	x4, x4, #32
 3c4:	53077c84 	lsr	w4, w4, #7
 3c8:	b9402820 	ldr	w0, [x1, #40]
 3cc:	321d0082 	orr	w2, w4, #0x8
 3d0:	7100089f 	cmp	w4, #0x2
 3d4:	1a842044 	csel	w4, w2, w4, cs	// cs = hs, nlast
 3d8:	2a000084 	orr	w4, w4, w0
 3dc:	b9002824 	str	w4, [x1, #40]
 3e0:	2a0503e0 	mov	w0, w5
 3e4:	17ffffd4 	b	0x334
 3e8:	aa1303e1 	mov	x1, x19
 3ec:	aa1503e0 	mov	x0, x21
 3f0:	12800178 	mov	w24, #0xfffffff4            	// #-12
 3f4:	97ff6be4 	bl	0xfffffffffffdb384
 3f8:	aa1a03e1 	mov	x1, x26
 3fc:	17ffffa5 	b	0x290
 400:	12800178 	mov	w24, #0xfffffff4            	// #-12
 404:	17ffff9f 	b	0x280
 408:	b9406660 	ldr	w0, [x19, #100]
 40c:	373ffae0 	tbnz	w0, #7, 0x368
 410:	72b0000b 	movk	w11, #0x8000, lsl #16
 414:	17ffffd5 	b	0x368
 418:	12800d78 	mov	w24, #0xffffff94            	// #-108
 41c:	17ffff9c 	b	0x28c
 420:	aa1303e1 	mov	x1, x19
 424:	aa1603e0 	mov	x0, x22
 428:	97ffe138 	bl	0xffffffffffff8908
 42c:	aa1303e1 	mov	x1, x19
 430:	aa1603e0 	mov	x0, x22
 434:	97fff2a2 	bl	0xffffffffffffcebc
 438:	17ffff84 	b	0x248
 43c:	910e92b8 	add	x24, x21, #0x3a4
 440:	aa1803e0 	mov	x0, x24
 444:	94156a31 	bl	0x55ad08
 448:	aa0003eb 	mov	x11, x0
 44c:	b940a660 	ldr	w0, [x19, #164]
 450:	6b1f001f 	cmp	w0, wzr
 454:	54000ecd 	b.le	0x62c
 458:	91008377 	add	x23, x27, #0x20
 45c:	5280001a 	mov	w26, #0x0                   	// #0
 460:	14000021 	b	0x4e4
 464:	f94000a0 	ldr	x0, [x5]
 468:	d2802009 	mov	x9, #0x100                 	// #256
 46c:	f94004aa 	ldr	x10, [x5, #8]
 470:	d2804002 	mov	x2, #0x200                 	// #512
 474:	f2fbd5a9 	movk	x9, #0xdead, lsl #48
 478:	f2fbd5a2 	movk	x2, #0xdead, lsl #48
 47c:	f900040a 	str	x10, [x0, #8]
 480:	f9000140 	str	x0, [x10]
 484:	f90000a9 	str	x9, [x5]
 488:	f90004a2 	str	x2, [x5, #8]
 48c:	f85e00a0 	ldur	x0, [x5, #-32]
 490:	f90047a0 	str	x0, [x29, #136]
 494:	a9057c9f 	stp	xzr, xzr, [x4, #80]
 498:	a9027c9f 	stp	xzr, xzr, [x4, #32]
 49c:	a9047c9f 	stp	xzr, xzr, [x4, #64]
 4a0:	a9007c9f 	stp	xzr, xzr, [x4]
 4a4:	a9017c9f 	stp	xzr, xzr, [x4, #16]
 4a8:	a9037c9f 	stp	xzr, xzr, [x4, #48]
 4ac:	91012085 	add	x5, x4, #0x48
 4b0:	1100075a 	add	w26, w26, #0x1
 4b4:	f94047a2 	ldr	x2, [x29, #136]
 4b8:	f9001482 	str	x2, [x4, #40]
 4bc:	528ea5e2 	mov	w2, #0x752f                	// #29999
 4c0:	b9005882 	str	w2, [x4, #88]
 4c4:	f9400322 	ldr	x2, [x25]
 4c8:	f9000445 	str	x5, [x2, #8]
 4cc:	f9002482 	str	x2, [x4, #72]
 4d0:	f9002899 	str	x25, [x4, #80]
 4d4:	f9000325 	str	x5, [x25]
 4d8:	b940a662 	ldr	w2, [x19, #164]
 4dc:	6b02035f 	cmp	w26, w2
 4e0:	54000a6a 	b.ge	0x62c  // b.tcont
 4e4:	f9401362 	ldr	x2, [x27, #32]
 4e8:	eb0202ff 	cmp	x23, x2
 4ec:	540000e0 	b.eq	0x508  // b.none
 4f0:	f9401365 	ldr	x5, [x27, #32]
 4f4:	b94192c0 	ldr	w0, [x22, #400]
 4f8:	d10120a4 	sub	x4, x5, #0x48
 4fc:	b9405881 	ldr	w1, [x4, #88]
 500:	6b00003f 	cmp	w1, w0
 504:	54fffb01 	b.ne	0x464  // b.any
 508:	aa0b03e1 	mov	x1, x11
 50c:	aa1803e0 	mov	x0, x24
 510:	94156a8a 	bl	0x55af38
 514:	f9414ec0 	ldr	x0, [x22, #664]
 518:	910223a2 	add	x2, x29, #0x88
 51c:	2a1c03e1 	mov	w1, w28
 520:	97ec772c 	bl	0xffffffffffb1e1d0
 524:	aa0003e4 	mov	x4, x0
 528:	f94047a1 	ldr	x1, [x29, #136]
 52c:	b2638be0 	mov	x0, #0xffffffffe0000000    	// #-536870912
 530:	8b000022 	add	x2, x1, x0
 534:	b2407fe0 	mov	x0, #0xffffffff            	// #4294967295
 538:	eb00005f 	cmp	x2, x0
 53c:	540001a9 	b.ls	0x570  // b.plast
 540:	90005460 	adrp	x0, 0xa8c000
 544:	f9400802 	ldr	x2, [x0, #16]
 548:	eb02003f 	cmp	x1, x2
 54c:	540004c3 	b.cc	0x5e4  // b.lo, b.ul, b.last
 550:	d1000440 	sub	x0, x2, #0x1
 554:	eb00003f 	cmp	x1, x0
 558:	54000468 	b.hi	0x5e4  // b.pmore
 55c:	d2c00020 	mov	x0, #0x100000000           	// #4294967296
 560:	8b000020 	add	x0, x1, x0
 564:	cb020002 	sub	x2, x0, x2
 568:	b100045f 	cmn	x2, #0x1
 56c:	540003c0 	b.eq	0x5e4  // b.none
 570:	aa1803e0 	mov	x0, x24
 574:	f90037a4 	str	x4, [x29, #104]
 578:	f90047a2 	str	x2, [x29, #136]
 57c:	941569e3 	bl	0x55ad08
 580:	aa0003eb 	mov	x11, x0
 584:	f94037a4 	ldr	x4, [x29, #104]
 588:	b5fff864 	cbnz	x4, 0x494
 58c:	f90037a0 	str	x0, [x29, #104]
 590:	aa1903e1 	mov	x1, x25
 594:	aa1b03e0 	mov	x0, x27
 598:	97ffe126 	bl	0xffffffffffff8a30
 59c:	f94037ab 	ldr	x11, [x29, #104]
 5a0:	aa1803e0 	mov	x0, x24
 5a4:	aa0b03e1 	mov	x1, x11
 5a8:	94156a64 	bl	0x55af38
 5ac:	12800160 	mov	w0, #0xfffffff4            	// #-12
 5b0:	17fffed6 	b	0x108
 5b4:	f9402261 	ldr	x1, [x19, #64]
 5b8:	91010260 	add	x0, x19, #0x40
 5bc:	eb01001f 	cmp	x0, x1
 5c0:	54ffe440 	b.eq	0x248  // b.none
 5c4:	f9402262 	ldr	x2, [x19, #64]
 5c8:	f9402661 	ldr	x1, [x19, #72]
 5cc:	f9000441 	str	x1, [x2, #8]
 5d0:	f9000022 	str	x2, [x1]
 5d4:	f9002260 	str	x0, [x19, #64]
 5d8:	f9002660 	str	x0, [x19, #72]
 5dc:	17ffff1b 	b	0x248
 5e0:	d4210000 	brk	#0x800
 5e4:	90003dc0 	adrp	x0, 0x7b8000
 5e8:	91084000 	add	x0, x0, #0x210
 5ec:	97ea745c 	bl	0xffffffffffa9d75c
 5f0:	90003dc0 	adrp	x0, 0x7b8000
 5f4:	d2a40001 	mov	x1, #0x20000000            	// #536870912
 5f8:	91090000 	add	x0, x0, #0x240
 5fc:	97ea7458 	bl	0xffffffffffa9d75c
 600:	90005460 	adrp	x0, 0xa8c000
 604:	f9400801 	ldr	x1, [x0, #16]
 608:	90003dc0 	adrp	x0, 0x7b8000
 60c:	91098000 	add	x0, x0, #0x260
 610:	97ea7453 	bl	0xffffffffffa9d75c
 614:	90005461 	adrp	x1, 0xa8c000
 618:	90003dc0 	adrp	x0, 0x7b8000
 61c:	910a0000 	add	x0, x0, #0x280
 620:	f9400c21 	ldr	x1, [x1, #24]
 624:	97ea744e 	bl	0xffffffffffa9d75c
 628:	d4210000 	brk	#0x800
 62c:	aa0b03e1 	mov	x1, x11
 630:	f9000679 	str	x25, [x19, #8]
 634:	aa1803e0 	mov	x0, x24
 638:	b900ae7f 	str	wzr, [x19, #172]
 63c:	94156a3f 	bl	0x55af38
 640:	aa1803e0 	mov	x0, x24
 644:	941569b1 	bl	0x55ad08
 648:	aa0003f9 	mov	x25, x0
 64c:	f94096a0 	ldr	x0, [x21, #296]
 650:	36000ec0 	tbz	w0, #0, 0x828
 654:	aa1303e1 	mov	x1, x19
 658:	aa1503e0 	mov	x0, x21
 65c:	97ff6b61 	bl	0xfffffffffffdb3e0
 660:	35001020 	cbnz	w0, 0x864
 664:	aa1b03e2 	mov	x2, x27
 668:	aa1303e1 	mov	x1, x19
 66c:	aa1603e0 	mov	x0, x22
 670:	97ffecb6 	bl	0xffffffffffffb948
 674:	6b1f001f 	cmp	w0, wzr
 678:	2a0003f7 	mov	w23, w0
 67c:	54000e61 	b.ne	0x848  // b.any
 680:	f9400b60 	ldr	x0, [x27, #16]
 684:	9100436b 	add	x11, x27, #0x10
 688:	b94132cc 	ldr	w12, [x22, #304]
 68c:	eb00017f 	cmp	x11, x0
 690:	f9400661 	ldr	x1, [x19, #8]
 694:	b9406369 	ldr	w9, [x27, #96]
 698:	54000cc0 	b.eq	0x830  // b.none
 69c:	b94082a0 	ldr	w0, [x21, #128]
 6a0:	11000400 	add	w0, w0, #0x1
 6a4:	b90082a0 	str	w0, [x21, #128]
 6a8:	b9401424 	ldr	w4, [x1, #20]
 6ac:	b940a660 	ldr	w0, [x19, #164]
 6b0:	6b04001f 	cmp	w0, w4
 6b4:	540008cd 	b.le	0x7cc
 6b8:	f9400020 	ldr	x0, [x1]
 6bc:	5280002a 	mov	w10, #0x1                   	// #1
 6c0:	eb00003f 	cmp	x1, x0
 6c4:	54000820 	b.eq	0x7c8  // b.none
 6c8:	f9400022 	ldr	x2, [x1]
 6cc:	2a0403e3 	mov	w3, w4
 6d0:	d37ef460 	lsl	x0, x3, #2
 6d4:	cb030000 	sub	x0, x0, x3
 6d8:	d1012047 	sub	x7, x2, #0x48
 6dc:	f9400045 	ldr	x5, [x2]
 6e0:	f9400443 	ldr	x3, [x2, #8]
 6e4:	8b000c20 	add	x0, x1, x0, lsl #3
 6e8:	91004008 	add	x8, x0, #0x10
 6ec:	f90004a3 	str	x3, [x5, #8]
 6f0:	f9000065 	str	x5, [x3]
 6f4:	f9400f63 	ldr	x3, [x27, #24]
 6f8:	f9000f62 	str	x2, [x27, #24]
 6fc:	f900004b 	str	x11, [x2]
 700:	f9000443 	str	x3, [x2, #8]
 704:	f9000062 	str	x2, [x3]
 708:	f81f805b 	stur	x27, [x2, #-8]
 70c:	f81f0053 	stur	x19, [x2, #-16]
 710:	b81b804a 	stur	w10, [x2, #-72]
 714:	b9407f63 	ldr	w3, [x27, #124]
 718:	b81bc043 	stur	w3, [x2, #-68]
 71c:	b9406763 	ldr	w3, [x27, #100]
 720:	b81c0043 	stur	w3, [x2, #-64]
 724:	b9402003 	ldr	w3, [x0, #32]
 728:	b81c4043 	stur	w3, [x2, #-60]
 72c:	b81d004a 	stur	w10, [x2, #-48]
 730:	f9400c05 	ldr	x5, [x0, #24]
 734:	b81c8045 	stur	w5, [x2, #-56]
 738:	d360fca3 	lsr	x3, x5, #32
 73c:	b81d4043 	stur	w3, [x2, #-44]
 740:	b9402800 	ldr	w0, [x0, #40]
 744:	b81cc040 	stur	w0, [x2, #-52]
 748:	39405100 	ldrb	w0, [x8, #20]
 74c:	34000060 	cbz	w0, 0x758
 750:	914004a3 	add	x3, x5, #0x1, lsl #12
 754:	d360fc63 	lsr	x3, x3, #32
 758:	b81d8043 	stur	w3, [x2, #-40]
 75c:	b9005ce4 	str	w4, [x7, #92]
 760:	b94132c3 	ldr	w3, [x22, #304]
 764:	f94216a0 	ldr	x0, [x21, #1064]
 768:	51000463 	sub	w3, w3, #0x1
 76c:	0a490c63 	and	w3, w3, w9, lsr #3
 770:	f8635800 	ldr	x0, [x0, w3, uxtw #3]
 774:	f81e8040 	stur	x0, [x2, #-24]
 778:	f94202a0 	ldr	x0, [x21, #1024]
 77c:	b8635800 	ldr	w0, [x0, w3, uxtw #2]
 780:	b81b8040 	stur	w0, [x2, #-72]
 784:	f94216a0 	ldr	x0, [x21, #1064]
 788:	f8235807 	str	x7, [x0, w3, uxtw #3]
 78c:	b90058e3 	str	w3, [x7, #88]
 790:	d5033e9f 	dsb	st
 794:	f94202a5 	ldr	x5, [x21, #1024]
 798:	11000484 	add	w4, w4, #0x1
 79c:	f85e0040 	ldur	x0, [x2, #-32]
 7a0:	321e0000 	orr	w0, w0, #0x4
 7a4:	b82358a0 	str	w0, [x5, w3, uxtw #2]
 7a8:	b940a662 	ldr	w2, [x19, #164]
 7ac:	7940d360 	ldrh	w0, [x27, #104]
 7b0:	6b02009f 	cmp	w4, w2
 7b4:	0b000129 	add	w9, w9, w0
 7b8:	540000aa 	b.ge	0x7cc  // b.tcont
 7bc:	f9400020 	ldr	x0, [x1]
 7c0:	eb00003f 	cmp	x1, x0
 7c4:	54fff821 	b.ne	0x6c8  // b.any
 7c8:	d4210000 	brk	#0x800
 7cc:	531d718c 	lsl	w12, w12, #3
 7d0:	aa1b03e0 	mov	x0, x27
 7d4:	5100058c 	sub	w12, w12, #0x1
 7d8:	0a0c0129 	and	w9, w9, w12
 7dc:	b9006369 	str	w9, [x27, #96]
 7e0:	97ffe094 	bl	0xffffffffffff8a30
 7e4:	f900067b 	str	x27, [x19, #8]
 7e8:	b9419ec0 	ldr	w0, [x22, #412]
 7ec:	b941a2c1 	ldr	w1, [x22, #416]
 7f0:	11000400 	add	w0, w0, #0x1
 7f4:	b9019ec0 	str	w0, [x22, #412]
 7f8:	11000420 	add	w0, w1, #0x1
 7fc:	b901a2c0 	str	w0, [x22, #416]
 800:	340000e1 	cbz	w1, 0x81c
 804:	97e4d3b5 	bl	0xffffffffff9356d8
 808:	aa1803e0 	mov	x0, x24
 80c:	aa1903e1 	mov	x1, x25
 810:	941569ca 	bl	0x55af38
 814:	2a1703e0 	mov	w0, w23
 818:	17fffe3c 	b	0x108
 81c:	aa1603e0 	mov	x0, x22
 820:	97fff18f 	bl	0xffffffffffffce5c
 824:	17fffff8 	b	0x804
 828:	12800d77 	mov	w23, #0xffffff94            	// #-108
 82c:	17fffff7 	b	0x808
 830:	b9407aa2 	ldr	w2, [x21, #120]
 834:	b9406f60 	ldr	w0, [x27, #108]
 838:	0b000040 	add	w0, w2, w0
 83c:	b9007aa0 	str	w0, [x21, #120]
 840:	17ffff97 	b	0x69c
 844:	97e5eba3 	bl	0xffffffffff97b6d0
 848:	5400012d 	b.le	0x86c
 84c:	52800002 	mov	w2, #0x0                   	// #0
 850:	aa1303e1 	mov	x1, x19
 854:	aa1603e0 	mov	x0, x22
 858:	52800017 	mov	w23, #0x0                   	// #0
 85c:	97ffe006 	bl	0xffffffffffff8874
 860:	17ffffe9 	b	0x804
 864:	2a0003f7 	mov	w23, w0
 868:	17ffffe8 	b	0x808
 86c:	aa1303e1 	mov	x1, x19
 870:	aa1503e0 	mov	x0, x21
 874:	97ff6ac4 	bl	0xfffffffffffdb384
 878:	17ffffe3 	b	0x804
 87c:	a9bd7bfd 	stp	x29, x30, [sp, #-48]!
 880:	910003fd 	mov	x29, sp
 884:	f9000bf3 	str	x19, [sp, #16]
 888:	aa0003f3 	mov	x19, x0
 88c:	aa1e03e0 	mov	x0, x30
 890:	f90017a1 	str	x1, [x29, #40]
 894:	d503201f 	nop
 898:	f94017a1 	ldr	x1, [x29, #40]
 89c:	39421020 	ldrb	w0, [x1, #132]
 8a0:	7100041f 	cmp	w0, #0x1
 8a4:	54000080 	b.eq	0x8b4  // b.none
 8a8:	f9400bf3 	ldr	x19, [sp, #16]
 8ac:	a8c37bfd 	ldp	x29, x30, [sp], #48
 8b0:	d65f03c0 	ret
 8b4:	f9402020 	ldr	x0, [x1, #64]
 8b8:	91010029 	add	x9, x1, #0x40
 8bc:	eb00013f 	cmp	x9, x0
 8c0:	540000e0 	b.eq	0x8dc  // b.none
 8c4:	f9402022 	ldr	x2, [x1, #64]
 8c8:	f9402420 	ldr	x0, [x1, #72]
 8cc:	f9000440 	str	x0, [x2, #8]
 8d0:	f9000002 	str	x2, [x0]
 8d4:	f9002029 	str	x9, [x1, #64]
 8d8:	f9002429 	str	x9, [x1, #72]
 8dc:	7940e827 	ldrh	w7, [x1, #116]
 8e0:	7940ec25 	ldrh	w5, [x1, #118]
 8e4:	b9413260 	ldr	w0, [x19, #304]
 8e8:	6b1f00ff 	cmp	w7, wzr
 8ec:	1a9f14e7 	csinc	w7, w7, wzr, ne	// ne = any
 8f0:	6b0000bf 	cmp	w5, w0
 8f4:	54000362 	b.cs	0x960  // b.hs, b.nlast
 8f8:	f940b260 	ldr	x0, [x19, #352]
 8fc:	2a0503e2 	mov	w2, w5
 900:	f9409e66 	ldr	x6, [x19, #312]
 904:	8b020c04 	add	x4, x0, x2, lsl #3
 908:	f8655803 	ldr	x3, [x0, w5, uxtw #3]
 90c:	8b0208c2 	add	x2, x6, x2, lsl #2
 910:	b4000203 	cbz	x3, 0x950
 914:	eb03003f 	cmp	x1, x3
 918:	540009a0 	b.eq	0xa4c  // b.none
 91c:	b9400042 	ldr	w2, [x2]
 920:	121f0442 	and	w2, w2, #0x6
 924:	7100085f 	cmp	w2, #0x2
 928:	54000880 	b.eq	0xa38  // b.none
 92c:	7100185f 	cmp	w2, #0x6
 930:	540007e0 	b.eq	0xa2c  // b.none
 934:	34000862 	cbz	w2, 0xa40
 938:	7100085f 	cmp	w2, #0x2
 93c:	9100c064 	add	x4, x3, #0x30
 940:	54000781 	b.ne	0xa30  // b.any
 944:	f9400062 	ldr	x2, [x3]
 948:	f9400083 	ldr	x3, [x4]
 94c:	b5fffe43 	cbnz	x3, 0x914
 950:	b9413260 	ldr	w0, [x19, #304]
 954:	0b0700a5 	add	w5, w5, w7
 958:	6b0000bf 	cmp	w5, w0
 95c:	54fffce3 	b.cc	0x8f8  // b.lo, b.ul, b.last
 960:	d10b2264 	sub	x4, x19, #0x2c8
 964:	3941f425 	ldrb	w5, [x1, #125]
 968:	b9407883 	ldr	w3, [x4, #120]
 96c:	34000d45 	cbz	w5, 0xb14
 970:	3941e820 	ldrb	w0, [x1, #122]
 974:	3941ec22 	ldrb	w2, [x1, #123]
 978:	0b020002 	add	w2, w0, w2
 97c:	1ac50c40 	sdiv	w0, w2, w5
 980:	4b000060 	sub	w0, w3, w0
 984:	b9007880 	str	w0, [x4, #120]
 988:	f900083f 	str	xzr, [x1, #16]
 98c:	52800040 	mov	w0, #0x2                   	// #2
 990:	39021020 	strb	w0, [x1, #132]
 994:	f9407660 	ldr	x0, [x19, #232]
 998:	eb00003f 	cmp	x1, x0
 99c:	54000c20 	b.eq	0xb20  // b.none
 9a0:	f9401425 	ldr	x5, [x1, #40]
 9a4:	d2802003 	mov	x3, #0x100                 	// #256
 9a8:	f9401824 	ldr	x4, [x1, #48]
 9ac:	d2804002 	mov	x2, #0x200                 	// #512
 9b0:	f2fbd5a3 	movk	x3, #0xdead, lsl #48
 9b4:	f2fbd5a2 	movk	x2, #0xdead, lsl #48
 9b8:	f90004a4 	str	x4, [x5, #8]
 9bc:	f9000085 	str	x5, [x4]
 9c0:	f9001423 	str	x3, [x1, #40]
 9c4:	f9001822 	str	x2, [x1, #48]
 9c8:	d5033e9f 	dsb	st
 9cc:	b9418e62 	ldr	w2, [x19, #396]
 9d0:	9105e260 	add	x0, x19, #0x178
 9d4:	b9008022 	str	w2, [x1, #128]
 9d8:	f940c262 	ldr	x2, [x19, #384]
 9dc:	f900c269 	str	x9, [x19, #384]
 9e0:	f9002020 	str	x0, [x1, #64]
 9e4:	f9002422 	str	x2, [x1, #72]
 9e8:	f9000049 	str	x9, [x2]
 9ec:	39439260 	ldrb	w0, [x19, #228]
 9f0:	3717f5c0 	tbnz	w0, #2, 0x8a8
 9f4:	b940e260 	ldr	w0, [x19, #224]
 9f8:	7100041f 	cmp	w0, #0x1
 9fc:	540009a9 	b.ls	0xb30  // b.plast
 a00:	f940be60 	ldr	x0, [x19, #376]
 a04:	eb09001f 	cmp	x0, x9
 a08:	54fff501 	b.ne	0x8a8  // b.any
 a0c:	aa1303e0 	mov	x0, x19
 a10:	52800022 	mov	w2, #0x1                   	// #1
 a14:	52800061 	mov	w1, #0x3                   	// #3
 a18:	97ffe15f 	bl	0xffffffffffff8f94
 a1c:	b9418e60 	ldr	w0, [x19, #396]
 a20:	11000400 	add	w0, w0, #0x1
 a24:	b9018e60 	str	w0, [x19, #396]
 a28:	17ffffa0 	b	0x8a8
 a2c:	91004064 	add	x4, x3, #0x10
 a30:	aa0303e2 	mov	x2, x3
 a34:	17ffffc5 	b	0x948
 a38:	91004064 	add	x4, x3, #0x10
 a3c:	17ffffc2 	b	0x944
 a40:	9101a064 	add	x4, x3, #0x68
 a44:	aa0303e2 	mov	x2, x3
 a48:	17ffffc0 	b	0x948
 a4c:	b9400040 	ldr	w0, [x2]
 a50:	121f0400 	and	w0, w0, #0x6
 a54:	7100081f 	cmp	w0, #0x2
 a58:	540002c0 	b.eq	0xab0  // b.none
 a5c:	7100181f 	cmp	w0, #0x6
 a60:	54000280 	b.eq	0xab0  // b.none
 a64:	9100c068 	add	x8, x3, #0x30
 a68:	9101a066 	add	x6, x3, #0x68
 a6c:	6b1f001f 	cmp	w0, wzr
 a70:	9a8800c0 	csel	x0, x6, x8, eq	// eq = none
 a74:	f9400000 	ldr	x0, [x0]
 a78:	f9000080 	str	x0, [x4]
 a7c:	394af660 	ldrb	w0, [x19, #701]
 a80:	37080220 	tbnz	w0, #1, 0xac4
 a84:	b9400040 	ldr	w0, [x2]
 a88:	121f0400 	and	w0, w0, #0x6
 a8c:	7100081f 	cmp	w0, #0x2
 a90:	54000320 	b.eq	0xaf4  // b.none
 a94:	b9400060 	ldr	w0, [x3]
 a98:	b9000040 	str	w0, [x2]
 a9c:	b9413260 	ldr	w0, [x19, #304]
 aa0:	0b0700a5 	add	w5, w5, w7
 aa4:	6b0000bf 	cmp	w5, w0
 aa8:	54fff283 	b.cc	0x8f8  // b.lo, b.ul, b.last
 aac:	17ffffad 	b	0x960
 ab0:	91004060 	add	x0, x3, #0x10
 ab4:	f9400000 	ldr	x0, [x0]
 ab8:	f9000080 	str	x0, [x4]
 abc:	394af660 	ldrb	w0, [x19, #701]
 ac0:	360ffe20 	tbz	w0, #1, 0xa84
 ac4:	b9400040 	ldr	w0, [x2]
 ac8:	121f0400 	and	w0, w0, #0x6
 acc:	7100081f 	cmp	w0, #0x2
 ad0:	540001a1 	b.ne	0xb04  // b.any
 ad4:	f9400060 	ldr	x0, [x3]
 ad8:	b9400000 	ldr	w0, [x0]
 adc:	7100041f 	cmp	w0, #0x1
 ae0:	54fffdc1 	b.ne	0xa98  // b.any
 ae4:	f9407e60 	ldr	x0, [x19, #248]
 ae8:	f9400400 	ldr	x0, [x0, #8]
 aec:	b9000040 	str	w0, [x2]
 af0:	17ffffeb 	b	0xa9c
 af4:	f9400060 	ldr	x0, [x3]
 af8:	b9400000 	ldr	w0, [x0]
 afc:	b9000040 	str	w0, [x2]
 b00:	17ffffe7 	b	0xa9c
 b04:	b9400064 	ldr	w4, [x3]
 b08:	7100049f 	cmp	w4, #0x1
 b0c:	54fffc01 	b.ne	0xa8c  // b.any
 b10:	17fffff5 	b	0xae4
 b14:	3941e820 	ldrb	w0, [x1, #122]
 b18:	531d7000 	lsl	w0, w0, #3
 b1c:	17ffff99 	b	0x980
 b20:	f9401420 	ldr	x0, [x1, #40]
 b24:	d100a000 	sub	x0, x0, #0x28
 b28:	f9007660 	str	x0, [x19, #232]
 b2c:	17ffff9d 	b	0x9a0
 b30:	aa1303e0 	mov	x0, x19
 b34:	97fffac8 	bl	0xfffffffffffff654
 b38:	17ffff5c 	b	0x8a8
 b3c:	a9bd7bfd 	stp	x29, x30, [sp, #-48]!
 b40:	910003fd 	mov	x29, sp
 b44:	a90153f3 	stp	x19, x20, [sp, #16]
 b48:	f90013f5 	str	x21, [sp, #32]
 b4c:	aa0003f3 	mov	x19, x0
 b50:	aa1e03e0 	mov	x0, x30
 b54:	9105a274 	add	x20, x19, #0x168
 b58:	d503201f 	nop
 b5c:	f940b660 	ldr	x0, [x19, #360]
 b60:	b940e275 	ldr	w21, [x19, #224]
 b64:	eb00029f 	cmp	x20, x0
 b68:	54000300 	b.eq	0xbc8  // b.none
 b6c:	f940b662 	ldr	x2, [x19, #360]
 b70:	710006bf 	cmp	w21, #0x1
 b74:	aa1303e0 	mov	x0, x19
 b78:	d1010043 	sub	x3, x2, #0x40
 b7c:	aa0303e1 	mov	x1, x3
 b80:	540000a9 	b.ls	0xb94  // b.plast
 b84:	b9418a64 	ldr	w4, [x19, #392]
 b88:	b9408065 	ldr	w5, [x3, #128]
 b8c:	6b0400bf 	cmp	w5, w4
 b90:	540001c0 	b.eq	0xbc8  // b.none
 b94:	f9400045 	ldr	x5, [x2]
 b98:	f9400444 	ldr	x4, [x2, #8]
 b9c:	f90004a4 	str	x4, [x5, #8]
 ba0:	f9000085 	str	x5, [x4]
 ba4:	f9000042 	str	x2, [x2]
 ba8:	f9000442 	str	x2, [x2, #8]
 bac:	39421862 	ldrb	w2, [x3, #134]
 bb0:	321c0042 	orr	w2, w2, #0x10
 bb4:	39021862 	strb	w2, [x3, #134]
