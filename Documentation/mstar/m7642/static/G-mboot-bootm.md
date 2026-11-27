# G — mboot（MStar u-boot-2011.06 派生）的 `bootm` 对 Android boot 镜像的处理

对象：`logs/mboot-now.bin`（5 MiB，dd 自 `by-name/MBOOT`，md5 `2db7eb81…2cf9`，与 `ref/emmcboot/e64.bin` 的 MBOOT 区逐字节相同）。
方法：**纯离线**。源码 `ref/mboot-src/` + `arm-linux-gnueabihf-objdump` 线性反汇编（产物在 `m7642-build/tmp/{mboot.bin,ram.bin,full.dis}`）。
全程未接触硬件（无 adb / mihome-ctl / tools/host）。

标注约定：
**[反汇编]** = 实测自 mboot-now.bin 的反汇编；**[源码]** = 来自 `ref/mboot-src`；**[推测]** = 由前两者推出、但无直接证据。

---

## 0. 结论速览（先看这个）

| 问题 | 答案 | 依据 |
|---|---|---|
| 执行入口 | **`hdr->kernel_addr + 0`（code0）**，不是 code1，也不是固定偏移 | 反汇编：`bootm_start` 把 kernel_addr 同时写进 `images->os.load(+0x58)` 和 `images->ep(+0x60)` |
| 对 code0/code1 操作码有没有检查 | **完全没有**。没有 `bl`/`b` 检查、没有 imm 范围检查、没有 `"MZ"` 检查、没有 arm64 `"ARM\x64"` magic 检查 | 反汇编：全镜像搜不到 `0x5a4d`、`0x644d5241`、`"MZ"`；唯一对 payload 的检查是 `kernel_size != 0` |
| kernel_size 上限 | **没有上限**，u32 原样用作 memmove 长度；但 `kernel_size==0` 会中止 | 反汇编 `0x27497674`、`0x27496d74` |
| 拷贝是否覆盖 0x380cc0 / 0x1400000 | **是**（只要 `recoverycmd` 真把那么多字节读进 0x45000000），拷贝是 `kernel_size` 字节的线性 memmove | 反汇编 `bootm_load_os` |
| 有没有 cache/MMU 操作 | **有**：拷贝后 flush dcache 范围；跳转前 `cleanup_before_linux` 关 dcache/icache + `ICIALLU` | 反汇编 `0x274963a4`、`0x27495800` |
| 谁真正跳进 kernel | **不是 mboot 自己 `blx`**，是 `smc #0` 把控制权交给 OP-TEE/ATF | 反汇编 `0x274962c4`、`0x27495ed8` |

**一句话解释矛盾**：mboot 拷贝到哪个地址、往固件"登记"哪个入口地址，**全部取自 `ANDROID!` 头里的 `kernel_addr` 字段**（只有 `kernel_addr==0x10008000` 这一个特例会改成"就地 XIP"）。所以决定性变量不是 code0/code1 的操作码，而是 **`kernel_addr` 的值 + payload 是否真的在 RAM 里 + payload 在 CPU 实际所处模式（A32/A64）下是否是合法指令**。详见 §6。

---

## 1. 装载基址 = `0x27400000`（code 从文件偏移 0x2400 开始）

文件头 0x00–0x23FF 是 MStar 的 boot 头（版本串 `MBOT-1106.0.10.1426731` @文件 0xa0、`Board=MT167B_10AT_MT5888_M7642_CUS19` @0x100、`Kernel=64BIT` @0x13a、`Security=OPTEE` @0x148、`Load_DTB=True` @0x158）。
第一个字 `0x00002400` 就是"头长度" ⇒ 镜像正文在文件偏移 **0x2400**。

