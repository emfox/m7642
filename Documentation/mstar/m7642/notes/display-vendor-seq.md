# 厂方显示路径的完整序列（反汇编取证）—— 并对旧笔记做三处更正

> 生成时间：2026-12-06 11:0x
> 方法：**纯离线**反汇编 `~/coding/m7642-build/tmp/android-kernel.elf`（43,832 符号），**未刷机、未写任何寄存器**；
> 现场读数全部为只读 `mmio-dump`。
> 配套子代理报告（本次的原始标注，含逐条指令地址）：
> `~/coding/m7642-build/tmp/dis/notes-init.md`（`_HAL_GOP_Init` / `InitGopPart` / `SetOSDBEnable` / `GWIN_SetDstPlane`）
> `~/coding/m7642-build/tmp/dis/notes-scale.md`（`SetStretchWin` / `SetHScale` / `SetVScale` / `GWIN_Enable` / `SetBlending` / …）

本篇是 `display-write-path.md` §85–§90 的**续篇**，读它之前请先读 HANDOVER 与那两节。

---

## 0. 五条结论（先看这里）

1. **【更正】OSD 使能位 = `bit(15 − opMux)`**，不是旧笔记的 "bit12=mux0, bit11=mux1, 15/14/13=mux2"。
   因此旧 §89.1 的"只开 bits 15/14/13 = 只开 mux2 → logo 出现"是**误读**：那三位 = **opMux0 + opMux1 + opMux2 同时开**。
   单开 0x1000（=opMux3）和 0x0800（=opMux4）当然黑屏 —— 那两路本来就没内容。
2. **【新】`mux → GOP 实例` 的绑定在 `GOP_MUX`（`RIU+0x2405F8`）**，是 3 个 3-bit 字段，字段 *i* = "mux *i* 属于哪个 GOP"。
   本机实测 `GOP_MUX = 0x42` ⟹ **mux0→gop2、mux1→gop0、mux2→gop1**。
   这解释了旧 §89.2"GOP0 是可见实例"（它其实是 mux1 的提供者）以及"配 GOP2 从来无效"（GOP2 是 mux0，当时 mux0 没单独开过）。
3. **【更正】厂方 `mstar_fb_probe`/`pan_display` 那条路是 recovery 专用的**：
   `pan_display` 第一件事就是 `strncmp(current->comm, "recovery", 8)`，不等就直接 `return 0`。
   Android 正常运行时**不走**这条路，走 `/dev/graphics` → GFLIP ioctl（只翻地址，不写几何）。
   ⟹ HANDOVER §10.1 "完整重放 `mstar_fb_probe`"这个方向本身选错了消费者。
4. **`mstar_fb_probe` 之后真正的窗口配置发生在 `pan_display`，不在 probe**：
   probe 只做 `_MDrv_GRAPHIC_Init(0)`、mirror、`OutputColor_EX`、`SetGOPDst`、`EnableTransClr_EX`、`SetBlending`、`InitGopPart`、`register_framebuffer`；
   窗口几何/地址/格式由 `pan_display → _fb_gwin_update → _HAL_GOP_SetGwinInfo + UpdateReg` 完成（§4 有全部数值）。
5. **现场（10:51 只读快照）显示：GOP0/1/2 三个窗口都已指向 `0x24E00000`、1920×1080、ARGB8888、enable=1，
   OSD 三路 mux 全开，2× 放大寄存器 = 2048，面板时序 3840×2160 —— 配置层面已经是"应当显示"的状态。**
   而 `/dev/fb0` 是设备树 `chosen:framebuffer@24e00000` 的 **simple-framebuffer**，fbcon 已接管（240×67 字符），
   前 1 MiB 里有 497,366 个非零字节。⟹ **很可能画面本来就是好的，只是缺一次"看屏幕"的确认**（见 §7）。

---

## 1. 取证环境与寻址约定（本篇所有地址都按这套换算）

### 1.1 工具

```bash
OD=~/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-objdump
ELF=~/coding/m7642-build/tmp/android-kernel.elf
SYMS=~/coding/m7642-build/tmp/syms.txt
~/coding/m7642-build/tmp/dis/dis1.sh <addr>    # 自动"本符号 → 下一个符号"地反汇编单个函数
```

### 1.2 寄存器地址公式（三条路径都收敛到同一处，可交验）

厂方 RIU 基址指针取自全局 `[0xffffff8009358000 + 72]`。GOP 寄存器是 **32-bit 槽里只放 16-bit 值**，
所以同一块内相邻寄存器相差 **4 字节**，`strh [riu, wIdx, uxtw #1]` 里的 `wIdx` 是**半字**索引。

