# 08 — Android 内核内置 GFLIP（`/dev/gflip`）路径确认

- 任务：确认 Android normal 可见 GOP0 window 的写者是否可能是 Android 内核内置 GFLIP（`/dev/gflip`）路径。
- 范围：Android 内核 Image 的 built-in GFLIP 驱动、`/dev/gflip` 注册、ioctl、GOP 寄存器写集、与 libutopia/libmi3/libimgdisp 的关系、GFLIP 缓冲区来源。
- 约束：板子不可达，只做静态确认。**最终必须以在板二进制/运行态为准**；`ref/m7642-hal/gflip` 与当前 Linux `mstar-gflip.c` 只作机制对照，不作为 Android normal 的最终判据。
- 记号沿用 00/07：`[K]` 在板 Android 内核 Image/符号表，`[U]` 在板 Android 用户态库，`[C]` 配置/init 脚本，`[R]` 运行态快照，`[I]` 推断，`[?]` 静态未闭合。本报告新增的“代码路径已确认但运行态调用者未确认”一律标 `[I][?]`。
- 本报告只写本文件，不修改 00/01/02/06/07 或 CURRENT/MECHANISM/SCAN 文档。

---

## 0. 结论摘要

1. **Android Image 确实内置 GFLIP 驱动，并注册 `/dev/gflip`。** 不是当前 Linux recovery 用的 `mstar-gflip.c`，而是 MStar legacy 的 `MDrv_GFLIP*`/`MHal_GFLIP*` 实现。`_MDrv_GFLIPIO_ModuleInit`（`0xffffff80088eb35c`）做 `class_create("gflip")`、`alloc_chrdev_region("GFLIP")`、`cdev_add`、`device_create("gflip")`、`platform_driver_register("Mstar-gflip"/"mstar-gflip")`；probe（`0xffffff80088e8cec`）是空操作。**[K]**
2. **GFLIP 的 kernel flip 路径只写 GOP 地址/控制寄存器，不写窗口格式/CSC/alpha/blending。** `MHal_GFLIP_SetFlipToGop`（`0xffffff80088f13dc`）实际写 `W_RBLK_L/H/EX`、`3DOSD_SUB_RBLK_L/H/EX`，并通过 `GOP_BANK_SEL` 的 `GOP_FWR` 或 `MHal_GFLIP_Fire` 触发；`SetTLBFlipToGop` 另写 TLB 地址。**没有**写 `W_CTRL0`、`HSTR/HEND/VSTR/VEND`、`PITCH`、`SIZE`、`ALPHA`、`CSC`、`GOP_MUX`、`OSD`。**[K]**
3. **`_MDrv_GFLIP_SetGwinInfo` 只写内部 24 字节影子表，不调用 `_HAL_GOP_SetGwinInfo`。** 它按 `48*gop + 24*win` 写入全局表 `0xffffff800946bd00`；翻转 worker 用的是另一张 40 字节环形队列 `0xffffff800946bdd0`，不是这张影子表。`_HAL_GOP_SetGwinInfo`（`0xffffff80088f3984`）在 Image 内唯一直接调用者是 `_MDrv_GOP_SetGwinInfo`（`0xffffff80088f2b68`），后者唯一直接调用者是 built-in fb0 的 `_fb_gwin_update`（`0xffffff80088f27a8`），即 recovery 前缀门控的 pan 路径。**[K][I]**
4. **GFLIP 可以解释可见 GOP0 win0 的动态 `W_RBLK`（`0x30244000` / 历史 `0x2F100000`），但不能解释 `0x1F240600=0x4051`（format5/enable/blending）、`0x1F240880=0x30`（CSC 控制字）、几何、`W_SIZE`、`W_ALPHA`。** 运行态 `0x1F240604=0x4000`、`0x1F240608=0x3024` 正好是 `0x30244000` 按 GFLIP 的 `L/H` 打包；GFLIP 若被用户态以该地址调用，会写出同样的值。**[K][R][I]**
5. **用户态确实存在打开 `/dev/gflip` 并调用 GFLIP ioctl 的代码。** `libutopia.so` 的 `MDrv_GOP_GFLIP_Init`（`0x308468`）以 `O_RDWR` 打开 `/dev/gflip`，把 fd 存在 utopia 实例 `+0x1b28`，mode=1 时发 ioctl `0x80043200`；`MDrv_GOP_GFLIP_SetGwinInfo`（`0x308e70`）发 `0xC018320C`；`MDrv_GOP_GFLIP_SetFlipInfo`（`0x308988`）发 `0xC0203202` 或 `0xC028320F`。**[U]**
6. **libutopia 的 GOP 窗口切换路径已经接到 GFLIP。** `GOP_SwitchByAddr`（`0x1d20dc`）/`GOP_SwitchByFBID`（`0x1d2588`）→ `MDrv_GOP_SwitchGWIN2Addr`（`0x3128ac`）→ `MDrv_GOP_GFLIP_SetFlipInfo`（`0x312a34`）；`GOPIoctl`（`0x1e33b8`）也走这两个 switch。也就是说，**只要调用者走 libutopia 的 GOP switch-by-address API，W_RBLK 的写入就可能经过 `/dev/gflip`**。**[U]**
7. **但 libutopia 的 `MDrv_GOP_GFLIP_SetFlipInfo` 有两条路径。** 每个 GOP 有一个 mode 字节（`ctx+gop+0x1b25`，由 `MDrv_GOP_GFLIP_Init` 的第三个参数设置）：`==1` 走 `/dev/gflip` ioctl；`!=1` 走 `HAL_GOP_Write16Reg`/`Write32Reg` 的直接 MMIO 路径，绕过内核 GFLIP。**因此 `/dev/gflip` 被 open、甚至 `lsof` 能看到 fd，都不能单独证明内核 GFLIP 驱动写了 `W_RBLK`。** **[U][K][I]**
8. **libmi3.so / libimgdisp.so 没有 `/dev/gflip` 字符串，也没有 GFLIP 符号导入。** `libimgdisp.so` 导入的是 `MApi_GOP_GWIN_SetWinInfo`/`SetBlending`/`SetGOPDst` 等 GOP 窗口 API（来自 libutopia），不是 GFLIP API。**HWC 真实实现（`vendor.hwcomposer-2-3`）未取得**，所以“哪个进程调用 GFLIP Init/SetFlipInfo”仍未确认。**[U][?]**
9. **GFLIP 不分配翻转缓冲区，也没有 `mmap`。** fops 的 mmap 槽为 0；翻转缓冲区是用户态通过 `SetFlipInfo` 传入的 48 位物理地址（或 GFLIP 内部队列中保存的同一地址）。没有内核分配、没有大小/对齐强制校验（TLB 路径除外）。**[K]**
10. **`init.fusion.rc` 的 `restorecon /dev/gflip` 只说明节点在 early-boot 预期已存在**，由 built-in 驱动的 `device_create`（ueventd）产生；没有 `mknod`，也不能证明任何进程实际打开它。**[C]**

> 对 07-audit §8.1 的修订：GFLIP 确实是可见窗口的候选写者，但**仅限 `W_RBLK`/`SUB_RBLK`/TLB 地址**；它不是 `format5`/`CSC=0x30`/alpha/blending 的写者。07-audit 用“当前 Linux `mstar-gflip` 写 format5、`C_CSC=0x000D`”来加强“GFLIP 极可能是可见窗口另一候选写者”的论证，**不能套用到 Android built-in GFLIP**：两者是不同驱动/不同实现，Android built-in 的 flip 路径不写 format/CSC。当前 Linux 驱动的行为只能作为移植对照。

---

## 1. 证据、方法与限制

### 1.1 证据文件与 MD5

| 文件 | MD5 | 用途 |
|---|---|---|
| `/home/emfox/coding/m7642-build/tmp/android-kernel.bin` | `6c650b9c2ffcfa43d1e11615d1bb286a` | Android 内核 Image（raw，19,745,280 字节，`Linux version 4.9.118+ ... MStar GCC`；02 报告已记） |
| `/home/emfox/coding/m7642/Documentation/mstar/m7642/reference/m7642-android-kernel-symbols.txt.gz` | `6c0ca492976757c7b0dadde6f473700d` | Android 内核 text 符号表（仅 `t/T/W`，无数据符号） |
| `/home/emfox/coding/m7642-build/analysis/android-gop-dump.txt` | `0a4b3f56424902cb11fdda4101f7c652` | Android 运行态 GOP0/1/2 快照 |
| `/home/emfox/coding/m7642-build/tmp/init.fusion.rc.orig` | `8e6eaea0a31e2509227591dbcaa60880` | init rc；`on early-boot` 中 `restorecon /dev/gflip` |
| `/home/emfox/coding/m7642-build/analysis/libutopia.so` | `ba4c29b0401bf87ce5b0e46a078a3af5` | Android 用户态低层实现；`/dev/gflip` 打开与 GFLIP/GOP API |
| `/home/emfox/coding/m7642-build/analysis/libmi3.so` | `b853fefdb41072b8e59d379d8fed2d6d` | Android MI 用户态库；无 GFLIP 字符串/导入 |
| `/home/emfox/coding/m7642-build/analysis/libimgdisp.so` | `181df4043ef4a01de3be74b37f341dac` | Android ImageDisp 库；导入 `MApi_GOP_GWIN_*`，无 GFLIP |
| `/home/emfox/coding/m7642-build/ref/m7642-hal/gflip/mhal_gflip.c` | `7afd5574b2a9848f59e32dedd74e762e` | 参考 GFLIP HAL（只作机制对照） |
| `/home/emfox/coding/m7642-build/ref/m7642-hal/gflip/mhal_gflip_reg.h` | `b8314487dc1d3f5cbc129aeafbec885f` | 参考寄存器宏/偏移 |
| `/home/emfox/coding/m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-gflip.c` | `2df701e7ac21e4e7051a945bfb4cc685` | 当前 Linux recovery 驱动（只作对比，不是 Android built-in） |
| `/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/confirmed-facts.md` | `8364a7e2ef1c42fe60e9182c1d52d773` | 历史两次读 `0x2F100000`/`0x30244000`（§13） |