```
# objdump -D -b binary -m arm --adjust-vma=0 mboot.bin (文件偏移视图)
00002400: ea000016  b     0x2460          <- 复位入口
00002404: e59ff014  ldr   pc, [pc, #20]   <- 7 个异常向量
00002420: 27400420  .word 0x27400420      <- 各异常处理程序地址(已含基址)
00002440: 27400000  .word 0x27400000      <- CONFIG_SYS_TEXT_BASE
00002444: 20000000  .word 0x20000000      <- DRAM 基址
0000244c: 00a270b4  .word 0x00a270b4
00002450: 002d002c  .word 0x002d002c      <- 镜像长度类字段
00002454: 0badc0de  (x3)
...
000024a0: e24f00a8  sub   r0, pc, #168     ; r0 = 0x2400+8+0xa8-0xa8 = 0x2400 = 镜像起点
```
VA 视图（`ram.bin` = 去掉头 0x2400 字节后的镜像）：
```
274000a0: e24f00a8  sub   r0, pc, #168     ; r0 = 0x27400000 = 链接基址
```
**[反汇编]** 由此得换算：`VA = 0x27400000 + (文件偏移 - 0x2400)`。
自洽性验证：PIC 字面量全部落在 `0x27400000..0x276da210`（= 非零区末尾 0x2dc60f 对应的 VA）；例如 `0x27495f4c: add r4, pc, r4 → 0x276b2b00`（GOT），`0x27497f50` 处的 `+0x21e028 → 0x276b5f80`（boot_os 表）。**若基址错 1 字节，这些全部会跑飞，故基址确凿。**

> 注意：5 MiB 分区里只有前 0x2dc60f 字节有内容，其余是 0xFF/0x00 填充，不是被截断。

---

## 2. 命令表 → `do_bootm`

u-boot 的 `U_BOOT_CMD` 展开成 `{name, maxargs, repeatable, cmd, usage, help}` 6 个字。
`"bootm"` 串在文件 0x2aa2fa ⇒ VA `0x276a7efa`。用这个 4 字节小端字面量反查，命中**唯一**一处：

```
文件 0x2c86b8 (VA 0x276c62b8):
  fa7e6a27  name       = 0x276a7efa -> "bootm"
  40000000  maxargs    = 0x40          (= CONFIG_SYS_MAXARGS)
  01000000  repeatable = 1
  a47c4927  cmd        = 0x27497ca4    <== do_bootm
  007f6a27  usage      = 0x276a7f00 -> "boot application image from memory"
  237f6a27  help       = 0x276a7f23 -> "[addr [arg ...]] ... start/loados/cmdline/bdt/prep/go"
```
**[反汇编]** `do_bootm` = VA `0x27497ca4`（文件 `0x9a0a4`）：

```
27497ca4: push {r4,r5,r6,r7,r9,sl,fp,lr}
27497cac: sub  sp, sp, #0x40
27497cd4: ldr  r0, [r4, #4]        ; argv[1]
27497cdc: mov  r2, #16
27497ce0: bl   0x274ba228          ; simple_strtoul(argv[1], NULL, 16)
...
27497d24: bl   0x27497180          ; bootm_start(cmdtp, argc, argv)
27497d28: subs sl, r0, #0
27497d2c: bne  0x27497fd4          ; !=0 -> 错误返回
...
27497ddc: add  r0, r6, #0x48       ; &images->os
27497de0: ldm  r0, {r0,r1,r2,r3}   ; os.start/end/load/len
27497de4: bl   0x27496d74          ; bootm_load_os(...)
```
（0x27497d30–0x27497dc4 那几条 `bl 0x274aaf38` 分别是 `r0=1/2/3/4` 的进度/LED 打点，属 MStar 私有改动。）
结尾还有一条**独立于** Linux 路径的"直接调用 ep"：
```
27497f1c: ldr r0, [r3, #0x60]      ; images->ep   <-- 全二进制里唯一读 +0x60 的地方
27497f28: bl  0x27496b14           ; rev(r0)  (大端兼容残留)
27497f34: sub r0, r5, #1           ; argc-1
27497f2c: add r1, r4, #4           ; argv+1
27497f38: blx r3
```
**[反汇编]** 这条只管 standalone 类型；Linux/Android 走的是 §5 的 `smc` 路径，**不读 ep**。

---

## 3. `bootm_start`：ANDROID! 头的解析（全部字段都在这）