| 路径 | 公式（gop0/mux0 anchor = `RIU+0x240600`） |
|---|---|
| `_HAL_GOP_SetGwinInfo` 等 HAL | `RIU + 0x200000 + 2*(bank_ofst + 0x20000 + delta + 0x40*mux)`；`bank_ofst` = gop0..4 → `0, 0x300, 0x600, 0x900, 0xC00` |
| GFLIP 侧 `WriteGopReg` | `RIU + 0x200000 + 2*(0x20200 + 2*regIdx + 0x100*(3*gop + bank))` = `RIU + 0x240400 + 4*regIdx + 0x200*(3*gop+bank)` |
| Suspend/Resume 存档 `SC_Save_Bank` | `RIU + 0x260000 + 0x200*bank + 4*i`（i = 0..0x7F，**这是 0x260000 那套 OSD 块的 bank**） |

每实例空间 = 3 个 0x200 字节 bank：**global / window / CSC**（gop0 = `0x240400 / 0x240600 / 0x240800`，实例步长 `0x600`）。

块内字索引（`word = (byte - 块基)/4`）：

```
global (delta 0x200..0x2FF, 128 字)          window (delta 0x300..0x33F, 32 字, mux 步长 0x80)
 w00 CTRL0        w01 CTRL1(dst plane)         w00 CTRL0        <- bit0 使能, bits[7:4] 格式
 w02 ...          w0C 0x3FFF   w0D 0x0FFF      w01 ADDR_LO      <- 地址 bits[15:0]
 w0F HS_PIPE      w30/w31 StretchWin W/2, H    w02 ADDR_HI      <- 地址 bits[31:16]
 w35 H_SCALE      w36 V_SCALE                  w04 HSTR         w05 HEND
 w7E GOP_MUX      w7F BAK_SEL (0x2FE)          w06 VSTR         w08 VEND
                                               w09 PITCH(px)    w0A ALPHA
                                               w10/w11 RING lo/hi
```

---

## 2. 【更正 1】OSD 使能位：`bit = 15 − opMux`

`MHal_GOP_SetOSDBEnable(u8 opMux)` @ `0x88f44c4`，`0x88f44dc: cmp w19,#4` → 越界打印 `"[%s][fbdev] not support OpMux:%d!!\n"`；
`0x88f4518: ldrb w0,[0x8d90620 + opMux]` 后跳转。分派表字节 = `18 23 2f 00 0c`（基址 `0x88f4528`，单位 4 字节）：

| opMux | 表项 | 跳转目标 | 指令 | **净效果** |
|---|---|---|---|---|
| 0 | `0x18`(24) | `0x88f4588` | `0x88f459c: orr w1,w1,#0xffff8000` + `0x88f45a0: uxth` | **bit15**（0x8000）|
| 1 | `0x23`(35) | `0x88f45b4` | `0x88f45cc: orr #0x4000` | bit14 |
| 2 | `0x2f`(47) | `0x88f45e4` | `0x88f45fc: orr #0x2000` | bit13 |
| 3 | `0x00`(0)  | `0x88f4528` | `0x88f4540: orr #0x1000` | bit12 |
| 4 | `0x0c`(12) | `0x88f4558` | `0x88f4570: orr #0x800`  | bit11 |

要点：

* `0x88f459c` 的 `orr #0xffff8000` 是 **32-bit 立即数**，紧跟 `uxth` 截断 ⟹ opMux0 实际只置 **bit15** ——
  这正是旧笔记把三位一起误当成"mux2"的根源。
* 地址固定 `RIU+0x260018`（`0x88f4534: add x2,x2,#0x260,lsl#12` + `ldrh/strh [x2,#24]`）。
* **只读-改-写、只置位**，没有清位路径；ELF 里也没有配对的 `SetOSDBDisable`。
* 全 ELF 唯一调用者 = `MHal_GRAPHIC_InitGopPart`（`0x88f4778`），实参 i ∈ {0,1,2}。

### 2.1 与硬件实测的交叉验证

`GOP_MUX = 0x42` 时（见 §3）`InitGopPart(0)` 命中 i=1、i=2 ⟹ 置 bit14+bit13 = `0x6000`。
HANDOVER 记的启动值 `0xD800` 加上它 = `0xF800`，与 `display-write-path.md` §49 实测
"加了 InitGopPart 后变**全屏纯浅蓝**"一致 ✓。
若按旧笔记（bit12=mux0…）推算会得到 bit12/bit13，与实测矛盾 ⟹ **旧映射可判定为错**。

---

## 3. 【新】`mux → GOP` 绑定：`GOP_MUX`（`RIU+0x2405F8`，global word 0x7E）

