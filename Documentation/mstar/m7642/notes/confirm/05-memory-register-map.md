# 05 · M7642 显示跨模块内存与寄存器总清单

- 日期：2026-12-23
- 范围：mboot、Android 内核 built-in fbdev、vendor 内核模块、Android 用户态库、Linux 当前构建树（仅参考）、env / bootargs / DTB / tvconfig / MMAP 头、运行态寄存器快照。
- 方法：只做静态确认；板卡不可达，未尝试 adb / 串口 / 网络 / 动态测试。
- 判据：**在板二进制和在板运行态快照为准**；`ref/mstar-mboot`、`kernel_mstar-main`、`ref/m7642-hal`、当前 Linux `mstar-gflip` / `mstar-pnl` 只作机制参考，不作为最终判据。
- 只写本文件及同目录两份 CSV，未修改 `CURRENT.md`、`DISPLAY-MECHANISM-MAP.md`、`DISPLAY-SCAN-STATIC-2026-12-22.md` 或其他代理报告。

配套机器可读清单：

- [`05-register-inventory.csv`](05-register-inventory.csv)：55 条寄存器/字段记录。
- [`05-memory-map.csv`](05-memory-map.csv)：51 条 MMIO 区域、保留内存、缓冲区和配置地址记录。

> 本报告同时复核了 `00-FULL-FLOW-CONFIRMATION.md`、`01-mboot-fullflow.md`、`02-android-kernel-fb0.md`、`04-panel-sc-tcon.md`、`06-fbdev-hwc-userspace.md`、`07-audit.md` 以及更早的 `CURRENT.md` / `DISPLAY-MECHANISM-MAP.md` / `DISPLAY-SCAN-STATIC-2026-12-22.md`。发现的不一致集中列在 §8，不修改原文档。

---

## 0. 结论摘要

### 0.1 实际使用的内存与寄存器坐标系

1. **寄存器物理地址**：显示寄存器窗口以 `mstar_pm_base = 0x1F000000` 为基址，RIU 子窗口为 `+0x200000`，即 **RIU base = `0x1F200000`**。GOP / SC / PNL / XC 的寄存器物理地址都落在 `0x1F200000` 之上（如 GOP0 global `0x1F240400`、OSD enable `0x1F260018`、VOP/Mode1 `0x1F26216C`）。**[B][K][R]**
2. **GOP bank**：每实例 stride `0x600`，实例内 global / window / CSC 三个子 bank 起点相隔 `0x200`。GOP0 global `0x1F240400`、GOP1 `0x1F240A00`、GOP2 `0x1F241000`；GOP0 win0 `0x1F240600`、win1 `0x1F240680`、CSC 矩阵 `0x1F240800`、CSC 控制字 `0x1F240880`。**[R][V]**
3. **GOP 窗口地址字段不是 CPU 总线地址的高位形式**：GOP `W_RBLK` 使用物理 / MIU0 偏移（运行态 `0x30244000`、fb0 `0x2D100000`、bootlogo `0x24E00000`），不是 `physical + 0x40000000` 的总线地址。历史在板实验记录：把窗口地址写成 `0x44E00000` 会挂死整机。**[R]**（历史结论，本轮未重新上板）
4. **MIU**：CPU/总线地址换算为 `bus = physical + 0x40000000`，但 GOP 窗口寄存器里存的是 MIU0 偏移；`fb0` 用户态 mmap 另加 `0x20000000`（运行态 fb0 映射到 `0x4D100000`）。这三个偏移语义不能混用。**[R][S]**
5. **采集器的 ioremap 地址不是物理地址**：`android-gop-dump.txt` 首行 `[gop] RIU 0xefb80000` 和早期快照的 `0xedd80000` 是采集工具映射后的 VA，不是 RIU 物理基址；不能用它反推物理地址。**[R]**

### 0.2 显示内存主坐标

| 逻辑用途 | 物理地址 / 长度 | 说明 |
|---|---|---|
| `MI_BOOTLOGO_BUF` | `0x24E00000` / `0x1000000` | mboot 正常路径 `bootlogo_gopidx=2` → GOP2；16 MiB |
| `MI_GOP_GWIN_RB` | `0x2D100000` / `0x1000000` | GOP GWin ring buffer 静态区段 |
| `MI_AN_RECOVERY_BUF` | `0x2D100000` / `0x2000000` | Android recovery / fb0 区段；完整覆盖上两者和 `MI_LINUX_FBDEV_BUF` |
| `recovery_fbaddr` | `0x2D100000` | Android bootargs 值 |
| built-in fb0 | `0x2D100000` / `0x7E9000` | 1920×1080×4，`line_length=7680` |
| `MI_LINUX_FBDEV_BUF` | `0x2E100000` / `0x1000000` | Linux fbdev 区段 |
| `MI_AN_FBDEV_GOP_BUF` | `0x2F100000` / `0x1E00000` | Android fbdev GOP 区段，`0x10000` 对齐 |
| 运行态可见 GOP0 win0 | `0x30244000`（本次快照） | 逐帧/逐次变化，历史读到 `0x2F100000`；不能硬编码 |
| vendor FBDEV0 | `0x16C` → `directfb_frame1` | 动态 heap，最大 `0x1200000`；不是固定 `MI_GOP_GWIN_RB` |

### 0.3 确认程度一句话

- **已确认**：上述寄存器地址、GOP bank / window stride、运行态快照值、env/MMAP 中给出的固定内存区段、built-in fb0 的 `0x2D100000/0x7E9000`。
- **仅代码参考或未确认**：MIU 寄存器基址、参考头文件中的窗口 `widx<<5` 步距、`GOP_InitPart` 的实际执行、0x16C 动态分配地址、Android normal DTB 的 reserved-memory、TCON 表、Mode1 `0xC0` / CSC `0x30` 的实际写者。

---

## 1. 证据清单

### 1.1 在板二进制与镜像（md5 本轮重算）

| 文件 | md5 | 用途 |
|---|---|---|
| [`mboot-part-full-2026-11-17.bin`](/home/emfox/coding/m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin) | `2db7eb81c0209e18a1b5d15a79bb2cf9` | mboot 分区；文件偏移 → VA：`VA = 0x27400000 + (file_offset - 0x2400)` |
| [`mboot-2026-12-05.asm`](/home/emfox/coding/m7642-attic/artifacts/mboot-2026-12-05.asm) | `9dfb50abb0ab3c3123a7eab6c7407c90` | mboot 反汇编；**asm 地址 = VA + 0x2400**（例如 VA `0x2744F350` 在 asm 中显示为 `0x27451750`） |
| [`android-kernel.bin`](/home/emfox/coding/m7642-build/tmp/android-kernel.bin) | `6c650b9c2ffcfa43d1e11615d1bb286a` | Android 内核 raw Image；符号 VA 前 `0xffffff800...` |
| [`m7642-android-kernel-symbols.txt.gz`](/home/emfox/coding/m7642/Documentation/mstar/m7642/reference/m7642-android-kernel-symbols.txt.gz) | `6c0ca492976757c7b0dadde6f473700d` | 内核符号表 |
| [`utpa2k.ko`](/home/emfox/coding/m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko) | `4a31f2e8f4ea962b89bc63577ab7ac1a` | GOP / XC / PNL 内核 API |
| [`mik.ko`](/home/emfox/coding/m7642/tools/tv/kernel-lab/vendor-modules/modules/mik.ko) | `b359a428e281612cb03f315475581935` | MI_OSD / MI_DISP 内核 API |
| [`xcker.ko`](/home/emfox/coding/m7642/tools/tv/kernel-lab/vendor-modules/modules/xcker.ko) | `1683036713986bdfb3fe61019de197e3` | PNL / SC / XC 路由 |
| [`mstar_fbdev_mi.ko`](/home/emfox/coding/m7642/tools/tv/kernel-lab/vendor-modules/modules/mstar_fbdev_mi.ko) | `5b67f5d94d9b1321064aa878e7e33cd6` | vendor FBDEV0 |
| [`dtv_driver.ko`](/home/emfox/coding/m7642/tools/tv/kernel-lab/vendor-modules/modules/dtv_driver.ko) | `9d7135c07c3732ae7c2702d697a93f48` | MI_OSD 另一调用方（旁证） |
| [`libutopia.so`](/home/emfox/coding/m7642-build/analysis/libutopia.so) | `ba4c29b0401bf87ce5b0e46a078a3af5` | 低层 GOP / utopia 库 |
| [`libmi3.so`](/home/emfox/coding/m7642-build/analysis/libmi3.so) | `b853fefdb41072b8e59d379d8fed2d6d` | MI_OSD / MI_DISP 用户库 |
| [`libimgdisp.so`](/home/emfox/coding/m7642-build/analysis/libimgdisp.so) | `181df4043ef4a01de3be74b37f341dac` | GOP 直写路径 |
| [`mstar.hardware.hwcomposer.composer@2.3.so`](/home/emfox/coding/m7642-build/analysis/android-libs/mstar.hardware.hwcomposer.composer@2.3.so) | `4cba0ed8d25f938583eefb839634dda2` | HIDL 接口 / 传输层，**不是 HWC 实现** |
| [`mstar.hardware.imgdisp@1.0-impl.so`](/home/emfox/coding/m7642-build/analysis/android-libs/mstar.hardware.imgdisp@1.0-impl.so) | `c466ce730d6d64c5a424abbbf58cffbb` | imgdisp HIDL wrapper |
| [`mstar.hardware.mmdisp@1.0-impl.so`](/home/emfox/coding/m7642-build/analysis/android-libs/mstar.hardware.mmdisp@1.0-impl.so) | `7d6ba0537f4b711a4a73df9552770b6d` | mmdisp HIDL wrapper |