`bootm_start` = VA `0x27497180`（文件 `0x94d80`）。

`genimg_get_format()` = VA `0x274a862c`：8 字节 memcmp 判 `"ANDROID!"`，命中返回 **3**：
```
274a864c: ldr r0, [pc,#36]   ; -> 0x276acf81  "ANDROID!"
274a8654: mov r2, #8
274a8658: bl  0x274b9c18     ; memcmp(addr, "ANDROID!", 8)
274a8660: beq -> 274a8670
274a8670: mov r0, #3         ; = IMAGE_FORMAT_ANDROID
```
`bootm_start` 里 `cmp r0,#1 / cmp r0,#3`，**3 → 跳 0x2749741c**（android 分支），否则打印 `Wrong Image Format for %s command`。

### 3.1 头字段偏移（实测，小端）

```
27497628: ldrb r1,[r5,#9] ; ldrb r2,[r5,#8] ... orr r2, r2, r1, lsl #8   ; hdr+8  = kernel_size (LE)
274974ac: orr  r1, r3, r1, lsl #24                                       ; hdr+12 = kernel_addr
274975a0: ...                                                            ; hdr+16 = ramdisk_size
274975c0: ...                                                            ; hdr+20 = ramdisk_addr
27497600: ldrb r2,[r5,#36] ...                                           ; hdr+36 = page_size
27497790: ldrb ip,[r4,#40] ...                                           ; hdr+40 = header_version
```
即标准 `boot_img_hdr` v0/v1/v2（`+48 name[16]`、`+64 cmdline[512]`、`+1632 recovery_dtbo_size`、`+1648 dtb_size` 都被读到）。
打印串（VA）：`"## Booting Android Image at 0x%08lx ..."`=`0x276a7bdf`、`"Android's image name: %s"`=`0x276a7c08`、`"Kernel load addr 0x%08x size %u KiB"`=`0x276a7c22`、`"RAM disk load addr ..."`=`0x276a7c93`。

### 3.2 三个关键赋值（这是全文最重要的一段）

```
# (A) 拷贝源 = image + page_size
2749761c: add  r3, pc, r3        ; r3 = gd
27497620: add  r2, r5, r2        ; r2 = image + page_size
27497624: str  r2, [r3, #80]     ; images+0x50 = image+page_size        <== SRC
27497644: str  r5, [r3, #300]    ; images+0x12c = image (原图基址)
27497648: str  r2, [r3, #84]     ; images+0x54 = kernel_size            <== LEN

# (B) 拷贝目标 / 入口 = hdr->kernel_addr，唯一特例 0x10008000
27497854: str  r0, [r3, #76]     ; images+0x4c = os.end
27497860..27497878: 逐字节拼 hdr+12..15  -> r2 = hdr->kernel_addr
2749787c: ldr  r3, [pc,#388]     ; r3 = 0x10008000  (ANDROID_IMAGE_DEFAULT_KERNEL_ADDR)
27497880: cmp  r2, r3
27497884: bne  0x274978b4
27497888: ... printf("ANDROID_IMAGE_DEFAULT_KERNEL_ADDR, kernel address=%ld")   # VA 0x276a7cfd
27497894: r2 = hdr->page_size
274978b0: add  r2, r4, r2        ; kernel_addr = image + page_size  (就地!)
274978b4: ldr  r3, [pc,#340]     ; r3 = gd
274978b8: str  r2, [r3, #88]     ; images+0x58 = kernel_addr           <== DST
274978bc: str  r2, [r3, #96]     ; images+0x60 = kernel_addr           <== EP
```
```
# (C) 类型/压缩/OS
274976e4: mov r3,#2 ; strb r3,[r7,#0x5d]   ; +0x5d = IH_TYPE_KERNEL(2)
274976ec: mov r3,#0 ; strb r3,[r7,#0x5c]   ; +0x5c = IH_COMP_NONE(0)
274976f4: add r3,r3,#5 ; strb r3,[r7,#0x5e] ; r3 先被清 0，故 +0x5e = IH_OS_LINUX(5)
# (D) 空的 kernel_size 才报错
27497674: ldr r3,[r7,#84] ; cmp r3,#0 ; beq 0x274978d0   ; -> "ERROR: can't get kernel image!"
```
`os.end(+0x4c)` 的算法（0x274976fc–0x27497854）是
`image + page_size + roundup(kernel_size) + roundup(ramdisk_size) [+ roundup(recovery_dtbo_size) if hdr_version==1] [+ roundup(dtb_size) if hdr_version==2]`，
即"整张 boot.img 的末尾"——**据此可反推 mboot 认为这张图有多大**。