### 1.2 方法

- Android Image：`/home/emfox/coding/m7642-build/toolchain/gcc13/bin/aarch64-linux-objdump -b binary -m aarch64 --adjust-vma=0xffffff8008080000 -D --start-address=... --stop-address=... android-kernel.bin`。
- 符号地址：`zcat .../m7642-android-kernel-symbols.txt.gz`。数据符号表未提供，因此 GFLIP 全局表/队列地址由 `adrp/add` 指令计算，标注为“由指令计算，无数据符号”。
- libutopia.so：`/usr/bin/arm-linux-gnueabihf-objdump -d`；ELF32 ARM。字符串 `/dev/gflip` 在文件 offset `0x74e071`（VA `0x752071`），通过 PC 相对字面量引用（`MDrv_GOP_GFLIP_Init` 中 `0x3084c0`/`0x308510` 的 `ldr` + `add pc` 解析到 `0x752071`）。
- libutopia 是 stripped，但含 `.gnu_debugdata`（MiniDebugInfo）；本报告主要用动态符号表 + 反汇编，不用它推断静态函数。
- 参考源码：只用于确认寄存器语义/函数命名；Android Image 的地址/控制流以反汇编为准。

### 1.3 限制

- 板子不可达；没有 `/dev/gflip` 的实际 `lsof`、ftrace、strace、ioctl 抓包。
- Android normal 的 DTB 未取得；提供的 `dtb.img` 是 Linux recovery DTB，不能证明 Android 的 `mstar-gflip` DT 节点存在（但 char 设备注册不依赖 DT probe）。
- HWC 真实实现 `vendor.hwcomposer-2-3` 未取得；无法确认哪个进程调用 libutopia 的 GFLIP/GOP API。
- 数据符号表缺失；GFLIP 全局表/队列地址由指令计算，未见符号名。
- 内核 `EXPORT_SYMBOL`/ksymtab 未逐项核对；不能排除外部 `.ko` 通过标准导出机制调用 `_HAL_GOP_SetGwinInfo`/GFLIP 函数。
- `0x1F24060C`（`W_RBLK_EX`）未在 `android-gop-dump.txt` 中抓取；`0x30244000` 的 48 位地址推断假设 EX=0（与 `0x4000/0x3024` 一致，但未直接读到 EX）。
- 历史 `0x2F100000` 来自 `confirmed-facts.md` §13 的两次读，不是本次快照；该节还把窗口步距写成 `0x40`，已被 07-audit 纠正为 `0x80`。

---

## 2. Android Image 中的 GFLIP 驱动、初始化与 `/dev/gflip`

### 2.1 关键符号（Android Image）

| 符号 | 地址（VA） | 说明 |
|---|---|---|
| `_MDrv_GFLIPIO_ModuleInit` | `0xffffff80088eb35c` | char 设备/class/platform driver 注册 |
| `_MDrv_GFLIPIO_Open` | `0xffffff80088e8dec` | fops.open；首个 open 时 `_MDrv_GFLIP_InitTimer` |
| `_MDrv_GFLIPIO_Release` | `0xffffff80088e8d44` | fops.release |
| `_MDrv_GFLIPIO_IOCtl` | `0xffffff80088eb7a0` | fops.unlocked_ioctl |
| `_Compat_MDrv_GFLIPIO_IOCtl` | `0xffffff80088e8a14` | fops.compat_ioctl |
| `_MDrv_GFLIPIO_IOC_Init` | `0xffffff80088e948c` | ioctl `0x80043200` |
| `_MDrv_GFLIPIO_IOC_SetGwinInfo` | `0xffffff80088ead28` | ioctl `0xC018320C` |
| `_MDrv_GFLIP_SetGwinInfo` | `0xffffff80088ebe1c` | 只写 24 字节影子表 |
| `MDrv_GFLIP_GetGwinInfo` | `0xffffff80088ebeb8` | 读影子表（24 字节） |
| `_MDrv_GFLIPIO_IOC_SetFlipInfo` | `0xffffff80088e9bc0` | ioctl `0xC0203202` |
| `_MDrv_GFLIP_SetFlipInfo` | `0xffffff80088ed468` | 入队/等待；不直接写 GOP 窗口 |
| `_MDrv_GFLIP_FlipBufWithTimer` | `0xffffff80088ec65c` | timer/worker；调 `MHal_GFLIP_SetFlipToGop` |
| `MDrv_GFLIP_SetFlipToGop` | `0xffffff80088ee560` | 导出包装；可走内部 FB/TLB 分支 |
| `MHal_GFLIP_SetFlipToGop` | `0xffffff80088f13dc` | 实际写 `W_RBLK`/`SUB_RBLK`/`GOP_BANK_SEL` |
| `MHal_GFLIP_SetTLBFlipToGop` | `0xffffff80088f1660` | TLB 地址 + `W_RBLK` |
| `MHal_GFLIP_WriteGopReg` | `0xffffff80088f0cfc` | 通用 16-bit RMW |
| `MHal_GFLIP_WriteGopReg.part.1` | `0xffffff80088f0b2c` | 实际 RIU 地址计算/写 |
| `MDrv_GFLIP_Init` | `0xffffff80088ee398` | 每 GOP 状态复位 + `MHal_GFLIP_IntEnable` |
| `_MDrv_GFLIP_CSC_Calc` | `0xffffff80088f00f8` | 只计算 CSC 系数到缓冲区 |
| `_MDrv_GFLIPIO_IOC_CSC_Calc` | `0xffffff80088eb550` | ioctl `0xC0C1321D`；把系数拷回用户 |
| `_HAL_GOP_SetGwinInfo` | `0xffffff80088f3984` | 真正的窗口格式/CSC bit4 写入者（built-in fb0 路径） |
| `_MDrv_GOP_SetGwinInfo` | `0xffffff80088f2b68` | 唯一调用 `_HAL_GOP_SetGwinInfo` |
| `_fb_gwin_update` | `0xffffff80088f27a8` | 唯一调用 `_MDrv_GOP_SetGwinInfo`；recovery 前缀门控 |

### 2.2 initcall 与 `/dev/gflip` 注册

**initcall**：`_MDrv_GFLIPIO_ModuleInit` 的地址在 Image 中只出现一次，作为 8 字节函数指针位于 `0xffffff800918a190`；其周围 `0x918a150..` 是一串密集的函数指针。该位置符合 `module_init` 的 `__initcall` 表，但符号表没有 section 符号，无法命名具体 initcall level（例如 `device_initcall`）。**[K][I]**

`_MDrv_GFLIPIO_ModuleInit`（`0x88eb35c`）的实际注册序列（反汇编）：

1. `__class_create(owner=0, name="gflip")`：字符串 `0x8f4cb50` = `"gflip"`（`0x88eb390` 的 `add x1, x23, #0xb50`；`x23=0x8f4c000`）。
2. 若 class 创建失败，返回错误；否则 `memset` cdev 区。
3. major 为 0 时 `alloc_chrdev_region(&dev, 0, 1, "GFLIP")`；字符串 `0x8f4cb58` = `"GFLIP"`。major 存到 `0x9297850`（`[x20+2128]`，`x20=0x9297000`）。**[K]**
4. `cdev_init(&cdev, &fops)`：fops 在 `0x92978c8`；`cdev_add`。**[K]**
5. `device_create(class, NULL, dev, NULL, "gflip")`：字符串仍为 `0x8f4cb50`。**`/dev/gflip` 由此产生**（ueventd），不是 init 的 `mknod`。**[K]**
6. `platform_driver_register`：driver name `"Mstar-gflip"`（`0x8f4cbf8`）；`of_match_table` 的 compatible 为 `"mstar-gflip"`（`0x9297ab0`）。**[K]**

**probe/remove**：
- probe `0x88e8cec`：只 `str xzr, [x19, #176]`，`mov w0, #0`，返回 0；没有寄存器映射、没有 `MDrv_GFLIP_Init`、没有 GOP 窗口写。**[K]**
- remove `0x88e8d18`：同样只清 `[x19,#176]`，返回 0。**[K]**
- 因此 `/dev/gflip` 的存在**不依赖 DT probe**；只要 `module_init` 执行，char 设备就会注册。DT 节点只影响 platform driver 的绑定，而 probe 本身是空操作。**[K][I]**