### 1.2 运行态 / 静态快照

| 文件 | md5 | 范围 |
|---|---|---|
| [`android-gop-dump.txt`](/home/emfox/coding/m7642-build/analysis/android-gop-dump.txt) | `0a4b3f56424902cb11fdda4101f7c652` | Android normal GOP 窗口 / CSC / global 区 |
| [`display-android-sctg-2026-12-23.txt`](/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-android-sctg-2026-12-23.txt) | 见文件 | Android OSD/SC/VOP 页 + GOP_MUX |
| [`display-android-scmux-2026-12-23.txt`](/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-android-scmux-2026-12-23.txt) | 见文件 | Android SC / XC / GOP clock 页 |
| [`display-android-pnl-2026-12-23.txt`](/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-android-pnl-2026-12-23.txt) | 见文件 | Android PNL MOD / output config |
| [`display-linux-scmux-2026-12-23.txt`](/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-linux-scmux-2026-12-23.txt) | 见文件 | Linux recovery / 无模块对照 |
| [`display-linux-pnl-2026-12-23.txt`](/home/emfox/coding/m7642/Documentation/mstar/m7642/notes/static/display-linux-pnl-2026-12-23.txt) | 见文件 | Linux recovery PNL |

> 注意时间不对齐：mboot 为 2026-11-17、env 为 2026-12-04、Android 寄存器为 2026-12-22/23、Linux 为 2026-12-23。**没有证据证明这些快照来自同一次启动**；跨快照的因果只能标为推断。

### 1.3 配置证据（md5 本轮重算）

| 文件 | md5 | 用途 |
|---|---|---|
| [`env-20261204-233433-primary.bin`](/home/emfox/coding/m7642-build/backups/env-20261204-233433-primary.bin) | `84933171c3a275002d5ae01b65662ef8` | env（与 backup 文件 md5 相同） |
| [`env-20261204-233433-backup.bin`](/home/emfox/coding/m7642-build/backups/env-20261204-233433-backup.bin) | `84933171c3a275002d5ae01b65662ef8` | 同上 |
| [`dtb.img`](/home/emfox/coding/m7642-build/backups/dtb.img) | `b3e1886db49b2299e363bf1f611e7d97` | **Linux recovery DTB**，不是 Android normal DTB |
| [`MMAP_MI.h`](/home/emfox/coding/m7642-build/tmp/tvconfig-extract/config/MMAP_MI.h) | `e82ddb7b9dd720ed873b64f1c7898579` | env `MI_MAP_PATH=config/MMAP_MI.h` 指向的 MMAP 头 |
| [`OsdDefine.ini`](/home/emfox/coding/m7642-build/tmp/tvconfig-extract/config/OSD/OsdDefine.ini) | `38ecb1c8e6a7a9b6dcf7482a7d904eb3` | `[MBOOTLOGO]`、`[FBDEV0]` |
| [`OsdConfig.ini`](/home/emfox/coding/m7642-build/tmp/tvconfig-extract/config/OSD/OsdConfig.ini) | `532727177891cf396b9330a65b7236e8` | OsdConfig GOP_MUX / zorder |
| [`ID108_UD_VB1_8LANE_CSOT_URSA.ini`](/home/emfox/coding/m7642-build/tmp/tvconfig-extract/config/panel/ID108_UD_VB1_8LANE_CSOT_URSA.ini) | `8eed62ab9c8ecdddeab4b3e47da452b9` | 任务给定的面板 ini；按 env 实际面板选择见 00 §7 第 10 条（`Customer_183.ini` / ID183） |

### 1.4 关键函数地址（在板二进制，VA）

| 域 | 函数 | 地址 |
|---|---|---|
| mboot | `MsDrvGOP_Init` / `MsDrvGOP_Show` | `0x2744F350` / `0x2744F6D8` |
| mboot | `MsApiDisplay_Logo` / `showLogo` | `0x27441184` / `0x2740233C` |
| mboot | `panel_pre_init` / PNL 输出配置 helper（旧称 `MsDrv_PNL_Init`，符号名未确认） | `0x2743FC70` / `0x27474B28` |
| mboot | `HAL_GOP_SetGOPEnable2Mode1` | `0x2750DEC8` |
| Android 内核 | `mstar_fb_init` / `mstar_fb_probe` | `0xFFFFFF80090DEDA0` / `0xFFFFFF80090DEA00` |
| Android 内核 | `mstar_fb_pan_display` / `_fb_gwin_update` | `0xFFFFFF80088F2868` / `0xFFFFFF80088F27A8` |
| Android 内核 | `_HAL_GOP_Init` / `_HAL_GOP_SetGwinInfo` | `0xFFFFFF80088F3024` / `0xFFFFFF80088F3984` |
| Android 内核 | `MHal_GRAPHIC_IsInit` / `InitGopPart` | `0xFFFFFF80088F4440` / `0xFFFFFF80088F4614` |
| Android 内核 | `_MDrv_GFLIP_SetGwinInfo` / `MHal_GFLIP_SetFlipToGop` | `0xFFFFFF80088EBE1C` / `0xFFFFFF80088F13DC` |
| vendor | `mik MI_OSD_Init` / `MI_OSD_LayerCreate` / `MI_OSD_WindowCreate` | `0x1818B0` / `0x17F320` / `0x169460` |
| vendor | `utpa2k MApi_GOP_InitByGOP` / `Ioctl_GOP_Init` | `0x36B380` / `0x35A238` |
| vendor | `utpa2k HAL_GOP_GWIN_SetMUX` / `HAL_GOP_SetGOPEnable2SC` | `0x386700` / `0x387918` |
| vendor | `utpa2k HAL_GOP_Write16Reg` / `HAL_GOP_Init` | `0x385598` / `0x385C08` |
| vendor | `utpa2k MApi_GOP_GWIN_SetWinInfo` / `MApi_GOP_GWIN_SwitchGOP` | `0x366AA4` / `0x367E78` |
| vendor | `utpa2k MApi_GOP_GWIN_SetMux` / `MApi_GOP_MIUSel` | `0x367890` / `0x36F808` |
| vendor | `utpa2k MHal_GOP_VOP_Path_Sel` / `MHal_GOP_GWIN_SetColorMatrix` | `0x389D88` / `0x38A928` |
| vendor | `utpa2k Ioctl_GOP_SetProperty` / `MDrv_GOP_SetGOPEnable2Mode1` | `0x35B718` / `0x3769D0` |
| vendor | `mstar_fbdev_mi init_module` / `mstar_FB_InitContext` | `0x840` / `0x3780` |
| userspace | `libmi3 MI_OSD_LayerCreate` / `MI_OSD_WindowCreate` | `0x5A7D1` / `0x5C335` |
| userspace | `libutopia MApi_GOP_GWIN_SetMux` / `HAL_GOP_SetGOPEnable2Mode1` | `0x1C640C` / `0x566758` |
| userspace | `libutopia HAL_GOP_GWIN_SetMUX` / `GOPIoctl` | `0x565CEC` / `0x1E33B8` |