---

## 4. `bootm_load_os`：真正拷贝的地方（`0x27496d74`）

调用点把 `images+0x48..0x54` 装进 r0–r3，再把 `+0x58`（DST）、`+0x5c`(comp)、`+0x5d`(type)、`&load_end`、`1` 压栈。

```
27496d7c: ldrb fp,[sp,#44]        ; fp = comp
27496d94: ldr  r4,[sp,#40]        ; r4 = images+0x58 = 拷贝目标(kernel_addr)
27496da0: str  r3,[sp]            ; 异步引擎块长上限 0x4000000? 见下
27496da8: cmp  fp,#1 ; beq 0x27496eb8   ; IH_COMP_GZIP
27496db4: bcc  0x27496dc4               ; comp==0 -> NONE
27496db8: cmp  fp,#4 ; bne 0x27496f54   ; IH_COMP_LZO/BZIP2
27496dc4: cmp  r4, sl                    ; if (dst == os.start
27496dc8: cmpne r4, r5                   ;     || dst == image_start)
27496dcc: bne  0x27496de0
27496dd0: ... "   XIP %s ... "            ; -> 不拷贝
27496de0: ... "   Loading %s ... "
27496dec: mov r0, r5  ; = images+0x50 (SRC=image+page_size)
27496df0: bl  0x274bbc1c                 ; -> virt/phys 转换
27496df8: mov r0, r4  ; = images+0x58 (DST=kernel_addr)
27496dfc: bl  0x274bbc1c
27496e08: mov r1, r0  ; src 参数(注意:MStar 异步引擎的形参序是 src,dst,len)
27496e0c: bl  0x27616b14                 ; 提交给 MStar 快速拷贝引擎；成功返回 1
27496e10: cmp r0,#1 ; beq 0x27496e2c     ; 提交成功就不再做同步 memmove
27496e18: mov r0, r4                     ; 同步兜底：memmove(kernel_addr, image+page_size, len)
27496e1c: mov r1, r5
27496e24: mov r3, #0x10000               ; CHUNKSZ 64 KiB
27496e28: bl  0x274a8360                 ; memmove_wd()
27496e2c..27496e40:  [r6]=dst+len;  bl 0x274963a4(dst,len)   ; flush dcache 范围
27496e50: ldrh r2,[r5,#56] ; tst r2,#0x800                    ; 轮询引擎完成位
27496e70..27496eb4: 打印 + mdelay(1000) * 11                  ; 约 11 s 超时
```
**[反汇编]** 结论：
* 拷贝是 **`memmove(kernel_addr, image + page_size, kernel_size)`**，**线性、无上限**（只受 11 s 超时与目标内存可用性约束）。payload 偏移 0x380cc0 / 0x1400000 都在覆盖范围内（前提：这些字节真的在 0x45000800 处）。
* `kernel_size` 没有任何与 8 MiB / 0x1400000 的比较。
* 拷贝完有 **flush dcache 范围**（`0x274963a4 → 0x27495750`：`mcr p15,0,r0,c7,c14,1` 循环 + `dsb`）。
* 有一个 MStar 私有"快速拷贝引擎"分支（`0x27616b14` 把 `{src,dst,len}` 挂到队列，成功则**跳过**同步 memmove，并轮询寄存器 bit11 等完成，超时 ~11 s）。若该引擎在某些地址上不可用/失败，会退化成普通 memmove——两种都能到达 `kernel_addr`。

### 4.1 "MZ" 与操作码检查：确认为"没有"