`MHal_GRAPHIC_InitGopPart` 的循环（`0x88f4708` 每轮重读）：

```
muxmap = ldrh(RIU + 0x2405F8)          // 3 个 3-bit 字段
for i in 0..2:  if ((muxmap >> (3*i)) & 7) == gop: SetOSDBEnable(i)
```

`MHal_GOP_GetMux` @ `0x88f2e38` 用的也是这个寄存器（`0x88f2e6c: ldrh w1,[x1,#1528]`，(0x5F8−0x400)/4 = 0x7E ✓）。

**本机实测（只读）**：`0x1F2405F8 = 0x00000042`（gop0/gop1/gop2/gop4 读到同一值 0x42，gop3 读 0）
⟹ 字段0 = 2、字段1 = 0、字段2 = 1 ⟹

| mux | OSD 使能位 | 绑定实例 | 备注 |
|---|---|---|---|
| mux0 | bit15 (0x8000) | **gop2**（"1G"）| 旧笔记从未单独开过这一位 |
| mux1 | bit14 (0x4000) | **gop0**（"4G"）| 旧笔记从未单独开过这一位 |
| mux2 | bit13 (0x2000) | gop1 | |
| mux3 | bit12 (0x1000) | — | 实测黑屏 ✓ 合理 |
| mux4 | bit11 (0x0800) | — | 实测黑屏 ✓ 合理 |

> `GOP_MUX` 在 gop0/gop1/gop2/gop4 都读到 0x42 ⟹ 它不是"每实例一份"，而是**全局**的 mux→gop 映射表
> （五个实例地址上都可读，值相同）。这点与"HAL 按 gop 传参"的写法容易混淆，标注在此。

---

## 4. `mstar_fb_probe` / `pan_display` 的完整序列（逐个参数）

### 4.1 `mstar_fb_probe(dev)` @ `0x90dea00`（长度 0x2B8）

| 地址 | 动作 |
|---|---|
| `0x90dea50` | `framebuffer_alloc(0x388, dev+0x10)` |
| `0x90dea74` | `fb->par = &S_GRAPHIC_PAR`（`0x9297000+0xdf8`）|
| `0x90dea7c` | `if (par[+200] == NULL) → printk("[Graphic Driver] parsing recovery buffer address error in bootargs\n") → -ENOTTY` |
| `0x90dea90` | printk `" mstar_fb_fix.smem_start = 0x%lx"` |
| `0x90dea94-0x90deaa0` | `_MDrv_GRAPHIC_GetXCTiming(&H, &V, par[+264])` ← **par[+264] 是"gwin 索引"** |
| `0x90deaa8` | `if (H > 0x77F)` → 走"1920×1080 硬编码"分支（`0x90deab0..0x90deac8`） |
| `0x90deacc` | 否则 `GetPixelModeSupport()`；不支持则 `H &= ~7`（`0x90deae0`）|
| `0x90deaf0` | `var.xres=H, var.yres=V, var.xres_virtual=H, var.yres_virtual=V`（`fb+0x110+0/4/8/12`）|
| `0x90deb10` | `memcpy(&fb->var, par+0x110, 0xA0)` ← **var 模板来自厂方数据段**（bpp=32 等）|
| `0x90deb24` | `memcpy(&fb->fix, par+0xB8, 0x50)` |
| `0x90deb44` | `fix.smem_start = *(u32*)(par+0xC8)` |
| `0x90deb48` | `fix.smem_len = xres*yres*(bpp/8)`（bpp==1 时按 1 字节）|
| `0x90deb50` | `_MDrv_GRAPHIC_Init(0)` → `_HAL_GOP_Init(0)` |
| `0x90deb5c-0x90debbc` | 按全局 `[0x946e000+1504]`（0..3）跳表做 H/V mirror |
| `0x90debcc` | `_MDrv_GRAPHIC_OutputColor_EX(0, 0)` |
| `0x90debdc` | `_MDrv_GRAPHIC_SetGOPDst(0, par[+264], 0)` |
| `0x90debec` | `_MDrv_GRAPHIC_EnableTransClr_EX(0, 0, 0)` |
| `0x90dec00` | `_MDrv_GRAPHIC_SetBlending(0, 0, 0, 0xFFFFFFFF)` |
| `0x90dec08` | `if (!MDrv_GRAPHIC_IsInit(0)) MDrv_GRAPHIC_InitGopPart(0)` |
| `0x90dec40` | `fb_alloc_cmap(&fb->cmap, 256, 0)` |
| `0x90dec50` | `register_framebuffer(fb)` → `dev_set_drvdata(dev, fb)` |