> 上表来自 00 §1.5 与 07 审计，并在本轮对内核符号、utpa2k/mik 符号和 mboot asm 做了抽样复核。`0x367E78` 对应 `MApi_GOP_GWIN_SwitchGOP`；`0x36D040` 对应 `CreateWin_Assign_32FB`（00 §1.5）。

### 1.5 采集值说明

- 运行态快照中，16-bit 寄存器以 32-bit word 的形式出现在每隔 4 字节的地址上（如 `0x1F260018 = 0xF800` 位于 word 地址 `0x1F260018`）。本报告的物理地址按**字节地址**记录，不把 32-bit word 地址换算成 `+0x1A`。
- 部分寄存器是两段 16-bit（`W_RBLK`、`W_SIZE`），本报告在 CSV 中拆成 `_L` / `_H` 两行，并在 `notes` 中给合并值。
- 运行态 dump 进行了非零过滤；**某地址未出现在 dump 中时，不能据此断定其值为 0**。CSV 中未采集的写为 `not in dump` / `not captured`，状态标 `unconfirmed`。

---

## 2. 统一地址坐标系

### 2.1 三层地址

```text
CPU 物理地址 / MIU0 偏移：  0x1F240400、0x24E00000、0x2D100000、0x30244000
MIU 总线地址：              物理 + 0x40000000（历史在板结论）
fb0 用户态 mmap：           物理 + 0x20000000（_mstar_fb_mmap）
```

- 寄存器物理地址由 `mstar_pm_base (0x1F000000) + 0x200000` 的 RIU 窗口给出。
- `W_RBLK` / `W_SIZE` / `fb0.smem_start` 使用第一层（物理 / MIU0 偏移）。
- 不能把 `0x30244000` 改成 `0x50244000` 或 `0x70244000` 再写入 `W_RBLK`。
- `0xefb80000`、`0xedd80000` 是采集工具 ioremap 后的 VA，不是物理地址。**[R]**

### 2.2 GOP bank 地址公式

参考 HAL / mboot 的写法（`ref/m7642-hal` 与 mboot `HAL_GOP_Write16Reg`）：

```text
phys(bank, reg) = 0x1F200000 + 2 * (0x20200 + bank*0x100 + reg*2)
```

其中 `reg` 是 HAL 的寄存器参数（16-bit 寄存器序号）。验证：

- GOP_MUX `reg=0x7E, bank=0`：`0x1F200000 + 2*(0x20200+0xFC) = 0x1F2405F8` ✅
- GOP0 window bank `reg=0, bank=1`：`0x1F200000 + 2*(0x20200+0x100) = 0x1F240600` ✅
- GOP0 CSC bank `reg=0, bank=2`：`0x1F200000 + 2*(0x20200+0x200) = 0x1F240800` ✅

> 该公式的 `off` 参数与 ref HAL 头文件中的 `REG_GOP4G_GWIN_CTRL0(widx) = (0x0000+(widx<<5))` 存在**步距冲突**，见 §2.3。

### 2.3 窗口 stride：`0x80`，不是 `0x40`

在板运行态：

- GOP0 win0 `W_CTRL0` 位于 `0x1F240600`；
- GOP0 win1 `W_CTRL0` 位于 `0x1F240680`（值 `0x0060`，disabled）。

两者相差 `0x80`。`0x1F240640/644` 是 win0 的 `W_SIZE_L/H`（`0x9000/0x007E`，合并 `0x7E9000`），不是 win1 的 CTL。因此：

- **在板确认 stride = 0x80**；
- 旧文档 `confirmed-facts.md:510` 的 `0x40` 是错误；
- ref HAL 头文件 `REG_GOP4G_GWIN_CTRL0(widx) = (0x0000+(widx<<5))` 隐含 `0x40` 字节步距，**不适用于本板的窗口数量/布局**（该头文件可能面向其它 GOP 代次）。本报告只把它当机制参考，窗口地址以在板运行态为准。

### 2.4 GOP 实例能力

在板 `HAL_GOP_GetMaxGwinNumByGOP` 给出 GOP0/1 各 2 个 GWin、GOP2 1 个 GWin。运行态对应：

- GOP0：win0 active（`0x4051`），win1 disabled（`0x0060`）；
- GOP1：win0 disabled（`0x1F240C00 = 0x0060`）；
- GOP2：win0 disabled（`0x1F241200 = 0x0060`）。

所以不能把 GOP1/GOP2 当作本快照的可见 UI 输出。**[R]**

### 2.5 MIU

- 历史在板结论（`CURRENT.md` §六）：`bus = physical + 0x40000000`（`ARM_MIU0_BUS_BASE`），但 GOP 窗口地址字段使用 MIU0 偏移。
- Android 运行态 `W_RBLK = 0x30244000` 落在 `MI_AN_FBDEV_GOP_BUF` 内，值本身就是物理/MIU0 偏移；这从侧面确认了“窗口字段用第一层地址”。**[R][C]**
- MIU0/1/2 的**寄存器基址**（参考头文件）：`MIU0 0x1F202400`、`MIU1 0x1F200C00`、`MIU2 0x1F2C4000`（由 `REG_MIU*_BASE` 推算）。**仅参考，未在板确认**，CSV 中标 `reference_only`。

---

## 3. MMIO 区域与 GOP bank map

### 3.1 MMIO 区域表（完整值见 `05-memory-map.csv`）

| 区域 | 起始物理地址 | 说明 | 证据 |
|---|---:|---|---|
| display register window (`mstar_pm_base`) | `0x1F000000` | RIU 在其 `+0x200000`；区域上限未定 | [K][S][R] |
| RIU base | `0x1F200000` | GOP/SC/PNL/XC 寄存器空间 | [B][R] |
| GOP0 instance | `0x1F240400` | 大小 `0x600`；global/win0/win1/CSC | [R][V] |
| GOP1 instance | `0x1F240A00` | 大小 `0x600` | [R][V] |
| GOP2 instance | `0x1F241000` | 大小 `0x600` | [R][V] |
| SC1 mux/window page | `0x1F201754` / `0x1F205C04` | 两个观测点，非连续 bank | [R] |
| SC window enable page | `0x1F264000` | 观测页 `0x1F264000..7F` | [R] |
| PNL/TCON sub-bank page | `0x1F206000` | 低字节 selector | [R] |
| PNL MOD page | `0x1F206400` | `0x1F206400..5FF` | [R] |
| PNL output config page | `0x1F223C00` | `0x1F223C00..DFF` | [R] |
| XC timing / VOP page | `0x1F262100` | 本次快照 `0x1F262100..17F`，VOP/Mode1 0x1F26216C 在此 | [R] |
| MIU0 register base | `0x1F202400` | 参考头文件，仅参考 | [S] |
| MIU1 register base | `0x1F200C00` | 参考头文件，仅参考 | [S] |
| MIU2 register base | `0x1F2C4000` | 参考头文件，仅参考 | [S] |

> `0x1F201700/704` 的 GOP clock、`0x1F201754` 的 SC1 mux 位于同一 `0x1F2017xx` 段，不能简单按“GOP clock 区”整段处理；它们是独立寄存器。

### 3.2 GOP 实例 bank map

| 对象 | GOP0 | GOP1 | GOP2 | 证据 |
|---|---:|---:|---:|---|
| global base | `0x1F240400` | `0x1F240A00` | `0x1F241000` | [R] |
| win0 base | `0x1F240600` | `0x1F240C00` | `0x1F241200` | [R] |
| win1 base | `0x1F240680` | `0x1F240C80` | —（1 GWin） | [R][V] |
| CSC matrix base | `0x1F240800` | `0x1F240E00` | `0x1F241400` | [R] |
| CSC control | `0x1F240880` | `0x1F240E80` | `0x1F241480` | [R] |
| 实例长度 | `0x600` | `0x600` | `0x600` | [R][S] |