**[反汇编]** 在整个镜像中：
* 没有 `b'MZ'`、没有字面量 `0x00005a4d`、没有 `movw rX,#0x5a4d`；
* 没有 arm64 Image magic `0x644d5241`，也没有 zImage magic `0x016f2818`；
* 对 payload 头两字**没有任何读取**——`kernel_addr+0`/`+4` 的内容从不参与分支判断。
所以"必须让 code1 是 `bl`"这类说法 **不成立**。

---

## 5. 跳到 kernel：`do_bootm_linux` + `smc`（不是 `blx ep`）

`do_bootm` 用 `images->os.os(+0x5e)` 索引一个函数表：
```
27497f4c: ldr r3,[pc,#208]      ; -> 0x276b5f80 = boot_os[]
27497f54: ldrb r2,[sl,#0x5e]    ; IH_OS_LINUX = 5
27497f58: ldr r6,[r3, r2, lsl #2]
27497fb4: blx r6                ; r0=0, r1=argc, r2=argv, r3=images
```
表内容（**[反汇编]**，`0x276b5f80`，文件 `0x2b8380`）：
```
[2] = 0x27496fd0   (do_bootm_netbsd)
[5] = 0x27495f44   <== IH_OS_LINUX -> do_bootm_linux
```
`do_bootm_linux` = VA `0x27495f44`（文件 `0x93b44`）。它的行为：

```
27495f68: getenv("bootargs")                     ; 0x276892cb
27495f74: cmp r5,#0x80 ; cmpne r5,#0      ; flag：0/128 才继续真启动
27495f8c: getenv("machid") ; ...
27495ff0: [DEBUG] %s:%d:  (0x27687085) 打印 "do_bootm_linux:456 bootarg=%s"
2749600c: str 0x54410001 (ATAG_CORE) 到 bd->bi_boot_params
2749604c: str 0x54410002 (ATAG_MEM)  + bd->bi_dram[0]
27496098: str 0x54410009 (ATAG_CMDLINE) + strlen/拷贝
274960dc: if (images->rd_start(+0x64) && images->rd_end(+0x68)) -> ATAG_INITRD2
2749613c: 读 MStar 寄存器 0x1f006000+0x90/0x94 (计时)
27496158: printf("[AT][MB][start kr][%u]")        ; 0x276a7362
27496168: printf("\nStarting kernel ...\n\n")     ; 0x276a737a
27496178/27496188/274961dc: getenv("sync_miuprot") / "KERNEL_PROTECT" / "kernelProtectBist"
27496238: 读一个 board 配置全局，cmp #0
27496258: bne 0x27496270   ; -> 64bit 分支
   # 32-bit 分支：
2749625c: r0 = [sp+4] (参数块) ; r1 = *glob54 ; r2 = *glob50
27496268: bl  0x27495e2c          ; 里面：smc #0 (r0=0x8400000f)
   # 64-bit 分支：
27496270: movw r1,#0xeeff ; bl 0x2743ec08       ; AT 打印
27496280: 读改写寄存器 0x16001080 |= 0xC0000000
27496294/274962a0/274962ac: 写 0x16001000=3, 0x16002000=3, 0x16002004=0xF8
27496230: printf("set 64 bit mode \n")           ; 0x276a739e
274962b8: r3=*glob54 ; r4=*glob50 ; r2=参数块
274962c4: smc  #0
```
`0x27495e2c` 内部的打印（**[反汇编]**）：`"armfw_real_va_addr : %x"`、`"optee_real_va_addr : %x"`，然后
```
27495ed8: smc  #0            ; r0 = 0x8400000f
```
**关键点**：
1. **[反汇编]** `do_bootm_linux` 全程**没有读 `images->ep(+0x60)`**（`0x27495f44..0x274962d0` 内无 `#96]` 访问）。真正进入 kernel 的是 `smc #0`（交 OP-TEE/ATF），mboot 里没有 `blx ep`。
2. **[反汇编]** 送进 smc 的是 `armfw/optee` 的两个 VA 全局（`0x27dbe054` / `0x27dbe050`）+ ATAG 参数块地址，**入口地址不在这几个参数里**。
3. **[推测]** 因此入口地址必然是通过 mboot 更早登记到固定共享结构/firmware 里的；而 mboot 里唯一来自镜像头的 kernel 地址就是 `hdr->kernel_addr`（§3.2 同时写进 `os.load` 和 `ep`）。这与"厂方镜像 kernel_addr=0x20280000 正常启动、code0 立刻被执行"一致。
4. **[反汇编]** 跳转前 `274961f0: bl 0x27495800` = `cleanup_before_linux`：
   ```
   27495804: bl 0x274964c0     ; (SCTLR 相关准备)
   27495808: bl 0x27496454     ; 传 r0=0x1000 -> CR_I (bit12) 的关闭辅助
   2749580c: bl 0x2749645c     ; 传 r0=4      -> CR_C (bit2)  的关闭辅助
   27495810: isb
   27495818: mcr p15,0,r3,c7,c5,{0}   ; ICIALLU 失效整个 I-cache
   2749581c: dsb
   ```
   ⇒ **"考进去了但跑的是旧指令"这条可以排除**：拷贝后按范围 flush dcache，跳转前再关 cache + ICIALLU。