**注意：probe 里没有任何 `SetGwinInfo`** —— 窗口几何不在 probe 里配。

### 4.2 `mstar_fb_pan_display(var, info)` @ `0x88f2868`

```
0x88f28a4  strlen(current->comm)            // sp_el0 + 0x788 = task->comm
0x88f28bc  strncmp(comm, 0x8efbfb0, len)    // 0x8efbfb0 = "recovery"
0x88f28c0  if (!=0) return 0;               // ★ 非 recovery 进程：直接成功返回，什么都不写
```
```
GetXCTiming(&h@x29+0x34, &v@x29+0x36, par[+264])        // 0x88f290c
SetStretchWin(0, 0, 0, (u16)var.xres, (u16)var.yres)     // 0x88f2924
SetHScale(0, 1, (u16)var.xres, (u16)h)                   // 0x88f2938
SetVScale(0, 1, (u16)var.yres, (u16)v)                   // 0x88f294c
_fb_gwin_update(var, info)                               // 0x88f2960
if (!g_first)  { GWIN_Enable(0,0,1); UpdateReg(0); g_first=1; }   // 0x88f2984..0x88f299c
memcpy(par+0x110, var, 0xA0)                             // 0x88f297c  记住当前 mode
```

### 4.3 `_fb_gwin_update(var, info)` @ `0x88f27a8`（真正算地址与窗口）

```
bpp_bytes = (var.bits_per_pixel == 1) ? 1 : var.bits_per_pixel >> 3
base      = (u32)g_fb_base        // [0x9297000+3776]；> 0x7FFFFFFF 时取 0（0x88f27dc..0x88f27e8）
addr      = base + (var.yoffset*var.xres_virtual + var.xoffset) * bpp_bytes
MIUSel(0, 0)
GwinInfo gi = {               // 20 字节，栈上拼装（0x88f2838..0x88f2850）
   u16 0,                     // p[0]  —— HSTR 的源 x（恒 0）
   u16 var.xres,              // p[2]  —— HEND
   u16 0,                     // p[4]  —— VSTR（恒 0）
   u16 var.yres,              // p[6]  —— VEND
   u32 var.xres_virtual,      // p[8]  —— PITCH
   u32 addr,                  // p[12] —— 缓冲地址
   u32 7 };                   // p[16] —— 格式选择子（**厂方 fb 路径用的是 7**）
GOP_SetGwinInfo(0, mux=0, &gi); UpdateReg(0)
```

### 4.4 `_HAL_GOP_SetGwinInfo(gop, mux, gi)` @ `0x88f3984` 写入明细

`bank_ofst = GetBnkOfstByGop(gop)`；`idx = bank_ofst + 0x20000 + delta + 0x40*mux`；`base = RIU+0x200000`。
`fmt = gi[16]`（0..11）；`bpp = table[fmt]`，表在 `0x8d90640` = `{2,2,2,2,1,4,2,4,2,2,2,2}`
⟹ **fmt=5 与 fmt=7 都是 4 字节/像素**；`unit = 32/bpp`（=8 for 32bpp），`al(v, n) = ((v-1+n) & ~(n-1))`。

| 寄存器 | delta | 值 | 证据 |
|---|---|---|---|
| CTRL0 (w0) | `0x300` | `(old & 0xFF0F) \| ((fmt & 0xF) << 4)` —— **RMW，保留 bit0 使能与其它位** | `0x88f3a80` `0x88f3acc` `0x88f3ae0` |
| ADDR_LO (w1) | `0x302` | `(u16)(al(gi[12], 32) >> 0)` | `0x88f3a9c` `0x88f3b40` |
| ADDR_HI (w2) | `0x304` | `(u16)(al(gi[12], 32) >> 16)` | `0x88f3ac0` `0x88f3b1c` |
| HSTR (w4) | `0x308` | `(u16)(bpp * al(gi[0], unit))` | `0x88f3b24` `0x88f3b80` |
| HEND (w5) | `0x30A` | `(u16)al(gi[2], unit)` | `0x88f3b14` `0x88f3ba0` |
| VSTR (w6) | `0x30C` | `(u16)gi[4]` | `0x88f3bc0` |
| VEND (w8) | `0x310` | `(u16)gi[6]` | `0x88f3be0` |
| PITCH (w9) | `0x312` | `(u16)al(gi[8], unit)` | `0x88f3b60` |
| RING lo/hi (w10/11) | `0x320`/`0x322` | `ring = bpp * (gi[6]-gi[4]) * al(gi[8], unit)`，lo=`ring&0xFFFF`，hi=`ring>>16` | `0x88f3ad8` `0x88f3b2c` `0x88f3c00` `0x88f3c0c` |
| CSC 0x280 (w0xA0) | `0x440` | 按 `fmt` 跳表（`0x8d90614`=`21..21,3c,00,...`）：**fmt≠8** → `old & ~0x10`（**清 bit4**）；fmt=8 → 打印不支持 | `0x88f3c3c..0x88f3c4c`、`0x88f3ccc` |