- 运行态 global CTRL0：GOP0 `0x4018`、GOP1 `0xC008`、GOP2 `0xC018`。
- 运行态 CSC control：GOP0 `0x30`、GOP1 `0x30`、GOP2 `0x0D`。
- 运行态 dump 中 GOP1 win0/win1 与 GOP2 win0 均为 `0x0060`（`0x1F240C00`、`0x1F240C80`、`0x1F241200`），即全部 disabled。

---

## 4. 寄存器总表

### 4.1 表头说明

完整表在 `05-register-inventory.csv`。核心字段：

- `phys_addr`：CPU 物理地址（字节地址）。
- `width_bits`：该寄存器/字段的位宽（本板显示寄存器以 16-bit 为主）。
- `field_bits`：位域；无法解码时写 `not decoded`，不臆造。
- `writer_api` / `writer_func_va` / `writer_module`：能定位到函数时写 VA（内核为 `0xffffff800...`，vendor 为模块内偏移，mboot 为 VA）。**写者未闭合时留空或写候选，不写死。**
- `timing`：写入时机（bootlogo、probe、MI_OSD init、用户态每帧等）。
- `value_android` / `value_linux`：Android normal 与 Linux recovery/无模块快照；`value_linux` 仅作对照，不代表同一路径。
- `status`：`confirmed` / `partially_confirmed` / `inferred` / `unconfirmed` / `reference_only`。
- `evidence`：`R` 运行态、`B` mboot、`K` Android 内核、`V` vendor、`U` 用户态、`C` 配置、`S` 仅参考。

### 4.2 核心寄存器表

| 地址 | 字段 / bit | writer / API | 时机 | Android | Linux | 证据 |
|---:|---|---|---|---:|---:|---|
| `0x1F2405F8` | GOP_MUX，5×3-bit `[14:0]` | mboot `MApi_GOP_GWIN_SetMux`；utpa2k `HAL_GOP_GWIN_SetMUX`；mik `MI_OSD_WindowDisableScroll` | bootlogo init；Android MI_OSD | `0x81` | `0x42` | [B][V][R] |
| `0x1F260018` | OSD enable，`bit(15−mux)` → bits[15:11] | `HAL_GOP_SetGOPEnable2SC`（utpa2k `0x387918`） | GOP init | `0xF800` | `0xD800` | [V][K][R] |
| `0x1F260014` | GOP→SC 输入选择，值 `0x0808` | `HAL_GOP_SetIPSel2SC`（`Ioctl_GOP_Init`） | `Ioctl_GOP_Init` | `0x0808` | `0x0808`（00 转述） | [V][R] |
| `0x1F26216C` | VOP path bits[1:0] | `MHal_GOP_VOP_Path_Sel`（utpa2k `0x389D88`） | property/ioctl | `0xC2`（低两位=2） | `0x02` | [V][R] |
| `0x1F26216C` | Mode1 组 bits[4:5]/[6:7]/[8:9]/[12:13]/[14:15] | `HAL_GOP_SetGOPEnable2Mode1`（`0x386C70`）/ `MDrv_GOP_SetGOPEnable2Mode1`（`0x3769D0`）；mboot `0x2750DEC8` | **实际调用者未确认** | 差 `0xC0` | 0 | [B][V][R] |
| `0x1F201700` | GOP0/GOP1 CLK 组 | `SetGOPClk` / `HAL_GOP_Init` | GOP init | `0x0000` | — | [V][R] |
| `0x1F201704` | GOP2 CLK 组 | 同上 | GOP init | `0x0100` | — | [V][R] |
| `0x1F240400` | GOP0 CTRL0：bit0 rst、bit10 output color、bit12/13 mirror、bit15 init-part | `_HAL_GOP_Init` / `InitGopPart` | mstar_fb_probe | `0x4018` | — | [K][R] |
| `0x1F24043C` | HS_PIPE | `MHal_GOP_SetPipeDelay`（经 SetGOPDst） | probe | `0x011C` | — | [K][R] |
| `0x1F24047C` | MIU_SEL | `MIUSel(0)` / `MApi_GOP_MIUSel` | recovery pan / init | `0x1000` | — | [K][R] |
| `0x1F2404F0` | MULTI_ALPHA bit10 | `InitGopPart`（条件） | 仅 IsInit=false | `0x1790` | — | [K][R] |
| `0x1F2405FC` | BANK_SEL / UpdateReg | `UpdateReg` | 提交 | `0x1000` | — | [R] |
| `0x1F2404C0/4C4/4D4/4D8` | scaler HSZ/VSZ/HSTR/VSTR | `SetStretchWin` | GOP init | `0x3C0/0x438/0x800/0x800` | — | [V][R] |
| `0x1F240600` | win0 W_CTRL0：bit0 EN、bits[7:4] format、bit14 blend | built-in `_fb_gwin_update` 仅 recovery pan；utpa2k `SetWinInfo`；GFLIP 候选 | Android 用户态 | `0x4051` | — | [K][V][R] |
| `0x1F240604/608` | win0 W_RBLK（32-bit 分高低） | 同上；GFLIP `MHal_GFLIP_SetFlipToGop` 候选 | 每帧 | `0x30244000`（快照） | — | [K][R] |
| `0x1F240614/620/624` | HEND / VEND / PITCH | `SetWinInfo` | 用户态 | `0x780/0x438/0x780` | — | [R] |
| `0x1F240628` | W_ALPHA | probe `SetBlending` 只写低 8 位 `0xFF` | probe / 用户态 | `0x80FF` | — | [K][R] |
| `0x1F240640/644` | W_SIZE（`0x7E9000`） | `SetWinInfo` | 用户态 | `0x9000/0x7E` | — | [R] |
| `0x1F240680` | win1 W_CTRL0 | — | — | `0x0060` disabled | — | [R] |
| `0x1F240880/0E80/1480` | CSC control（bit4=YUV，bit5 未解释） | `_HAL_GOP_SetGwinInfo` bit4 / `MHal_GOP_GWIN_SetColorMatrix` | 窗口更新 | `0x30/0x30/0x0D` | — | [K][V][R] |
| `0x1F262010/14/18/1C` | XC timing | 时序配置（writer 未定位） | boot | `0xA8/0xFA7/0x27/0x896` | — | [R] |
| `0x1F201754` | SC1 mainwin mux（bits[5:2]） | `Hal_SC_mux_set_mainwin_ip_mux`（`0x222B40`）/ `HAL_SC_ip_set_ipmux`（`0x2B2820`）；xcker `SetConnect_EX` 链 | 路由 | `0x0C` | `0x00` | [V][R] |
| `0x1F205C04` | SC1 window（bits[7:4]） | 同上 | 路由 | `0x0630` | `0x0000` | [V][R] |
| `0x1F201594` | SC2 mainwin mux | `Hal_SC2_mux_set_mainwin_ip_mux`（`0x222F90`） | 路由 | `0x0021` | `0x0021` | [V][R] |
| `0x1F205D84` | SC2 window | 同上 | 路由 | `0x0000` | `0x0000` | [V][R] |
| `0x1F264040` | SC window enable | `Hal_SC_enable_window`（`0x260DA0`）/ `MDrv_XC_EnableWindow`（`0x1FC448`） | 路由 | `0x2C01` | `0x2001` | [V][R] |
| `0x1F206000` | PNL/TCON sub-bank selector | `MHal_PNL_Read_TCON_SubBank` / `TCON_Patch` | PNL 访问 | `0x0007` | `0x0007` | [V][R] |
| `0x1F206404` | PNL MOD 间接访问/ lane 控制 | `MHal_PNL_Init_MOD`（`0x338560`） | PNL 访问 | `0x0FF0` | `0x0FF0` | [V][R] |
| `0x1F206494` | PNL MOD_4A（bit1 dual-port） | `MHal_PNL_Init_MOD` | PNL 初始化 | `0x0000` | `0x0000` | [V][R] |
| `0x1F2064B0` | PNL link-ext 分支值 | `MHal_PNL_Init_MOD` | PNL 初始化 | `0x000D` | `0x000D` | [V][R] |
| `0x1F206580` | VBY1 training mode | `MHal_PNL_VBY1_Hardware_TrainingMode_En` | PNL 初始化 | `0x0AAE` | `0x0AAE` | [V][R] |
| `0x1F206420..2C` | PNL channel order | utpa2k `MHal_Output_Channel_Order`（`0x327D70`，USER 分支）；xcker `MI_DISP_IMPL_XC_EnableOverDrive`（`0xE568`） | 面板初始化 | `0x89AB/0x4567/0x0123/0x00DC` | 相同 | [V][R] |
| `0x1F223C00/04` | PNL output config | `OutputConfig_User` / xcker | 面板初始化 | `0x5555/0x0055` | 相同 | [R] |

