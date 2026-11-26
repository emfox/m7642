
ehci_hub_status_data.bin:     file format binary


Disassembly of section .data:

ffffff80087496b8 <.data>:
ffffff80087496b8:	a9ba7bfd 	stp	x29, x30, [sp, #-96]!
ffffff80087496bc:	910003fd 	mov	x29, sp
ffffff80087496c0:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff80087496c4:	a9025bf5 	stp	x21, x22, [sp, #32]
ffffff80087496c8:	a90363f7 	stp	x23, x24, [sp, #48]
ffffff80087496cc:	a9046bf9 	stp	x25, x26, [sp, #64]
ffffff80087496d0:	f9002bfb 	str	x27, [sp, #80]
ffffff80087496d4:	aa0103f4 	mov	x20, x1
ffffff80087496d8:	aa0003f6 	mov	x22, x0
ffffff80087496dc:	aa1e03e0 	mov	x0, x30
ffffff80087496e0:	910b22d7 	add	x23, x22, #0x2c8
ffffff80087496e4:	52800033 	mov	w19, #0x1                   	// #1
ffffff80087496e8:	d503201f 	nop
ffffff80087496ec:	3900029f 	strb	wzr, [x20]
ffffff80087496f0:	b940daf5 	ldr	w21, [x23, #216]
ffffff80087496f4:	12000eb5 	and	w21, w21, #0xf
ffffff80087496f8:	71001ebf 	cmp	w21, #0x7
ffffff80087496fc:	5400006d 	b.le	0xffffff8008749708
ffffff8008749700:	3900069f 	strb	wzr, [x20, #1]
ffffff8008749704:	52800053 	mov	w19, #0x2                   	// #2
ffffff8008749708:	d00058e1 	adrp	x1, 0xffffff8009267000
ffffff800874970c:	910e92d8 	add	x24, x22, #0x3a4
ffffff8008749710:	aa1803e0 	mov	x0, x24
ffffff8008749714:	5280055a 	mov	w26, #0x2a                  	// #42
ffffff8008749718:	b9427afb 	ldr	w27, [x23, #632]
ffffff800874971c:	39778021 	ldrb	w1, [x1, #3552]
ffffff8008749720:	6b1f003f 	cmp	w1, wzr
ffffff8008749724:	52800141 	mov	w1, #0xa                   	// #10
ffffff8008749728:	1a81035a 	csel	w26, w26, w1, eq	// eq = none
ffffff800874972c:	941589ae 	bl	0xffffff8008cabde4
ffffff8008749730:	aa0003f9 	mov	x25, x0
ffffff8008749734:	394b22e0 	ldrb	w0, [x23, #712]
ffffff8008749738:	12800008 	mov	w8, #0xffffffff            	// #-1
ffffff800874973c:	36100160 	tbz	w0, #2, 0xffffff8008749768
ffffff8008749740:	f94066e8 	ldr	x8, [x23, #200]
ffffff8008749744:	91001100 	add	x0, x8, #0x4
ffffff8008749748:	9278dc08 	and	x8, x0, #0xffffffffffffff00
ffffff800874974c:	8b200508 	add	x8, x8, w0, uxtb #1
ffffff8008749750:	b9400100 	ldr	w0, [x8]
ffffff8008749754:	d5033d9f 	dsb	ld
ffffff8008749758:	91001108 	add	x8, x8, #0x4
ffffff800874975c:	b9400108 	ldr	w8, [x8]
ffffff8008749760:	d5033d9f 	dsb	ld
ffffff8008749764:	53003d08 	uxth	w8, w8
ffffff8008749768:	340006b5 	cbz	w21, 0xffffff800874983c
ffffff800874976c:	52800025 	mov	w5, #0x1                   	// #1
ffffff8008749770:	d2800004 	mov	x4, #0x0                   	// #0
ffffff8008749774:	2a0503e7 	mov	w7, w5
ffffff8008749778:	b0005400 	adrp	x0, 0xffffff80091ca000
ffffff800874977c:	14000017 	b	0xffffff80087497d8
ffffff8008749780:	f9429ac1 	ldr	x1, [x22, #1328]
ffffff8008749784:	9ac92421 	lsr	x1, x1, x9
ffffff8008749788:	370000e1 	tbnz	w1, #0, 0xffffff80087497a4
ffffff800874978c:	8b040ec1 	add	x1, x22, x4, lsl #3
ffffff8008749790:	f9425021 	ldr	x1, [x1, #1184]
ffffff8008749794:	b40004a1 	cbz	x1, 0xffffff8008749828
ffffff8008749798:	f9454002 	ldr	x2, [x0, #2688]
ffffff800874979c:	cb010041 	sub	x1, x2, x1
ffffff80087497a0:	b7f80441 	tbnz	x1, #63, 0xffffff8008749828
ffffff80087497a4:	f100189f 	cmp	x4, #0x6
ffffff80087497a8:	54000729 	b.ls	0xffffff800874988c  // b.plast
ffffff80087497ac:	39400683 	ldrb	w3, [x20, #1]
ffffff80087497b0:	510020a2 	sub	w2, w5, #0x8
ffffff80087497b4:	1ac220e2 	lsl	w2, w7, w2
ffffff80087497b8:	2a0503e1 	mov	w1, w5
ffffff80087497bc:	2a030042 	orr	w2, w2, w3
ffffff80087497c0:	5280009b 	mov	w27, #0x4                   	// #4
ffffff80087497c4:	39000682 	strb	w2, [x20, #1]
ffffff80087497c8:	6b0102bf 	cmp	w21, w1
ffffff80087497cc:	91000484 	add	x4, x4, #0x1
ffffff80087497d0:	110004a5 	add	w5, w5, #0x1
ffffff80087497d4:	5400034d 	b.le	0xffffff800874983c
ffffff80087497d8:	1ac420e2 	lsl	w2, w7, w4
ffffff80087497dc:	2a0403e9 	mov	w9, w4
ffffff80087497e0:	6a08005f 	tst	w2, w8
ffffff80087497e4:	54fffce0 	b.eq	0xffffff8008749780  // b.none
ffffff80087497e8:	93407c82 	sxtw	x2, w4
ffffff80087497ec:	f94066e1 	ldr	x1, [x23, #200]
ffffff80087497f0:	91002042 	add	x2, x2, #0x8
ffffff80087497f4:	8b020822 	add	x2, x1, x2, lsl #2
ffffff80087497f8:	9278dc41 	and	x1, x2, #0xffffffffffffff00
ffffff80087497fc:	8b220422 	add	x2, x1, w2, uxtb #1
ffffff8008749800:	b9400046 	ldr	w6, [x2]
ffffff8008749804:	d5033d9f 	dsb	ld
ffffff8008749808:	91001042 	add	x2, x2, #0x4
ffffff800874980c:	b9400043 	ldr	w3, [x2]
ffffff8008749810:	d5033d9f 	dsb	ld
ffffff8008749814:	12003cc2 	and	w2, w6, #0xffff
ffffff8008749818:	2a034042 	orr	w2, w2, w3, lsl #16
ffffff800874981c:	6a1a005f 	tst	w2, w26
ffffff8008749820:	54fffc21 	b.ne	0xffffff80087497a4  // b.any
ffffff8008749824:	17ffffd7 	b	0xffffff8008749780
ffffff8008749828:	2a0503e1 	mov	w1, w5
ffffff800874982c:	91000484 	add	x4, x4, #0x1
ffffff8008749830:	6b0102bf 	cmp	w21, w1
ffffff8008749834:	110004a5 	add	w5, w5, #0x1
ffffff8008749838:	54fffd0c 	b.gt	0xffffff80087497d8
ffffff800874983c:	f9413ee0 	ldr	x0, [x23, #632]
ffffff8008749840:	b50001a0 	cbnz	x0, 0xffffff8008749874
ffffff8008749844:	aa1803e0 	mov	x0, x24
ffffff8008749848:	aa1903e1 	mov	x1, x25
ffffff800874984c:	941589f2 	bl	0xffffff8008cac014
ffffff8008749850:	6b1f037f 	cmp	w27, wzr
ffffff8008749854:	f9402bfb 	ldr	x27, [sp, #80]
ffffff8008749858:	1a9f1260 	csel	w0, w19, wzr, ne	// ne = any
ffffff800874985c:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff8008749860:	a9425bf5 	ldp	x21, x22, [sp, #32]
ffffff8008749864:	a94363f7 	ldp	x23, x24, [sp, #48]
ffffff8008749868:	a9446bf9 	ldp	x25, x26, [sp, #64]
ffffff800874986c:	a8c67bfd 	ldp	x29, x30, [sp], #96
ffffff8008749870:	d65f03c0 	ret
ffffff8008749874:	b0005401 	adrp	x1, 0xffffff80091ca000
ffffff8008749878:	9102e2c0 	add	x0, x22, #0xb8
ffffff800874987c:	f9454021 	ldr	x1, [x1, #2688]
ffffff8008749880:	91001c21 	add	x1, x1, #0x7
ffffff8008749884:	97e82c0d 	bl	0xffffff80081548b8
ffffff8008749888:	17ffffef 	b	0xffffff8008749844
ffffff800874988c:	39400283 	ldrb	w3, [x20]
ffffff8008749890:	1ac520e2 	lsl	w2, w7, w5
ffffff8008749894:	2a0503e1 	mov	w1, w5
ffffff8008749898:	5280009b 	mov	w27, #0x4                   	// #4
ffffff800874989c:	2a030042 	orr	w2, w2, w3
ffffff80087498a0:	39000282 	strb	w2, [x20]
ffffff80087498a4:	17ffffc9 	b	0xffffff80087497c8
ffffff80087498a8:	a9bd7bfd 	stp	x29, x30, [sp, #-48]!
ffffff80087498ac:	910003fd 	mov	x29, sp
ffffff80087498b0:	f9000bf3 	str	x19, [sp, #16]
ffffff80087498b4:	aa0003f3 	mov	x19, x0
ffffff80087498b8:	aa1e03e0 	mov	x0, x30
ffffff80087498bc:	f90017a1 	str	x1, [x29, #40]
ffffff80087498c0:	d503201f 	nop
ffffff80087498c4:	f94017a1 	ldr	x1, [x29, #40]
ffffff80087498c8:	52800082 	mov	w2, #0x4                   	// #4
ffffff80087498cc:	91040260 	add	x0, x19, #0x100
ffffff80087498d0:	91010023 	add	x3, x1, #0x40
ffffff80087498d4:	39021022 	strb	w2, [x1, #132]
ffffff80087498d8:	f9408662 	ldr	x2, [x19, #264]
ffffff80087498dc:	f9008663 	str	x3, [x19, #264]
ffffff80087498e0:	f9002020 	str	x0, [x1, #64]
ffffff80087498e4:	f9002422 	str	x2, [x1, #72]
ffffff80087498e8:	f9000043 	str	x3, [x2]
ffffff80087498ec:	f9407a63 	ldr	x3, [x19, #240]
ffffff80087498f0:	14000002 	b	0xffffff80087498f8
ffffff80087498f4:	aa0203e3 	mov	x3, x2
ffffff80087498f8:	f9400862 	ldr	x2, [x3, #16]
ffffff80087498fc:	eb01005f 	cmp	x2, x1
ffffff8008749900:	54ffffa1 	b.ne	0xffffff80087498f4  // b.any
ffffff8008749904:	f9400022 	ldr	x2, [x1]
ffffff8008749908:	f9400060 	ldr	x0, [x3]
ffffff800874990c:	b9400042 	ldr	w2, [x2]
ffffff8008749910:	b9000002 	str	w2, [x0]
ffffff8008749914:	f9400820 	ldr	x0, [x1, #16]
ffffff8008749918:	f9000860 	str	x0, [x3, #16]
ffffff800874991c:	f9407660 	ldr	x0, [x19, #232]
ffffff8008749920:	eb01001f 	cmp	x0, x1
ffffff8008749924:	540000a0 	b.eq	0xffffff8008749938  // b.none
ffffff8008749928:	97e4f3a3 	bl	0xffffff80080867b4
ffffff800874992c:	f9400bf3 	ldr	x19, [sp, #16]
ffffff8008749930:	a8c37bfd 	ldp	x29, x30, [sp], #48
ffffff8008749934:	d65f03c0 	ret
ffffff8008749938:	f9400820 	ldr	x0, [x1, #16]
ffffff800874993c:	f9007660 	str	x0, [x19, #232]
ffffff8008749940:	97e4f39d 	bl	0xffffff80080867b4
ffffff8008749944:	f9400bf3 	ldr	x19, [sp, #16]
ffffff8008749948:	a8c37bfd 	ldp	x29, x30, [sp], #48
ffffff800874994c:	d65f03c0 	ret
ffffff8008749950:	a9bd7bfd 	stp	x29, x30, [sp, #-48]!
ffffff8008749954:	910003fd 	mov	x29, sp
ffffff8008749958:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff800874995c:	aa0103f4 	mov	x20, x1
ffffff8008749960:	aa0003f3 	mov	x19, x0
ffffff8008749964:	aa1e03e0 	mov	x0, x30
ffffff8008749968:	b9002fa2 	str	w2, [x29, #44]
ffffff800874996c:	d10b2273 	sub	x19, x19, #0x2c8
ffffff8008749970:	d503201f 	nop
ffffff8008749974:	b9405a80 	ldr	w0, [x20, #88]
ffffff8008749978:	b9402fa2 	ldr	w2, [x29, #44]
ffffff800874997c:	531e7c00 	lsr	w0, w0, #30
ffffff8008749980:	7100041f 	cmp	w0, #0x1
ffffff8008749984:	54000280 	b.eq	0xffffff80087499d4  // b.none
ffffff8008749988:	b9401a80 	ldr	w0, [x20, #24]
ffffff800874998c:	350000a0 	cbnz	w0, 0xffffff80087499a0
ffffff8008749990:	3101e45f 	cmn	w2, #0x79
ffffff8008749994:	540001c0 	b.eq	0xffffff80087499cc  // b.none
ffffff8008749998:	3101cc5f 	cmn	w2, #0x73
ffffff800874999c:	54000180 	b.eq	0xffffff80087499cc  // b.none
ffffff80087499a0:	aa1403e1 	mov	x1, x20
ffffff80087499a4:	aa1303e0 	mov	x0, x19
ffffff80087499a8:	b9002fa2 	str	w2, [x29, #44]
ffffff80087499ac:	97ff8aad 	bl	0xffffff800872c460
ffffff80087499b0:	b9402fa2 	ldr	w2, [x29, #44]
ffffff80087499b4:	aa1403e1 	mov	x1, x20
ffffff80087499b8:	aa1303e0 	mov	x0, x19
ffffff80087499bc:	97ff8e3e 	bl	0xffffff800872d2b4
ffffff80087499c0:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff80087499c4:	a8c37bfd 	ldp	x29, x30, [sp], #48
ffffff80087499c8:	d65f03c0 	ret
ffffff80087499cc:	52800002 	mov	w2, #0x0                   	// #0
ffffff80087499d0:	17fffff4 	b	0xffffff80087499a0
ffffff80087499d4:	b9407e60 	ldr	w0, [x19, #124]
ffffff80087499d8:	51000400 	sub	w0, w0, #0x1
ffffff80087499dc:	b9007e60 	str	w0, [x19, #124]
ffffff80087499e0:	17ffffea 	b	0xffffff8008749988
ffffff80087499e4:	a9be7bfd 	stp	x29, x30, [sp, #-32]!
ffffff80087499e8:	910003fd 	mov	x29, sp
ffffff80087499ec:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff80087499f0:	aa0103f3 	mov	x19, x1
ffffff80087499f4:	aa0003f4 	mov	x20, x0
ffffff80087499f8:	aa1e03e0 	mov	x0, x30
ffffff80087499fc:	d503201f 	nop
ffffff8008749a00:	f9400261 	ldr	x1, [x19]
ffffff8008749a04:	f9400e63 	ldr	x3, [x19, #24]
ffffff8008749a08:	b9401822 	ldr	w2, [x1, #24]
ffffff8008749a0c:	36380162 	tbz	w2, #7, 0xffffff8008749a38
ffffff8008749a10:	b85c0060 	ldur	w0, [x3, #-64]
ffffff8008749a14:	b9001020 	str	w0, [x1, #16]
ffffff8008749a18:	39422260 	ldrb	w0, [x19, #136]
ffffff8008749a1c:	37180440 	tbnz	w0, #3, 0xffffff8008749aa4
ffffff8008749a20:	39422260 	ldrb	w0, [x19, #136]
ffffff8008749a24:	121c7800 	and	w0, w0, #0xfffffff7
ffffff8008749a28:	39022260 	strb	w0, [x19, #136]
ffffff8008749a2c:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff8008749a30:	a8c27bfd 	ldp	x29, x30, [sp], #32
ffffff8008749a34:	d65f03c0 	ret
ffffff8008749a38:	39421260 	ldrb	w0, [x19, #132]
ffffff8008749a3c:	71000c1f 	cmp	w0, #0x3
ffffff8008749a40:	540004a1 	b.ne	0xffffff8008749ad4  // b.any
ffffff8008749a44:	f85f8063 	ldur	x3, [x3, #-8]
ffffff8008749a48:	52800025 	mov	w5, #0x1                   	// #1
ffffff8008749a4c:	b9400420 	ldr	w0, [x1, #4]
ffffff8008749a50:	b9001023 	str	w3, [x1, #16]
ffffff8008749a54:	b9001425 	str	w5, [x1, #20]
ffffff8008749a58:	37700160 	tbnz	w0, #14, 0xffffff8008749a84
ffffff8008749a5c:	39422264 	ldrb	w4, [x19, #136]
ffffff8008749a60:	d3482c00 	ubfx	x0, x0, #8, #4
ffffff8008749a64:	f9402a66 	ldr	x6, [x19, #80]
ffffff8008749a68:	d3400084 	ubfx	x4, x4, #0, #1
ffffff8008749a6c:	92400083 	and	x3, x4, #0x1
ffffff8008749a70:	91002063 	add	x3, x3, #0x8
ffffff8008749a74:	8b0308c3 	add	x3, x6, x3, lsl #2
ffffff8008749a78:	b9400c63 	ldr	w3, [x3, #12]
ffffff8008749a7c:	1ac02463 	lsr	w3, w3, w0
ffffff8008749a80:	360002e3 	tbz	w3, #0, 0xffffff8008749adc
ffffff8008749a84:	12010442 	and	w2, w2, #0x80000001
ffffff8008749a88:	b9001822 	str	w2, [x1, #24]
ffffff8008749a8c:	39422260 	ldrb	w0, [x19, #136]
ffffff8008749a90:	121c7800 	and	w0, w0, #0xfffffff7
ffffff8008749a94:	39022260 	strb	w0, [x19, #136]
ffffff8008749a98:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff8008749a9c:	a8c27bfd 	ldp	x29, x30, [sp], #32
ffffff8008749aa0:	d65f03c0 	ret
ffffff8008749aa4:	d10b2294 	sub	x20, x20, #0x2c8
ffffff8008749aa8:	d0003e01 	adrp	x1, 0xffffff8008f0b000
ffffff8008749aac:	aa1303e2 	mov	x2, x19
ffffff8008749ab0:	91332021 	add	x1, x1, #0xcc8
ffffff8008749ab4:	f9400280 	ldr	x0, [x20]
ffffff8008749ab8:	97fc6875 	bl	0xffffff8008663c8c
ffffff8008749abc:	39422260 	ldrb	w0, [x19, #136]
ffffff8008749ac0:	121c7800 	and	w0, w0, #0xfffffff7
ffffff8008749ac4:	39022260 	strb	w0, [x19, #136]
ffffff8008749ac8:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff8008749acc:	a8c27bfd 	ldp	x29, x30, [sp], #32
ffffff8008749ad0:	d65f03c0 	ret
ffffff8008749ad4:	d4210000 	brk	#0x800
ffffff8008749ad8:	17ffffdb 	b	0xffffff8008749a44
ffffff8008749adc:	12007842 	and	w2, w2, #0x7fffffff
ffffff8008749ae0:	b9001822 	str	w2, [x1, #24]
ffffff8008749ae4:	53001c84 	uxtb	w4, w4
ffffff8008749ae8:	1ac020a0 	lsl	w0, w5, w0
ffffff8008749aec:	f9402a62 	ldr	x2, [x19, #80]
ffffff8008749af0:	8b040844 	add	x4, x2, x4, lsl #2
ffffff8008749af4:	b9402c85 	ldr	w5, [x4, #44]
ffffff8008749af8:	0a2000a5 	bic	w5, w5, w0
ffffff8008749afc:	2a0000a0 	orr	w0, w5, w0
ffffff8008749b00:	b9002c80 	str	w0, [x4, #44]
ffffff8008749b04:	b9401822 	ldr	w2, [x1, #24]
ffffff8008749b08:	17ffffdf 	b	0xffffff8008749a84
ffffff8008749b0c:	a9bd7bfd 	stp	x29, x30, [sp, #-48]!
ffffff8008749b10:	910003fd 	mov	x29, sp
ffffff8008749b14:	f9000bf3 	str	x19, [sp, #16]
ffffff8008749b18:	aa0003f3 	mov	x19, x0
ffffff8008749b1c:	aa1e03e0 	mov	x0, x30
ffffff8008749b20:	f90017a1 	str	x1, [x29, #40]
ffffff8008749b24:	d503201f 	nop
ffffff8008749b28:	f94017a1 	ldr	x1, [x29, #40]
ffffff8008749b2c:	b40001c1 	cbz	x1, 0xffffff8008749b64
ffffff8008749b30:	f9400020 	ldr	x0, [x1]
ffffff8008749b34:	91008264 	add	x4, x19, #0x20
ffffff8008749b38:	eb00003f 	cmp	x1, x0
ffffff8008749b3c:	54000100 	b.eq	0xffffff8008749b5c  // b.none
ffffff8008749b40:	f9400023 	ldr	x3, [x1]
ffffff8008749b44:	f9400422 	ldr	x2, [x1, #8]
ffffff8008749b48:	f9401260 	ldr	x0, [x19, #32]
ffffff8008749b4c:	f9000464 	str	x4, [x3, #8]
ffffff8008749b50:	f9001263 	str	x3, [x19, #32]
ffffff8008749b54:	f9000040 	str	x0, [x2]
ffffff8008749b58:	f9000402 	str	x2, [x0, #8]
ffffff8008749b5c:	aa0103e0 	mov	x0, x1
ffffff8008749b60:	97ece433 	bl	0xffffff8008282c2c
ffffff8008749b64:	f9400bf3 	ldr	x19, [sp, #16]
ffffff8008749b68:	a8c37bfd 	ldp	x29, x30, [sp], #48
ffffff8008749b6c:	d65f03c0 	ret
ffffff8008749b70:	a9bd7bfd 	stp	x29, x30, [sp, #-48]!
ffffff8008749b74:	910003fd 	mov	x29, sp
ffffff8008749b78:	f9000bf3 	str	x19, [sp, #16]
ffffff8008749b7c:	2a0003f3 	mov	w19, w0
ffffff8008749b80:	aa1e03e0 	mov	x0, x30
ffffff8008749b84:	b9002fa1 	str	w1, [x29, #44]
ffffff8008749b88:	d503201f 	nop
ffffff8008749b8c:	52800300 	mov	w0, #0x18                  	// #24
ffffff8008749b90:	b9402fa1 	ldr	w1, [x29, #44]
ffffff8008749b94:	1b007e60 	mul	w0, w19, w0
ffffff8008749b98:	32110021 	orr	w1, w1, #0x8000
ffffff8008749b9c:	11006000 	add	w0, w0, #0x18
ffffff8008749ba0:	93407c00 	sxtw	x0, w0
ffffff8008749ba4:	97ecd3f1 	bl	0xffffff800827eb68
ffffff8008749ba8:	b4000060 	cbz	x0, 0xffffff8008749bb4
ffffff8008749bac:	f9000000 	str	x0, [x0]
ffffff8008749bb0:	f9000400 	str	x0, [x0, #8]
ffffff8008749bb4:	f9400bf3 	ldr	x19, [sp, #16]
ffffff8008749bb8:	a8c37bfd 	ldp	x29, x30, [sp], #48
ffffff8008749bbc:	d65f03c0 	ret
ffffff8008749bc0:	a9bc7bfd 	stp	x29, x30, [sp, #-64]!
ffffff8008749bc4:	910003fd 	mov	x29, sp
ffffff8008749bc8:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff8008749bcc:	a9025bf5 	stp	x21, x22, [sp, #32]
ffffff8008749bd0:	a90363f7 	stp	x23, x24, [sp, #48]
ffffff8008749bd4:	aa0003f4 	mov	x20, x0
ffffff8008749bd8:	aa1e03e0 	mov	x0, x30
ffffff8008749bdc:	d503201f 	nop
ffffff8008749be0:	f9401293 	ldr	x19, [x20, #32]
ffffff8008749be4:	b40006f3 	cbz	x19, 0xffffff8008749cc0
ffffff8008749be8:	b9400a60 	ldr	w0, [x19, #8]
ffffff8008749bec:	35000180 	cbnz	w0, 0xffffff8008749c1c
ffffff8008749bf0:	91004277 	add	x23, x19, #0x10
ffffff8008749bf4:	52800018 	mov	w24, #0x0                   	// #0
ffffff8008749bf8:	52800015 	mov	w21, #0x0                   	// #0
ffffff8008749bfc:	d2800016 	mov	x22, #0x0                   	// #0
ffffff8008749c00:	f94002e0 	ldr	x0, [x23]
ffffff8008749c04:	b4000300 	cbz	x0, 0xffffff8008749c64
ffffff8008749c08:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff8008749c0c:	a9425bf5 	ldp	x21, x22, [sp, #32]
ffffff8008749c10:	a94363f7 	ldp	x23, x24, [sp, #48]
ffffff8008749c14:	a8c47bfd 	ldp	x29, x30, [sp], #64
ffffff8008749c18:	d65f03c0 	ret
ffffff8008749c1c:	f9400a76 	ldr	x22, [x19, #16]
ffffff8008749c20:	52800018 	mov	w24, #0x0                   	// #0
ffffff8008749c24:	b40000b6 	cbz	x22, 0xffffff8008749c38
ffffff8008749c28:	b9402a95 	ldr	w21, [x20, #40]
ffffff8008749c2c:	510006b5 	sub	w21, w21, #0x1
ffffff8008749c30:	8b354ed7 	add	x23, x22, w21, uxtw #3
ffffff8008749c34:	17fffff3 	b	0xffffff8008749c00
ffffff8008749c38:	f9400260 	ldr	x0, [x19]
ffffff8008749c3c:	52900401 	mov	w1, #0x8020                	// #32800
ffffff8008749c40:	72a04101 	movk	w1, #0x208, lsl #16
ffffff8008749c44:	b984b800 	ldrsw	x0, [x0, #1208]
ffffff8008749c48:	d37df000 	lsl	x0, x0, #3
ffffff8008749c4c:	97ecd3c7 	bl	0xffffff800827eb68
ffffff8008749c50:	aa0003f6 	mov	x22, x0
ffffff8008749c54:	b4000420 	cbz	x0, 0xffffff8008749cd8
ffffff8008749c58:	f9000a60 	str	x0, [x19, #16]
ffffff8008749c5c:	52800038 	mov	w24, #0x1                   	// #1
ffffff8008749c60:	17fffff2 	b	0xffffff8008749c28
ffffff8008749c64:	b0006240 	adrp	x0, 0xffffff8009392000
ffffff8008749c68:	52900401 	mov	w1, #0x8020                	// #32800
ffffff8008749c6c:	72a04101 	movk	w1, #0x208, lsl #16
ffffff8008749c70:	d2800802 	mov	x2, #0x40                  	// #64
ffffff8008749c74:	f9402294 	ldr	x20, [x20, #64]
ffffff8008749c78:	f9409c00 	ldr	x0, [x0, #312]
ffffff8008749c7c:	97ecd2e1 	bl	0xffffff800827e800
ffffff8008749c80:	aa0003e1 	mov	x1, x0
ffffff8008749c84:	b4000220 	cbz	x0, 0xffffff8008749cc8
ffffff8008749c88:	f9431284 	ldr	x4, [x20, #1568]
ffffff8008749c8c:	91004005 	add	x5, x0, #0x10
ffffff8008749c90:	f9031285 	str	x5, [x20, #1568]
ffffff8008749c94:	91186282 	add	x2, x20, #0x618
ffffff8008749c98:	f9000c24 	str	x4, [x1, #24]
ffffff8008749c9c:	91008003 	add	x3, x0, #0x20
ffffff8008749ca0:	f9000822 	str	x2, [x1, #16]
ffffff8008749ca4:	f9000085 	str	x5, [x4]
ffffff8008749ca8:	f9001023 	str	x3, [x1, #32]
ffffff8008749cac:	f9001423 	str	x3, [x1, #40]
ffffff8008749cb0:	f9001833 	str	x19, [x1, #48]
ffffff8008749cb4:	b9003835 	str	w21, [x1, #56]
ffffff8008749cb8:	f90002e1 	str	x1, [x23]
ffffff8008749cbc:	17ffffd3 	b	0xffffff8008749c08
ffffff8008749cc0:	d2800000 	mov	x0, #0x0                   	// #0
ffffff8008749cc4:	17ffffd1 	b	0xffffff8008749c08
ffffff8008749cc8:	34000098 	cbz	w24, 0xffffff8008749cd8
ffffff8008749ccc:	f9000a7f 	str	xzr, [x19, #16]
ffffff8008749cd0:	aa1603e0 	mov	x0, x22
ffffff8008749cd4:	97ece3d6 	bl	0xffffff8008282c2c
ffffff8008749cd8:	92800160 	mov	x0, #0xfffffffffffffff4    	// #-12
ffffff8008749cdc:	17ffffcb 	b	0xffffff8008749c08
ffffff8008749ce0:	a9bc7bfd 	stp	x29, x30, [sp, #-64]!
ffffff8008749ce4:	910003fd 	mov	x29, sp
ffffff8008749ce8:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff8008749cec:	a9025bf5 	stp	x21, x22, [sp, #32]
ffffff8008749cf0:	f9001bf7 	str	x23, [sp, #48]
ffffff8008749cf4:	aa0103f3 	mov	x19, x1
ffffff8008749cf8:	aa0003f4 	mov	x20, x0
ffffff8008749cfc:	aa1e03e0 	mov	x0, x30
ffffff8008749d00:	2a0203f5 	mov	w21, w2
ffffff8008749d04:	d503201f 	nop
ffffff8008749d08:	7940e277 	ldrh	w23, [x19, #112]
ffffff8008749d0c:	7940ee62 	ldrh	w2, [x19, #118]
ffffff8008749d10:	528ea5e1 	mov	w1, #0x752f                	// #29999
ffffff8008749d14:	3941ee60 	ldrb	w0, [x19, #123]
ffffff8008749d18:	6b01005f 	cmp	w2, w1
ffffff8008749d1c:	3941ea63 	ldrb	w3, [x19, #122]
ffffff8008749d20:	2a0003e7 	mov	w7, w0
ffffff8008749d24:	54000520 	b.eq	0xffffff8008749dc8  // b.none
ffffff8008749d28:	3941e262 	ldrb	w2, [x19, #120]
ffffff8008749d2c:	531d7056 	lsl	w22, w2, #3
ffffff8008749d30:	37f80915 	tbnz	w21, #31, 0xffffff8008749e50
ffffff8008749d34:	3941e661 	ldrb	w1, [x19, #121]
ffffff8008749d38:	0b0102c1 	add	w1, w22, w1
ffffff8008749d3c:	7100fc3f 	cmp	w1, #0x3f
ffffff8008749d40:	54000168 	b.hi	0xffffff8008749d6c  // b.pmore
ffffff8008749d44:	53001c63 	uxtb	w3, w3
ffffff8008749d48:	8b214282 	add	x2, x20, w1, uxtw
ffffff8008749d4c:	394b2840 	ldrb	w0, [x2, #714]
ffffff8008749d50:	0b000060 	add	w0, w3, w0
ffffff8008749d54:	390b2840 	strb	w0, [x2, #714]
ffffff8008749d58:	3941f260 	ldrb	w0, [x19, #124]
ffffff8008749d5c:	0b000021 	add	w1, w1, w0
ffffff8008749d60:	7100fc3f 	cmp	w1, #0x3f
ffffff8008749d64:	54ffff29 	b.ls	0xffffff8008749d48  // b.plast
ffffff8008749d68:	3941ee60 	ldrb	w0, [x19, #123]
ffffff8008749d6c:	340002c0 	cbz	w0, 0xffffff8008749dc4
ffffff8008749d70:	7100fedf 	cmp	w22, #0x3f
ffffff8008749d74:	2a1603e1 	mov	w1, w22
ffffff8008749d78:	5400026c 	b.gt	0xffffff8008749dc4
ffffff8008749d7c:	11000824 	add	w4, w1, #0x2
ffffff8008749d80:	11002020 	add	w0, w1, #0x8
ffffff8008749d84:	52808003 	mov	w3, #0x400                 	// #1024
ffffff8008749d88:	7940e665 	ldrh	w5, [x19, #114]
ffffff8008749d8c:	8b244286 	add	x6, x20, w4, uxtw
ffffff8008749d90:	11000484 	add	w4, w4, #0x1
ffffff8008749d94:	6a05007f 	tst	w3, w5
ffffff8008749d98:	0b030063 	add	w3, w3, w3
ffffff8008749d9c:	54000080 	b.eq	0xffffff8008749dac  // b.none
ffffff8008749da0:	394b28c5 	ldrb	w5, [x6, #714]
ffffff8008749da4:	0b0500e5 	add	w5, w7, w5
ffffff8008749da8:	390b28c5 	strb	w5, [x6, #714]
ffffff8008749dac:	6b00009f 	cmp	w4, w0
ffffff8008749db0:	54fffec1 	b.ne	0xffffff8008749d88  // b.any
ffffff8008749db4:	3941f260 	ldrb	w0, [x19, #124]
ffffff8008749db8:	0b000021 	add	w1, w1, w0
ffffff8008749dbc:	7100fc3f 	cmp	w1, #0x3f
ffffff8008749dc0:	54fffde9 	b.ls	0xffffff8008749d7c  // b.plast
ffffff8008749dc4:	350000d7 	cbnz	w23, 0xffffff8008749ddc
ffffff8008749dc8:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff8008749dcc:	a9425bf5 	ldp	x21, x22, [sp, #32]
ffffff8008749dd0:	f9401bf7 	ldr	x23, [sp, #48]
ffffff8008749dd4:	a8c47bfd 	ldp	x29, x30, [sp], #64
ffffff8008749dd8:	d65f03c0 	ret
ffffff8008749ddc:	f9402a60 	ldr	x0, [x19, #80]
ffffff8008749de0:	97ffff78 	bl	0xffffff8008749bc0
ffffff8008749de4:	6b1f02bf 	cmp	w21, wzr
ffffff8008749de8:	540003cd 	b.le	0xffffff8008749e60
ffffff8008749dec:	f9401401 	ldr	x1, [x0, #40]
ffffff8008749df0:	91018262 	add	x2, x19, #0x60
ffffff8008749df4:	f9001402 	str	x2, [x0, #40]
ffffff8008749df8:	91008003 	add	x3, x0, #0x20
ffffff8008749dfc:	f9003661 	str	x1, [x19, #104]
ffffff8008749e00:	f9003263 	str	x3, [x19, #96]
ffffff8008749e04:	f9000022 	str	x2, [x1]
ffffff8008749e08:	53037ec2 	lsr	w2, w22, #3
ffffff8008749e0c:	71001c5f 	cmp	w2, #0x7
ffffff8008749e10:	54fffdc8 	b.hi	0xffffff8008749dc8  // b.pmore
ffffff8008749e14:	53003ee4 	uxth	w4, w23
ffffff8008749e18:	2a0203e1 	mov	w1, w2
ffffff8008749e1c:	8b010021 	add	x1, x1, x1
ffffff8008749e20:	78616803 	ldrh	w3, [x0, x1]
ffffff8008749e24:	0b030083 	add	w3, w4, w3
ffffff8008749e28:	78216803 	strh	w3, [x0, x1]
ffffff8008749e2c:	3941f661 	ldrb	w1, [x19, #125]
ffffff8008749e30:	0b010042 	add	w2, w2, w1
ffffff8008749e34:	71001c5f 	cmp	w2, #0x7
ffffff8008749e38:	54ffff09 	b.ls	0xffffff8008749e18  // b.plast
ffffff8008749e3c:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff8008749e40:	a9425bf5 	ldp	x21, x22, [sp, #32]
ffffff8008749e44:	f9401bf7 	ldr	x23, [sp, #48]
ffffff8008749e48:	a8c47bfd 	ldp	x29, x30, [sp], #64
ffffff8008749e4c:	d65f03c0 	ret
ffffff8008749e50:	4b0303e3 	neg	w3, w3
ffffff8008749e54:	4b0003e7 	neg	w7, w0
ffffff8008749e58:	4b1703f7 	neg	w23, w23
ffffff8008749e5c:	17ffffb6 	b	0xffffff8008749d34
ffffff8008749e60:	f9403264 	ldr	x4, [x19, #96]
ffffff8008749e64:	d2802002 	mov	x2, #0x100                 	// #256
ffffff8008749e68:	f9403663 	ldr	x3, [x19, #104]
ffffff8008749e6c:	d2804001 	mov	x1, #0x200                 	// #512
ffffff8008749e70:	f2fbd5a2 	movk	x2, #0xdead, lsl #48
ffffff8008749e74:	f2fbd5a1 	movk	x1, #0xdead, lsl #48
ffffff8008749e78:	f9000483 	str	x3, [x4, #8]
ffffff8008749e7c:	f9000064 	str	x4, [x3]
ffffff8008749e80:	f9003262 	str	x2, [x19, #96]
ffffff8008749e84:	f9003661 	str	x1, [x19, #104]
ffffff8008749e88:	17ffffe0 	b	0xffffff8008749e08
ffffff8008749e8c:	a9bc7bfd 	stp	x29, x30, [sp, #-64]!
ffffff8008749e90:	910003fd 	mov	x29, sp
ffffff8008749e94:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff8008749e98:	a9025bf5 	stp	x21, x22, [sp, #32]
ffffff8008749e9c:	f9001bf7 	str	x23, [sp, #48]
ffffff8008749ea0:	aa0103f5 	mov	x21, x1
ffffff8008749ea4:	aa0003f3 	mov	x19, x0
ffffff8008749ea8:	aa1e03e0 	mov	x0, x30
ffffff8008749eac:	2a0203f4 	mov	w20, w2
ffffff8008749eb0:	d503201f 	nop
ffffff8008749eb4:	7940a2b7 	ldrh	w23, [x21, #80]
ffffff8008749eb8:	7940aea1 	ldrh	w1, [x21, #86]
ffffff8008749ebc:	528ea5e0 	mov	w0, #0x752f                	// #29999
ffffff8008749ec0:	39416aa8 	ldrb	w8, [x21, #90]
ffffff8008749ec4:	6b00003f 	cmp	w1, w0
ffffff8008749ec8:	39416eaa 	ldrb	w10, [x21, #91]
ffffff8008749ecc:	54000860 	b.eq	0xffffff8008749fd8  // b.none
ffffff8008749ed0:	394162a2 	ldrb	w2, [x21, #88]
ffffff8008749ed4:	531d7056 	lsl	w22, w2, #3
ffffff8008749ed8:	37f80af4 	tbnz	w20, #31, 0xffffff800874a034
ffffff8008749edc:	b94066a0 	ldr	w0, [x21, #100]
ffffff8008749ee0:	34000860 	cbz	w0, 0xffffff8008749fec
ffffff8008749ee4:	7940a6a7 	ldrh	w7, [x21, #82]
ffffff8008749ee8:	7100fedf 	cmp	w22, #0x3f
ffffff8008749eec:	2a1603e9 	mov	w9, w22
ffffff8008749ef0:	5280002b 	mov	w11, #0x1                   	// #1
ffffff8008749ef4:	53087ce1 	lsr	w1, w7, #8
ffffff8008749ef8:	5400040c 	b.gt	0xffffff8008749f78
ffffff8008749efc:	394166a3 	ldrb	w3, [x21, #89]
ffffff8008749f00:	11002120 	add	w0, w9, #0x8
ffffff8008749f04:	71001c7f 	cmp	w3, #0x7
ffffff8008749f08:	1ac32164 	lsl	w4, w11, w3
ffffff8008749f0c:	0b090063 	add	w3, w3, w9
ffffff8008749f10:	54000129 	b.ls	0xffffff8008749f34  // b.plast
ffffff8008749f14:	14000015 	b	0xffffff8008749f68
ffffff8008749f18:	394b28a6 	ldrb	w6, [x5, #714]
ffffff8008749f1c:	0b060106 	add	w6, w8, w6
ffffff8008749f20:	390b28a6 	strb	w6, [x5, #714]
ffffff8008749f24:	11000463 	add	w3, w3, #0x1
ffffff8008749f28:	0b040084 	add	w4, w4, w4
ffffff8008749f2c:	6b00007f 	cmp	w3, w0
ffffff8008749f30:	540001c0 	b.eq	0xffffff8008749f68  // b.none
ffffff8008749f34:	6a07009f 	tst	w4, w7
ffffff8008749f38:	8b234265 	add	x5, x19, w3, uxtw
ffffff8008749f3c:	54fffee1 	b.ne	0xffffff8008749f18  // b.any
ffffff8008749f40:	6a01009f 	tst	w4, w1
ffffff8008749f44:	8b234265 	add	x5, x19, w3, uxtw
ffffff8008749f48:	54fffee0 	b.eq	0xffffff8008749f24  // b.none
ffffff8008749f4c:	394b28a2 	ldrb	w2, [x5, #714]
ffffff8008749f50:	11000463 	add	w3, w3, #0x1
ffffff8008749f54:	6b00007f 	cmp	w3, w0
ffffff8008749f58:	0b040084 	add	w4, w4, w4
ffffff8008749f5c:	0b020142 	add	w2, w10, w2
ffffff8008749f60:	390b28a2 	strb	w2, [x5, #714]
ffffff8008749f64:	54fffe81 	b.ne	0xffffff8008749f34  // b.any
ffffff8008749f68:	394172a0 	ldrb	w0, [x21, #92]
ffffff8008749f6c:	0b000129 	add	w9, w9, w0
ffffff8008749f70:	7100fd3f 	cmp	w9, #0x3f
ffffff8008749f74:	54fffc49 	b.ls	0xffffff8008749efc  // b.plast
ffffff8008749f78:	f9401aa0 	ldr	x0, [x21, #48]
ffffff8008749f7c:	97ffff11 	bl	0xffffff8008749bc0
ffffff8008749f80:	6b1f029f 	cmp	w20, wzr
ffffff8008749f84:	5400060d 	b.le	0xffffff800874a044
ffffff8008749f88:	f9401401 	ldr	x1, [x0, #40]
ffffff8008749f8c:	910102a2 	add	x2, x21, #0x40
ffffff8008749f90:	f9001402 	str	x2, [x0, #40]
ffffff8008749f94:	91008003 	add	x3, x0, #0x20
ffffff8008749f98:	f90026a1 	str	x1, [x21, #72]
ffffff8008749f9c:	f90022a3 	str	x3, [x21, #64]
ffffff8008749fa0:	f9000022 	str	x2, [x1]
ffffff8008749fa4:	53037ec2 	lsr	w2, w22, #3
ffffff8008749fa8:	71001c5f 	cmp	w2, #0x7
ffffff8008749fac:	54000168 	b.hi	0xffffff8008749fd8  // b.pmore
ffffff8008749fb0:	53003ee4 	uxth	w4, w23
ffffff8008749fb4:	2a0203e1 	mov	w1, w2
ffffff8008749fb8:	8b010021 	add	x1, x1, x1
ffffff8008749fbc:	78616803 	ldrh	w3, [x0, x1]
ffffff8008749fc0:	0b030083 	add	w3, w4, w3
ffffff8008749fc4:	78216803 	strh	w3, [x0, x1]
ffffff8008749fc8:	394176a1 	ldrb	w1, [x21, #93]
ffffff8008749fcc:	0b010042 	add	w2, w2, w1
ffffff8008749fd0:	71001c5f 	cmp	w2, #0x7
ffffff8008749fd4:	54ffff09 	b.ls	0xffffff8008749fb4  // b.plast
ffffff8008749fd8:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff8008749fdc:	a9425bf5 	ldp	x21, x22, [sp, #32]
ffffff8008749fe0:	f9401bf7 	ldr	x23, [sp, #48]
ffffff8008749fe4:	a8c47bfd 	ldp	x29, x30, [sp], #64
ffffff8008749fe8:	d65f03c0 	ret
ffffff8008749fec:	394166a2 	ldrb	w2, [x21, #89]
ffffff8008749ff0:	0b0202c2 	add	w2, w22, w2
ffffff8008749ff4:	7100fc5f 	cmp	w2, #0x3f
ffffff8008749ff8:	54ffff08 	b.hi	0xffffff8008749fd8  // b.pmore
ffffff8008749ffc:	53001d08 	uxtb	w8, w8
ffffff800874a000:	8b224261 	add	x1, x19, w2, uxtw
ffffff800874a004:	394b2820 	ldrb	w0, [x1, #714]
ffffff800874a008:	0b000100 	add	w0, w8, w0
ffffff800874a00c:	390b2820 	strb	w0, [x1, #714]
ffffff800874a010:	394172a0 	ldrb	w0, [x21, #92]
ffffff800874a014:	0b000042 	add	w2, w2, w0
ffffff800874a018:	7100fc5f 	cmp	w2, #0x3f
ffffff800874a01c:	54ffff29 	b.ls	0xffffff800874a000  // b.plast
ffffff800874a020:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff800874a024:	a9425bf5 	ldp	x21, x22, [sp, #32]
ffffff800874a028:	f9401bf7 	ldr	x23, [sp, #48]
ffffff800874a02c:	a8c47bfd 	ldp	x29, x30, [sp], #64
ffffff800874a030:	d65f03c0 	ret
ffffff800874a034:	4b0803e8 	neg	w8, w8
ffffff800874a038:	4b0a03ea 	neg	w10, w10
ffffff800874a03c:	4b1703f7 	neg	w23, w23
ffffff800874a040:	17ffffa7 	b	0xffffff8008749edc
ffffff800874a044:	f94022a4 	ldr	x4, [x21, #64]
ffffff800874a048:	d2802002 	mov	x2, #0x100                 	// #256
ffffff800874a04c:	f94026a3 	ldr	x3, [x21, #72]
ffffff800874a050:	d2804001 	mov	x1, #0x200                 	// #512
ffffff800874a054:	f2fbd5a2 	movk	x2, #0xdead, lsl #48
ffffff800874a058:	f2fbd5a1 	movk	x1, #0xdead, lsl #48
ffffff800874a05c:	f9000483 	str	x3, [x4, #8]
ffffff800874a060:	f9000064 	str	x4, [x3]
ffffff800874a064:	f90022a2 	str	x2, [x21, #64]
ffffff800874a068:	f90026a1 	str	x1, [x21, #72]
ffffff800874a06c:	17ffffce 	b	0xffffff8008749fa4
ffffff800874a070:	a9bd7bfd 	stp	x29, x30, [sp, #-48]!
ffffff800874a074:	910003fd 	mov	x29, sp
ffffff800874a078:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff800874a07c:	f90013f5 	str	x21, [sp, #32]
ffffff800874a080:	aa0003f3 	mov	x19, x0
ffffff800874a084:	53001c55 	uxtb	w21, w2
ffffff800874a088:	aa1e03e0 	mov	x0, x30
ffffff800874a08c:	2a0103f4 	mov	w20, w1
ffffff800874a090:	d503201f 	nop
ffffff800874a094:	350002b5 	cbnz	w21, 0xffffff800874a0e8
ffffff800874a098:	b9400661 	ldr	w1, [x19, #4]
ffffff800874a09c:	52800022 	mov	w2, #0x1                   	// #1
ffffff800874a0a0:	b9400260 	ldr	w0, [x19]
ffffff800874a0a4:	1ad42042 	lsl	w2, w2, w20
ffffff800874a0a8:	2a020022 	orr	w2, w1, w2
ffffff800874a0ac:	b9000662 	str	w2, [x19, #4]
ffffff800874a0b0:	6b00029f 	cmp	w20, w0
ffffff800874a0b4:	54000122 	b.cs	0xffffff800874a0d8  // b.hs, b.nlast
ffffff800874a0b8:	b9000274 	str	w20, [x19]
ffffff800874a0bc:	d2884802 	mov	x2, #0x4240                	// #16960
ffffff800874a0c0:	8b344e74 	add	x20, x19, w20, uxtw #3
ffffff800874a0c4:	f2a001e2 	movk	x2, #0xf, lsl #16
ffffff800874a0c8:	f9400681 	ldr	x1, [x20, #8]
ffffff800874a0cc:	52800003 	mov	w3, #0x0                   	// #0
ffffff800874a0d0:	9101c260 	add	x0, x19, #0x70
ffffff800874a0d4:	97e830d4 	bl	0xffffff8008156424
ffffff800874a0d8:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff800874a0dc:	f94013f5 	ldr	x21, [sp, #32]
ffffff800874a0e0:	a8c37bfd 	ldp	x29, x30, [sp], #48
ffffff800874a0e4:	d65f03c0 	ret
ffffff800874a0e8:	97e84772 	bl	0xffffff800815beb0
ffffff800874a0ec:	d00030e1 	adrp	x1, 0xffffff8008d68000
ffffff800874a0f0:	8b344e62 	add	x2, x19, w20, uxtw #3
ffffff800874a0f4:	9122c021 	add	x1, x1, #0x8b0
ffffff800874a0f8:	91004021 	add	x1, x1, #0x10
ffffff800874a0fc:	b8745821 	ldr	w1, [x1, w20, uxtw #2]
ffffff800874a100:	8b010000 	add	x0, x0, x1
ffffff800874a104:	f9000440 	str	x0, [x2, #8]
ffffff800874a108:	17ffffe4 	b	0xffffff800874a098
ffffff800874a10c:	a9ba7bfd 	stp	x29, x30, [sp, #-96]!
ffffff800874a110:	910003fd 	mov	x29, sp
ffffff800874a114:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff800874a118:	a9025bf5 	stp	x21, x22, [sp, #32]
ffffff800874a11c:	a90363f7 	stp	x23, x24, [sp, #48]
ffffff800874a120:	a9046bf9 	stp	x25, x26, [sp, #64]
ffffff800874a124:	aa0003f3 	mov	x19, x0
ffffff800874a128:	aa1e03e0 	mov	x0, x30
ffffff800874a12c:	d0005417 	adrp	x23, 0xffffff80091cc000
ffffff800874a130:	9101b278 	add	x24, x19, #0x6c
ffffff800874a134:	d503201f 	nop
ffffff800874a138:	910183b5 	add	x21, x29, #0x60
ffffff800874a13c:	911c22e1 	add	x1, x23, #0x708
ffffff800874a140:	aa1803e0 	mov	x0, x24
ffffff800874a144:	f9400022 	ldr	x2, [x1]
ffffff800874a148:	f9002fa2 	str	x2, [x29, #88]
ffffff800874a14c:	d2800002 	mov	x2, #0x0                   	// #0
ffffff800874a150:	d00030fa 	adrp	x26, 0xffffff8008d68000
ffffff800874a154:	d101c274 	sub	x20, x19, #0x70
ffffff800874a158:	9122c35a 	add	x26, x26, #0x8b0
ffffff800874a15c:	94158722 	bl	0xffffff8008cabde4
ffffff800874a160:	aa0003f9 	mov	x25, x0
ffffff800874a164:	b8594260 	ldur	w0, [x19, #-108]
ffffff800874a168:	52800c61 	mov	w1, #0x63                  	// #99
ffffff800874a16c:	b819427f 	stur	wzr, [x19, #-108]
ffffff800874a170:	b8190261 	stur	w1, [x19, #-112]
ffffff800874a174:	f81f0ea0 	str	x0, [x21, #-16]!
ffffff800874a178:	97e8474e 	bl	0xffffff800815beb0
ffffff800874a17c:	aa0003f6 	mov	x22, x0
ffffff800874a180:	d2800002 	mov	x2, #0x0                   	// #0
ffffff800874a184:	d28001a1 	mov	x1, #0xd                   	// #13
ffffff800874a188:	aa1503e0 	mov	x0, x21
ffffff800874a18c:	97f96744 	bl	0xffffff80085a3e9c
ffffff800874a190:	7100301f 	cmp	w0, #0xc
ffffff800874a194:	2a0003f3 	mov	w19, w0
ffffff800874a198:	540001a9 	b.ls	0xffffff800874a1cc  // b.plast
ffffff800874a19c:	1400001b 	b	0xffffff800874a208
ffffff800874a1a0:	91012342 	add	x2, x26, #0x48
ffffff800874a1a4:	aa1403e0 	mov	x0, x20
ffffff800874a1a8:	f8735841 	ldr	x1, [x2, w19, uxtw #3]
ffffff800874a1ac:	d63f0020 	blr	x1
ffffff800874a1b0:	11000662 	add	w2, w19, #0x1
ffffff800874a1b4:	d28001a1 	mov	x1, #0xd                   	// #13
ffffff800874a1b8:	aa1503e0 	mov	x0, x21
ffffff800874a1bc:	97f96738 	bl	0xffffff80085a3e9c
ffffff800874a1c0:	7100301f 	cmp	w0, #0xc
ffffff800874a1c4:	2a0003f3 	mov	w19, w0
ffffff800874a1c8:	54000208 	b.hi	0xffffff800874a208  // b.pmore
ffffff800874a1cc:	8b334e80 	add	x0, x20, w19, uxtw #3
ffffff800874a1d0:	f9400400 	ldr	x0, [x0, #8]
ffffff800874a1d4:	eb16001f 	cmp	x0, x22
ffffff800874a1d8:	54fffe4d 	b.le	0xffffff800874a1a0
ffffff800874a1dc:	2a1303e1 	mov	w1, w19
ffffff800874a1e0:	52800002 	mov	w2, #0x0                   	// #0
ffffff800874a1e4:	aa1403e0 	mov	x0, x20
ffffff800874a1e8:	97ffffa2 	bl	0xffffff800874a070
ffffff800874a1ec:	11000662 	add	w2, w19, #0x1
ffffff800874a1f0:	d28001a1 	mov	x1, #0xd                   	// #13
ffffff800874a1f4:	aa1503e0 	mov	x0, x21
ffffff800874a1f8:	97f96729 	bl	0xffffff80085a3e9c
ffffff800874a1fc:	7100301f 	cmp	w0, #0xc
ffffff800874a200:	2a0003f3 	mov	w19, w0
ffffff800874a204:	54fffe49 	b.ls	0xffffff800874a1cc  // b.plast
ffffff800874a208:	aa1803e0 	mov	x0, x24
ffffff800874a20c:	aa1903e1 	mov	x1, x25
ffffff800874a210:	911c22f7 	add	x23, x23, #0x708
ffffff800874a214:	94158780 	bl	0xffffff8008cac014
ffffff800874a218:	f9402fa2 	ldr	x2, [x29, #88]
ffffff800874a21c:	f94002e1 	ldr	x1, [x23]
ffffff800874a220:	ca010041 	eor	x1, x2, x1
ffffff800874a224:	52800000 	mov	w0, #0x0                   	// #0
ffffff800874a228:	b50000e1 	cbnz	x1, 0xffffff800874a244
ffffff800874a22c:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff800874a230:	a9425bf5 	ldp	x21, x22, [sp, #32]
ffffff800874a234:	a94363f7 	ldp	x23, x24, [sp, #48]
ffffff800874a238:	a9446bf9 	ldp	x25, x26, [sp, #64]
ffffff800874a23c:	a8c67bfd 	ldp	x29, x30, [sp], #96
ffffff800874a240:	d65f03c0 	ret
ffffff800874a244:	97e6095a 	bl	0xffffff80080cc7ac
ffffff800874a248:	a9bd7bfd 	stp	x29, x30, [sp, #-48]!
ffffff800874a24c:	910003fd 	mov	x29, sp
ffffff800874a250:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff800874a254:	f90013f5 	str	x21, [sp, #32]
ffffff800874a258:	aa0003f4 	mov	x20, x0
ffffff800874a25c:	aa1e03e0 	mov	x0, x30
ffffff800874a260:	910b2293 	add	x19, x20, #0x2c8
ffffff800874a264:	d503201f 	nop
ffffff800874a268:	39564680 	ldrb	w0, [x20, #1425]
ffffff800874a26c:	34000200 	cbz	w0, 0xffffff800874a2ac
ffffff800874a270:	910e9295 	add	x21, x20, #0x3a4
ffffff800874a274:	aa1503e0 	mov	x0, x21
ffffff800874a278:	941586f6 	bl	0xffffff8008cabe50
ffffff800874a27c:	b902ce9f 	str	wzr, [x20, #716]
ffffff800874a280:	394eb281 	ldrb	w1, [x20, #940]
ffffff800874a284:	52800060 	mov	w0, #0x3                   	// #3
ffffff800874a288:	b903aa80 	str	w0, [x20, #936]
ffffff800874a28c:	aa1503e0 	mov	x0, x21
ffffff800874a290:	321b0021 	orr	w1, w1, #0x20
ffffff800874a294:	390eb281 	strb	w1, [x20, #940]
ffffff800874a298:	9415877f 	bl	0xffffff8008cac094
ffffff800874a29c:	aa1303e0 	mov	x0, x19
ffffff800874a2a0:	97fffcc6 	bl	0xffffff80087495b8
ffffff800874a2a4:	910ce280 	add	x0, x20, #0x338
ffffff800874a2a8:	97e83051 	bl	0xffffff80081563ec
ffffff800874a2ac:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff800874a2b0:	f94013f5 	ldr	x21, [sp, #32]
ffffff800874a2b4:	a8c37bfd 	ldp	x29, x30, [sp], #48
ffffff800874a2b8:	d65f03c0 	ret
ffffff800874a2bc:	a9be7bfd 	stp	x29, x30, [sp, #-32]!
ffffff800874a2c0:	910003fd 	mov	x29, sp
ffffff800874a2c4:	f9000bf3 	str	x19, [sp, #16]
ffffff800874a2c8:	aa0003f3 	mov	x19, x0
ffffff800874a2cc:	aa1e03e0 	mov	x0, x30
ffffff800874a2d0:	d503201f 	nop
ffffff800874a2d4:	f941ca61 	ldr	x1, [x19, #912]
ffffff800874a2d8:	91008021 	add	x1, x1, #0x20
ffffff800874a2dc:	9278dc20 	and	x0, x1, #0xffffffffffffff00
ffffff800874a2e0:	8b210401 	add	x1, x0, w1, uxtb #1
ffffff800874a2e4:	b9400023 	ldr	w3, [x1]
ffffff800874a2e8:	d5033d9f 	dsb	ld
ffffff800874a2ec:	91001021 	add	x1, x1, #0x4
ffffff800874a2f0:	b9400022 	ldr	w2, [x1]
ffffff800874a2f4:	d5033d9f 	dsb	ld
ffffff800874a2f8:	12003c61 	and	w1, w3, #0xffff
ffffff800874a2fc:	2a024021 	orr	w1, w1, w2, lsl #16
ffffff800874a300:	36000041 	tbz	w1, #0, 0xffffff800874a308
ffffff800874a304:	360800a1 	tbz	w1, #1, 0xffffff800874a318
ffffff800874a308:	52800020 	mov	w0, #0x1                   	// #1
ffffff800874a30c:	f9400bf3 	ldr	x19, [sp, #16]
ffffff800874a310:	a8c27bfd 	ldp	x29, x30, [sp], #32
ffffff800874a314:	d65f03c0 	ret
ffffff800874a318:	f9403660 	ldr	x0, [x19, #104]
ffffff800874a31c:	52800021 	mov	w1, #0x1                   	// #1
ffffff800874a320:	97ff665c 	bl	0xffffff8008723c90
ffffff800874a324:	b4ffff20 	cbz	x0, 0xffffff800874a308
ffffff800874a328:	b9401800 	ldr	w0, [x0, #24]
ffffff800874a32c:	f9400bf3 	ldr	x19, [sp, #16]
ffffff800874a330:	6b1f001f 	cmp	w0, wzr
ffffff800874a334:	1a9f17e0 	cset	w0, eq	// eq = none
ffffff800874a338:	a8c27bfd 	ldp	x29, x30, [sp], #32
ffffff800874a33c:	d65f03c0 	ret
ffffff800874a340:	a9bb7bfd 	stp	x29, x30, [sp, #-80]!
ffffff800874a344:	910003fd 	mov	x29, sp
ffffff800874a348:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff800874a34c:	a9025bf5 	stp	x21, x22, [sp, #32]
ffffff800874a350:	a90363f7 	stp	x23, x24, [sp, #48]
ffffff800874a354:	aa0003f5 	mov	x21, x0
ffffff800874a358:	aa1e03e0 	mov	x0, x30
ffffff800874a35c:	aa0203f6 	mov	x22, x2
ffffff800874a360:	aa0303f3 	mov	x19, x3
ffffff800874a364:	d0005414 	adrp	x20, 0xffffff80091cc000
ffffff800874a368:	d503201f 	nop
ffffff800874a36c:	911c2283 	add	x3, x20, #0x708
ffffff800874a370:	910113a2 	add	x2, x29, #0x44
ffffff800874a374:	52800001 	mov	w1, #0x0                   	// #0
ffffff800874a378:	aa1603e0 	mov	x0, x22
ffffff800874a37c:	f9400064 	ldr	x4, [x3]
ffffff800874a380:	f90027a4 	str	x4, [x29, #72]
ffffff800874a384:	d2800004 	mov	x4, #0x0                   	// #0
ffffff800874a388:	f94056b8 	ldr	x24, [x21, #168]
ffffff800874a38c:	97f97ee0 	bl	0xffffff80085a9f0c
ffffff800874a390:	37f808c0 	tbnz	w0, #31, 0xffffff800874a4a8
ffffff800874a394:	b94047a2 	ldr	w2, [x29, #68]
ffffff800874a398:	51019040 	sub	w0, w2, #0x64
ffffff800874a39c:	7100601f 	cmp	w0, #0x18
ffffff800874a3a0:	54000788 	b.hi	0xffffff800874a490  // b.pmore
ffffff800874a3a4:	910e9315 	add	x21, x24, #0x3a4
ffffff800874a3a8:	910b2317 	add	x23, x24, #0x2c8
ffffff800874a3ac:	aa1503e0 	mov	x0, x21
ffffff800874a3b0:	9415868d 	bl	0xffffff8008cabde4
ffffff800874a3b4:	aa0003f6 	mov	x22, x0
ffffff800874a3b8:	b94047a3 	ldr	w3, [x29, #68]
ffffff800874a3bc:	b941a6e0 	ldr	w0, [x23, #420]
ffffff800874a3c0:	6b03001f 	cmp	w0, w3
ffffff800874a3c4:	54000189 	b.ls	0xffffff800874a3f4  // b.plast
ffffff800874a3c8:	91164b04 	add	x4, x24, #0x592
ffffff800874a3cc:	91174b06 	add	x6, x24, #0x5d2
ffffff800874a3d0:	52800002 	mov	w2, #0x0                   	// #0
ffffff800874a3d4:	38401485 	ldrb	w5, [x4], #1
ffffff800874a3d8:	6b25005f 	cmp	w2, w5, uxtb
ffffff800874a3dc:	1a8230a2 	csel	w2, w5, w2, cc	// cc = lo, ul, last
ffffff800874a3e0:	eb06009f 	cmp	x4, x6
ffffff800874a3e4:	53001c42 	uxtb	w2, w2
ffffff800874a3e8:	54ffff61 	b.ne	0xffffff800874a3d4  // b.any
ffffff800874a3ec:	6b02007f 	cmp	w3, w2
ffffff800874a3f0:	54000443 	b.cc	0xffffff800874a478  // b.lo, b.ul, b.last
ffffff800874a3f4:	52800c82 	mov	w2, #0x64                  	// #100
ffffff800874a3f8:	5289ba64 	mov	w4, #0x4dd3                	// #19923
ffffff800874a3fc:	72a20c44 	movk	w4, #0x1062, lsl #16
ffffff800874a400:	f9400300 	ldr	x0, [x24]
ffffff800874a404:	1b027c62 	mul	w2, w3, w2
ffffff800874a408:	b0003e01 	adrp	x1, 0xffffff8008f0b000
ffffff800874a40c:	91360021 	add	x1, x1, #0xd80
ffffff800874a410:	9ba47c42 	umull	x2, w2, w4
ffffff800874a414:	d363fc42 	lsr	x2, x2, #35
ffffff800874a418:	97fc6671 	bl	0xffffff8008663ddc
ffffff800874a41c:	b94047a0 	ldr	w0, [x29, #68]
ffffff800874a420:	7101901f 	cmp	w0, #0x64
ffffff800874a424:	540000c0 	b.eq	0xffffff800874a43c  // b.none
ffffff800874a428:	f9400300 	ldr	x0, [x24]
ffffff800874a42c:	b0003e01 	adrp	x1, 0xffffff8008f0b000
ffffff800874a430:	91370021 	add	x1, x1, #0xdc0
ffffff800874a434:	97fc6616 	bl	0xffffff8008663c8c
ffffff800874a438:	b94047a0 	ldr	w0, [x29, #68]
ffffff800874a43c:	b901a6e0 	str	w0, [x23, #420]
ffffff800874a440:	aa1503e0 	mov	x0, x21
ffffff800874a444:	aa1603e1 	mov	x1, x22
ffffff800874a448:	941586f3 	bl	0xffffff8008cac014
ffffff800874a44c:	aa1303e0 	mov	x0, x19
ffffff800874a450:	911c2294 	add	x20, x20, #0x708
ffffff800874a454:	f94027a1 	ldr	x1, [x29, #72]
ffffff800874a458:	f9400281 	ldr	x1, [x20]
ffffff800874a45c:	ca010021 	eor	x1, x1, x1
ffffff800874a460:	b5000281 	cbnz	x1, 0xffffff800874a4b0
ffffff800874a464:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff800874a468:	a9425bf5 	ldp	x21, x22, [sp, #32]
ffffff800874a46c:	a94363f7 	ldp	x23, x24, [sp, #48]
ffffff800874a470:	a8c57bfd 	ldp	x29, x30, [sp], #80
ffffff800874a474:	d65f03c0 	ret
ffffff800874a478:	f9400300 	ldr	x0, [x24]
ffffff800874a47c:	b0003e01 	adrp	x1, 0xffffff8008f0b000
ffffff800874a480:	91348021 	add	x1, x1, #0xd20
ffffff800874a484:	928002b3 	mov	x19, #0xffffffffffffffea    	// #-22
ffffff800874a488:	97fc6655 	bl	0xffffff8008663ddc
ffffff800874a48c:	17ffffed 	b	0xffffff800874a440
ffffff800874a490:	f9400300 	ldr	x0, [x24]
ffffff800874a494:	b0003e01 	adrp	x1, 0xffffff8008f0b000
ffffff800874a498:	9133a021 	add	x1, x1, #0xce8
ffffff800874a49c:	97fc6650 	bl	0xffffff8008663ddc
ffffff800874a4a0:	928002a0 	mov	x0, #0xffffffffffffffea    	// #-22
ffffff800874a4a4:	17ffffeb 	b	0xffffff800874a450
ffffff800874a4a8:	928002a0 	mov	x0, #0xffffffffffffffea    	// #-22
ffffff800874a4ac:	17ffffe9 	b	0xffffff800874a450
ffffff800874a4b0:	97e608bf 	bl	0xffffff80080cc7ac
ffffff800874a4b4:	a9be7bfd 	stp	x29, x30, [sp, #-32]!
ffffff800874a4b8:	910003fd 	mov	x29, sp
ffffff800874a4bc:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff800874a4c0:	aa0003f4 	mov	x20, x0
ffffff800874a4c4:	aa1e03e0 	mov	x0, x30
ffffff800874a4c8:	aa0203f3 	mov	x19, x2
ffffff800874a4cc:	d503201f 	nop
ffffff800874a4d0:	f9405683 	ldr	x3, [x20, #168]
ffffff800874a4d4:	b0003ca2 	adrp	x2, 0xffffff8008edf000
ffffff800874a4d8:	91174042 	add	x2, x2, #0x5d0
ffffff800874a4dc:	d2820001 	mov	x1, #0x1000                	// #4096
ffffff800874a4e0:	aa1303e0 	mov	x0, x19
ffffff800874a4e4:	b9446c63 	ldr	w3, [x3, #1132]
ffffff800874a4e8:	97f92c62 	bl	0xffffff8008595670
ffffff800874a4ec:	93407c00 	sxtw	x0, w0
ffffff800874a4f0:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff800874a4f4:	a8c27bfd 	ldp	x29, x30, [sp], #32
ffffff800874a4f8:	d65f03c0 	ret
ffffff800874a4fc:	a9bb7bfd 	stp	x29, x30, [sp, #-80]!
ffffff800874a500:	910003fd 	mov	x29, sp
ffffff800874a504:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff800874a508:	a9025bf5 	stp	x21, x22, [sp, #32]
ffffff800874a50c:	a90363f7 	stp	x23, x24, [sp, #48]
ffffff800874a510:	a9046bf9 	stp	x25, x26, [sp, #64]
ffffff800874a514:	aa0003f3 	mov	x19, x0
ffffff800874a518:	aa1e03e0 	mov	x0, x30
ffffff800874a51c:	aa0203f7 	mov	x23, x2
ffffff800874a520:	d503201f 	nop
ffffff800874a524:	f9405679 	ldr	x25, [x19, #168]
ffffff800874a528:	b943a335 	ldr	w21, [x25, #928]
ffffff800874a52c:	72000eb5 	ands	w21, w21, #0xf
ffffff800874a530:	54000400 	b.eq	0xffffff800874a5b0  // b.none
ffffff800874a534:	b0003cb8 	adrp	x24, 0xffffff8008edf000
ffffff800874a538:	aa1703f6 	mov	x22, x23
ffffff800874a53c:	52800033 	mov	w19, #0x1                   	// #1
ffffff800874a540:	5282001a 	mov	w26, #0x1000                	// #4096
ffffff800874a544:	91174318 	add	x24, x24, #0x5d0
ffffff800874a548:	14000004 	b	0xffffff800874a558
ffffff800874a54c:	6b1402bf 	cmp	w21, w20
ffffff800874a550:	11000673 	add	w19, w19, #0x1
ffffff800874a554:	5400020d 	b.le	0xffffff800874a594
ffffff800874a558:	f9429323 	ldr	x3, [x25, #1312]
ffffff800874a55c:	51000661 	sub	w1, w19, #0x1
ffffff800874a560:	2a1303f4 	mov	w20, w19
ffffff800874a564:	9ac12461 	lsr	x1, x3, x1
ffffff800874a568:	3607ff21 	tbz	w1, #0, 0xffffff800874a54c
ffffff800874a56c:	2a1303e3 	mov	w3, w19
ffffff800874a570:	93407f41 	sxtw	x1, w26
ffffff800874a574:	aa1603e0 	mov	x0, x22
ffffff800874a578:	aa1803e2 	mov	x2, x24
ffffff800874a57c:	11000673 	add	w19, w19, #0x1
ffffff800874a580:	97f92c3c 	bl	0xffffff8008595670
ffffff800874a584:	4b00035a 	sub	w26, w26, w0
ffffff800874a588:	6b1402bf 	cmp	w21, w20
ffffff800874a58c:	8b20c2d6 	add	x22, x22, w0, sxtw
ffffff800874a590:	54fffe4c 	b.gt	0xffffff800874a558
ffffff800874a594:	cb1702c0 	sub	x0, x22, x23
ffffff800874a598:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff800874a59c:	a9425bf5 	ldp	x21, x22, [sp, #32]
ffffff800874a5a0:	a94363f7 	ldp	x23, x24, [sp, #48]
ffffff800874a5a4:	a9446bf9 	ldp	x25, x26, [sp, #64]
ffffff800874a5a8:	a8c57bfd 	ldp	x29, x30, [sp], #80
ffffff800874a5ac:	d65f03c0 	ret
ffffff800874a5b0:	d2800000 	mov	x0, #0x0                   	// #0
ffffff800874a5b4:	17fffff9 	b	0xffffff800874a598
ffffff800874a5b8:	a9be7bfd 	stp	x29, x30, [sp, #-32]!
ffffff800874a5bc:	910003fd 	mov	x29, sp
ffffff800874a5c0:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff800874a5c4:	aa0003f4 	mov	x20, x0
ffffff800874a5c8:	aa1e03e0 	mov	x0, x30
ffffff800874a5cc:	aa0203f3 	mov	x19, x2
ffffff800874a5d0:	d503201f 	nop
ffffff800874a5d4:	f9405683 	ldr	x3, [x20, #168]
ffffff800874a5d8:	b0003ca2 	adrp	x2, 0xffffff8008edf000
ffffff800874a5dc:	91174042 	add	x2, x2, #0x5d0
ffffff800874a5e0:	d2800081 	mov	x1, #0x4                   	// #4
ffffff800874a5e4:	aa1303e0 	mov	x0, x19
ffffff800874a5e8:	b9428863 	ldr	w3, [x3, #648]
ffffff800874a5ec:	d3430c63 	ubfx	x3, x3, #3, #1
ffffff800874a5f0:	97f92c20 	bl	0xffffff8008595670
ffffff800874a5f4:	93407c00 	sxtw	x0, w0
ffffff800874a5f8:	a94153f3 	ldp	x19, x20, [sp, #16]
ffffff800874a5fc:	a8c27bfd 	ldp	x29, x30, [sp], #32
ffffff800874a600:	d65f03c0 	ret
ffffff800874a604:	a9bb7bfd 	stp	x29, x30, [sp, #-80]!
ffffff800874a608:	910003fd 	mov	x29, sp
ffffff800874a60c:	a90153f3 	stp	x19, x20, [sp, #16]
ffffff800874a610:	a9025bf5 	stp	x21, x22, [sp, #32]
ffffff800874a614:	aa0003f5 	mov	x21, x0
ffffff800874a618:	aa1e03e0 	mov	x0, x30
ffffff800874a61c:	aa0203f6 	mov	x22, x2
ffffff800874a620:	aa0303f4 	mov	x20, x3
ffffff800874a624:	d0005413 	adrp	x19, 0xffffff80091cc000
ffffff800874a628:	d503201f 	nop
ffffff800874a62c:	911c2263 	add	x3, x19, #0x708
ffffff800874a630:	b0003b61 	adrp	x1, 0xffffff8008eb7000
ffffff800874a634:	aa1603e0 	mov	x0, x22
ffffff800874a638:	910113a2 	add	x2, x29, #0x44
ffffff800874a63c:	9124e021 	add	x1, x1, #0x938
ffffff800874a640:	f9400064 	ldr	x4, [x3]
ffffff800874a644:	f90027a4 	str	x4, [x29, #72]
ffffff800874a648:	d2800004 	mov	x4, #0x0                   	// #0
ffffff800874a64c:	f94056b5 	ldr	x21, [x21, #168]
ffffff800874a650:	97f927f9 	bl	0xffffff8008594634
ffffff800874a654:	7100041f 	cmp	w0, #0x1