**1920×1080 / fmt=7 / addr=A 的实例数值**：CTRL0 保留原值 + `0x70`；ADDR_LO=`A&0xFFFF`；ADDR_HI=`A>>16`；
HSTR=0；HEND=1920；VSTR=0；VEND=1080；PITCH=1920；RING=`4*1080*1920` = `0x7E9000`
（lo=`0x9000`、hi=`0x7E`）；CSC bit4=0。

> ⚠ 现场实测 RING 读到 `0x3F4800`（= ring 的一半），与上式不符 —— 说明**现场那次不是这条路径写的**，
> 或 ring 的语义另有约定。列为待确认项（§8-①）。

---

## 5. 缩放：1920×1080 → 3840×2160 的 2× 放大（本次新读出）

`_HAL_GOP_GettXCTiming(pH, pV, idx)` @ `0x88f4020`：

```
idx != 9 :  H = (u16)[RIU+0x262014] + 1 - (u16)[RIU+0x262010]
            V = (u16)[RIU+0x26201C] + 1 - (u16)[RIU+0x262018]
idx == 9 :  H = (u16)[RIU+0x266E10..E0C], V = (u16)[RIU+0x266E2C..E28]
```

**本机实测**：`0x1F262010=0x00A8(168)`、`0x1F262014=0x0FA7(4007)`、`0x1F262018=0x0027(39)`、`0x1F26201C=0x0896(2198)`
⟹ **H = 3840、V = 2160** ⟹ probe 的 `H > 0x77F` 分支成立 ⟹ 厂方**故意**用 1920×1080 的 OSD 窗口 + 2× 放大。

放大比（详见 `notes-scale.md`）：

```
0x26A (global w0x35, RIU+0x2404D4) ← ceil((srcW << 12) / H)       // 1920: 0x0800 = 2048 = 2×
0x26C (global w0x36, RIU+0x2404D8) ← ceil((srcH << 12) / V)       // 1080: 0x0800 = 2048
0x270 / 0x272                     ← 0
SetStretchWin: 0x264←srcX, 0x268←srcY, 0x260←srcW>>1(960), 0x262←srcH(1080), 0x21C←(old&0xF800)|(((srcW+3)>>1)&0x7FF)
```

**关键点：目标矩形没有独立寄存器** —— 目标尺寸由面板有效区（`0x2620x0`）隐式决定；
比例 `< 0x1000` 为放大。本机现场 `0x26A = 0x26C = 0x800` ⟹ 2× 放大**已经在生效**。

---

## 6. Android 实际运行路径（与 fb 路径**互不相同**）

```
用户态 /dev/graphics/fb0 ioctl
  → _MDrv_GFLIPIO_IOCtl            @ 0x88eb7a0   (cmd 长 if-else 链)
  → _MDrv_GFLIPIO_IOC_SetGwinInfo  @ 0x88ead28   校验后仅 **存 RAM**（无寄存器写）
  → _MDrv_GFLIP_SetGwinInfo        @ 0x88ebe1c   存到数组 0x946BD00[gwin*48]，24 字节/项；**无寄存器写**
翻转时（定时器/中断驱动）
  → _MDrv_GFLIP_FlipBufWithTimer   @ 0x88ec65c
  → MDrv_GFLIP_SetFlipToGop        @ 0x88ee560   (GOPACK 时走 TLB 变体)
  → MHal_GFLIP_SetFlipToGop        @ 0x88f13dc   ★ 只写"地址"
  → MHal_GFLIP_WriteGopReg         @ 0x88f0b2c   RMW：val = (old & ~mask) | (val & mask)
```

`MHal_GFLIP_SetFlipToGop(gop, bufIdx, addr64, addr2_64, commit)` 写（idx = `bufIdx*0x20 + δ`）：

| idx | 值 | 掩码 |
|---|---|---|
| `bufIdx*0x20 + 0` | `addr64 & 0xFFFF` | 全 1 |
| `bufIdx*0x20 + 2` | `(addr64 >> 16) & 0xFFFF` | 全 1 |
| `bufIdx*0x20 + 3` | `((addr64 >> 32) & 0x3) << 14` | `0xC000` |
| `bufIdx*0x20 + 0x1E` / `+0x1F` / `+0x1D` | `addr2` 的低/中/高位（`addr2 != 0` 时才写）| 全 1 / 全 1 / `0xC000` |
| `BAK_SEL` | `old \| 0x200`（FWR）→ 读回 → `old & ~0x200` | — |