> `0x1F206400` 本身在这两次 2026-12-23 快照中都是 `0x0000`；旧的 DISPLAY-SCAN §52.3 表把 `0x0FF0` 记在 `0x1F206400` 上，本报告按原始 dump 纠正为 `0x1F206404`（见 §8）。

### 4.3 未采集 / 未闭合的寄存器

- mboot 侧：`01-mboot-fullflow.md` 明确记录 mboot 未见直接写 `0x1F260018`（OSD/SC 回调为桩）。因此本报告的 OSD enable 写者只列 vendor/built-in 路径，不把 mboot 列为写者；GOP_MUX / Mode1 的 mboot 路径仅限 01 已确认的函数。
- `0x1F240540` BANK_FWR：dump 中没有该地址，值未确认。
- `0x1F2405DC` OutputColor：00 报告提到 `0x1F2405DC`（`0x1fee` → 0x1F2405DC）；本轮 dump 未包含，值未确认。
- `0x1F24047C` MIU_SEL 的 bit12 语义来自参考头文件（AFBC_EN），不是本板实测语义。
- Mode1 各 bit 的实际调用者、CSC `0x30` 的 bit5 来源，均未闭合。

---

## 5. 物理内存 / 保留区清单

### 5.1 env + MMAP_MI.h（显示相关）

| 名称 | 地址 / 长度 | 对齐 | 来源 |
|---|---:|---:|---|
| `MI_MBOOT_MEM_USAGE` | `0x07400000` / `0x02400000` (36 MiB) | `0x1000` | env + MMAP |
| `MI_MENULOAD_BUF` | `0x23FB8000` / `0x00020000` | `0x1000` | env + MMAP |
| `MI_GOP_REGDMA_BASE` | `0x24010000` / `0x00002000` | `0x4000` | MMAP |
| `MI_VE_FRAME_BUF` | `0x24A39000` / `0x00260000` | `0x1000` | env + MMAP |
| `MI_BOOTLOGO_BUF` | `0x24E00000` / `0x01000000` (16 MiB) | `0x1000` | env + MMAP |
| `MI_DISP_AUTO_DOWNLOAD` | `0x25E0C000` / `0x0032E000` | `0x1000` | env + MMAP |
| `MI_AN_HWC_GOP_BUF` | `0x28F3A000` / `0x01800000` (24 MiB) | `0x1000` | MMAP |
| `MI_DISPOUT_DEMURA` | `0x2C93C000` / `0x00300000` | `0x1000` | env + MMAP |
| `MI_GOP_GWIN_RB` | `0x2D100000` / `0x01000000` (16 MiB) | `0x1000` | env + MMAP |
| `MI_AN_RECOVERY_BUF` | `0x2D100000` / `0x02000000` (32 MiB) | `0x1000` | env + MMAP |
| `MI_LINUX_FBDEV_BUF` | `0x2E100000` / `0x01000000` (16 MiB) | `0x1000` | MMAP |
| `MI_AN_FBDEV_GOP_BUF` | `0x2F100000` / `0x01E00000` (30 MiB) | `0x10000` | MMAP |
| `MI_CM4_VOICE` | `0x30F00000` / `0x00200000` | `0x1000` | env + MMAP |
| `MI_DISP_FRC_R2` | `0x31D03000` / `0x00500000` | `0x1000` | env + MMAP |

> `MI_AN_FBDEV_GOP_BUF` 是唯一一个 `0x10000` 对齐的显示相关 MI 区段；其余多为 `0x1000`，`MI_GOP_REGDMA_BASE` 为 `0x4000`。

### 5.2 bootargs 中出现的地址 / 尺寸

12-04 Android bootargs 关键项：

- `recovery_fbaddr=0x2D100000`；
- `GOPDst=3`、`MIRROR=0`、`delaylogo=true`；
- `LX_MEM=0x21600000`（第一段是**长度**，Linux 起始 `0x20200000` → 结束 `0x41800000`）；
- `LX_MEM2=0x54400000,0x49600000`、`LX_MEM3=0x180000000,0x40000000`（起点,长度）；
- `total_memory=3145728`（3 GiB）；`CMA0=...,sz=0x4000000,st=0x7400000`；
- `PM51_ADDR=0x43FF0000`、`PM51_LEN=0x10000`；`FRC_R2_INFO=1,0x51D03000`；`VOC_MEM=0x30F00000,0x200000`。

**结论**：`LX_MEM` 第一段 `0x20200000..0x41800000` 覆盖了 `0x24E00000`、`0x28F3A000`、`0x2D100000`、`0x2F100000`、`0x30244000` 等所有显示缓冲。**不能假定这些区域在 Android 内核正常内存之外**；Android normal DTB 的 `reserved-memory` / memblock 记录未取得。**[C][?]**

> 补充：env 的 `MI_KERNEL_POOL1/2/3` 与 `LX_MEM` 三段的长度一致，但 base 相差 `0x20000000`（`0x200000`→`0x20200000`、`0x34400000`→`0x54400000`；POOL3 的 `0x80000000` 与 `0x180000000` 的低 32 位一致）。该地址空间关系未在给定证据中说明，本报告在 CSV 中把 `MI_KERNEL_POOL*` 与 `LX_MEM_SEG*` 分开记录，不混用。历史在板 `memblock.memory.total_size=0xaac00000`（三段合计 2864 MiB）与这三段吻合（`notes/confirmed-facts.md`），但 Android normal 的 reserved 状态仍未确认。

### 5.3 DTB

- 任务给定的 [`dtb.img`](/home/emfox/coding/m7642-build/backups/dtb.img) 解出：
  - `chosen.bootargs = "root=/dev/ram0 rw init=/sbin/init ip=dhcp console=ttyS0,38400,LX_MEM=0x03000000"`；
  - `memory@20200000` 仅 `0x20200000..0x28200000`（128 MiB）；
  - `gflip { compatible = "mstar-gflip"; }`，没有 `mstar,gop-instance` 属性。
- 该 DTB 是**Linux recovery DTB**，不是 Android normal DTB；不能用来证明 Android 的保留内存或 GOP 实例参数。**[C]**
- 本地 Linux 构建树的 `m7642-tcl-65s535d.dts`（当前移植用）额外加了 `reserved-memory`：`framebuffer@2d100000`（`0x7E9000`, no-map）、`bootlogo@24e00000`（`0x1000000`, no-map）、`fb4k@30000000`（`0x2200000`, no-map）等。**这是当前 Linux 的显式处理，不是 Android 的既有保留**。**[S]**

### 5.4 MI_OSD mmap layout `0x16C`

- `OsdDefine.ini [FBDEV0]`：`FB_LAYER_ID=1`、`FB_WINDOW_WIDTH=1280`、`FB_WINDOW_HEIGHT=720`、`FB_WINDOW_FORMAT=8`、`FB_MMAP_ID=364`（`0x16C`）、`FB_DFB_RESERVED=1`。
- `MI_OSD_Init` 在构造 `GOP_InitInfo` 之前调用 `MI_SYS_GetMmapLayout(0x16C)`，并用其 `field8+field16` 作为 `RBAdr`、`field24` 作为 `RBLen`；另调用 `MI_SYS_GetMmapLayout(0x125)`，`0x125` 名称未解析。
- 在板 `mik.ko` 的 layout 名称表中，`0x16C` 分支的名字是 **`directfb_frame1`**（`max_size=0x1200000`，18 MiB，heap 分配）。
- **`0x16C` 不是固定 `MI_GOP_GWIN_RB (0x2D100000)`，也不是 `MI_BOOTLOGO_BUF`**。`FB_MMAP_ID=364` 与 `0x16C` 数值相同，只说明 vendor FBDEV0 和 MI_OSD init 使用同一个 layout ID，不说明它等于某个固定地址。**[V][C]**