**fops**（`0x92978c8`，4.9 kernel `file_operations` 布局）：

| 槽位 | 地址 | 符号 | 说明 |
|---|---|---|---|
| `+0x48` | `0x88eb7a0` | `_MDrv_GFLIPIO_IOCtl` | unlocked_ioctl |
| `+0x50` | `0x88e8a14` | `_Compat_MDrv_GFLIPIO_IOCtl` | compat_ioctl |
| `+0x58` | 0 | — | **无 mmap** |
| `+0x60` | `0x88e8dec` | `_MDrv_GFLIPIO_Open` | open |
| `+0x70` | `0x88e8d44` | `_MDrv_GFLIPIO_Release` | release |

`_MDrv_GFLIPIO_Open` 只增加 open 计数，并在首个 open 时调 `_MDrv_GFLIP_InitTimer`（`0x88ecb58`）；不直接写 GOP 窗口。`Release` 减少计数；最后一个 release 调 `MDrv_GFLIP_DeInit`（`0x88ee3f8`）。**[K]**

**init rc**：`init.fusion.rc.orig` 第 112 行，位于 `on early-boot`（第 84 行起），在 `insmod mstar_fbdev_mi.ko`、`dtv_driver.ko`、`devnode.ko` 之后：

```
restorecon /dev/gflip
```

没有 `mknod /dev/gflip`。它只恢复 SELinux 上下文，说明系统预期该节点在 early-boot 已存在（与 built-in 驱动的 `device_create` 一致）。不能据此证明 HWC/bootvideo 打开过它。**[C]**

### 2.3 硬件初始化的实际入口

- `_MDrv_GFLIPIO_IOC_Init`（ioctl `0x80043200`）在 `0x88e9594` 调 `MDrv_GFLIP_Init`（`0x88ee398`）。`MDrv_GFLIP_Init` 清每 GOP 状态/队列，并调 `MHal_GFLIP_IntEnable`（`0x88f10d4`）开中断；**不写窗口格式/几何/地址**。**[K]**
- `_MDrv_GFLIPIO_Init`（`0x88e8f80`）也调 `MDrv_GFLIP_Init`；它是 Image 导出符号表（`0x8fab7c0` 槽位）中的 `_MDrv_GFLIPIO_Init`，可能被外部模块调用，但 Image 内没有直接 `bl`。**[K][I]**
- 因此 GFLIP 的“初始化”是 per-GOP 的 timer/IRQ/队列状态，不是 GOP window 配置。**[K]**

---

## 3. GFLIP 的 ioctl 与数据流

### 3.1 ioctl 命令表（从 `_MDrv_GFLIPIO_IOCtl` 的 switch 提取）

`_MDrv_GFLIPIO_IOCtl`（`0x88eb7a0`）先检查一个全局开关（`[0x9297000+2136] > 0`），再按 `w19` 的命令字分派。关键命令：

| ioctl 命令 | 处理函数 | 地址 | 说明 |
|---|---|---|---|
| `0x80043200` | `_MDrv_GFLIPIO_IOC_Init` | `0x88e948c` | 参数 size=4；per-GOP init |
| `0xC0203202` | `_MDrv_GFLIPIO_IOC_SetFlipInfo` | `0x88e9bc0` | size=0x20；入队翻转 |
| `0xC018320C` | `_MDrv_GFLIPIO_IOC_SetGwinInfo` | `0x88ead28` | size=0x18；只写影子表 |
| `0xC028320F` | `_MDrv_GFLIPIO_IOC_Set3DFlipInfo` | `0x88e95c4` | size=0x28；3D/多地址翻转 |
| `0xC00C320B` | `_MDrv_GFLIPIO_IOC_ClearFlipQueue` | `0x88eac40` | 清翻转队列 |
| `0xC0C1321D` | `_MDrv_GFLIPIO_IOC_CSC_Calc` | `0x88eb550` | CSC 系数计算，返回用户 |
| `0xC0203206` | `_MDrv_GFLIPIO_IOC_SetPixelIDAddr` | `0x88e9edc` | 像素 ID 地址 |
| `0xC0023204` | `_MDrv_GFLIPIO_IOC_GetDWinIntInfo` | `0x88ea9f8` | 读 DWin 中断信息 |
| `0xC001321C` | `_MDrv_GFLIPIO_IOC_HDRCentralInfo` | `0x88eb020` | HDR 信息 |
| `0xC0033208` | `_MDrv_GFLIPIO_IOC_EnableVECapture` | `0x88ea134` | VE capture 使能 |
| `0x80107600` | `_MDrv_GFLIP_VECIO_IOC_VECaptureConfig` | `0x88ea848` | VE capture 配置 |

（其余 `0xC0xx` 命令走 `0x88ebadc` 的 “not support” 日志；上表只列与窗口/翻转/格式相关的关键项。**[K]**）

### 3.2 `SetGwinInfo`：只写 24 字节影子表

**用户结构**：`_MDrv_GFLIPIO_IOC_SetGwinInfo`（`0x88ead28`）把 0x18 字节的结构分三段拷贝到栈缓冲区 `x29+0x60`（8 + 0xA + 4 = 0x16 有效字节；`+0x12..+0x13` 为填充），再整块复制到 `x29+0x40` 后调用 `_MDrv_GFLIP_SetGwinInfo`。校验：
- `struct+16`（gop）`<= 2`；
- `struct+17`（win）`<= 1`；
- 否则返回 `0xE`（EFAULT）。
- 通过后 `0x88eae9c` 调 `_MDrv_GFLIP_SetGwinInfo`，返回非零则 ioctl 返回 0。**[K]**

**内核影子表**：`_MDrv_GFLIP_SetGwinInfo`（`0x88ebe1c`）：
- `idx1 = byte[struct+16]`，`idx2 = byte[struct+17]`；
- 偏移 = `48*idx1 + 24*idx2`（`idx1` 为 GOP，`idx2` 为 win；与参考头 `MAX_GOP0_GWIN=2/MAX_GOP1_GWIN=2/MAX_GOP2_GWIN=1` 一致）；
- 表基址 `0xffffff800946bd00`（`0x946bcf8 + 0x8`，由 `adrp 0x946b000` + `add #0xcf8` + `add #8` 计算）；
- 写入 24 字节：`u64 addr`（来自用户结构 +0/+4，即用户 `info+8/+12`）、四个 `u16`（用户结构 +8/+10/+12/+14）、`u8 gop`（+16）、`u8 win`（+17）、`u32`（+20，用户态由 format 查表得到）。**[K]**

**读回**：`MDrv_GFLIP_GetGwinInfo`（`0x88ebeb8`）从同一表读 24 字节。Image 内没有直接 `bl` 到它；它是全局符号，使用方式未确认（未在 §5.6 的导出表中看到它）。**[K][I]**

**关键结论**：
- `_MDrv_GFLIP_SetGwinInfo` **没有**任何 GOP 寄存器写指令；没有调用 `MHal_GFLIP_WriteGopReg`/`MHal_GFLIP_SetFlipToGop`；没有调用 `_HAL_GOP_SetGwinInfo`（`0x88f3984`）或 `_MDrv_GOP_SetGwinInfo`（`0x88f2b68`）。**[K]**
- 这张 24 字节表只被 Set/GetGwinInfo 访问；翻转 worker 用的是另一张 40 字节环形队列（见 §3.3）。**[K]**
- 因此 `SetGwinInfo` 不是窗口格式/地址的写入路径；它只是 GFLIP 的记录/查询影子表。**[K]**

### 3.3 `SetFlipInfo` → 环形队列 → `SetFlipToGop`

**用户结构**：`_MDrv_GFLIPIO_IOC_SetFlipInfo`（`0x88e9bc0`）从用户拷贝 0x20 字节，调用：

```
_MDrv_GFLIP_SetFlipInfo(gop = struct+0,
                        win = struct+4,
                        addr = (u64)(struct+8),
                        sub  = 0,
                        force = struct+16,
                        out0 = &struct+20,
                        out1 = &struct+24)
```

随后把 `out0/out1` 写回用户。**[K]**

**队列**：`_MDrv_GFLIP_SetFlipInfo`（`0x88ed468`）把 `addr`/`sub` 写入 `0xffffff800946bdd0`（`0x946bcf8 + 0xd8`）的环形队列：
- 每 GOP stride `0x500`，每 window stride `0x280`，每条目 `0x28`，每 window 16 条；
- 条目：`+0x00 u64 main_addr`（`0x88ed5b0` 的 `str x22,[x10,x3]`）、`+0x08 u64 sub_addr`（`0x88ed5c8`）、`+0x10 u32`、`+0x14 u8 flag`、`+0x18 u32`。
- 该函数还会等待/定时，不直接写 GOP 窗口寄存器；它不在 `0x88ed468` 内调用 `MHal_GFLIP_SetFlipToGop`（已核对无 `bl 0x88f13dc`）。**[K]**