`BAK_SEL` 地址 = `RIU + 0x240000 + gop*0x600 + 0x5FC`（`0x88f142c..0x88f1438`），与 §90 的
"bit9=FWR + 实例位（gop0=bit12 … gop4=bit4）"吻合。

### 6.1 两条路径的**寄存器布局冲突**（重要，未解决）

* fb 路径（`_HAL_GOP_SetGwinInfo`）：`+0x00 = CTRL0`、`+0x04 = ADDR_LO`、`+0x08 = ADDR_HI`。
* GFLIP 路径（`SetFlipToGop`）：`+0x00 = ADDR_LO`、`+0x08 = ADDR_HI(>>16)`、`+0x0C = ADDR[47:46]`。

同一基址（gop0/mux0 = `RIU+0x240600`）两套写法互斥。**现场硬件证据支持 fb 路径那套**：
`0x1F240600` 实测 `0x0051`（bit0=1、bits7:4=5 → ARGB8888 + 使能），`0x1F240604 = 0`、`0x1F240608 = 0x24E0`
⟹ word0 是 CTRL0、word1/2 是地址。且历史上把 `0x44E0` 写进 `+0x08` 会**挂死整机**（越界），
把 `0x24E0` 写进去则正常 ⟹ `+0x08` 确实是地址高位。

⟹ 结论：**`MHal_GFLIP_SetFlipToGop` 的 `regIdx 0/2/3` 映射要么是过时代码，要么 `regIdx` 还有别的进位**
（`WriteGopReg` 里 `2*regIdx` 与 `~0x3F` 之类尚未完全确认）。这条**不要凭它去改驱动**，
需要一次硬件对照实验（§7 的实验 B）。

---

## 7. 现场只读快照（2026-12-06 10:51，全程未写）

```
面板时序   0x1F262010/14/18/1C = 0x00A8 / 0x0FA7 / 0x0027 / 0x0896   ⟹ H=3840 V=2160
OSD 使能   0x1F260018 = 0x0000E000                                  ⟹ mux0+mux1+mux2
GOP_MUX    0x1F2405F8 = 0x00000042                                   ⟹ mux0→gop2, mux1→gop0, mux2→gop1
BAK_SEL    0x1F2405FC = 0x00006210

gop0 window  0x1F240600: w0=0x51  w1=0x0000  w2=0x24E0  w4=0  w5=1920  w6=0  w8=1080  w9=1920  wA=0xFF
gop1 window  0x1F240C00: 同上（完全一致）
gop2 window  0x1F241200: 同上（完全一致）
gop3 / gop4 窗口 0x1F241800 / 0x1F241E00: 全 0

gop0 global 0x1F240400: w00=0xC418  w01=2(dst)  w0F=0x011C(HS_PIPE)  w30=960  w31=1080
                        w35=0x0800  w36=0x0800  w7E=0x42(GOP_MUX)  w7F=0x6210
gop0 CSC    0x1F240800: 矩阵 0x19 0x4E 0x0A 0x4D 0x2C 0xFD …，w06=0x0001（bit4 已是 0 ✓）
```

### 7.1 `fb0` 是谁？

```
dmesg: simple-framebuffer chosen:framebuffer@24e00000: fb0: simplefb registered!
       Console: switching to colour frame buffer device 240x67
/sys/class/graphics/fb0: virtual_size=1920,1080  bits_per_pixel=32  stride=7680
前 1 MiB 非零字节 = 497,366（console 正在往里画）
```

⟹ 当前 `fb0` 是设备树的 **simple-framebuffer**，地址 **0x24e00000**；
三个 GOP 窗口也都指向 `0x24E00000`；三路 mux 全开；2× 放大已生效。

**配置层面已经满足"显示"的全部条件。** 所以第一个该做的动作不是写寄存器，而是：

> **问一句：屏幕上现在是什么？**
> 若是 Debian 的 console 文字/光标 → 显示**早就是好的**，之前所有"半 logo / 四横条 / 一帧暗红"
> 都是把画面打坏之后再修回来的过程记录。
> 若是 logo / 黑屏 / 花屏 → 再按下面的实验矩阵走。

### 7.2 实验矩阵（按代价从低到高，一次只改一个变量）