---

## 6. 为什么 (1) 能跑，(2)(3)(4) 不能 —— 矛盾的解

先把"能影响的变量"按反汇编收敛成 4 个，其余全部与操作码无关：

| 变量 | 由谁决定 | 出错后果 |
|---|---|---|
| V1 `hdr->kernel_addr` | 镜像头 +12 | 拷贝目标 & 登记入口都变 |
| V2 `kernel_addr == 0x10008000` | 镜像头 | 走"就地 XIP"，**完全不拷贝**，只在 0x45000000+page_size 执行 |
| V3 0x45000000 处到底有多少字节是这张图 | `recoverycmd`/`mmc read.p` 的 size | 超出部分被拷贝的是**陈旧 DRAM** |
| V4 payload 指令在 CPU 当前模式(A32/A64)下是否合法 | "Kernel=64BIT" 板级配置 | 非法指令 → 取指异常，狗不会被布 |

### 6.1 最可能的主因：V2（就地 XIP 陷阱）
`kernel_addr == 0x10008000` 是 `mkbootimg` 的**默认值**（base 0x10000000 + kernel offset 0x8000）。一旦如此，`bootm_start` 会打印
`ANDROID_IMAGE_DEFAULT_KERNEL_ADDR, kernel address=...`（VA `0x276a7cfd`，控制台可见！），并把 `os.load`/`ep` 改成 `image+page_size`：
* `bootm_load_os` 的 XIP 判定 `dst == image_start` 成立 ⇒ **一个字节都不拷贝**，0x20280000 保持陈旧内容；
* 而固件侧跳的仍是 Android 约定的 kernel 地址（0x20280000），于是"看起来什么都没执行"。

**这一条可以直接对照实验记录**：只要串口出现 `ANDROID_IMAGE_DEFAULT_KERNEL_ADDR`，就说明命中了这个特例，任何"改 code0/code1"的尝试都不可能生效。厂方镜像（事实 5）与事实 1 的容器写的都是 `kernel_addr=0x20280000`，所以不会命中——这与"1 能跑、3/4 不能"高度吻合（事实 3/4 只报告了 `kernel_size`，没报告 `kernel_addr`）。

### 6.2 次因：V3（8 MiB 的默认读长度）
**[源码]** `MsBoot.h:84` `#define BOOT_COMMAND "mmc read.p 0x45000000 recovery 0x00800000; bootm 0x45000000"`，
`MsBoot.c:246 boot_mode_recovery()` 只在 `recoverycmd` 环境变量存在且前 4 字符等于 `"mmc "` 时才用它，否则用内建 8 MiB。
**[反汇编]** `bootm_load_os` 会把 `kernel_size` 字节全部搬走，**不校验源是否有效**。若 `recoverycmd` 的 size < 图长：
* 事实 1 的桩在容器 0x1400000（20 MiB）——它真的被执行，说明那一次确实读了 ≥ 20 MiB（否则那是陈旧 DRAM，不可能正好是桩）；
* 事实 3/4 若只读了 8 MiB 而 `kernel_size=0x1400800`，0x380cc0 仍在 8 MiB 内 ⇒ 仍应能跑。
  ⇒ **V3 不足以解释 3/4**，但它会让"图长 > 读取长度"的实验产生完全不可复现的结果，必须先排除。**任何上机实验都必须先确认 `recoverycmd` 的 size ≥ `page_size + kernel_size + ramdisk`。**