**worker**：`_MDrv_GFLIP_FlipBufWithTimer`（`0x88ec65c`）遍历 GOP/window/队列条目，在 `0x88ec7a4` 调 `MHal_GFLIP_SetFlipToGop(gop, win, main, sub, force)`；在 `0x88ec940` 调 `MHal_GFLIP_SetTLBFlipToGop`（TLB 路径）。**[K]**

**导出包装**：`MDrv_GFLIP_SetFlipToGop`（`0x88ee560`）：
- 若每 GOP 的 flag `0x946ccd8+gop` != 1：直接 `MHal_GFLIP_SetFlipToGop(gop, win, user_main, user_sub, force)`；
- 若 flag == 1：从环形队列取地址，做 `>>12`/`>>3` 的 TLB 地址转换，先 `MHal_GFLIP_SetTLBFlipToGop`，再 `MHal_GFLIP_SetFlipToGop`。
- 两条都只写地址/银行选择，不写 format/CSC。**[K]**

### 3.4 GFLIP 实际写的寄存器

`MHal_GFLIP_WriteGopReg` 的 RIU 公式（参考头 + 反汇编一致）：

```
RIU_MAP = mstar_pm_base + 0x200000
GOP_REG(addr, bank) = RIU[(addr<<1) + 0x20200 + (bank<<8)]
```

`MHal_GFLIP_SetFlipToGop`（`0x88f13dc`）写：

| 寄存器（参考名） | GOP0 win0 物理地址 | 写值/说明 |
|---|---|---|
| `REG_GOP_DRAM_RBLK_STR_L(win)` | `0x1F240604 + 0x80*win + 0x600*gop` | `addr & 0xFFFF` |
| `REG_GOP_DRAM_RBLK_STR_H(win)` | `0x1F240608 + 0x80*win + 0x600*gop` | `(addr>>16) & 0xFFFF` |
| `REG_GOP_DRAM_RBLK_STR_EX(win)` | `0x1F24060C + 0x80*win + 0x600*gop` | `(addr>>32) & 0x3`（mask `0xC000`） |
| `REG_GOP_3DOSD_SUB_RBLK_L(win)` | `0x1F240678 + 0x80*win + 0x600*gop` | `sub & 0xFFFF`（sub != 0 时） |
| `REG_GOP_3DOSD_SUB_RBLK_H(win)` | `0x1F24067C + 0x80*win + 0x600*gop` | `(sub>>16) & 0xFFFF` |
| `REG_GOP_3DOSD_SUB_RBLK_EX(win)` | `0x1F240674 + 0x80*win + 0x600*gop` | `(sub>>32) & 0x3` |
| `REG_GOP_BANK_SEL` | `0x1F2405FC + 0x600*gop` | `GOP_FWR` bit9 脉冲，或 `MHal_GFLIP_Fire` 的 bank 位 |

`MHal_GFLIP_SetTLBFlipToGop`（`0x88f1660`）另写 GOP bank 2 的 `REG_GOP_TLB_MAIN_ADDR_L/H`（`0x1F240960/962 + 0x600*gop`）、`REG_GOP_TLB_SUB_ADDR_L/H`（`0x1F240964/966 + 0x600*gop`），并写 `W_RBLK`。**[K]**

其他 GFLIP 调用点：
- `MDrv_GFLIP_Suspend`（`0x88ef270`）/`Resume`（`0x88ef5b0`）：保存/恢复 `REG_GOP_4G_PALCTRL`（`0x05`）、`REG_GOP_4G_OLDADDR`（`0x3B`），读 `PALDATA`（`0x03/0x04`）；不是窗口格式/CSC。
- `MHal_GFLIP_IntEnable`：写 `REG_GOP_INT`（`0x08`，GOP0 `0x1F240420`）。
- `MHal_GFLIP_ClearDWINIRQ` 等：中断寄存器。
- `_MDrv_GFLIP_CSC_Calc`：只把 CSC 系数算到调用者缓冲区；`_MDrv_GFLIPIO_IOC_CSC_Calc` 把 0xC1 字节结果拷回用户。**不写 `0x1F240880` CSC 控制字，也不写 CSC 矩阵。** **[K]**

### 3.5 与 `_HAL_GOP_SetGwinInfo` 的关系

- `_HAL_GOP_SetGwinInfo`（`0x88f3984`）才是写 `W_CTRL0`（format）、`W_RBLK`（地址）、`HSTR/HEND/VSTR/VEND`、`PITCH`、`SIZE`、`CSC` bit4 的函数。02 §5.4 已逐寄存器列出。
- 在 Image 中：
  - `_HAL_GOP_SetGwinInfo` 的唯一直接调用者是 `_MDrv_GOP_SetGwinInfo`（`0x88f2ba8`）；
  - `_MDrv_GOP_SetGwinInfo` 的唯一直接调用者是 `_fb_gwin_update`（`0x88f2850`）；
  - `_fb_gwin_update` 只在 built-in `mstar_fb` 的 `pan_display` recovery 前缀门控通过时执行（02 §5.4/§5.5）。
- GFLIP 代码中没有任何 `bl 0x88f3984` 或 `bl 0x88f2b68`；也没有 `_MDrv_GFLIP_SetGwinInfo` → `_MDrv_GOP_SetGwinInfo` 的调用。**[K]**
- 因此 **GFLIP 不依赖 `_HAL_GOP_SetGwinInfo`，也不走 built-in fb0 的窗口配置路径**。GFLIP 的 `SetGwinInfo` 与 GOP 的 `SetGwinInfo` 只是名字相似，实际是两套表/两套函数。**[K]**

> 限制：`_HAL_GOP_SetGwinInfo`/`_MDrv_GOP_SetGwinInfo` 可能通过标准 `EXPORT_SYMBOL` 被外部 `.ko` 调用；本报告未逐项核对 ksymtab。若存在，那是 GFLIP 之外的路径，不影响“GFLIP 自身不调用它”的结论。

### 3.6 GFLIP 是否能写 format5 / CSC0x30 / blending / alpha

| 运行态可见项 | 运行值（快照） | GFLIP 能否写 | 依据 |
|---|---|---|---|
| `W_CTRL0` format5 / enable / blending | `0x1F240600 = 0x4051` | **不能** | GFLIP flip/init/IRQ/suspend 路径均不写 `W_CTRL0`；`SetGwinInfo` 只写影子表 |
| `W_RBLK` 动态地址 | `0x1F240604=0x4000`, `0x1F240608=0x3024` → `0x30244000` | **能** | `MHal_GFLIP_SetFlipToGop` 写 `RBLK_L/H/EX` |
| `W_SIZE` / `W_ALPHA` | `0x7E9000` / `0x80FF` | **不能** | GFLIP 不写 `SIZE`/`ALPHA` |
| `CSC` 控制字 | `0x1F240880 = 0x30` | **不能** | GFLIP 只计算系数，不写控制字；`CSC_Calc` 无 GOP 寄存器写 |
| `GOP_MUX` | `0x1F2405F8 = 0x81` | **不能** | `MHAL_GFLIP_SetOpmuxInfo` 是 stub；GFLIP 不写 GOP_MUX |
| `HEND/VEND/PITCH` | `0x780/0x438/0x780` | **不能** | GFLIP 不写窗口几何 |
| `W_ALPHA` / blending | `0x80FF` / bit14 | **不能** | GFLIP 不写 |

**结论**：GFLIP 的 kernel 路径是 **W_RBLK/SUB_RBLK/TLB 地址的写者**，不是完整窗口配置的写者。**[K]**

---

## 4. 与运行态可见 GOP0 window 的关系

### 4.1 运行态值（`android-gop-dump.txt`，快照）

- GOP0 global `0x1F240400 = 0x4018`；GOP0 win0 `0x1F240600 = 0x4051`（format5 + enable + blending）。
- `0x1F240604 = 0x4000`（W_RBLK_L），`0x1F240608 = 0x3024`（W_RBLK_H）→ 按 48 位打包推断 `W_RBLK = 0x30244000`。`0x1F24060C`（EX）未抓取；若 EX≠0 则地址高 2 位不同。**[R]**
- `0x1F240614 = 0x780`（HEND）、`0x1F240620 = 0x438`（VEND）、`0x1F240624 = 0x780`（PITCH）、`0x1F240640/644 = 0x9000/0x7E`（SIZE=0x7E9000）、`0x1F240628 = 0x80FF`（ALPHA）。**[R]**
- `0x1F240880 = 0x30`（CSC 控制字）；GOP1/GOP2 win0 `0x1F240C00 = 0x60`、`0x1F241200 = 0x60`（disabled）。**[R]**
- 历史两次读：`0x2F100000` 与 `0x30244000`（`confirmed-facts.md` §13；该节窗口步距 `0x40` 已被 07-audit 纠正为 `0x80`）。**[R]**

### 4.2 GFLIP 能解释的部分

`MHal_GFLIP_SetFlipToGop` 对 `addr=0x30244000` 会写：

- `W_RBLK_L = 0x4000`
- `W_RBLK_H = 0x3024`
- `W_RBLK_EX = 0`