| # | 动作 | 判据 | 风险 |
|---|---|---|---|
| **A** | 只读：`mmio-dump` 三个窗口 + OSD + GOP_MUX（已做） | 配置是否自洽 | 无 |
| **B** | 只读对照：进 Android（p8 正常启动）后，用同一套 `mmio-dump` 取 **GOP0/1/2 窗口 + GOP_MUX + OSD**，与本节快照 diff | 差异即"标准答案 vs 我们" | 无（只需重启到 Android） |
| **C** | 写 `0x1F260018 = 0x8000`（只开 mux0→gop2） | 记住先存 0xE000 以便还原 | 低（纯 OSD 使能位，历史上反复测过） |
| **C'** | 写 `0x1F260018 = 0x4000`（只开 mux1→gop0） | 同上 | 低 |
| **D** | 给 fb0 写四象限图（`fb-pattern`），再开单路 mux | 问"左上是不是红块"（**不要问"变了吗"**） | 低 |

> 纪律照旧：**先存旧值**，一次一写，写完立刻 `cat /proc/uptime` 确认板子活着。

---

## 8. 仍未解 / 待确认（明确列出，不猜）

① **RING 现场值 `0x3F4800` ≠ 公式 `0x7E9000`**：现场那次是谁写的？ring 语义是"总字节数"还是"半幅"？
② **GFLIP 路径的 `regIdx 0/2/3` 与 fb 路径 `+0x00/+0x04/+0x08` 冲突**（§6.1）：需实验 B 判定哪套是现行的。
③ **`par[+264]`（gwin 索引）与 `par[+200]`（bootargs 缓冲地址）的实际值**：需 dump `0x9297000+0xdf8` 段；
   若 `par[+200]==NULL`，厂方 probe 会直接失败（打印 "parsing recovery buffer address error"），
   这说明**厂方自己也没指望 recovery 之外能跑这条路**。
④ **`_HAL_GOP_Init` 的 9 条 RMW 与 gop0 专属的 4 个清零写**（`0x240650/0x240654/0x2406D0/0x2406D4`）
   在我们的驱动里是否已按同样顺序实现：需与 `mstar-gflip.c` 对照一次。
⑤ `0x240438`（`SetStretchWin` 的 `0x21C` 半宽限幅字段）现场读到 0，而公式给出 961 ⟹ 该字段的语义未确认。
⑥ **`opMux` 与"哪一路真正在屏上"**：`GOP_MUX` 给出绑定，但 mboot 的 ini 里 opMux 的具体用途（主画面/副画面）还没有交叉证据。

---

## 9. 对旧笔记的更正清单（请同步到 `display-write-path.md` / HANDOVER）

| 位置 | 旧说法 | 更正 |
|---|---|---|
| `display-write-path.md` §89.1 | "只开 bits 15/14/13（= mux2）→ logo 出现 ⟹ mux2 承载画面" | bits 15/14/13 = **opMux0+1+2 同时开**；单 bit 映射为 `bit = 15 − opMux` |
| 同 §89.1 表 | "0x1000=bit12 → 黑屏；0x0800=bit11 → 黑屏" | 那两位是 opMux3 / opMux4，本来无内容，黑屏**不构成证据** |
| 同 §89.2 / HANDOVER §四.2 | "可见实例 = GOP0；配 GOP2 从来没有效果" | 真正原因：**mux1→gop0**、**mux0→gop2**；旧实验里 mux0 从未单独开过 |
| HANDOVER §六 | "OSD 使能：bit12=mux0, bit11=mux1, bits15/14/13=mux2, bit14=mux3" | `bit = 15 − opMux`（mux0..4 = bit15..bit11）；另加 `GOP_MUX(0x2405F8)` 的 3×3-bit 绑定 |
| HANDOVER §10.1 | "完整重放 `mstar_fb_probe` 的调用序列" | 该路径受 `comm=="recovery"` 门控；**应重放的是 GFLIP 路径**，或直接用 `pan_display` 的窗口数值 |

---

## 10. 2026-12-06 11:0x–12:1x 实测记录（第一轮"单路 mux"实验）

设备：板子在线，只通过 `gop-show --poke/--osdval` 与 `/dev/fb0` 写入；每次写完立即 `cat /proc/uptime` 确认存活。
用户通过**看屏幕**报告（唯一的人工判据）。

### 10.1 结果（按时间顺序）