### 5.5 logo / fb / MI_OSD 缓冲区

| 缓冲区 | 地址 / 大小 | 对齐 / 备注 | 证据 |
|---|---|---|---|
| built-in fb0 | `0x2D100000` / `0x7E9000` | 1920×1080×4；`line_length=7680`；`smem_start` 来自 `recovery_fbaddr` | [K][C][R] |
| fb0 user mmap | `0x4D100000` | `0x2D100000 + 0x20000000`；不是独立物理区 | [K] |
| bootlogo | `0x24E00000` / `0x1000000` | normal `bootlogo_gopidx=2` → GOP2 | [B][C] |
| vendor FBDEV0 | `0x16C` → `directfb_frame1` | 动态地址；最大 18 MiB | [V][C] |
| 可见 GOP0 win0 | `0x30244000`（快照） | `W_SIZE=0x7E9000`；历史 `0x2F100000`；逐帧变化 | [R] |
| HWC GOP 区 | `0x28F3A000` / `0x1800000` | 静态区段；实际占用者未确认 | [C] |
| fb0 GOP 区 | `0x2F100000` / `0x1E00000` | 静态区段；可见窗口落在其中 | [C][R] |

- **所有权**：`0x30244000` 位于 `MI_AN_FBDEV_GOP_BUF`（`0x2F100000..0x30F00000`）内，说明它属于这一类 fbdev/HWC GOP 缓冲区；但仅凭地址不能证明分配者。候选：vendor `mstar_fbdev_mi` / HWC / GFLIP / ION。**[R][?]**
- **`fb0` 与可见窗口不是同一个 buffer**：built-in fb0 固定 `0x2D100000`，可见 win0 为 `0x30244000`，且 built-in 的窗口更新 `_fb_gwin_update` 在 `current->comm` 前缀 `"recovery"` 时才执行。**[K][R]**

### 5.6 重叠与覆盖关系

1. `MI_AN_RECOVERY_BUF (0x2D100000..0x2F100000)` **完整覆盖**：
   - `MI_GOP_GWIN_RB (0x2D100000..0x2E100000)`；
   - `MI_LINUX_FBDEV_BUF (0x2E100000..0x2F100000)`。
   不是“覆盖前部”（06 的措辞错误）。
2. `MI_AN_FBDEV_GOP_BUF (0x2F100000..0x30F00000)` 内含运行态可见窗口 `0x30244000`。
3. `bootcmd` 把 boot 读到 `0x25000000` 长度 `0x02000000`，与 `MI_BOOTLOGO_BUF (0x24E00000..0x25E00000)` 的 `0x25000000..0x25E00000` 重叠。是否为厂商原值、是否真的覆盖 bootlogo，未确认。**[C][?]**
4. 当前 Linux DTS 的 `fb4k@30000000`（`0x30000000..0x32200000`）与运行态可见窗口 `0x30244000` 重叠。该 DTS 是 Linux 侧保留，不适用于 Android；但提醒移植时不能让 Linux reserved-memory 与 Android 遗留窗口冲突。**[S]**

### 5.7 对齐总结

- `MI_AN_FBDEV_GOP_BUF`：`0x10000`；
- `MI_GOP_REGDMA_BASE`：`0x4000`；
- `MI_AN_HWC_GOP_BUF`、`MI_LINUX_FBDEV_BUF`、`MI_BOOTLOGO_BUF`、`MI_AN_RECOVERY_BUF`、`MI_GOP_GWIN_RB`：`0x1000`；
- `0x2D100000` 实际是 1 MiB 对齐，但配置对齐写的是 `0x1000`；不要把“实际地址属性”当成“配置要求”；
- `_HAL_GOP_SetGwinInfo` 对地址按 32 B 对齐；`0x30244000` 满足；
- `fix.line_length=7680`、`smem_len=0x7E9000` 与 1920×4 / 1920×1080×4 一致。

---

## 6. 端到端数据流与写入时机

### 6.1 内存地址数据流

```text
env: MI_BOOTLOGO_BUF_ADR=0x24E00000, bootlogo_gopidx=2
  └─ mboot showLogo/do_bootlogo -> GOP2 win0 数据源 0x24E00000
     (GOP2 global/window 寄存器；静态路径，当前快照 GOP2 window disabled)

bootargs: recovery_fbaddr=0x2D100000
  └─ Android built-in mstar_fb_probe
       ├─ GOP0 global init (_HAL_GOP_Init)
       ├─ fb0 smem_start=0x2D100000, smem_len=0x7E9000
       └─ 窗口更新 _fb_gwin_update 仅 recovery 前缀；normal 不写窗口

Android vendor mstar_fbdev_mi probe
  └─ mstar_FB_InitContext -> MI_OSD_Init
       ├─ MI_SYS_GetMmapLayout(0x16C) -> directfb_frame1 (动态)
       ├─ GOP_InitInfo RBAdr/RBLen
       └─ 遍历 GOP0..2，跳过 bootlogo GOP，调 MApi_GOP_InitByGOP

Android 用户态 HWC/SF + libmi3/libutopia
  └─ MI_OSD_LayerCreate(config[0]=FB_LAYER_ID=1)
       -> WindowCreate -> GetFreeWinID/Map32FB2Win
       -> GOP0 win0 W_RBLK=0x30244000 (本次快照)
```

### 6.2 四个域的写入链（确认来源）

| 域 | 入口 | 关键寄存器写点 | 时机 | 判据 |
|---|---|---|---|---|
| mboot | `do_bootlogo` / `MsApiDisplay_Logo` / `MsDrvGOP_Init` | GOP_MUX、GOP global/window、PNL init、Mode1（property 路径） | bootlogo init | [B] |
| Android 内核 built-in | `mstar_fb_probe` → `_HAL_GOP_Init` → SetGOPDst/SetPipeDelay | GOP0 global、HS_PIPE、MIU_SEL、MULTI_ALPHA/BANK_FWR（条件）、fb0 注册 | probe | [K] |
| Android vendor | `mstar_fbdev_mi` probe → `MI_OSD_Init` → `mi_osd_InitHW` → `MApi_GOP_InitByGOP` | GOP0/1/2 global、OSD enable、IPSel2SC、GOP_MUX（部分路径） | early-boot insmod | [V] |
| Android 用户态 | HWC/SF → `libmi3` / `libutopia` → `MI_OSD_LayerCreate/WindowCreate` | W_CTRL0、W_RBLK、geometry、CSC、alpha | per-frame / layer create | [U] |
| Linux（当前移植） | `mstar-gflip` / `mstar-pnl` | 仅单实例、固定 window0、写 CSC `0x000D` 等 | probe/show | [S]（仅参考） |

- 系统 **built-in fb0** 与 vendor **mstar_fbdev_mi** 是两条不同路径：前者 `fix.id="MStar FB"`、`smem_start=0x2D100000`，后者 controller 编号 `FBDEV0`、`FB_LAYER_ID=1`、`FB_WINDOW_FORMAT=8`、`FB_MMAP_ID=0x16C`。`FBDEV0` 不等于 Linux `/dev/fb0`，后者晚注册通常得 fb1+（未抓取）。**[K][V]**
- `MI_OSD_LayerCreate` 的第一参数 `config[0]` 是 GOP index；`FB_LAYER_ID=1` 很可能使它走 GOP1。但运行态 GOP1 win0 disabled，可见 UI 仍在 GOP0 win0。**[V][R][I]**
- 模式选择/HWC 真实实现（`vendor.hwcomposer-2-3` 可执行文件、`hwcomposer13.ini`）未在给定证据中；`mstar.hardware.hwcomposer.composer@2.3.so` 只是 HIDL 传输层。**[?]**

### 6.3 写入时机与运行态时间