### 6.3 次因：V4（A32/A64 模式错配）——这是"改成 `b` 也不跑"的最佳解释
**[反汇编]** 板级配置 `Kernel=64BIT`（版本头 0x13a 处的字符串，且 `0x27496238` 处按一个全局选择 `set 64 bit mode` 分支）⇒ 固件是在 **AArch64** 下跳到入口的。
于是 payload 前两个字必须按 **A64** 编码。而 A32 的 `b`（`0xEAxxxxxx`）和 `bl`（`0xEBxxxxxx`）在 A64 里是**合法但完全不同的指令**：

```
0xEA000000  A32: b   0x8            A64: ands x0, x0, x0        <- 顺落，不跳
0xEB000000  A32: bl  0x8            A64: adds x0, x0, x0        <- 顺落，不跳
```
⇒ 用 A32 汇编器写出来的"b / bl 到桩"，在 A64 下会**静默变成两条无害指令然后顺落**，结果就是"桩一次都不响、也不复位"——**与事实 (2)(3)(4) 的现象完全一致**（(3) 的 `ccmp`、(4) 的 `b` 都会顺落）。
反过来，事实 (1) 之所以响，只可能是那一次的两个字恰好是**当前模式下的真分支**（例如 A64 的 `0x14xxxxxx/0x94xxxxxx`，或那次板子跑的是 A32 配置）。

**[推测]** 综合看，事实 (1) 与 (2)(3)(4) 之间最可疑的差异不是"目标地址在 0x13xxxxx 还是 0x1400000"，而是**这几次实验里 payload 前两字的汇编模式是否与固件实际跳转模式一致**（V4），其次是 `kernel_addr` 是否被 mkbootimg 写成了 0x10008000（V2）。

### 6.4 三个变量的一次性判别法

同一张图里同时放三个探针，一次上机即可分辨（狗时长各不相同，看复位时刻）：

```
page_size   = 0x800
kernel_addr = 0x20280000          # 必须显式指定，绝不能用 mkbootimg 默认 0x10008000
kernel_size = 0x400000            # 4 MiB：远小于任何读取/拷贝上限
recoverycmd = "mmc read.p 0x45000000 recovery 0x00600000; bootm 0x45000000"   # 6 MiB >= 整图
payload 偏移（= 容器偏移 - 0x800）：
  +0x0000 (code0) : 真分支 -> +0x1000     # 若入口是 code0，跳到 A
  +0x0004 (code1) : 真分支 -> +0x2000     # 若入口是 code1，跳到 B
  +0x1000 : STUB_A  布 12 s 狗后自旋
  +0x2000 : STUB_B  布 18 s 狗后自旋
```
判读：
* **12 s 复位** ⇒ 入口 = `kernel_addr + 4`（code1）；
* **18 s 复位** ⇒ 入口 = `kernel_addr + 0`（code0）；
* **不复位** ⇒ 入口两者都不是（或 V2/V3/V4 任一失效）；此时串口是否出现 `ANDROID_IMAGE_DEFAULT_KERNEL_ADDR` 可立刻区分 V2。
* 若不复位，再把同一份 payload 用**另一种指令集**（A64 ↔ A32）重编一遍重跑：能响的那个就是正确模式（V4）。

### 6.5 可操作的修法（按反汇编能保证的语义写）