这与运行态 `0x1F240604/608` 完全一致；`0x2F100000` 会写 `0x0000/0x2F10`，也符合 GFLIP 的打包。**因此 GFLIP 是这两个地址变化的合法、机制上自洽的写者。** **[K][R][I]**

### 4.3 GFLIP 不能解释的部分

- `0x1F240600=0x4051`（format5/enable/blending）不是 GFLIP 写的（§3.6）。
- `0x1F240880=0x30` 不是 GFLIP 写的；GFLIP 的 CSC 只算系数，不写控制字。
- `0x1F240614/620/624/640/644/628`（几何、SIZE、ALPHA）不是 GFLIP 写的。
- 因此 **GFLIP 不能单独解释“normal 可见 GOP0 win0 的完整窗口状态”**；它最多解释 `W_RBLK` 的动态地址。可见窗口的 format/CSC/几何仍必须由另一条路径提供。**[K][I]**

### 4.4 0x30244000 / 0x2F100000 与内存区

| 区域 | 基址/大小 | 与 `0x30244000` / `0x2F100000` 的关系 |
|---|---|---|
| `MI_AN_FBDEV_GOP_BUF` | `0x2F100000` / `0x1E00000`（`0x2F100000..0x30F00000`） | `0x2F100000` 是基址；`0x30244000` 落在区间内 |
| `MI_AN_HWC_GOP_BUF` | `0x28F3A000` / `0x1800000`（`0x28F3A000..0x3073A000`） | `0x30244000` 也落在区间内 |
| `MI_GOP_GWIN_RB` | `0x2D100000` / `0x1000000` | 不是 `0x30244000`；`recovery_fbaddr=0x2D100000` |
| `MI_AN_RECOVERY_BUF` | `0x2D100000` / `0x2000000` | 覆盖 `0x2D100000..0x2F100000`；与 `0x30244000` 无关 |
| `MI_BOOTLOGO_BUF` | `0x24E00000` / `0x1000000` | 不是可见窗口地址 |
| `MI_AN_FBDEV_GOP_BUF` 与 `MI_AN_HWC_GOP_BUF` 重叠 | — | `0x30244000` 同时落在两个静态区间内，**静态上不能据此判定分配者** |

- `0x30244000` 不是 built-in fb0 的 `0x2D100000`，不是 bootlogo 的 `0x24E00000`，也不是 recovery fbaddr；因此**可见窗口不是 built-in fb0/bootlogo/recovery 缓冲**。**[R][C]**
- `0x30244000` 同时落在 `MI_AN_FBDEV_GOP_BUF` 与 `MI_AN_HWC_GOP_BUF` 的静态区间内；它也可能来自 `directfb_frame1` 动态堆或 ION/gralloc。**静态不能确定分配者。** **[R][?]**

### 4.5 与 MI_OSD/HWC 的关系

- MI_OSD 的 `LayerCreate`/`WindowCreate`/`SetWinInfo`/`WindowReSize` 会通过 `MApi_GOP_*` 写窗口格式/地址/几何（00 §4.4、06 §3）。这是可见窗口 format/CSC/几何的主要候选。
- GFLIP 的 `W_RBLK` 写路径与 MI_OSD 的 `MApi_GOP_GWIN_SetWinInfo` 是**两条不同的 API**：前者是 `MDrv_GOP_SwitchGWIN2Addr`/GOP switch-by-address，后者是 `MApi_GOP_GWIN_SetWinInfo` → `UtopiaIoctl`。
- 但 libutopia 的 `GOP_SwitchByAddr` 也由 `GOPIoctl` 调用，`GOPIoctl` 是 libutopia 的 GOP 命令分发器；因此 MI_OSD/HWC 若使用 GOP switch-by-address，也会触发 GFLIP。**两者不是互斥的：MI_OSD 可能先用 `SetWinInfo` 建窗口（format/几何），再用 GFLIP/switch 做每帧地址翻转。** **[U][I]**
- 这与运行态完全一致：窗口的 format/几何是 MI_OSD/HWC 一侧配置的；`W_RBLK` 的逐帧变化可由 GFLIP 一侧完成。**但“哪条路径实际写了 0x30244000”仍未动态确认。** **[I][?]**

### 4.6 小结

- **已确认**：GFLIP 能写 `W_RBLK`/`SUB_RBLK`/TLB；不能写 format/CSC/几何/alpha/blending。
- **强推断**：可见 GOP0 win0 的 `W_RBLK` 动态变化与 GFLIP 的机制一致；GFLIP 是合法候选写者之一。
- **未确认**：`0x30244000` 这一次具体是由 GFLIP kernel 驱动、libutopia 直接 MMIO、还是 MI_OSD/GOP 内核路径写入；需要 ftrace/lsof/寄存器相关性测试。

---

## 5. 用户态谁使用 `/dev/gflip`

### 5.1 libutopia：打开与 ioctl

`libutopia.so`（md5 `ba4c29b0…`）是 Android 用户态低层实现，导出 `MApi_GOP_*`/`MDrv_GOP_*`/`HAL_GOP_*`。与 GFLIP 直接相关的函数：

| 用户态符号 | 地址 | 作用 |
|---|---|---|
| `MDrv_GOP_GFLIP_Init` | `0x308468` | 打开 `/dev/gflip`；mode=1 时 ioctl `0x80043200` |
| `MDrv_GOP_GFLIP_DeInit` | `0x308578` | 关闭 fd |
| `MDrv_GOP_GFLIP_SetGwinInfo` | `0x308e70` | ioctl `0xC018320C` |
| `MDrv_GOP_GFLIP_SetFlipInfo` | `0x308988` | ioctl `0xC0203202`/`0xC028320F`；或直接 MMIO |
| `MDrv_GOP_GFLIP_GetDWinIntInfo` | `0x309010` | 读 DWin 中断信息 |
| `MDrv_GOP_GFLIP_ClearFlipQueue` | `0x30909c` | ioctl `0xC00C320B` |
| `MDrv_GOP_GFLIP_CSC_Tuning` | `0x309208` | CSC 系数 |
| `GOPIoctl` | `0x1e33b8` | GOP 命令分发 |
| `Ioctl_GFlip_SwitchGwin` | `0x1e16d0` | 调 `GOP_SwitchByAddr`/`GOP_SwitchByFBID` |
| `MDrv_GOP_SwitchGWIN2Addr` | `0x3128ac` | 计算 GOP/win 后调 GFLIP `SetFlipInfo` |
| `MDrv_GOP_GWIN_SendGwinInfo2Flip` | `0x312a50` | 计算 GOP/win 后调 GFLIP `SetGwinInfo` |
| `MDrv_GOP_PerClientInit` | `0x30ae58` | 调 `MDrv_GOP_GFLIP_Init` |

**打开 `/dev/gflip` 的证据**：`MDrv_GOP_GFLIP_Init`（`0x308468`）在 `0x3084c0`/`0x308510` 用 PC 相对字面量加载 `0x752071`（`/dev/gflip`），`__open_2(path, O_RDWR)`；fd 存到 `ctx+0x1b28`（`0x3084d4`/`0x308524`）。mode==1 时 `0x3084dc` 发 ioctl `0x80043200`；mode!=1 时 `0x30852c` 调 `MHal_GOP_GFLIP_IntEnable`（不通过 kernel ioctl）。**两种 mode 都会打开 `/dev/gflip`**，所以 fd 存在不等于 kernel flip ioctl 被使用。**[U][K]**

**ioctl 结构**（用户态 `MDrv_GOP_GFLIP_SetGwinInfo`，`0x308e70`）：

- 栈上 24 字节：`+0x00 u64`（来自 `info+8/+12`）、`+0x08 u16`（`info+4`）、`+0x0A u16`（`info+0`）、`+0x0C u16`（`info+16`）、`+0x0E u16`（`info+18`）、`+0x10 u8 gop`、`+0x11 u8 win`、`+0x14 u32`（format 查表结果）。
- 校验 `format` 在 `4..31` 且位图 `0x08003d7d` 命中；否则不发送。
- 发 ioctl `0xC018320C`（`0x308f20`）。**[U]**

**ioctl 结构**（用户态 `MDrv_GOP_GFLIP_SetFlipInfo`，`0x308988`）：

- 32 字节：`+0 u32 gop`、`+4 u32 win`、`+8 u64 addr`、`+16 u32 flag`、`+20/24` 输出字段。
- 若某个配置字节（`ctx+0xa0e`）为 0，走 `0xC028320F`（3D/multi）；否则走 `0xC0203202`。**[U]**
- 若每 GOP mode 字节 `ctx+gop+0x1b25` == 1，走 ioctl；否则走直接 MMIO（`HAL_GOP_Write16Reg`/`Write32Reg`，`0x308b18`/`0x308b88` 等）。**[U]**

### 5.2 libutopia 的 GOP switch 已接到 GFLIP