- **mboot 阶段**：`MsDrvGOP_Init` 初始化 bootlogo GOP（正常 GOP2）；env 有 `bootlogo_gopidx=2`，`OsdDefine [MBOOTLOGO] BOOTLOGO_GOPINDEX=2`。
- **内核 probe**：`mstar_fb_probe` 固定初始化 GOP0，注册 fb0；`IsInit` 读 `HS_PIPE=0x11C`（非零）→ 跳过 `InitGopPart`（由 CTRL0 `0x4018` bit15=0 反证）。
- **early-boot**：`mstar_fbdev_mi.ko`、`dtv_driver.ko` 在 `init.fusion.rc` 的 `early-boot` 才 insmod；`MI_OSD_Init` 由 `mstar_fbdev_mi` probe 触发。
- **用户态**：HWC/SF 在 `pre-bspko` 启动；不同 init trigger 的精确先后未证明，不能断言谁先完成初始化。
- **运行态快照**：Android normal GOP0 win0 active；Linux recovery/no-modules 快照则是 GOP0 基线，`0x42`/`0xD800`/`0x02` 等与 Android 不同。二者不是同一路径。

---

## 7. 已确认 / 推断 / 未确认

### 7.1 已确认（在板二进制 / 运行态可直接支持）

- RIU base `0x1F200000`；显示寄存器窗口 `0x1F000000`。
- GOP0/1/2 instance 基址、window0/window1/CSC 地址、窗口 stride `0x80`。
- `GOP_MUX`（5 个 3-bit 字段）、`0x1F260018`、`0x1F260014`、`0x1F26216C` 的地址与运行态值。
- 运行态 GOP0 win0 `W_CTRL0=0x4051`、`W_RBLK=0x30244000`、`W_SIZE=0x7E9000`、`W_ALPHA=0x80FF`、geometry 1920×1080。
- GOP0/GOP1/GOP2 CSC control `0x30/0x30/0x0D`；GOP1/GOP2 window disabled。
- `MI_BOOTLOGO_BUF=0x24E00000/0x1000000`、`MI_GOP_GWIN_RB=0x2D100000/0x1000000`、`MI_AN_RECOVERY_BUF=0x2D100000/0x2000000`、`MI_LINUX_FBDEV_BUF=0x2E100000/0x1000000`、`MI_AN_FBDEV_GOP_BUF=0x2F100000/0x1E00000`。
- built-in fb0 的 `smem_start=0x2D100000`、`smem_len=0x7E9000`、`line_length=7680`。
- bootargs `recovery_fbaddr=0x2D100000` 和 `LX_MEM` 第一段 `0x20200000..0x41800000`。
- 运行态 PNL channel order、PNL output config `0x5555/0x55` 与 `0x1F206000=0x0007`。

### 7.2 推断（证据强，但未完全闭合）

- `0x30244000` 的所有者来自 HWC / GFLIP / MI_OSD 的某一个；地址落在 `MI_AN_FBDEV_GOP_BUF` 内，但不能证明分配者。
- `GOP0` 的 `InitGopPart` 在 Android normal 被跳过（由 HS_PIPE 非零和 CTRL0 bit15=0 推断）。
- `GOP_MUX=0x81` 由 Android MI_OSD 路径写回（写入路径存在，调用时序未直接观测）。
- `0x16C` layout 的动态堆 `directfb_frame1` 被用于 GOP_InitInfo 的 RBAdr/RBLen（layout ID 相同，但实际分配地址未看到）。
- `MI_OSD_LayerCreate` 的 `FB_LAYER_ID=1` → GOP1（依据 `config[0]` 和 offset 对齐；运行态 GOP1 win0 disabled）。
- `MBoot` 正常路径通过 `bootlogo_gopidx=2` 选 GOP2（env + 配置 + 旧运行态记录；本轮没有同拍 mboot 后 GOP2 W_RBLK 读取）。

### 7.3 未确认（缺失证据 / 静态无法闭合）

- **Android normal DTB 的 reserved-memory / memblock 排除**：未取得；现有 `dtb.img` 是 Linux recovery DTB。
- `0x30244000` 的实际分配者与 heap 记录。
- `0x16C` 动态地址、`0x125` layout 名称/用途。
- `0x1F240540` BANK_FWR、`0x1F2405DC` OutputColor 的当前值。
- `Mode1` `0xC0` 位的实际调用者；CSC `0x30` 的 bit5 来源。
- `GOP_SET_MUX=2:0:1:3` 与运行态 `0x42`/`0x81` 的数值不一致。
- TCON 表 / 实际 TCON 时序写入序列；`0x1F206000` 之外的 TCON bank。
- HWC 真实实现、`hwcomposer13.ini`、实际 fbN 编号。
- MIU0/1/2 寄存器基址的在板确认（目前只有参考头文件）。

---

## 8. 对既有文档的复核与勘误

| # | 既有说法 / 位置 | 本轮证据 | 判定 |
|---|---|---|---|
| 1 | 早期 DISPLAY-SCAN 把 RIU base 记为 `0x1F000000`；§122 已自行更正 | 在板 HAL / 运行态寄存器都在 `0x1F2xxxxx`；例如 GOP_MUX `0x1F2405F8` | **正确应为 `0x1F200000`；旧值错误**。本报告全部采用 `0x1F200000`。 |
| 2 | `01`/`02`/`CURRENT`/`MECHANISM-MAP` 称 GOP_MUX 有“3 个 3-bit 字段” | utpa2k `HAL_GOP_GWIN_SetMUX` 使用移位 `#3/#6/#9/#12`，共 5 个字段；mboot 同样 | **字段数应为 5**。但 `0x42` 的数值解码（field0=2, field1=0, field2=1）与旧 3 字段映射一致；错的是字段数，不是这 3 个映射值。 |
| 3 | `confirmed-facts.md:510` 窗口步距 `0x40` | GOP0 win0 `0x1F240600`、win1 `0x1F240680`；`0x1F240640/644` 是 win0 W_SIZE | **步距应为 `0x80`；`0x40` 错误**。另注意参考头文件 `widx<<5` 也隐含 `0x40`，不能直接用于本板。 |
| 4 | `MECHANISM-MAP` §3.6 / `DISPLAY-SCAN` §126 表述“GOP_InitInfo 的 RB 来自 layout(0x16C)”，容易被读成 `0x16C = MI_GOP_GWIN_RB` | `mik` 名称表 `0x16C=directfb_frame1`，动态 heap，最大 18 MiB；`MI_GOP_GWIN_RB` 固定 `0x2D100000` | **二者不是同一固定区**。`0x16C` 只是 layout ID；实际地址动态。 |
| 5 | `DISPLAY-SCAN` §52.3 表：Android `0x1F206400=0x0FF0`，Linux `0x0000` | 2026-12-23 原始 dump：Android `0x1F206400=0x0000`、`0x1F206404=0x0FF0`；Linux 16-bit 快照 `0x1F206404=0x0FF0`、`0x1F206400=0x0000` | **旧表地址偏移 4 字节，且不能据此得出静态差异**。当前两份快照一致。 |
| 6 | `06` §4.2 “MI_AN_RECOVERY_BUF 覆盖 MI_GOP_GWIN_RB 和 MI_LINUX_FBDEV_BUF 的前部” | `0x2D100000..0x2F100000` 完整覆盖 `0x2D100000..0x2E100000` 与 `0x2E100000..0x2F100000` | **应为完整覆盖**，措辞需改。 |
| 7 | 旧快照 `0x1F206400=0x0FF0` 被当作 lane mask 配置差异 | 同 #5；该值可能是最后一次间接访问 side effect | **不可作为 Android/Linux 静态差异**，需同拍重取。 |
| 8 | `02`/`06` 把 `0x30244000` 当作“当前 GOP0 win0 地址”而不强调动态 | `confirmed-facts.md:511` 记录该地址逐帧变化，历史有 `0x2F100000` | **该地址只能作为快照值**；不能作为固定地址移植。本报告已在 CSV 标 `confirmed` 但 `notes` 注明 dynamic。 |
| 9 | `00` §7 第 1 条：`GOP_SET_MUX=2:0:1:3` 与 `0x42` 冲突 | 5 字段编码 `2:0:1:3` → `0x642`（与 `0x42`/`0x81` 均不同）；env 为 12-04，快照为 12-22/23 | **跨快照推断，来源/时序未闭合**；不能据此否定运行态值。 |
| 10 | `CURRENT.md` 用 `0x1F2404C0` 等 StretchWin 地址，但未给运行态值 | dump 显示 `0x3C0/0x438/0x800/0x800` | 运行态值已补入本报告；不构成错误，属于补全。 |
| 11 | 部分旧文把 `0xefb80000` 当 RIU 物理基址 | 该值是 `android-gop-dump` 的映射 VA；物理寄存器地址为 `0x1F2xxxxx` | **采集 VA ≠ 物理地址**。 |
| 12 | `fb0` 缓冲常被写成 `0x2D100000/0x7E9000`，但未区分 `recovery_fbaddr`、`MI_GOP_GWIN_RB`、`MI_AN_RECOVERY_BUF` 的同址关系 | 三者同为 `0x2D100000`，长度不同；`recovery_fbaddr` 是 bootargs 值，不是独立区段 | 数值正确但语义需并列说明；本报告 §5 已拆开。 |
| 13 | 04 §3.2 称 `0x27474B28` 是日志 helper、PNL 候选函数为 `0x27476F28`（并称 asm `0x27479328` 对应 VA `0x27476F28`） | 直接核对 `mboot-2026-12-05.asm`：asm `0x27476F28` 是函数入口 `push {r4,r5,r6,r7,r9,sl,fp,lr}`，内部有 `0x5555` 和 `bl 0x2753da4c`；按 asm=VA+0x2400，对应 **VA `0x27474B28`**。asm `0x27479328` 处是数据（`eoreq`），不是代码。 | **04 把 asm/VA 偏移方向弄反**；`0x27474B28` 才是 PNL 输出配置 helper 入口，`0x27476F28` 对应的是数据。本报告采用 `0x2743FC70` / `0x27474B28`；`MsDrv_PNL_Init` 这一符号名仍未由字符串/符号表证实，只标为 helper。 |
| 14 | 04 报告给出的 xcker 地址 `MI_DISP_IMPL_XC_EnableOverDrive=0xE90C`、`MI_DISP_IMPL_XC_SetConnect_EX=0x2A2B8` | 对给定 md5 的 `xcker.ko` 执行 `readelf -sW`：`MI_DISP_IMPL_XC_EnableOverDrive=0xE568`、`MI_DISP_IMPL_XC_SetConnect_EX=0x2AF40` | 本报告采用 **readelf 复核值 0xE568 / 0x2AF40**；04 的两个地址与给定模块不一致，建议 04 复核。 |
| 15 | 旧表把 `0x1F206400` / `0x1F206404` 的 `0x0FF0` 归属于前者 | 04 §5.1 与 2026-12-23 原始 dump 均为 `0x1F206400=0x0000`、`0x1F206404=0x0FF0` | 与 #5 同一问题；本报告已按原始 dump 记录，并新增 `0x1F2064B0=0x000D`、`0x1F206494=0x0000`、`0x1F206580=0x0AAE` 等 04 同轮值。 |