1. **永远显式写 `kernel_addr`**，不要用 mkbootimg 默认值。避开 `0x10008000`（会触发就地 XIP、不拷贝）；用 `0x20280000`（与厂方一致）。
2. **入口就是 `kernel_addr + 0`**：把第一跳放在 payload 偏移 0，且**必须是 CPU 实际模式下的合法分支**（`Kernel=64BIT` ⇒ A64：`b` 低 26 位 imm = 字节偏移/4）。不要依赖 code1。
3. **分支目标必须落在 `kernel_addr .. kernel_addr + kernel_size` 之内**，且该区域必须真的被读过（`recoverycmd` 的 size ≥ `page_size + kernel_size + ramdisk_size`，建议至少 `0x00800000`，大图要自己放大）。
4. **不要指望任何操作码/大小校验**：没有 `bl` 检查、没有 MZ 检查、没有 8/20 MiB 上限；唯一会中止的是 `kernel_size == 0`。
5. 如果确实要从 code1 起跳，把 code0 写成"跳过 code1 的真分支"（例如 A64 `b +8`），而不是写 `ccmp`/`nop` 之类——在执行模式不确定时，这类"无害指令"可能根本不是无害的。

---

## 7. 待定/未解（诚实标注）

* **入口地址传递链的最后一环没有静态证据**：`do_bootm_linux` 只把 `armfw/optee` 两个 VA 全局 + ATAG 块交给 `smc #0`（`0x8400000f`），入口地址不在这几个寄存器里；我未能定位把 `hdr->kernel_addr` 写进 firmware 可见结构的那个 store（该全局 `0x27dbe054` 只被 GOT 间接访问，`0x276b323c`/`0x276b3744` 两个槽位在代码里找不到引用者）。**§6.4 的 12 s/18 s 实验就是为了补这一环。**
* 字符串 `"Could not find kernel entry point!"`（VA `0x276a7d57`）与 `"Starting kernel ..."`（`0x276a737b`）在镜像里找不到对应的 PC 相对引用点（可能被 `add rD,pc,rM` 的远距离调度或调试宏路径引用），**未定位其打印点**，因此不能断言它们参与判定。
* `0x274976…` 附近的 `os.end` 计算里还有 0x1400000 之外的 roundup 分支（header_version 1/2 的 dtbo/dtb），我只验证了 v0 主路径。

---

## 附：本文引用的地址表

| 符号 | VA | 文件偏移 |
|---|---|---|
| 镜像正文起点 / 复位向量 | 0x27400000 | 0x2400 |
| 命令表 `bootm` 项 | 0x276c62b8 | 0x2c86b8 |
| `do_bootm` | 0x27497ca4 | 0x9a0a4 |
| `bootm_start`（ANDROID! 解析） | 0x27497180 | 0x94d80 |
| `bootm_load_os`（memmove/wd） | 0x27496d74 | 0x94974 |
| `do_bootm_linux`（= boot_os[5]） | 0x27495f44 | 0x93b44 |
| `do_bootm_netbsd`（= boot_os[2]） | 0x27496fd0 | 0x94bd0 |
| `boot_os[]` 表 | 0x276b5f80 | 0x2b8380 |
| `genimg_get_format`（memcmp "ANDROID!"） | 0x274a862c | 0xa622c |
| `smc #0`（32-bit 路径内） | 0x27495ed8 | 0x93cd8 |
| `smc #0`（64-bit 路径内） | 0x274962c4 | 0x940c4 |
| `cleanup_before_linux` | 0x27495800 | 0x93400 |
| dcache flush 范围 | 0x274963a4 → 0x27495750 | — |
| `"ANDROID!"` 串 | 0x276acf81 | 0x2af381 |
| `"bootm"` 串 | 0x276a7efa | 0x2aa2fa |
| `"## Booting Android Image at 0x%08lx ..."` | 0x276a7bdf | 0x2a9fdf |
| `"ANDROID_IMAGE_DEFAULT_KERNEL_ADDR, kernel address=%ld"` | 0x276a7cfd | 0x2aa0fd |
| `"\nStarting kernel ...\n\n"` | 0x276a737a | 0x2a977a |
| `"set 64 bit mode"` | 0x276a739e | 0x2a979e |