- `GOP_SwitchByAddr`（`0x1d20dc`）在 `0x1d2494` 调 `MDrv_GOP_SwitchGWIN2Addr`；`GOP_SwitchByFBID`（`0x1d2588`）在 `0x1d2880` 调同一函数。
- `MDrv_GOP_SwitchGWIN2Addr`（`0x3128ac`）计算 `gop`/`win` 后，在 `0x312a34` 调 `MDrv_GOP_GFLIP_SetFlipInfo`。
- `GOPIoctl`（`0x1e33b8`）在 `0x1e451c`/`0x1e4558` 调 `GOP_SwitchByFBID`/`GOP_SwitchByAddr`；`Ioctl_GFlip_SwitchGwin`（`0x1e16d0`）也调这两个函数。
- 结论：**libutopia 的 GOP switch-by-address/FBID 路径已经把 W_RBLK 写入委托给 GFLIP 模块**（在 mode=1 时是 kernel `/dev/gflip`，在 mode!=1 时是直接 MMIO）。**[U]**

### 5.3 libmi3 / libimgdisp

- `libmi3.so`：无 `/dev/gflip` 字符串；无 `GFLIP`/`MDrv_GOP_GFLIP_*` 导入；NEEDED 含 `libutopia`。它主要用 `/dev/mik!osd`/`/dev/mik!disp` 调 `MI_OSD_*`。**[U]**
- `libimgdisp.so`：无 `/dev/gflip` 字符串；无 GFLIP 导入；NEEDED 含 `libutopia`、`libmi3`；导入 `MApi_GOP_GWIN_SetWinInfo`、`MApi_GOP_GWIN_SetBlending`、`MApi_GOP_GWIN_SetGOPDst`、`MApi_GOP_GWIN_GetWinInfo`、`MApi_GOP_InitByGOP` 等。**[U]**
- 因此 libmi3/libimgdisp **不直接**使用 `/dev/gflip`；它们通过 `MApi_GOP_GWIN_*` 配置窗口，通过 libutopia 的 GOP API 间接触发 GFLIP（如果调用到 switch-by-address）。**[U][I]**

### 5.4 HWC 真实实现缺失

- 已取得的 `mstar.hardware.hwcomposer.composer@2.3.so` 只是 HIDL 接口/传输层（NEEDED 仅 HIDL/graphics 库，不含 libmi3/libutopia/libimgdisp）；不能证明 HWC 是否用 GFLIP。**[U]**
- `vendor.hwcomposer-2-3` 可执行文件、service rc、`/system/etc/hwcomposer13.ini` 未取得。**谁调用 `MDrv_GOP_GFLIP_Init`/`SetFlipInfo` 仍未确认。** **[?]**
- `init.fusion.rc` 在 `on pre-bspko` 启动 `vendor.hwcomposer-2-3`、`surfaceflinger`、`bootvideo`；`bootvideo`/HWC 都可能持有 GOP/GFLIP fd，但没有证据。**[C][?]**

### 5.5 `restorecon /dev/gflip` 说明什么

- 位置：`on early-boot`，在 `insmod mstar_fbdev_mi.ko`/`dtv_driver.ko`/`devnode.ko` 之后（`init.fusion.rc.orig` 第 84–112 行）。
- 只做 SELinux 标签恢复；没有 `mknod`。节点由 built-in GFLIP 的 `device_create` 产生（§2.2）。**[C][K]**
- 它说明系统预期 `/dev/gflip` 在 early-boot 已存在，供 vendor 进程访问；**不说明任何进程实际打开或使用它**。**[C]**

### 5.6 导出符号表（第二入口）

Android Image 在 `0xffffff8008fab790` 附近有一张 `{function, name}` 表，包含：

- `_MDrv_GFLIPIO_EnableVECapture` / `_MDrv_GFLIPIO_Init` / `_MDrv_GFLIPIO_SetIRQ`
- `_MDrv_GFLIP_CSC_Calc` / `_MDrv_GFLIP_ClearFlipQueue` / `_MDrv_GFLIP_GetDWinIntInfo`
- `_MDrv_GFLIP_HDRCentralInfo` / `_MDrv_GFLIP_RestoreFromVsyncLimitation`
- `_MDrv_GFLIP_SDR2HDRInfo` / `_MDrv_GFLIP_SetFlipInfo` / `_MDrv_GFLIP_SetGPIO3DPin`
- `_MDrv_GFLIP_SetGwinInfo` / `_MDrv_GFLIP_SetMultiFlipInfo` / `_MDrv_GFLIP_SetTLBMultiFlipInfo`

表头还有 `"UTOPIA_MODE"`、`"Utopia2K_resource_collection_Register"`。这说明 GFLIP 函数**除 `/dev/gflip` 外，还可能通过 utopia/MStar 导出表被内核模块/utopia 机制按名调用**。该表的消费者未在 Image 内直接引用到（`0x8fab790` 本身无直接指针引用），本报告未确认其使用方式。**[K][I][?]**

---

## 6. GFLIP 的缓冲区/内存

### 6.1 无内核分配、无 mmap

- fops 的 `mmap` 槽为 0（§2.2）；GFLIP 没有 `read`/`write`/`mmap` 来分配或映射缓冲区。**[K]**
- 翻转地址来自用户态 `SetFlipInfo` 的 `u64 addr`（`struct+8`），或来自 GFLIP 内部环形队列（由同一个 ioctl 写入）。GFLIP 的翻转路径不调用 `dma_alloc`/`ion`/`alloc_pages` 等分配器（反汇编中未见）；`_MDrv_GFLIP_CSC_Calc` 会临时分配 CSC 系数计算缓冲区（`kmem_cache_alloc_trace`），与 GOP 翻转缓冲无关。**[K]**
- `SetGwinInfo` 的 24 字节影子表里也有一个 `u64 addr`（用户 `info+8/+12`），但**翻转 worker 不读这张表**；翻转 worker 读的是 40 字节环形队列（`0x946bdd0`）。所以“SetGwinInfo 的地址”不是“翻转地址”。**[K]**
- 内核侧没有对 `SetFlipInfo` 地址做范围/对齐/大小校验（反汇编未见与内存区边界比较）；GFLIP 只是把地址写入 GOP。`SetGwinInfo` 的用户态会校验 format，但不校验地址。**[K][U]**

### 6.2 地址打包与运行态匹配

GFLIP 把 48 位物理地址拆成：

```
L  = addr & 0xFFFF
H  = (addr >> 16) & 0xFFFF
EX = (addr >> 32) & 0x3
```

写入 `W_RBLK_L/H/EX`（以及 `SUB_RBLK`）。运行态 `0x1F240604=0x4000`、`0x1F240608=0x3024` → `0x30244000`（假设 EX=0）。这与 GFLIP 的打包完全一致。**[K][R]**

### 6.3 与 bootargs / recovery_fbaddr / MI_GOP_GWIN_RB / MI_BOOTLOGO_BUF 的关系

| 配置/区域 | 值 | 与 GFLIP 缓冲区的关系 |
|---|---|---|
| `bootargs`/`recovery_fbaddr` | `0x2D100000` | built-in fb0 的 `smem_start`；GFLIP 不读这个变量，也不要求缓冲区是它 |
| `MI_GOP_GWIN_RB` | `0x2D100000` / `0x1000000` | built-in fb0 的 ring buffer；不是 `0x30244000` |
| `MI_BOOTLOGO_BUF` | `0x24E00000` / `0x1000000` | bootlogo 缓冲；不是可见窗口地址 |
| `MI_AN_FBDEV_GOP_BUF` | `0x2F100000` / `0x1E00000` | 静态区间包含 `0x30244000` |
| `MI_AN_HWC_GOP_BUF` | `0x28F3A000` / `0x1800000` | 静态区间也包含 `0x30244000` |
| `directfb_frame1` | 动态堆，最大 `0x1200000` | 可能来源；未确认 |

- GFLIP **不解析** `bootargs`/`recovery_fbaddr`/`MI_*`；它只接受用户态传入的物理地址。缓冲区属于谁（HWC/gralloc/ION/directfb/静态 MI 区）由用户态决定。**[K][U]**
- 可见窗口 `0x30244000` 与 built-in fb0/bootlogo/recovery 缓冲不同，说明它来自另一套用户态/驱动路径；但这不能区分 GFLIP、MI_OSD 或直接 MMIO。**[R][I]**

### 6.4 对齐/大小

- `MHal_GFLIP_SetFlipToGop` 直接写 `L/H/EX`，没有对齐检查；地址按 16 位半字打包。**[K]**
- TLB 路径（`MHal_GFLIP_SetTLBFlipToGop`）使用 `>>12` 的页地址和 `>>3` 的 8 字节单位（参考头 `GOP_TLB_PAGE_SIZE=0x1000`、`ADDRESSING_8BYTE_UNIT=8`）。**[K]**
- 运行态 `0x30244000` 是 `0x4000` 对齐，满足常见对齐；但这不是 GFLIP 强制的结果。**[R]**
- GFLIP 不写 `W_SIZE`；缓冲大小由窗口配置（另一条路径）决定。**[K]**

---

## 7. 已确认 / 强推断 / 未确认

### 7.1 已确认（静态）