---

## 9. 缺失项与下一步（板恢复后，仅静态计划的动态验证）

1. 取 Android normal 的 `/proc/device-tree/reserved-memory`、`/proc/iomem`、`/proc/cmdline`、`/sys/class/graphics/fb*`，确认：
   - `0x2D100000`、`0x2F100000`、`0x30244000` 是否被 memblock 排除；
   - fb0/fb1 的实际顺序与 `fix.id`。
2. 同一次启动、同一路径下，按顺序 dump：
   - `0x1F240400..0x1F2415FF`（GOP0/1/2）；
   - `0x1F260000..0x1F26003F`、`0x1F262000..0x1F26217F`；
   - `0x1F201700..0x1F2017FF`、`0x1F205C00..0x1F205DFF`、`0x1F264000..0x1F26407F`；
   - `0x1F206000`、`0x1F206400..0x1F2065FF`、`0x1F223C00..0x1F223DFF`。
3. 记录 `0x30244000` 在连续帧中的变化，找出分配者（GFLIP / MI_OSD / HWC / ION）。
4. 用 ftrace 补齐：`MI_OSD_LayerCreate` → `SwitchGOP`、`WindowCreate` → `SetWinInfo`、HWC 调用方、`MI_OSD_Init` 的 `0x16C` / `0x125` layout 调用时序。
5. 确认 `GOP_SET_MUX` 的实际生效阶段，以及 `0x1F260018/0x1F2405F8` 的写入时序。
6. 对 `0x1F240540`、`0x1F2405DC` 补采；确认 `0x1F206404=0x0FF0` 是否为瞬时 side effect。
7. 若后续需要把 Linux 的 reserved-memory 与 Android 遗留区域对齐，必须覆盖 `0x24E00000`、`0x2D100000`、`0x2F100000`、`0x30244000` 全部；当前 Linux DTS 的 fb4k `0x30000000` 与 `0x30244000` 冲突，需单独处理。

---

## 附录 A：CSV 表头与字段来源

### A.1 `05-register-inventory.csv`

| 字段 | 含义 |
|---|---|
| `id` | 稳定标识（与报告、其它表互查） |
| `category` | `gop_route` / `gop_vop` / `gop_global` / `gop_window` / `gop_scaler` / `gop_csc` / `gop_clock` / `xc_timing` / `sc_xc` / `pnl_tcon` |
| `register_name` | 寄存器/字段名 |
| `phys_addr` | CPU 物理字节地址 |
| `width_bits` | 寄存器/字段宽度 |
| `field_bits` | 已知位域；未解码则留空或 `not decoded` |
| `writer_api` | 写入 API/函数名 |
| `writer_func_va` | 能定位到的函数 VA（mboot 为 VA，vendor 为模块内偏移） |
| `writer_module` | 所在二进制模块 |
| `timing` | 初始化/更新时机 |
| `value_android` / `value_linux` | 运行态值；无值留空并写 `not captured` / `not in dump` 到 `notes` |
| `status` | `confirmed` / `partially_confirmed` / `inferred` / `unconfirmed` / `reference_only` |
| `evidence` | 证据类别：`R` 运行态、`B` mboot、`K` Android 内核、`V` vendor、`U` 用户态、`C` 配置、`S` 参考 |
| `notes` | 矛盾、动态性、未闭合点 |

字段取值来源：地址来自在板二进制反汇编 / HAL 公式 + 运行态 dump；运行态值来自 `notes/static/display-*-2026-12-23.txt` 与 `android-gop-dump.txt`；写者地址来自 `readelf -sW` / `nm` / mboot asm；配置来自 `MMAP_MI.h`、`OsdDefine.ini`、env。

### A.2 `05-memory-map.csv`

| 字段 | 含义 |
|---|---|
| `id` | 稳定标识 |
| `region_name` | 区域/缓冲区名 |
| `kind` | `mmio_window` / `reserved_ram` / `framebuffer` / `bootlogo` / `dynamic_buffer` / `bootargs_addr` / `bootargs_value` / `dtb_memory` / `linux_dts_reserved` / `user_mapping` / `bus_offset` / `config_load` |
| `start_phys` | 起始物理地址（用于展示范围的项为最小观测地址） |
| `end_phys` | 结束物理地址（不含） |
| `size_bytes` | 长度，十六进制字符串 |
| `alignment` | 配置对齐，十六进制字符串 |
| `config_key` | env / bootargs / DTB / MMAP 键名 |
| `config_value` | 配置值 |
| `source_ref` | 配置或运行态来源文件/表达式 |
| `usage` | 用途 |
| `writer_or_owner` | 写者/所有者（未知留空） |
| `timing` | 分配/写入时机 |
| `status` | 同寄存器表词汇 |
| `evidence_class` | `B`/`K`/`R`/`C`/`S` 等 |
| `notes` | 重叠关系、动态性、未确认点 |

> `start_phys`/`end_phys` 对 MMIO 区域是观测范围；对 `config_load`、`bus_offset` 等不是连续内存区的项，字段含义见 `notes`。CSV 中所有十六进制值都以 `0x` 前缀字符串保存，读取时请按字符串解析后转数值。