| # | 动作 | 屏幕（用户报告） | 事后寄存器 |
|---|---|---|---|
| 1 | `0x1F260018 ← 0x0000`（四路全关） | **黑**（背光在） | — |
| 2 | `0x1F260018 ← 0x4000`（只开 mux1→gop0；gop0 窗口 = 白缓冲 0x24E00000、1920×1080、CTRL0=0x51） | **黑约 0.5–1 s，然后回到"半 logo 半雪花"** | OSD 仍 `0x4000`、gop0 仍 `0x51/0x24E0/1920/1080`、fb 仍全 `0xFF` —— **一个都没被改回** |
| 3 | `0x1F260018 ← 0x8000`（只开 mux0→gop2；gop2 窗口同样指向白缓冲） | **黑（背光在）** | gop2 窗口保持我们写的值 |
| 4 | gop2 全局 `CTRL0 0x4009→0x4409`（补 bit10） | （未再询问） | — |
| 5 | gop2 全局对齐 gop0：`CTRL0←0xC018`、`CTRL1←2`、StretchWin `960/1080` | （未再询问） | 除缩放比外全部写入成功 |
| 6 | gop2 `0x2414D4/0x2414D8 ← 0x800`（H/V 缩放比） | — | **读回 0：写不进去**；同一手段写 gop0 `0x2404D4 ← 0x800` **可写**（读回 0x800） |

### 10.2 由实测确立的三条硬结论

1. **`0x1F260018` 的这些位真的是画面闸门**：写 0 → 全黑；写 0x8000（只开 mux0）→ 也变化。
2. **"一帧后回滚"不是软件恢复寄存器**：第 2 步之后所有寄存器都精确保持我们写入的值。
   因此"回滚"= **面板/TCON 在收不到有效数据时的自由运行**（那半屏"雪花"就是自由跑的产物），
   加上最后一次有效帧的残留（"半 logo"）。旧笔记 §89.4 那"一帧我们的红象限"很可能也是这个机制
   —— 不是"影子寄存器重载"，也不是"提交位没写对"。**旧 §89.5/§90 的方向应当撤回。**
3. **mux0（=gop2）确实在可见路径上**（开它屏幕就黑），**而 gop2 并没有从 `0x24E00000` 取到白色**。
   同时 gop2 的 H/V 缩放比寄存器**不可写**（gop0 同一地址可写）⟹ gop2 的**取数/缩放输出级还有一道条件**
   没打开（不是简单的"复位位"：清 bit0 之后仍然写不进）。

### 10.3 gop2 状态差（同一时刻实测）

```
gop0 global 0x1F240400: CTRL0=0xC018  CTRL1(dst)=2  StretchWin 960/1080  scale 0x4D4/0x4D8=0x800/0x800  ← 缩放比可写
gop2 global 0x1F241000: CTRL0=0x4009→0xC018  CTRL1=0→2  StretchWin 360/576→960/1080  scale=0/0        ← 缩放比写不进
gop2 window 0x1F241200: 已按 gop0 完整复制（0x51 / 0x24E00000 / 1920×1080 / pitch 1920 / alpha 0xFF）
```

> 原始 gop2 的 StretchWin 是 `360/576`、缩放比 `0`，说明 **mboot 当年给 gop2 配的是另一套尺寸**
> （360×576 → 可能对应 uboot logo 的源尺寸）。这条与"半 logo"的观感吻合。

### 10.4 工具坑（补进纪律）

* `gop-show --osdval <v>` 是**裸值写**（不是位操作）：`--osdval 0` 会把四路 mux 全关。
  要置某一位请自己算好值（`0x8000`=mux0、`0x4000`=mux1、`0x2000`=mux2、`0x1000`=mux3、`0x0800`=mux4）。
* `mmio-dump` 起始地址**不是 16 字节对齐**会 `Bus error`：`0x1f2404d4` 崩，改 `0x1f2404c0 0x40` 正常。
* `--poke` 是 **32-bit 整字写**（不是 16-bit），写入前先确认高半字本来就是 0。
* `fb0` 是 `simple-framebuffer`，**fbcon 会周期性重画**（我填的白被 console 覆盖成黑底白字），
  所以"填色测试"必须用 `tools/host/disp-probe.sh`（一次性按红/绿/蓝/白/黑循环），或填完立刻看。

### 10.5 下一步（给下次的自己）

* **只在有眼睛的时候做显示实验**。无观察的寄存器写入一律不做 —— 本轮已经证明：没有"画面回来了"
  这个判据时，一切"看起来对"的寄存器状态都可能毫无意义。
* 用 `tools/host/disp-probe.sh` 的**颜色序列**作为唯一判据（红→绿→蓝→白→黑）。
* 要找的是 **gop2 的取数/缩放使能**：拿一份"gop2 真的在出画面"时的全局寄存器做 diff
  （最可能是 Android 运行态快照，或厂方 `MHal_GOP_SetHScale` 之外还有一个使能位没复刻）。