1. Android Image 内置 GFLIP 驱动；`_MDrv_GFLIPIO_ModuleInit` 注册 `/dev/gflip`；probe 是空操作。**[K]**
2. `/dev/gflip` 是 char 设备（class `gflip`、chrdev `GFLIP`、device `gflip`），fops 无 mmap；open/ioctl/release 存在。**[K]**
3. `_MDrv_GFLIP_SetGwinInfo` 只写 24 字节影子表（基址 `0x946bd00`，`48*gop+24*win`）；不写 GOP 寄存器，不调用 `_HAL_GOP_SetGwinInfo`。**[K]**
4. `_MDrv_GFLIPIO_IOC_SetFlipInfo` → `_MDrv_GFLIP_SetFlipInfo` → 环形队列（`0x946bdd0`）→ `_MDrv_GFLIP_FlipBufWithTimer` → `MHal_GFLIP_SetFlipToGop`。**[K]**
5. `MHal_GFLIP_SetFlipToGop` 写 `W_RBLK_L/H/EX`、`SUB_RBLK_L/H/EX`、`GOP_BANK_SEL`（`GOP_FWR`）；不写 `W_CTRL0`/`CSC`/`ALPHA`/几何。**[K]**
6. `_HAL_GOP_SetGwinInfo` 的 Image 内直接调用链只有 `_fb_gwin_update` → `_MDrv_GOP_SetGwinInfo` → `_HAL_GOP_SetGwinInfo`；GFLIP 不在其中。**[K]**
7. libutopia 的 `MDrv_GOP_GFLIP_Init` 打开 `/dev/gflip`；`MDrv_GOP_GFLIP_SetGwinInfo`/`SetFlipInfo` 发 `0xC018320C`/`0xC0203202`/`0xC028320F`。**[U]**
8. libutopia 的 `GOP_SwitchByAddr`/`GOP_SwitchByFBID`/`GOPIoctl` 会调用 `MDrv_GOP_SwitchGWIN2Addr` → `MDrv_GOP_GFLIP_SetFlipInfo`。**[U]**
9. `libmi3.so`/`libimgdisp.so` 没有 `/dev/gflip` 字符串或 GFLIP 导入；`libimgdisp.so` 导入 `MApi_GOP_GWIN_*`。**[U]**
10. `init.fusion.rc` 在 `on early-boot` 有 `restorecon /dev/gflip`，没有 `mknod`。**[C]**
11. GFLIP 不分配翻转缓冲区、无 mmap；翻转地址来自用户态。**[K]**

### 7.2 强推断

1. GFLIP 是可见 GOP0 win0 `W_RBLK` 动态地址的**合法候选写者**；`0x30244000`/`0x2F100000` 与 GFLIP 的 `L/H` 打包一致。**[I]**
2. libutopia 的 GOP switch 路径（mode=1）在正常 Android 栈中很可能被调用；若 HWC/MI_OSD 使用 switch-by-address，则会走 `/dev/gflip`。**[I]**
3. 可见窗口的 format5/CSC0x30/几何不是 GFLIP 写的；更可能来自用户态 GOP 库（libutopia `MApi_GOP_GWIN_*` → `UtopiaIoctl` 或直接 `HAL_GOP_Write16Reg`）或 MI_OSD/HWC。**[I]**
4. `/dev/gflip` 在 early-boot 已存在（built-in `device_create`），`restorecon` 只是标签。**[I]**

### 7.3 未确认

1. **`0x30244000` 这一次具体由谁写**：GFLIP kernel 驱动 vs libutopia 直接 MMIO vs MI_OSD/GOP 内核路径。**[?]**
2. **正常路径的 per-GOP mode 字节值**：mode=1（kernel `/dev/gflip`）还是 mode!=1（直接 MMIO）。**[?]**
3. **谁调用 `MDrv_GOP_GFLIP_Init`/`MDrv_GOP_GFLIP_SetFlipInfo`**：HWC 真实实现、bootvideo、其他 vendor 进程均未确认。**[?]**
4. **GFLIP 是否被外部 `.ko` 通过 utopia 导出表调用**（`0x8fab790` 表）；消费者未确认。**[?]**
5. **`_HAL_GOP_SetGwinInfo` 是否通过 `EXPORT_SYMBOL` 被外部 `.ko` 调用**；未核对 ksymtab。**[?]**
6. **`0x1F24060C`（W_RBLK_EX）运行值**；未抓取。**[?]**
7. **`MDrv_GOP_GWIN_SendGwinInfo2Flip` 的调用者**；libutopia 内未发现直接调用，可能导出给外部。**[?]**
8. **`SetGwinInfo` 用户结构四个 `u16` 的确切语义**；本报告只给出偏移，未确认是 HStart/HEnd/VStart/VEnd 还是其他几何。**[?]**
9. **Android normal DTB 的 `mstar-gflip` 节点**；提供的 `dtb.img` 是 Linux recovery DTB。**[?]**
10. **`0x30244000` 是否被 Android `memblock`/reserved-memory 保留**；00/07 已列为未确认，本报告不改变。**[?]**

---

## 8. 最小动态验证清单

> 目标：用最少的 ftrace/lsof/寄存器读，区分“GFLIP kernel 写”“libutopia 直接 MMIO”“MI_OSD/GOP 写”，并确认 mode。

| # | 动作 | 预期能闭合 |
|---|---|---|
| 1 | `lsof /dev/gflip`；`ls -l /proc/*/fd 2>/dev/null \| grep gflip` | 哪些进程持有 fd；注意 mode!=1 也会 open，fd 存在不等于 kernel flip |
| 2 | `strace -e ioctl -f -p <hwc/bootvideo>`（或 kernel ioctl tracepoint），过滤 `0xC0203202`/`0xC028320F`/`0xC018320C`/`0x80043200` | 谁在调用 GFLIP ioctl；gop/win/addr 参数 |
| 3 | ftrace/kprobe `_MDrv_GFLIPIO_IOCtl`（`0x88eb7a0`）、`_MDrv_GFLIPIO_IOC_SetFlipInfo`（`0x88e9bc0`）、`_MDrv_GFLIP_SetFlipInfo`（`0x88ed468`）、`MHal_GFLIP_SetFlipToGop`（`0x88f13dc`）、`_MDrv_GFLIP_SetGwinInfo`（`0x88ebe1c`）；打印 `current->comm`、gop/win/addr、调用栈 | 是否真的走到 kernel GFLIP；地址是否 `0x30244000` |
| 4 | 连续读 `0x1F240600/604/608/60C/880`（每帧/vsync）；与 #3 的事件做时间相关性 | 若 W_RBLK 变但无 GFLIP 事件 → 直接 MMIO/其他写者；若有 GFLIP 事件 → kernel GFLIP 写 |
| 5 | 在用户态 trace `MDrv_GOP_SwitchGWIN2Addr`（`0x3128ac`）/`MDrv_GOP_GFLIP_SetFlipInfo`（`0x308988`）/`MDrv_GOP_GFLIP_Init`（`0x308468`），打印 mode 参数 | 正常路径用 mode=1 还是 mode!=1；谁调用 switch |
| 6 | 在用户态 trace `HAL_GOP_Write16Reg`/`HAL_GOP_Write32Reg`（`0x564708`/`0x56536c`） | 直接 MMIO 路径是否在写可见 `W_RBLK` |
| 7 | kprobe `_HAL_GOP_SetGwinInfo`（`0x88f3984`）/`_MDrv_GOP_SetGwinInfo`（`0x88f2b68`） | 正常模式是否调用 built-in fb0 窗口配置（预期不调用；若调用则 format/CSC 来源闭合） |
| 8 | 读 `0x1F24060C`（W_RBLK_EX）与 `0x1F240600/880` 的完整快照 | 补全 48 位地址；确认 format/CSC 的完整值 |
| 9 | 读 `0x946ccd8+gop`（若可读）/ trace `MDrv_GFLIP_SetFlipToGop` 的 flag 分支 | 内部 FB/TLB 分支是否启用 |
| 10 | 取 `vendor.hwcomposer-2-3` 二进制/service rc、`/system/etc/hwcomposer13.ini`；`lsof`/`strace` | 闭合 HWC 是否使用 GFLIP/GOP switch |

**最小判定逻辑**：
- 若 #3 出现 `MHal_GFLIP_SetFlipToGop(gop=0, win=0, addr=0x30244000)` 且 #4 的 `0x1F240604/608` 同步变化 → **GFLIP kernel 驱动是 W_RBLK 写者**。
- 若 #4 变化但 #3 无事件，且 #6 出现 `HAL_GOP_Write16Reg` 写 `W_RBLK` → **libutopia 直接 MMIO**。
- 若 #4 变化但 #3/#6 均无 → **MI_OSD/GOP 内核路径或其他驱动**。
- 若 #7 在 normal 出现 → built-in fb0 路径意外生效（与 recovery 门控结论冲突，需要重新审视）；若 #7 不出现 → format/CSC 来自用户态 GOP 库，需另查 `MApi_GOP_GWIN_SetWinInfo`/`UtopiaIoctl` 的内核侧。

---

## 附录 A. 关键符号地址（Android Image）

| 符号 | 地址 |
|---|---|
| `_MDrv_GFLIPIO_ModuleInit` | `0xffffff80088eb35c` |
| `_MDrv_GFLIPIO_Open` | `0xffffff80088e8dec` |
| `_MDrv_GFLIPIO_Release` | `0xffffff80088e8d44` |
| `_MDrv_GFLIPIO_IOCtl` | `0xffffff80088eb7a0` |
| `_Compat_MDrv_GFLIPIO_IOCtl` | `0xffffff80088e8a14` |
| `_MDrv_GFLIPIO_IOC_Init` | `0xffffff80088e948c` |
| `_MDrv_GFLIPIO_IOC_SetGwinInfo` | `0xffffff80088ead28` |
| `_MDrv_GFLIP_SetGwinInfo` | `0xffffff80088ebe1c` |
| `MDrv_GFLIP_GetGwinInfo` | `0xffffff80088ebeb8` |
| `_MDrv_GFLIPIO_IOC_SetFlipInfo` | `0xffffff80088e9bc0` |
| `_MDrv_GFLIP_SetFlipInfo` | `0xffffff80088ed468` |
| `_MDrv_GFLIP_FlipBufWithTimer` | `0xffffff80088ec65c` |
| `_MDrv_GFLIP_MultiFlipBufWithTimer` | `0xffffff80088ec3c4` |
| `MDrv_GFLIP_SetFlipToGop` | `0xffffff80088ee560` |
| `MHal_GFLIP_SetFlipToGop` | `0xffffff80088f13dc` |
| `MHal_GFLIP_SetTLBFlipToGop` | `0xffffff80088f1660` |
| `MHal_GFLIP_WriteGopReg` | `0xffffff80088f0cfc` |
| `MHal_GFLIP_WriteGopReg.part.1` | `0xffffff80088f0b2c` |
| `MHal_GFLIP_ReadGopReg` | `0xffffff80088f0d60` |
| `MDrv_GFLIP_Init` | `0xffffff80088ee398` |
| `_MDrv_GFLIPIO_Init` | `0xffffff80088e8f80` |
| `_MDrv_GFLIP_CSC_Calc` | `0xffffff80088f00f8` |
| `_MDrv_GFLIPIO_IOC_CSC_Calc` | `0xffffff80088eb550` |
| `_HAL_GOP_SetGwinInfo` | `0xffffff80088f3984` |
| `_MDrv_GOP_SetGwinInfo` | `0xffffff80088f2b68` |
| `_fb_gwin_update` | `0xffffff80088f27a8` |

## 附录 B. 关键 ioctl 命令与结构

| 命令 | 处理函数 | 用户结构大小 | 关键字段 |
|---|---|---|---|
| `0x80043200` | `_MDrv_GFLIPIO_IOC_Init` | 4 | `u32 gop` |
| `0xC018320C` | `_MDrv_GFLIPIO_IOC_SetGwinInfo` | 0x18 | `+0x00 u64 addr`、`+0x08/0x0A/0x0C/0x0E u16`、`+0x10 u8 gop`、`+0x11 u8 win`、`+0x14 u32 fmt` |
| `0xC0203202` | `_MDrv_GFLIPIO_IOC_SetFlipInfo` | 0x20 | `+0 u32 gop`、`+4 u32 win`、`+8 u64 addr`、`+16 u32 flag`、`+20/24 out` |
| `0xC028320F` | `_MDrv_GFLIPIO_IOC_Set3DFlipInfo` | 0x28 | 3D/multi 翻转 |
| `0xC00C320B` | `_MDrv_GFLIPIO_IOC_ClearFlipQueue` | 0x0C | 清队列 |
| `0xC0C1321D` | `_MDrv_GFLIPIO_IOC_CSC_Calc` | 0xC1 | CSC 系数计算 |

> 注：`SetGwinInfo` 的四个 `u16` 语义未确认；这里只列偏移。`SetFlipInfo` 的 `+20/+24` 是输出字段，语义未确认。

## 附录 C. 关键 GOP 寄存器（GOP0 win0）

| 物理地址 | 名称 | 运行态快照 | GFLIP 是否写 |
|---|---|---|---|
| `0x1F240600` | `W_CTRL0` | `0x4051` | 否 |
| `0x1F240604` | `W_RBLK_L` | `0x4000` | **是** |
| `0x1F240608` | `W_RBLK_H` | `0x3024` | **是** |
| `0x1F24060C` | `W_RBLK_EX` | 未抓取 | **是** |
| `0x1F240614` | `HEND` | `0x780` | 否 |
| `0x1F240620` | `VEND` | `0x438` | 否 |
| `0x1F240624` | `PITCH` | `0x780` | 否 |
| `0x1F240628` | `W_ALPHA` | `0x80FF` | 否 |
| `0x1F240640/644` | `W_SIZE_L/H` | `0x9000/0x7E` | 否 |
| `0x1F240674/678/67C` | `3DOSD_SUB_RBLK_EX/L/H` | 未抓取 | **是**（sub 路径） |
| `0x1F240880` | `CSC` 控制字 | `0x30` | 否 |
| `0x1F2405F8` | `GOP_MUX` | `0x81` | 否 |
| `0x1F2405FC` | `GOP_BANK_SEL` | 未抓取 | **是**（FWR/bank 位） |
| `0x1F240420` | `GOP_INT` | `0xba` | **是**（中断） |

## 附录 D. 关键 libutopia 地址

| 符号 | 地址 |
|---|---|
| `MDrv_GOP_GFLIP_Init` | `0x308468` |
| `MDrv_GOP_GFLIP_DeInit` | `0x308578` |
| `MDrv_GOP_GFLIP_SetGwinInfo` | `0x308e70` |
| `MDrv_GOP_GFLIP_SetFlipInfo` | `0x308988` |
| `MDrv_GOP_GFLIP_GetDWinIntInfo` | `0x309010` |
| `MDrv_GOP_GFLIP_ClearFlipQueue` | `0x30909c` |
| `GOPIoctl` | `0x1e33b8` |
| `Ioctl_GFlip_SwitchGwin` | `0x1e16d0` |
| `GOP_SwitchByAddr` | `0x1d20dc` |
| `GOP_SwitchByFBID` | `0x1d2588` |
| `MDrv_GOP_SwitchGWIN2Addr` | `0x3128ac` |
| `MDrv_GOP_GWIN_SendGwinInfo2Flip` | `0x312a50` |
| `MDrv_GOP_PerClientInit` | `0x30ae58` |
| `HAL_GOP_Write16Reg` | `0x564708` |
| `HAL_GOP_Write32Reg` | `0x56536c` |
| `UtopiaOpen` | `0x6f7180` |
| `/dev/gflip` 字符串 | VA `0x752071`（文件 offset `0x74e071`） |

---

## 9. 对既有文档的交叉引用

- **07-audit §8.1**：指出“Android 内置 `MDrv_GFLIP`/`/dev/gflip` 路径没有被 02/06 分析”，并把它列为最大遗漏。本报告确认该路径存在、可写 `W_RBLK`，并给出完整调用链；同时把“GFLIP 极可能”限定为 `W_RBLK`，不包含 format/CSC。
- **07-audit §6.3 第 7 条**：`/dev/gflip` 实际用户未确认。本报告确认 libutopia 的 `MDrv_GOP_GFLIP_Init` 打开它，libutopia 的 GOP switch 路径调用它；但 HWC 真实实现缺失，实际进程仍未确认。
- **02 §5.4**：`MHal_GOP_SetGwinInfo` 仅在 pan_display 门控通过时执行。本报告从调用图确认 `_MDrv_GOP_SetGwinInfo` 的唯一调用者是 `_fb_gwin_update`，因此 GFLIP 不依赖它。
- **06 §2.2**：`libutopia --(/dev/gflip)--> built-in mstar-gflip`。本报告确认该边存在，并补充“双模式”：mode=1 走 `/dev/gflip` ioctl，mode!=1 走直接 MMIO。
- **00 §4.4**：GFLIP 是可见窗口 `W_RBLK` 翻转的候选。本报告确认其机制并给出寄存器级证据；format/CSC 仍不归因于 GFLIP。
- **当前 Linux `mstar-gflip.c`**：其 `mstar_gflip_show` 写 format5、`C_CSC=0x000D`，是当前 Linux recovery 驱动行为；**不能**当作 Android built-in GFLIP 的行为。Android built-in GFLIP 的 flip 路径不写 format/CSC。移植时若要复刻 Android normal，需要另行实现窗口 format/CSC 配置（或走用户态 GOP 库），不能只靠 GFLIP 翻转。

---

## 10. 最终回答（一句话）

**Android 内核内置 GFLIP 路径确实是可见 GOP0 window 的一个写者，但只写 `W_RBLK`/`SUB_RBLK`/TLB 地址（以及 bank/interrupt 控制）；它不是 format5、CSC0x30、alpha、blending、几何的写者。** 它可以通过 libutopia 的 GOP switch API 被触发（mode=1 时走 `/dev/gflip`），但 libutopia 还有一条直接 MMIO 的 mode!=1 路径；HWC 实现缺失，具体运行态写者仍需 ftrace/lsof/寄存器相关性测试确认。
