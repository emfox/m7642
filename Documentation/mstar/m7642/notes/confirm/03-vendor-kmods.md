# 03 · vendor 内核模块显示全流程确认（utpa2k / mik / xcker / mstar_fbdev_mi / dtv_driver）

- 角色：`03-vendor-kmods.md`，子代理 agent-3。
- 日期：2026-12-23（静态确认；板卡不可达，未执行 adb / 串口 / 网络 / 动态测试）。
- 权威顺序：在板模块二进制 + 运行态快照 > 通用参考源码。参考源码只用于解释行为，不作为最终判据。
- 结论标记：**[V]** = 在板模块二进制直接反汇编/符号表确认；**[K]** = 在板 Android 内核 Image（built-in `mstar_fb`/GFLIP 等）确认；**[R]** = 运行态寄存器快照；**[C]** = env / tvconfig / DTB 配置；**[I]** = 由已确认事实推断；**[?]** = 未确认。
- 本报告只写本文件；未修改 `CURRENT.md`、`DISPLAY-MECHANISM-MAP.md`、`DISPLAY-SCAN-STATIC-2026-12-22.md`、`00/01/02/06/07` 或其他代理的文件。
- 地址约定：模块是 `ET_REL`，下文函数地址均为**模块内 `.text` 偏移**（`.text` 起点为 0）；`.init.text` / `.text.unlikely` 单独标注，勿与 `.text` 同址混淆。物理寄存器地址为 SoC 地址。

---

## 0. 结论摘要（先给核心判断）

1. **vendor 模块的显示入口分工明确 [V]**：
   - `utpa2k.ko`：GOP/XC/PNL 的低层实现（`MApi_GOP_*`、`MApi_XC_EX_*`、`MApi_PNL_*`、`GOPIoctl`）。
   - `mik.ko`：MI 系统层与 MI_OSD/MI_DISP 的软件骨架（`MI_OSD_Init/LayerCreate/WindowCreate`、`MI_SYS_GetMmapLayout`）；显示硬件仍落到 `utpa2k` 的 GOP/XC API。
   - `xcker.ko`：显示输出编排（`MI_DISP_IMPL_XC_InitPanel/Init_EX/SetConnect_EX/SetWin_EX/EnableWindow_EX/EnableOverDrive`），**本身是薄封装**，PNL/XC 的实际实现和真正 `MApi_*` 在 `utpa2k` 中（同名 `MApi_XC_EX_*`、`MApi_PNL_*` 的符号定义均在 `utpa2k`）[V]。
   - `mstar_fbdev_mi.ko`：vendor FBDEV0（platform driver `Mstar-fbdev`），独立于 Android built-in `mstar_fb`/系统 fb0；通过 `MI_OSD_*` 建立 layer/window 和注册自己的 framebuffer [V]。
   - `dtv_driver.ko`：TV/DTV 子系统，是 **MI_OSD / MI_DISP 的第三个使用方**（`MTGVDO_Init→MI_DISP_Init`、`MTGOSD_Init→MI_OSD_Init`、`MTGOSD_PLA_FlipTo→MI_OSD_LayerCreate/WindowCreate`）[V]；不注册 fbdev。
2. **GOP_MUX 是 5 个 3-bit field，不是 3 个 [V]**：`HAL_GOP_GWIN_SetMUX`（utpa2k `0x386700`）对 mux0..4 使用 3-bit 字段（`0x1ffc` 的 bits 0/3/6/9/12），`HAL_GOP_InitMux`（`0x3864c8`）写 identity 值 `0x4688`，`HAL_GOP_SetGOPEnable2Mode1`（`0x386c70`）读 `0x1ffc` 时按 5 个 3-bit 字段（bits 0-2、3-5、6-8、9-11、12-14）匹配。**因此 `01`/`02` 的“3 个 3-bit field / mux0..2”说法错误**，需按 `06`/`CURRENT` 的 5 字段修正。
3. **Android 可见 UI 的 GOP0 win0 不是 built-in fb0 的窗口 [K][R][V]**：运行态 GOP0 win0 format5、blending、`W_RBLK` 快照 `0x30244000`，与 built-in `_fb_gwin_update` 固定 format7 / `smem_start=0x2D100000` 不一致；built-in `mstar_fb_pan_display` 只在 `current->comm` 以 `"recovery"` 为前缀时更新窗口，normal 下不写。vendor `mstar_fbdev_mi` 的 `FB_LAYER_ID=1` 若按代码传入 `MI_OSD_LayerCreate` 的 `config[0]`，则其 layer 是 **GOP1**（强推断），与运行态 GOP1 win0 disabled 一致，说明它不是本次快照的可见 UI 层。
4. **MI_OSD 层/窗口映射机制已确认，HWC 具体映射未确认**：
   - `MI_OSD_LayerCreate(config)` 直接用 `config[0]` 作为 GOP index（0..4 检查，`uxtb` 后调 `MApi_GOP_GWIN_SwitchGOP`）[V]。
   - `MI_OSD_WindowCreate` 调 `MApi_GOP_GWIN_CreateWin_Assign_32FB → SwitchGOP → GetFreeWinID → Map32FB2Win`，window 为动态分配而非固定 window0 [V]。
   - **无法确认** HWC/其他用户态给 `MI_OSD_LayerCreate` 传入的 `config[0]` 实际值：`vendor.hwcomposer-2-3` 实现二进制、service rc、`/system/etc/hwcomposer13.ini` 均未取得；`libmi3` 只证明 ioctl 封装存在。`FB_LAYER_ID=1→GOP1` 的最后一步（`[parent+0x880]` 指针链与对象 +4 字段）只能由模块内偏移和调用点强推断，未在静态上看到写入该字段的 store。
5. **Mode1 `0xC0` 的写者仍未确认**：Android 侧存在完整静态路径 `GOPIoctl cmd 4 → Ioctl_GOP_SetProperty property 0x0A → MDrv_GOP_SetGOPEnable2Mode1 → HAL_GOP_SetGOPEnable2Mode1 → 0x1F26216C` [V]；`MDrv_GOP_SetGOPEnable2Mode1` 只此一个调用点；但调用者未确认（无用户态/内核 ftrace 证据）。mboot bootlogo 路径静态不可达（见 01）。
6. **GFLIP 边界**：`utpa2k` 不实现 GFLIP，但**直接 import 并在 GOP/翻转路径调用 built-in GFLIP 驱动导出的 `_MDrv_GFLIP_*` 符号**（如 `MDrv_GOP_GFLIP_Init` 调 `_MDrv_GFLIPIO_Init`、`GOPOpen` 调 `MDrv_GFLIP_InitTimer`、`MDrv_GOP_GFLIP_SetGwinInfo` 调 `_MDrv_GFLIP_SetGwinInfo`、`MDrv_GOP_GFLIP_CSC_Tuning` 调 `_MDrv_GFLIP_CSC_Calc`）[V]。`/dev/gflip` 的 ioctl 路径由 built-in GFLIP 驱动处理，属另一代理范围；vendor 模块侧只承担从其 API 调用的桥接。
7. **fbN 编号、HWC 实际调用者、Mode1/CSC 最终写者**仍为未确认（详见 §9）。

---

## 1. 证据清单

### 1.1 在板模块（本报告核心，md5 已重算）

| 文件 | md5 | 大小 | 版本 / 备注 | 本报告用途 |
|---|---|---|---|---|
| [`utpa2k.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko) | `4a31f2e8f4ea962b89bc63577ab7ac1a` | 25,664,936 | vermagic `4.9.118+ SMP preempt mod_unload modversions aarch64`；srcversion `533BB7E5866E52F63B9ACCB`；GPL | GOP/XC/PNL 低层 API、GOPIoctl |
| [`mik.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/mik.ko) | `b359a428e281612cb03f315475581935` | 6,765,864 | vermagic 同上；srcversion 同上；description `MI` | MI_OSD/MI_DISP 骨架、MI_SYS mmap |
| [`xcker.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/xcker.ko) | `1683036713986bdfb3fe61019de197e3` | 623,736 | vermagic 同上；srcversion 同上 | PNL/SC 编排 |
| [`mstar_fbdev_mi.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/mstar_fbdev_mi.ko) | `5b67f5d94d9b1321064aa878e7e33cd6` | 73,880 | vermagic 同上；srcversion `31E1CF64F0F1C2279923B72`；description `GRAPHIC ioctrl driver` | vendor FBDEV0 |
| [`dtv_driver.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/dtv_driver.ko) | `9d7135c07c3732ae7c2702d697a93f48` | 3,201,256 | vermagic 同上；srcversion 同上；description `sglue dtv-ko driver` | MI_OSD/MI_DISP 第三使用方 |

重复副本核对（内容一致，不是修改版）[V]：

- [`m7642-build/ref/hal-dumps/utpa2k.ko`](m7642-build/ref/hal-dumps/utpa2k.ko)、[`m7642-build/ref/hal-dumps/mik.ko`](m7642-build/ref/hal-dumps/mik.ko)：md5 与上表一致。
- [`m7642-build/vendor-mods/utpa2k.ko`](m7642-build/vendor-mods/utpa2k.ko)、[`m7642-build/vendor-mods/mik.ko`](m7642-build/vendor-mods/mik.ko)：md5 与上表一致。
- 未发现 utpa2k/mik/xcker/mstar_fbdev_mi/dtv_driver 的第二个不同 md5 版本。

### 1.2 交叉证据（本报告直接引用）

| 文件 | md5 | 用途 |
|---|---|---|
| [`android-kernel.bin`](m7642-build/tmp/android-kernel.bin) | `6c650b9c2ffcfa43d1e11615d1bb286a` | built-in `mstar_fb`、GFLIP 边界（另一代理主责，本报告只引用结论） |
| [`android-gop-dump.txt`](m7642-build/analysis/android-gop-dump.txt) | `0a4b3f56424902cb11fdda4101f7c652` | GOP0/1/2 运行态，GOP_MUX=0x81、GOP0 win0=0x4051 |
| [`android-sc-dump.txt`](m7642-build/analysis/android-sc-dump.txt) | `574d16e4fb8ca17dee347e32a2be6f1e` | SC/OSD/Mode1 运行态 |
| [`display-android-sctg-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-android-sctg-2026-12-23.txt) | `103e4259f0cadbe0c4a715f2bc246cea` | 交叉运行值 |
| [`display-android-scmux-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-android-scmux-2026-12-23.txt) | `2794d5f0ffb851e2892b7d58a4a0401a` | SC mux 运行值 |
| [`display-linux-scmux-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-linux-scmux-2026-12-23.txt) | `509a156338c0c1248b2abab9fa739a48` | Linux 对照：`0x1F2405F8=0x42`、`0x1F26216C=0x02` |
| [`env-20261204-233433-primary.bin`](m7642-build/backups/env-20261204-233433-primary.bin) | `84933171c3a275002d5ae01b65662ef8` | bootargs、`GOP_SET_MUX=2:0:1:3`、`bootlogo_gopidx=2` |
| [`env-20261204-233433-backup.bin`](m7642-build/backups/env-20261204-233433-backup.bin) | `84933171c3a275002d5ae01b65662ef8` | 与 primary 相同 |
| [`dtb.img`](m7642-build/backups/dtb.img) | `b3e1886db49b2299e363bf1f611e7d97` | `directfb_frame0/1` max_size（注意是 recovery/Linux 版，不能当 Android normal DTB） |
| [`OsdDefine.ini`](m7642-build/tmp/tvconfig-extract/config/OSD/OsdDefine.ini) | `38ecb1c8e6a7a9b6dcf7482a7d904eb3` | `[MBOOTLOGO]`、`[FBDEV0]` |
| [`OsdConfig.ini`](m7642-build/tmp/tvconfig-extract/config/OSD/OsdConfig.ini) | `532727177891cf396b9330a65b7236e8` | layer zorder/dst |
| [`ID108_UD_VB1_8LANE_CSOT_URSA.ini`](m7642-build/tmp/tvconfig-extract/config/panel/ID108_UD_VB1_8LANE_CSOT_URSA.ini) | `8eed62ab9c8ecdddeab4b3e47da452b9` | panel 3840×2160、OSD 1920×1080 |
| [`MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h`](m7642-build/tmp/tvconfig-extract/config/MMAP/MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h) | `e82ddb7b9dd720ed873b64f1c7898579` | 保留内存与对齐 |
| [`init.fusion.rc.orig`](m7642-build/tmp/init.fusion.rc.orig) | `8e6eaea0a31e2509227591dbcaa60880` | 模块加载与 HWC/服务启动时机 |
| [`libutopia.so`](m7642-build/analysis/libutopia.so) | `ba4c29b0401bf87ce5b0e46a078a3af5` | `/dev/gflip`、`GOPIoctl`、MApi/HAL 导出 |
| [`libmi3.so`](m7642-build/analysis/libmi3.so) | `b853fefdb41072b8e59d379d8fed2d6d` | `/dev/mik!osd`、`MI_OSD_LayerCreate` |
| [`DISPLAY-SCAN-STATIC-2026-12-22.md`](m7642/Documentation/mstar/m7642/notes/DISPLAY-SCAN-STATIC-2026-12-22.md) | — | 既有深度反汇编（待复核，不照抄） |
| [`07-audit.md`](m7642/Documentation/mstar/m7642/notes/confirm/07-audit.md)、[`00-FULL-FLOW-CONFIRMATION.md`](m7642/Documentation/mstar/m7642/notes/confirm/00-FULL-FLOW-CONFIRMATION.md) | — | 本轮审计与总报告（复核对象） |

### 1.3 关键函数地址（模块内 `.text` 偏移，均本报告直接反汇编复核）

| 模块 | 函数 | 地址 | 说明 |
|---|---|---:|---|
| utpa2k | `GOPIoctl` | `0x361fd8` | ioctl 大分发；cmd 0→Init、4→SetProperty、8→SetMux、0xC03→Select、0x202→FB/Map 类 |
| utpa2k | `Ioctl_GOP_Init` | `0x35a238` | 初始化单 GOP（见 §3.2） |
| utpa2k | `Ioctl_GOP_Select` | `0x360b68` | `MApi_GOP_GWIN_SwitchGOP` 的落点 |
| utpa2k | `Ioctl_GOP_SetProperty` | `0x35b718` | property 跳表，property 0x0A 在 `0x35ba18` |
| utpa2k | `Ioctl_GOP_SetMux` | `0x35dc50` | SetMux 落点 |
| utpa2k | `MApi_GOP_InitByGOP` | `0x36b380` | `UtopiaOpen(5)` + `UtopiaIoctl` |
| utpa2k | `MApi_GOP_GWIN_SwitchGOP` | `0x367e78` | ioctl cmd `0xC03` |
| utpa2k | `MApi_GOP_GWIN_SetMux` | `0x367890` | ioctl cmd `8` |
| utpa2k | `MApi_GOP_GWIN_CreateWin_Assign_32FB` | `0x36d040` | → SwitchGOP/GetFreeWinID/Map32FB2Win |
| utpa2k | `MApi_GOP_GWIN_GetFreeWinID` | `0x3680b0` | 动态 window 分配 |
| utpa2k | `MApi_GOP_GWIN_Map32FB2Win` | `0x36cd98` | ioctl cmd `0x202` |
| utpa2k | `MApi_GOP_GWIN_GetMaxGOPNum` | `0x368d78` | ioctl cmd `0xd` |
| utpa2k | `MDrv_GOP_SetGOPEnable2Mode1` | `0x3769d0` | → `HAL_GOP_SetGOPEnable2Mode1` |
| utpa2k | `HAL_GOP_SetGOPEnable2Mode1` | `0x386c70` | 读 `0x1ffc`、写 `0x102fb6` |
| utpa2k | `HAL_GOP_GWIN_SetMUX` | `0x386700` | 5 个 3-bit field |
| utpa2k | `HAL_GOP_InitMux` | `0x3864c8` | 写 `0x4688` 到 `0x1ffc` |
| utpa2k | `HAL_GOP_SetGOPEnable2SC` | `0x387918` | 按 GOP_MUX 置 OSD enable |
| utpa2k | `HAL_GOP_SetIPSel2SC` | `0x387c30` | 写 `0x2f0a` |
| utpa2k | `HAL_GOP_SetGOPClk` | `0x3870e8` | 写 `0xb80/0xb82/0xb86` |
| utpa2k | `HAL_GOP_SetDram_Addr` | `0x3895f8` | 写窗口 RB 地址 |
| utpa2k | `HAL_GOP_Write16Reg` | `0x385598` | 逻辑寄存器→物理地址映射 |
| utpa2k | `MDrv_GOP_Init` | `0x37e758` | → `HAL_GOP_Init` |
| utpa2k | `HAL_GOP_Init` | `0x385c08` | GOP global 初始化 |
| utpa2k | `MDrv_GOP_SetGOPEnable2SC` | `0x376560` | → HAL SetGOPEnable2SC |
| utpa2k | `MDrv_GOP_SetGOPClk` | `0x3767ec` | → HAL_SetGOPClk |
| utpa2k | `MDrv_GOP_GFLIP_Init` | `0x373110` | 调 `_MDrv_GFLIPIO_Init`（GFLIP 桥） |
| utpa2k | `MDrv_GOP_GFLIP_SetGwinInfo` | `0x373930` | 调 `_MDrv_GFLIP_SetGwinInfo` |
| utpa2k | `MDrv_GOP_GFLIP_CSC_Tuning` | `0x373ee4` | 调 `_MDrv_GFLIP_CSC_Calc` |
| utpa2k | `GOPOpen` | `0x34f6d0` | 调 `MDrv_GFLIP_InitTimer` |
| utpa2k | `HAL_GOP_Set_MIU` | `0x389148` | MIU 设置 |
| utpa2k | `MApi_GOP_MIUSel` | `0x36f808` | MI_OSD 用 MIU 选择 |
| utpa2k | `MApi_GOP_SetConfigEx` | `0x370888` | type 9 → property 0x25 |
| utpa2k | `HAL_SC_enable_window` | `0x260da0` | SC window 使能（ftrace 可见） |
| mik | `MI_OSD_Init` | `0x1818b0` | 入口，检查全局已初始化标志 |
| mik | `MI_OSD_Init` 内部路径 | `0x181330` | 取 config `0x900`/`0x902`，调 `mi_osd_InitHW` |
| mik | `mi_osd_InitHW` | `0x1812a8` | 调 helper `0x180338` |
| mik | `mi_osd_InitHW` 未命名 helper | `0x180338` | 取 `0x16c`/`0x125` layout、`0x244` config，遍历 GOP |
| mik | `MI_OSD_LayerCreate` | `0x17f320` | `config[0]` = GOP index |
| mik | `MI_OSD_WindowCreate` | `0x169460` | → `CreateWin_Assign_32FB` |
| mik | `_MI_OSD_GetMmapMiu` | `0x17f238` | `MI_SYS_GetMmapLayout(0x16c)`，field+4 = MIU id |
| mik | `MI_SYS_GetMmapLayout` | `0x1ff7b0` | layout 查询本体 |
| mik | `_MI_OSD_WindowReSize` | `0x17bfd8` | → `MApi_GOP_SetConfigEx`（ftrace 链） |
| mik | `MI_OSD_LayerSetAttr` | `0x17e258` | ftrace 链入口 |
| xcker | `MI_DISP_IMPL_XC_InitPanel` | `0xfee0` | → 本地 helper `0xeac8`（`MApi_PNL_SetSTRInfo` 等） |
| xcker | `MI_DISP_IMPL_XC_Init_EX` | `0x2a2b8` | → `MApi_XC_EX_Mux_Init` 等 |
| xcker | `MI_DISP_IMPL_XC_SetConnect_EX` | `0x2af40` | 建/删/使能 XC mux path |
| xcker | `MI_DISP_IMPL_XC_EnableWindow_EX` | `0x12998` | → `MApi_XC_EX_EnableMainWindow/EnableSubWindow/SetDispWinToReg` |
| xcker | `MI_DISP_IMPL_XC_SetWin_EX` | `0x32f60` | → `MApi_XC_EX_EnableWindow` 等 |
| xcker | `MI_DISP_IMPL_XC_EnableOverDrive` | `0xe568` | → `MApi_PNL_OverDriver_Enable` |
| mstar_fbdev_mi | probe（platform driver） | `.init.text+0` | 解析 ini、分配 fb、注册回调、`register_framebuffer` |
| mstar_fbdev_mi | `mstar_FB_InitContext` | `0x3780` | 调 `MI_OSD_Init` |
| mstar_fbdev_mi | `mstar_FB_LayerCreate` | `0x37e0` | 透传 `MI_OSD_LayerCreate` |
| mstar_fbdev_mi | `mstar_FB_WindowCreate` | `0x3858` | 透传 `MI_OSD_WindowCreate` |
| mstar_fbdev_mi | `mstar_FB_RegisterCallback` | `0x47d0` | `MI_OSD_RegisterCallback(0, cb, ...)` |
| mstar_fbdev_mi | `_fb_ParseOsdcINI` | `0x1d78` | 解析 `[FBDEV0]`、条件触发 `mstar_FB_InitContext` |
| mstar_fbdev_mi | 未命名 config/init helper | `0x2050` | 取 config，调 `_fb_ParseOsdcINI` |
| mstar_fbdev_mi | 未命名 bootlogo 回调 | `0x2640` | 回调：先打印，再调 `0x2348` |
| mstar_fbdev_mi | 未命名层创建 helper | `0x2348` | `mstar_FB_LayerCreate/WindowCreate/SurfaceCreate`，后调 `0x2050` |
| dtv_driver | `MTGOSD_Init` | — | 调 `MI_OSD_Init`（调用点 `0xf896c`） |
| dtv_driver | `MTGOSD_PLA_FlipTo` | — | 调 `MI_OSD_LayerCreate/WindowCreate`（`0xf9470`/`0xf953c`） |
| dtv_driver | `MTGVDO_Init` | — | 调 `MI_DISP_Init`（`0xd3ed0`） |

> 说明：`Ioctl_GOP_Init`、`MI_OSD_Init` 等地址与 `00`/`06`/`07` 的引用一致；`01`/`02` 对 GOP_MUX 字段数的描述与在板二进制不一致（见 §8）。

---

## 2. 模块身份 / 版本 / 重复副本核对

- 五个模块均为 **aarch64 `ET_REL`，`vermagic=4.9.118+ SMP preempt mod_unload modversions aarch64`**；`utpa2k/mik/xcker/dtv_driver` 的 `srcversion` 同为 `533BB7E5866E52F63B9ACCB`，`mstar_fbdev_mi` 为 `31E1CF64F0F1C2279923B72`，说明 `mstar_fbdev_mi` 是另一构建批次，其余四个同批；内核版本均匹配 Android 内核 Image `4.9.118+`。[V]
- 重复副本：`m7642-build/ref/hal-dumps/{utpa2k,mik}.ko` 与 `m7642-build/vendor-mods/{utpa2k,mik}.ko` 与工作副本 **md5 完全相同**，不是“内容不同但同名”的旧版；本报告以 `m7642/tools/tv/kernel-lab/vendor-modules/modules/*.ko` 为准，结论适用于这些一致副本。[V]
- `utpa2k` 的 `strings` 中出现 `MDLA driver` / `Mediatek` 的 `.modinfo` 片段，属于链接进来的多子模块信息，不影响其显示符号（`MApi_GOP_*`、`MApi_PNL_*`、`MApi_XC_EX_*`）是 MStar 实现的事实。[V]

---

## 3. 端到端调用 / 数据流程

### 3.1 启动顺序（`init.fusion.rc.orig`，md5 `8e6eaea0...`）

```text
bootloader (mboot)
  └─ 初始化 bootlogo GOP（normal: env bootlogo_gopidx=2 / recovery: 强制 0）
Android built-in fbdev (mstar_fb)
  └─ probe: GOP0 global init、register_framebuffer（系统 fb0，通常）
on early-init:
  └─ insmod utpa2k / mik / xcker / ...（显示驱动加载）
on pre-bspko:
  └─ start vendor.hwcomposer-2-3 / surfaceflinger / bootvideo
on early-boot:
  └─ insmod mstar_fbdev_mi.ko / dtv_driver.ko
     └─ vendor FBDEV0 probe → 注册 fbN、注册 MI_OSD bootlogo 回调
```

注意：`init.fusion.rc` 只证明“`start hwcomposer/surfaceflinger` 在 `on pre-bspko`、`insmod mstar_fbdev_mi/dtv_driver` 在 `on early-boot`”；这两个 trigger 的精确先后需要其它 init 脚本确认，不能据此断言 HWC 一定早于 MI_OSD 初始化。[C] 这与 `00`/`07` 的限定一致。

### 3.2 Android 显示的全链路（按调用方向）

```text
[备选/并行]
  mboot → bootlogo GOP2（normal）/ GOP0（recovery）
  built-in mstar_fb → GOP0 global init → fb0（recovery 前缀进程的 pan/blank 才会写窗口）

[DTV 路径]
  dtv_driver:
    MTGVDO_Init  → MI_DISP_Init  ──┐
    MTGOSD_Init  → MI_OSD_Init  ──┤
    MTGOSD_PLA_FlipTo → MI_OSD_LayerCreate / MI_OSD_WindowCreate ─┤
                                                                  ▼
[vendor FBDEV0 路径]
  mstar_fbdev_mi probe (.init.text+0)
    ├─ 解析 OsdDefine/OsdConfig → [FBDEV0]（FB_LAYER_ID=1、FB_MMAP_ID=364、1280x720/format8）
    ├─ mstar_FB_RegisterCallback(0, callback 0x2640, …)
    └─ register_framebuffer（vendor fbN）
  MI_OSD bootlogo 回调 0x2640
    └─ helper 0x2348
         ├─ mstar_FB_getCurTiming → 当前 1920x1080
         ├─ mstar_FB_LayerCreate(x22+4 = FB_LAYER_ID) → MI_OSD_LayerCreate
         │     └─ config[0] = GOP index (0..4) → MApi_GOP_GWIN_SwitchGOP
         ├─ mstar_FB_WindowCreate → MI_OSD_WindowCreate
         │     └─ MApi_GOP_GWIN_CreateWin_Assign_32FB
         │          → SwitchGOP → GetFreeWinID → Map32FB2Win
         ├─ SurfaceCreate/Clear、EnableTransClr、SetBlending、EnableMultiAlpha
         └─ config/init helper 0x2050
              └─ _fb_ParseOsdcINI → (条件) mstar_FB_InitContext
                   └─ MI_OSD_Init 0x1818b0
                        ├─ 0x181330: MI_SYS_GetConfigData(0x900/0x902)
                        └─ mi_osd_InitHW 0x1812a8 → helper 0x180338
                             ├─ MI_SYS_GetMmapLayout(0x16c) → RBAdr/RBLen + MIU
                             ├─ MI_SYS_GetMmapLayout(0x125) → 第二块 RB
                             ├─ mi_hwcaps_GetOsdCaps、mi_sys_GetConfigData(0x244)
                             ├─ _MI_OSD_GetMmapMiu(0x16c)
                             └─ 遍历 GOP0..max-1（跳过 bootlogo GOP）
                                  → MApi_GOP_InitByGOP(gop) → utpa2k GOPIoctl
                                  → EnableMultiAlpha / MIUSel / SetGOPDst(9)（条件）

[MI_OSD / HWC 路径]
  HWC（真正实现未取得）→ libmi3 ─/dev/mik!osd→ ioctl
    → MI_OSD_LayerCreate / WindowCreate / LayerSetAttr
    → utpa2k MApi_GOP_* → GOP0 win0（normal 可见，format5）
    → xcker/utpa2k XC/SC/PNL 输出路由
```

关键点：
- **probe 直接调用的是 `mstar_FB_RegisterCallback`，不是 `mstar_FB_InitContext`**；`MI_OSD_Init` 由回调/helper 路径经 `_fb_ParseOsdcINI` 条件触发。`mstar_FB_InitContext` 只有 `_fb_ParseOsdcINI` 一个调用点（`0x3648`）[V]。这与既有机制图中“probe → InitContext → MI_OSD_Init”的简图不完全一致，需按本节更正/补充限定。
- `_fb_ParseOsdcINI` 在 `0x3640` 读取 `[x23+1068]`（配置缓存）并在其为 0 时才调用 `mstar_FB_InitContext`（`0x3648`）；若此前 `MI_OSD` 已由其它调用方（`dtv_driver`/其它）初始化，`MI_OSD_Init` 入口本身也会检查全局已初始化标志（`0x1818e0` 起）并快速返回。**因此 `MI_OSD_Init` 的实际首个调用者需动态确认**，静态上存在多个入口（fbdev、dtv_driver）。
- `mstar_fbdev_mi` 的 `0x2348` 帮助函数先做 `LayerCreate/WindowCreate`，后调用 `0x2050`（含 `InitContext`）；这一顺序是静态可见的，但由于 `MI_OSD_Init` 的幂等检查以及 `dtv_driver` 也可能先初始化，实际初始化顺序需动态验证。本报告不把“先建层后初始化”作为最终运行态顺序断言。[I][?]

### 3.3 utpa2k：GOP init / window / OSD / clock / DRAM / MIU

**(a) 调用接口层**

```text
MApi_GOP_InitByGOP(gop, &InitInfo)  0x36b380
  → UtopiaOpen(5) / UtopiaOpen(8)
  → UtopiaIoctl(...) → GOPIoctl 0x361fd8 → cmd 0 → Ioctl_GOP_Init 0x35a238

MApi_GOP_GWIN_SwitchGOP(gop) 0x367e78
  → UtopiaIoctl(cmd=0xC03) → Ioctl_GOP_Select 0x360b68

MApi_GOP_GWIN_SetMux(gop, mux) 0x367890
  → UtopiaIoctl(cmd=8) → Ioctl_GOP_SetMux 0x35dc50
       → HAL_GOP_GWIN_SetMUX 0x386700

GOPIoctl cmd 4 → Ioctl_GOP_SetProperty 0x35b718
  property 0x0A 分支 (0x35ba18) → MDrv_GOP_SetGOPEnable2Mode1 0x3769d0
       → HAL_GOP_SetGOPEnable2Mode1 0x386c70
```

**(b) `Ioctl_GOP_Init` 的关键调用序列**（`0x35a238`，本报告直接读取调用目标）[V]：

```text
MDrv_GOP_SetIOMapBase
MDrv_GOP_GWIN_ForceWrite_Update
MDrv_GOP_GetGwinNum / _GOP_SelGwinId2 / MDrv_GOP_Get_MIU_Sel
MDrv_GOP_PerClientInit
MDrv_GOP_GWIN_ForceWrite_Update / SetForceWrite / SetBnkForceWrite
MDrv_GOP_SetIOMapBase
MDrv_GOP_SetVOPNBL(0)                      ; VOP NB 关闭
MDrv_GOP_GWIN_SetPaletteOpt / 2GSetPaletteOpt
MDrv_GOP_Init 0x37e758
  → HAL_GOP_Init 0x385c08（21 个 HAL 写点，既有扫描）
  → HAL_GOP_SetDram_Addr ×2（0x3895f8）
MDrv_GOP_GWIN_SetStretchWin
MDrv_GOP_SetIPSel2SC 0x387c30              ; 0x1F260014
MDrv_GOP_GWIN_EnableTransClr
MDrv_GOP_SetGOPEnable2SC 0x376560           ; 0x1F260018
MDrv_GOP_GWIN_EnableProgressive / SetAlphaInverse
MDrv_GOP_GWIN_SetDstPlane
MDrv_GOP_SetGOPClk 0x3767ec                 ; → HAL_GOP_SetGOPClk 0x3870e8
MDrv_GOP_GWIN_IsGWINEnabled / SetBlending / EnableGwin
MDrv_GOP_InitMux                            ; 写 0x4688 到 0x1ffc
```

**(c) 逻辑寄存器→物理地址映射**（`HAL_GOP_Write16Reg` `0x385598`）[V]：
写函数按逻辑寄存器的 `& 0xff00` 分块，再以物理基址 `x22+8` 存储 `base + w*2`。本报告验证了以下几项：

| 逻辑寄存器 | 物理地址 | 用途 |
|---:|---:|---|
| `0x1ffc` | `0x1F2405F8` | GOP_MUX（5×3-bit） |
| `0x102fb6` | `0x1F26216C` | VOP path / Mode1 类位 |
| `0xb80` / `0xb82` / `0xb86` | `0x1F201700` / `0x1F201704` / `0x1F20170C` | GOP0/1 clk、GOP2 clk、SRAM clk |
| `0x2f0c` | `0x1F260018` | OSD enable（bit15-mux） |
| `0x2f0a` | `0x1F260014` | GOP→SC 输入选择 |

**GOP_MUX 5 字段确认**（详见 §6）：`HAL_GOP_GWIN_SetMUX` 的代码对 mux 值走跳表，其中 mux 0..4 分支分别对 `0x1ffa`/`0x1fee`/`0x1ffc` 的 bits 0-2、3-5、6-8、9-11、12-14 操作，掩码 `7`；`0x1ffc` 写路径用 `w20*3` 移位；`HAL_GOP_InitMux` 写 `0x4688`（identity mux0..4→GOP0..4）；`HAL_GOP_SetGOPEnable2Mode1` 读 `0x1ffc` 并按同样的 5 个 3-bit 字段匹配 GOP，再改 `0x102fb6` 的 5 组位对（bits 4-5、6-7、8-9、12-13、14-15）。

**(d) clock [V]**：`HAL_GOP_SetGOPClk` 对 `0xb80`（GOP0/1 时钟）写 0x0/0x4/0x8/0xc/0x400/0x800/0xc00 等 mask 到 `0x3c`；`0xb82` 为 GOP2 时钟；`0xb86` 为 SRAM 时钟。`HAL_GOP_Init` 与 `MDrv_GOP_SetGOPClk` 都会触及。现有 Linux `mstar-gflip` 没有 0xb80 这组写（属 vendor MI_OSD 路径的缺口）。

**(e) DRAM / MIU [V]**：
- `HAL_GOP_SetDram_Addr 0x3895f8`：按 `_GetBnkOfstByGop` 的 GOP bank 偏移，写每窗口 RB（`0x11f28`/`0x11f3c` 等逻辑号 + 窗口号步进 `0x40`）的低/高 32-bit 地址与长度字段；在 `Ioctl_GOP_Init` 中被调两次（每次内部按窗口数循环）。
- `MApi_GOP_MIUSel 0x36f808` → utpa2k MIU 选择；MI_OSD 初始化时在 `0x180824` 调用；MIU 值来自 `MI_SYS_GetMmapLayout(0x16c)` 返回结构的 **field+4**（0/1/2；1/2 合法）[V]。
- `HAL_GOP_Set_MIU 0x389148` 为 HAL 层写 MIU 相关寄存器；`MDrv_GOP_Get_MIU_Sel` 在 `Ioctl_GOP_Init` 中调用。

**(f) GOP 能力 [V]**：`MApi_GOP_GWIN_GetMaxGOPNum 0x368d78` 通过 `UtopiaIoctl` cmd `0xd` 返回 GOP 数；在板 `00/02` 记录返回 3。`HAL_GOP_GetMaxGwinNumByGOP` 给出 GOP0/1/2 的 GWin 数（2/2/1），本报告未重跑该函数，引用 `06`/`07` 的结论。

**(g) GOP→GFLIP 桥 [V]**：utpa2k 的未定义符号表含 15 个 `_MDrv_GFLIP_*`/`MDrv_GFLIP_*` 导入；重定位显示：
- `MDrv_GOP_GFLIP_Init 0x373110` 调 `_MDrv_GFLIPIO_Init`；
- `GOPOpen 0x34f6d0` 调 `MDrv_GFLIP_InitTimer`；
- `MDrv_GOP_GFLIP_SetGwinInfo 0x373930` 调 `_MDrv_GFLIP_SetGwinInfo`；
- `MDrv_GOP_GFLIP_CSC_Tuning 0x373ee4` 调 `_MDrv_GFLIP_CSC_Calc`；
- 另有 `ClearFlipQueue`、`SetFlipInfo`、`SetMultiFlipInfo`、`GetDWinIntInfo`、`RestoreFromVsyncLimitation`、`HDRInfo` 等。

这说明 **utpa2k 的时序/翻转副作用可能通过 built-in GFLIP 路径发生**（例如 `mstar-gflip` 之外的 GFLIP 状态），因此仅看 GOP 窗口寄存器不能完全排除 GFLIP 的参与；`/dev/gflip` 的用户态调用由 built-in GFLIP 驱动处理（另一代理范围）。本报告不展开 `/dev/gflip` 内核路径。

### 3.4 mik：MI_OSD Init / Layer / Window / mmap

**(a) `MI_OSD_Init` 链 [V]**：

```text
MI_OSD_Init 0x1818b0
  ├─ 全局计数/已初始化检查（0x1818c8..0x1818e8）
  ├─ 未初始化时调用 0x181330
  │    ├─ mi_sys_GetConfigData(0x900)   ; OsdConfig（zorder/dst）
  │    ├─ mi_sys_GetConfigData(0x902)   ; ModelConfig_%d:MMAP_PATH 字符串
  │    └─ mi_osd_InitHW 0x1812a8
  │         └─ helper 0x180338
  │              ├─ MI_SYS_GetMmapLayout(0x16c)  @0x1806c4
  │              ├─ MI_SYS_GetMmapLayout(0x125)  @0x180714
  │              ├─ mi_hwcaps_GetOsdCaps           @0x180768
  │              ├─ mi_sys_GetConfigData(0x244)   @0x18077c
  │              ├─ _MI_OSD_GetMmapMiu(0x16c)     @0x180798
  │              └─ GOP 循环 @0x1807a0..0x180870:
  │                   ├─ 跳过 bootlogo GOP（w25 与配置字节）
  │                   ├─ MApi_GOP_InitByGOP(gop, &InitInfo)
  │                   ├─ MApi_GOP_GWIN_EnableMultiAlpha
  │                   ├─ MApi_GOP_MIUSel
  │                   └─ 条件 MApi_GOP_GWIN_SetGOPDst(9)
  └─ 已初始化则直接返回
```

**(b) `GOP_InitInfo` 的栈布局 [V]**（`0x180680..0x1807f8`）：
- `+0x00 u16` PanelWidth（`IPanel.Width()`）
- `+0x02 u16` PanelHeight
- `+0x04 u16` PanelHStr
- `+0x06 u8` EnableVsyncFlip = 1
- `+0x07 u64` RBAdr = layout(0x16c).qword(+8) + layout(0x16c).qword(+16)
- `+0x0f u32` RBLen = layout(0x16c).dword(+24)
这与 `06`/`00` 一致；本报告直接复核 `0x1806e8..0x180708` 的加载/相加/存储。

**(c) `0x16c` layout [V]**：`MI_SYS_GetMmapLayout(0x16c)` 返回结构（`0x16c`=364，与 `FB_MMAP_ID=364` 相同）；`_MI_OSD_GetMmapMiu` 读 `field+4` 作为 MIU id（1/2 合法，0→0，>2 报错 3）。同一 layout 的 `+8/+16/+24` 被 `mi_osd_InitHW` 用于 GOP RB。`0x125` 是第二块 RB / 其他 mmap 区。`07` 确认 `0x16c` 名称为 `directfb_frame1`。

**(d) `MI_OSD_LayerCreate` [V]**：
- 入口 `0x17f320`；`0x17f3f8` 从 `x21`（config）取 `w22 = config[0]`；`cmp w22,#4; b.ls` → 0..4 合法；不合法报错/返回。
- `0x17fa7c` `w0 = w26`（`uxtb w26,w22`）；`0x17fab4` 调 `MApi_GOP_GWIN_SwitchGOP`。
- 之后对 window/layer 控制字段（`config+8/+12/+16/+20/+24/+28` 等）写入并调用 `MApi_GOP_GWIN_SetGOPDst`、`MApi_GOP_GWIN_Set_STRETCHWIN/HSCALE/VSCALE`、`MApi_GOP_GWIN_EnableTransClr`、`MApi_GOP_GWIN_SetBlending`、`MApi_GOP_GWIN_OutputColor`、`MApi_GOP_GWIN_SetBnkForceWrite`、`MApi_GOP_MIUSel`、`MApi_GOP_SetConfigEx`（2 次）、`MApi_GOP_MIXER_SetOutputTiming` 等。
- **结论：layer 的 GOP 由调用方 `config[0]` 决定，不由 OsdConfig zorder 反推 [V]**。

**(e) `MI_OSD_WindowCreate` [V]**：`0x169460`，调用 `MApi_GOP_GWIN_CreateWin_Assign_32FB`（一次）、`GetGwinNum`、`Switch2Gwin`、`SetBlending`、`SetYCSwap/UVSwap`、`MI_OS_CreateQueue` 等；window 由 `GetFreeWinID` 动态分配，非固定 window0。

**(f) 用户态到内核的 MI_OSD 入口 [U]**：`libmi3.so` 通过 `/dev/mik!osd` 调 `MI_OSD_LayerCreate` 等；`/dev/mik!disp` 调 `MI_DISP_*`；`utpa2k` 通过 `/proc/utopia`/ioctl 接收 GOP 请求。`mik` 的 `mi_sys_GetConfigData` 读取 `0x900/0x902/0x244` 等配置。

### 3.5 xcker：PNL/SC 编排与窗口使能

xcker 的显示相关导出均为 `MI_DISP_IMPL_XC_*`/`MI_DISPOUT_IMPL_*` 高层入口，实际实现分两类：
1. 直接调用 `MApi_XC_EX_*` / `MApi_PNL_*`（这些符号 **由 utpa2k 定义**，xcker 只 import）[V]。
2. 调用 `MApi_XC_*` / `MApi_PNL_*` 的 utpa2k 实现，最终落到寄存器。

| xcker 入口 | 地址 | 主要下游 (utpa2k/其它) | 说明 |
|---|---:|---|---|
| `MI_DISP_IMPL_XC_InitPanel` | `0xfee0` | helper `0xeac8` → `MApi_PNL_SetSTRInfo`、`MApi_PNL_EX_SkipTimingChange` 等 | 初始化 panel 信息/时序 |
| `MI_DISP_IMPL_XC_Init_EX` | `0x2a2b8` | `MApi_XC_EX_Mux_Init`（`0x2a82c`）、`MI_DISP_IMPL_XC_CFD_Control`、`MI_DISP_IMPL_XC_Init_HDMIRx`、`MApi_XC_PCMonitor_EX_Init` | 系统级 XC 初始化（含 mux） |
| `MI_DISP_IMPL_XC_SetConnect_EX` | `0x2af40` | `MApi_XC_EX_Mux_CreatePath/DeletePath/EnablePath/GetPathInfo`、`MApi_XC_EX_SetInputSource`、`MApi_XC_EX_set_FD_Mask_byWin`、`MI_DISP_IMPL_XC_CheckInitStatus_EX`、`CFD_Control` | 创建/使能/删除 SC/XC 输入路径；`MsOS_SetEvent`×16 同步 |
| `MI_DISP_IMPL_XC_EnableWindow_EX` | `0x12998` | `MApi_XC_EX_EnableMainWindow`、`EnableSubWindow`、`DisableSubWindow`、`SetDispWinToReg`、`GetDispWinFromReg` | 主/子窗口使能 |
| `MI_DISP_IMPL_XC_SetWin_EX` | `0x32f60` | `MApi_XC_EX_EnableWindow`、`MApi_XC_EX_EnableSubWindow`、`MApi_XC_EX_EnableFrameBufferLess`、`MApi_XC_EX_OutputFrameCtrl`、`MApi_XC_ACE_ColorCorrectionTable` 等 | 窗口属性/输出控制 |
| `MI_DISP_IMPL_XC_EnableOverDrive` | `0xe568` | `MApi_PNL_OverDriver_Enable` | panel overdrive（PNL 寄存器在 utpa2k 实现） |
| PNL 输出配置 helper（未命名，`0xe6c8`/`0xe820`/`0xe854`/`0xe894`/`0xe8e4`） | — | `MApi_PNL_MOD_OutputConfig_User` | PNL 输出配置（USER 分支） |
| PNL 通道顺序 helper（未命名，`0xe91c`/`0xe9a8`） | — | `MApi_PNL_MOD_OutputChannelOrder` | PNL 通道顺序（USER 分支） |

- **PNL 实际写入**：`MApi_PNL_MOD_OutputConfig_User`（utpa2k `0x319e10`）经 `UtopiaIoctl cmd 0x19`；`MApi_PNL_MOD_OutputChannelOrder`（utpa2k `0x31a0d0`）经 `UtopiaIoctl cmd 0x1a`；具体物理寄存器写入在 utpa2k/utopia 服务内部，本报告未逐条展开。运行态 PNL 通道顺序在 `0x1F206420..2C`（`0x89AB/0x4567/0x0123/0x00DC`）与 Android/Linux 相同 [R]。
- **Xcker 的调用者**：`mik` 的 `MI_DISP` 代码调用 `MI_DISP_IMPL_XC_SetConnect_EX`（`0xcaeb4`、`0xd4900`…）、`SetWin_EX`（`0xb9f50`、`0xcaf68`…）、`EnableOverDrive`（`0xfc7f4`）、`Init_EX`（`.text.unlikely` 中 `0xee90`/`0xf220`）等 [V]。即 `MI_DISP`（用户态 `/dev/mik!disp` → mik）→ xcker → utpa2k。
- **SC mux/window 运行态**：`0x1F201754=0x0C`、`0x1F205C04=0x0630`、`0x1F264040=0x2C01`（Android normal）[R]。这些由 `MApi_XC_EX_*` 路径写入；本报告未在 xcker 里逐条定位到具体函数与位的映射，列为待动态追溯。

### 3.6 mstar_fbdev_mi：FBDEV0 配置、fbN 注册、MI_OSD 触发

**(a) 模块结构与 `init_module` [V]**：
- `init_module` 位于 `.init.text+0x840`；注册 platform driver（`__platform_driver_register`，driver 对象 `.data+0x1c0`）和 platform device（`.data+0x270`）。
- platform driver 的 probe 函数是 `.init.text+0`（`.data` 重定位 `probe=.init.text+0`）。probe 流程（从 `.init.text` 调用序列）：
  - `filp_open` 读 `OsdDefine.ini`/`OsdConfig.ini`（字符串 `open /config/OSD/OsdDefine.ini failed!`、`open /tvconfig/config/OSD/OsdDefine.ini failed!`、`.../proc/cmdline`）
  - `alloc_and_init_ini_tree`、`foreach_section`、`dump_ini`
  - `framebuffer_alloc`（`fb_info` 大小 0x388）、`memcpy` 模板 fix/var
  - `mstar_FB_RegisterCallback`（`0x47d0`）→ `MI_OSD_RegisterCallback(0, cb, …)`
  - `fb_alloc_cmap`、`register_framebuffer`、`printk`
  - 清理路径含 `unregister_framebuffer`、`fb_dealloc_cmap`、`framebuffer_release`
- 该 probe **不直接调用** `MI_OSD_Init`、`MI_OSD_LayerCreate` 或 `_fb_ParseOsdcINI`；它只注册 fbdev 和 MI_OSD 回调。`MI_OSD_Init` 只在 `_fb_ParseOsdcINI`（`0x3648`）条件调用。[V]

**(b) `[FBDEV0]` 配置 [C]**（`OsdDefine.ini`）：

```ini
[MBOOTLOGO]
BOOTLOGO_GOPINDEX = 2
[FBDEV0]
FB_LAYER_ID = 1
FB_WINDOW_WIDTH = 1280
FB_WINDOW_HEIGHT = 720
FB_WINDOW_FORMAT = 8
FB_MMAP_ID = 364          ; = 0x16c
FB_DFB_RESERVED = 1
```

模块字符串明确检查这些键缺失（`KeyWord FB_LAYER_ID not set!` 等）[V]。`_fb_ParseOsdcINI` 把 `FB_LAYER_ID` 写入对象 `+4`、`FB_WINDOW_WIDTH/HEIGHT` 写入对象 `+0x1c/+0x20`、`FB_MMAP_ID` 用于 `MI_SYS_GetMmapLayout` 相关调用；`mstar_FB_getCurTiming` 在 `0x23ac/0x23b0` 把当前 timing（运行态 1920×1080）写入对象 `+0x1c/+0x20`，覆盖 ini 的 1280×720（实际使用当前 timing）[V]。

**(c) 回调/层创建链 [V]**：
```text
mstar_FB_RegisterCallback(0, cb=0x2640, arg)
  → MI_OSD_RegisterCallback(0, cb, arg)

回调 0x2640:
  打印 "enter into bootlogo callback"
  → helper 0x2348(x0 = 控制对象 x22)
       ├─ mstar_FB_getCurTiming
       ├─ mstar_FB_LayerCreate(x22+4) → MI_OSD_LayerCreate(config=x22+4)
       ├─ mstar_FB_WindowCreate(x0=x22, x1=&win) → MI_OSD_WindowCreate
       ├─ mstar_FB_SurfaceCreate / Clear
       ├─ EnableTransClr / SetBlending / EnableMultiAlpha
       └─ helper 0x2050 (MI_SYS config + _fb_ParseOsdcINI)
```
`x22` 是 `[parent+0x880]` 取出的控制对象；`x22+4` 正是 `FB_LAYER_ID` 字段。`MI_OSD_LayerCreate` 的 `config[0]` 即该字段 → **vendor FBDEV0 的 GOP index = FB_LAYER_ID = 1 → GOP1 是强推断 [I]**。本模块内搜索不到对 `+0x880` 的直接 `str`，也没有对 `x22+4` 的直接 store（解析 helper 通过通用 ini 键表写），所以最后一步未闭合，不能标为已确认。

**(d) fbN 与 built-in fb0 的关系 [V][I]**：
- built-in `mstar_fb`（Image 内 initcall）先 `register_framebuffer`，`mstar_fbdev_mi` 在 `early-boot` 的 `insmod` 后 probe 再注册。按注册顺序，built-in 一般为 `fb0`，vendor 为下一个空闲 `fbN`（常见 `fb1`）[I]；**没有 `/proc/fb`/`/sys/class/graphics/fb*` 原始运行态抓取，fbN 不能标为已确认**（与 `07` 审计一致）。
- `[FBDEV0]` 是 vendor controller 编号，`.data` 中是 vendor 自己的 `fb_info`，**不等于 `/dev/fb0`**；`FB_LAYER_ID=1` 是 OSD layer/GOP 索引，也不是 Linux fb 编号。[V]
- built-in `mstar_fb` 的窗口写（`_fb_gwin_update`）只在 `comm` 以 `recovery` 为前缀的进程 pan/blank 时发生，normal 不写窗口；因此 Android normal 的 GOP0 win0（`0x4051`、format5、`W_RBLK=0x30244000`）不是 built-in fb0 产生的。[K][R]

**(e) `mstar_fbdev_mi` 的 ioctl/操作 [V]**：`virtualfb_ioctl`（`0x5420`）转发到 `mstar_FB_*`；其中 `mstar_FB_LayerCreate/Destroy`、`WindowCreate/Destroy`、`SurfaceCreate/...`、`SetLayerSize/Attr`、`SetBlending`、`EnableGwin`、`EnableTransClr_EX`、`SetHMirror/VMirror`、`SetLayerBrightness/Contrast`、`WindowFlipByExternQueue/Surface` 都是 MI_OSD 调用的薄封装。`mstar_FB_InitContext` 是唯一直接调用 `MI_OSD_Init` 的函数。

### 3.7 dtv_driver：MI_OSD/MI_DISP 的第三使用方

- 导入大量 `MI_DISP_*`（`MI_DISP_Init`、`MI_DISP_Open/Close`、`MI_DISP_OpenController`、`GetController`、`SetInputRect`/`SetOutputRect`、`Flip`、`SetFreeze` 等）和 `MI_OSD_*`（`MI_OSD_Init`、`LayerCreate`、`WindowCreate`、`BeginDraw/EndDraw`、`FillRect`、`Bitblit` 等）[V]。
- 内部代表调用点：
  - `MTGVDO_Init` → `MI_DISP_Init`（`0xd3ed0`；另 `MTGPHOTO4K_Init` 等也调 `MI_DISP_Init`）。
  - `MTGOSD_Init` → `MI_OSD_Init`（`0xf896c`）；`MTGOSD_PLA_FlipTo` → `MI_OSD_LayerCreate`（`0xf9470`）、`MI_OSD_WindowCreate`（`0xf953c`）。
- `dtv_driver` 不含 `register_framebuffer`/`framebuffer_alloc` 导入，**不是 fbdev 提供者**；它对 `MI_OSD` 的使用是 TV OSD（`MTGOSD_*`）路径，属于另一条并行 OSD 层，可能参与 GOP 选择/窗口初始化，需动态确认其是否早于 fbdev 的 `MI_OSD_Init`。
- `MTGOSD_MMU_Enable/GetEnable` 字符串存在，说明 dtv 侧也涉及 MMU/MIU 配置 [V]。

### 3.8 与 built-in fb0、GFLIP 的边界

- **built-in fb0（另一代理 / 02 主责）**：Image 内 `mstar_fb_probe` 做 GOP0 全局 init 并注册 fb0；`mstar_fb_pan_display` 只在 `comm` 前缀 `recovery` 时调 `_fb_gwin_update`（format7、`0x2D100000`）。vendor 模块不直接调用 built-in `mstar_fb` 的符号；二者通过同一 GOP 寄存器窗口共享硬件，通过 `MI_OSD`/`MI_OSD_RegisterCallback` 建立“bootlogo 释放后创建 vendor layer”的握手（`MI_OSD_RegisterCallback` 是 mik 的符号）。[K][V]
- **GFLIP（`/dev/gflip`，另一代理范围）**：`utpa2k` 导入并调用 built-in GFLIP 驱动的 `_MDrv_GFLIP_*`（见 §3.3(g)）；`libutopia.so` 打开 `/dev/gflip` 并含 `GOPIoctl`、`UtopiaOpen`；`libutopia` 还打开 `/dev/miomap`。`utpa2k` 的 `GOPOpen`/`MDrv_GOP_GFLIP_*` 是 GOP 与 GFLIP 翻转/中断/CSC 的桥接层。**本报告不展开 `/dev/gflip` 的内核 ioctl 内部实现**，仅指出此边界，以免重复另一代理的结论。
- **vendor 模块不写 built-in `mstar_fb` 的窗口**：`mstar_fbdev_mi`/`mik`/`xcker` 不 import `_fb_gwin_update` 或 `mstar_FB_*` 的 kernel 符号；`utpa2k` 的 GOP 写路径独立。”normal 可见窗口写者”候选包括 HWC/MI_OSD、built-in GFLIP、其它未取得用户态；目前无法静态闭环。

---

## 4. 内存矩阵

### 4.1 MMIO / 寄存器 bank（物理地址）

| 区域 | 地址 | 说明 |
|---|---|---|
| 显示 RIU 基址 | `0x1F200000` | mboot/`HAL_GOP_Write16Reg` 的块基址（`mstar_pm_base=0x1F000000` + 0x200000）；`android-gop-dump.txt` 的 `RIU 0xefb80000` 是用户态 ioremap 后的虚拟基址 |
| GOP0 global | `0x1F240400` | GOP 实例步进 `0x600`；global 子 bank 步进 `0x200` |
| GOP0 win0 / win1 | `0x1F240600` / `0x1F240680` | 窗口步进 **0x80**（运行态/布局确认）；每窗口字段：W_CTRL0 +0x00、W_RBLK +0x04/+0x08、W_HEND/VEND +0x14/+0x20、W_PITCH +0x24、W_ALPHA +0x28、W_SIZE +0x40 等 |
| GOP0 CSC 矩阵 / 控制 | `0x1F240800` / `0x1F240880` | `_HAL_GOP_SetGwinInfo` 写控制字 bit4；`MHal_GOP_GWIN_SetColorMatrix` 写矩阵 |
| GOP1 global / win0 / CSC 控制 | `0x1F240A00` / `0x1F240C00` / `0x1F240E80` | |
| GOP2 global / win0 / CSC 控制 | `0x1F241000` / `0x1F241200` / `0x1F241480` | |
| GOP 辅助寄存器 | `0x1F24043C`(HS_PIPE)、`0x1F2404F0`(MULTI_ALPHA)、`0x1F240540`(BANK_FWR)、`0x1F2405DC`(OC)、`0x1F2405F8`(GOP_MUX)、`0x1F24047C`(MIU_SEL) | |
| GOP 时钟 | `0x1F201700`(GOP0/1)、`0x1F201704`(GOP2)、`0x1F20170C`(SRAM) | 逻辑 `0xb80/0xb82/0xb86` |
| OSD enable / GOP→SC | `0x1F260018` / `0x1F260014` | 5 个 mux 的 bit(15-mux) / GOP 输入选择 |
| SC1 mainwin mux / window | `0x1F201754` / `0x1F205C04` | Android normal `0x0C` / `0x0630` |
| SC window enable | `0x1F264040`（另有 `0x1F264004`/`0x1F26407C`） | Android normal `0x2C01`（Linux 对照 `0x2001`） |
| VOP path / Mode1 | `0x1F26216C` | 低 2 位 VOP path=2；Android `0xC2`、Linux `0x02` |
| XC timing | `0x1F262010/14/18/1C` | 运行态 `0xA8/0xFA7/0x27/0x896` |
| PNL channel order + misc | `0x1F206420..2C` | `0x89AB/0x4567/0x0123/0x00DC` |
| PNL 区域 | `0x1F223C00` 起 | PNL 读值（`0x5555/0x55`…） |

### 4.2 保留 RAM / 缓冲区（env + `MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h`）

| 区域 | 地址 | 大小 | 对齐 | 来源 |
|---|---|---:|---:|---|
| `MI_GOP_REGDMA_BASE` | `0x24010000` | `0x2000` | `0x4000` | MMAP |
| `MI_BOOTLOGO_BUF` | `0x24E00000` | `0x1000000` (16MiB) | `0x1000` | env/MMAP；bootlogo GOP2 |
| `MI_AN_HWC_GOP_BUF` | `0x28F3A000` | `0x1800000` (24MiB) | `0x1000` | MMAP |
| `MI_GOP_GWIN_RB` | `0x2D100000` | `0x1000000` (16MiB) | `0x1000` | MMAP/env |
| `MI_AN_RECOVERY_BUF` | `0x2D100000` | `0x2000000` (32MiB) | `0x1000` | MMAP/env |
| `MI_LINUX_FBDEV_BUF` | `0x2E100000` | `0x1000000` (16MiB) | `0x1000` | MMAP |
| `MI_AN_FBDEV_GOP_BUF` | `0x2F100000` | `0x1E00000` (30MiB) | `0x10000` | MMAP |
| `fb0` 缓冲（built-in/recovery_fbaddr） | `0x2D100000` | `0x7E9000` (1920×1080×4) | 实际 1MiB | env `recovery_fbaddr=0x2D100000` |
| vendor FBDEV0 | `FB_MMAP_ID=0x16C` → `directfb_frame1` 动态 heap | DTB max_size `0x1200000` | — | `[FBDEV0]`/DTB/mik |
| `MI_MBOOT_MEM_USAGE` | `0x07400000` | `0x2400000` | — | env |
| `MI_MENULOAD_BUF` | `0x23FB8000` | `0x20000` | — | env |
| `MI_DISP_AUTO_DOWNLOAD` | `0x25E0C000` | `0x32E000` | — | env |
| `MI_DISPOUT_DEMURA` | `0x2C93C000` | `0x300000` | — | env |
| `MI_DISP_FRC_R2` | `0x31D03000` | `0x500000` | — | env |
| `MI_VE_FRAME_BUF` | `0x24A39000` | `0x260000` | — | env |
| `MI_CM4_VOICE` | `0x30F00000` | `0x200000` | — | env |

覆盖关系：`MI_AN_RECOVERY_BUF`（`0x2D100000..0x2F100000`）**完整覆盖** `MI_GOP_GWIN_RB`（`0x2D100000..0x2E100000`）和 `MI_LINUX_FBDEV_BUF`（`0x2E100000..0x2F100000`），不是“前部”。[V][C]

### 4.3 MI_OSD mmap / layout

- `MI_SYS_GetMmapLayout(0x16c=364)`：`FB_MMAP_ID=364` 与 `MI_OSD_Init`/`_MI_OSD_GetMmapMiu` 的 0x16c 相同。
  - `field +4`（u32）= MIU id（`0/1/2`；1/2 合法）。
  - `qword +8` + `qword +16` = GOP RB 起始地址；`dword +24` = RBLen；写入 `GOP_InitInfo` 的 `+0x07/+0x0f`。
- `MI_SYS_GetMmapLayout(0x125=293)`：另一块 RB / 配置；同结构在 `0x180714` 取用。
- `MI_SYS_GetConfigData(0x900)`/`(0x902)`：OsdConfig/ModelConfig 路径；`(0x244)`：MI capability/config（0x244=580）；`(0x16c)` 名称由 `07` 确认为 `directfb_frame1`。
- `MI_OSD_Init` 的 `GOP_InitInfo` 栈结构（`+0x00/+0x02/+0x04/+0x06/+0x07/+0x0f`）见 §3.4(b)。

### 4.4 对齐

- `0x2D100000` 实际 1MiB 对齐，但 MMAP 配置写 `0x1000`；配置对齐与地址实际属性不同。
- `MI_AN_FBDEV_GOP_BUF` 对齐 `0x10000`；`MI_GOP_REGDMA_BASE` `0x4000`；其余 `0x1000`。
- GOP 窗口地址由 `_HAL_GOP_SetGwinInfo` 按 32B 对齐；`W_RBLK` 快照 `0x30244000` 为 32B 对齐；`W_SIZE=0x7E9000` = 1920×1080×4；`fb0 smem_len=0x7E9000`、`line_length=7680` 与之相符。
- `FB_WINDOW` 初始 1280×720/format8 只是 ini 配置；`mstar_FB_getCurTiming` 写入当前 timing（1920×1080）覆盖对象 `+0x1c/+0x20`，运行态实际窗口几何以 1920×1080 为主。[V]

---

## 5. 寄存器矩阵（写入者 / 时机 / 运行态 / 证据）

| 物理地址 | 字段/bit | 写入函数/API | 写入时机 | 运行态值（Android normal） | 证据 |
|---|---|---|---|---|---|
| `0x1F2405F8` | GOP_MUX，5×3-bit | `HAL_GOP_GWIN_SetMUX 0x386700`；`HAL_GOP_InitMux 0x3864c8` 写 `0x4688`；`MApi_GOP_GWIN_SetMux` cmd 8 | GOP init/mux 设置；`Ioctl_GOP_Init` 末尾写 identity | `0x81`（Linux `0x42`） | [V][R] |
| `0x1F24043C` | HS_PIPE | `HAL_GOP_SetPipeDelay`（`MDrv_GOP_GWIN_SetDstPlane` 路径） | GOP 初始化/SetDstPlane | `0x11C` | [R]（[K] built-in 同读） |
| `0x1F2404F0` | MULTI_ALPHA | `HAL_GOP_Init`/`EnableMultiAlpha` | GOP init | `0x1790` | [R] |
| `0x1F240540` | BANK_FWR | `MDrv_GOP_GWIN_SetBnkForceWrite`（`Ioctl_GOP_Init` 调用） | GOP init | 未抓 | [V] |
| `0x1F24047C` | MIU_SEL | `MApi_GOP_MIUSel`（`_MI_OSD_GetMmapMiu` 的 MIU id）/`_fb_gwin_update` | MI_OSD init / recovery pan | `0x1000` | [V][R] |
| `0x1F240600` | W_CTRL0：bit0 enable、[7:4] format、bit14 blend | `MApi_GOP_GWIN_SetWinInfo` / built-in `_MDrv_GOP_SetGwinInfo`（recovery） | MI_OSD/HWC 建窗口；built-in 仅 recovery | `0x4051` | [V][R] |
| `0x1F240604/608` | W_RBLK 64 位 | `MApi_GOP_GWIN_SetWinInfo`；`HAL_GOP_SetDram_Addr` 初始化 RB；`MApi_GOP_GWIN_CreateWin_Assign_32FB`/`Map32FB2Win` 绑定 | 建窗/更新 | `0x30244000`（逐帧变化的历史值 `0x2F100000`） | [V][R] |
| `0x1F240614/620/624` | W_HEND/W_VEND/W_PITCH | 同上 | 同上 | `0x780/0x438/0x780`（1920×1080） | [R] |
| `0x1F240628` | W_ALPHA | `SetBlending`/窗口 alpha | 建窗 | `0x80FF` | [R] |
| `0x1F240640/644` | W_SIZE | 窗口配置 | 建窗 | `0x9000/0x7E`（组合 `0x7E9000`） | [R] |
| `0x1F240680` | win1 W_CTRL0 | 窗口配置 | — | `0x0060`（disabled） | [R] |
| `0x1F240880`/`0x1F240E80`/`0x1F241480` | CSC 控制字 bit4 等 | `_HAL_GOP_SetGwinInfo`；`MHal_GOP_GWIN_SetColorMatrix 0x38a928` | 建窗/CSC 设置 | `0x30/0x30/0x0D` | [V][R] |
| `0x1F260018` | OSD enable bits（mux0→bit15） | `HAL_GOP_SetGOPEnable2SC 0x387918`；`InitGopPart`（条件） | GOP init/SetGOPEnable2SC | `0xF800`（Linux `0xD800`） | [V][R] |
| `0x1F260014` | GOP→SC 输入选择 | `HAL_GOP_SetIPSel2SC 0x387c30`（逻辑 `0x2f0a`） | GOP init | `0x0808` Android/Linux 相同 | [V][R] |
| `0x1F26216C` | bits[1:0] VOP path；bits[4-5]/[6-7]/[8-9]/[12-13]/[14-15] Mode1 | `Ioctl_GOP_SetProperty` property 0x0A → `MDrv_GOP_SetGOPEnable2Mode1` → `HAL_GOP_SetGOPEnable2Mode1 0x386c70`；另 `MDrv_GOP_VOP_Path_Sel` 写低 2 位 | property 0x0A 路径（调用者未确认） | `0xC2`（Linux `0x02`） | [V][R] |
| `0x1F262010/14/18/1C` | XC timing | 由 XC/PNL 初始化（xcker/utpa2k PNL） | boot 早期 | `0xA8/0xFA7/0x27/0x896` | [R] |
| `0x1F201700/704/70C` | GOP0/1、GOP2、SRAM clk（0xb80/0xb82/0xb86） | `HAL_GOP_SetGOPClk 0x3870e8` | GOP init | 未抓 | [V] |
| `0x1F201754` | SC1 mainwin mux | xcker/utpa2k `MApi_XC_EX_*`（具体函数未逐一映射） | 输出路由 | `0x0C`（Linux `0x00`） | [R] |
| `0x1F205C04` | SC1 window | 同上 | 同上 | `0x0630`（Linux `0x0000`） | [R] |
| `0x1F264040` | SC window enable | 同上 | 同上 | `0x2C01`（Linux `0x2001`） | [R] |
| `0x1F206420..2C` | PNL channel order | xcker PNL 输出 helper → `MApi_PNL_MOD_OutputChannelOrder 0x31a0d0` | 启动 | `0x89AB/0x4567/0x0123/0x00DC` | [V][R] |
| `0x1F201700..` | GOP 相关时钟 | `HAL_GOP_SetClock 0x387438`（另一入口） | GOP init | 未抓 | [V] |

补充说明：
- **GOP_MUX 的 identity 值 `0x4688` 是 `Ioctl_GOP_Init` 的结果**；若后续不再写回 OsdConfig 的 `0x81`，运行态会停留在 `0x4688`。Android normal 为 `0x81`，说明有 `SetMux` 路径在初始化之后重新写入（由 mik/OSD/用户态实际调用，具体调用者待 ftrace）。[V][R][?]
- **`MApi_GOP_SetConfigEx`** 的 type 映射在 `0x370888` 直接可见：type 9 → property `0x25`（`0x370a88`）；`MI_OSD_LayerCreate`/`_MI_OSD_WindowReSize` 走此路径（ftrace 已有记录）。property `0x25` 不写 `0x0A`/Mode1。因此 **Mode1 不是 via SetConfigEx**。[V][R]
- **`HAL_GOP_SetGOPEnable2Mode1` 的位语义**：按 GOP_MUX field 找到匹配的 mux 后，对 `0x102fb6` 的对应 2-bit 组做置/清（bits 4-5/6-7/8-9/12-13/14-15）；mux0→bits4-5、mux1→6-7、mux2→8-9、mux3→12-13、mux4→14-15。Android `0xC2` 对应 bit6/7 置位，与 GOP_MUX=0x81 中 GOP0→mux1 的匹配一致。[V]（解释性，非写者归因）

---

## 6. GOP_MUX 5 个 3-bit field 的核实（专项）

**直接证据（utpa2k，在板）[V]：**

1. `HAL_GOP_GWIN_SetMUX 0x386700`：
   - 入口 `cmp w20,#0x16`（mux 值参数上界 0x16）；mux 值经跳表进入 5 个分支。
   - `0x38679c`：`ubfiz w2,w22,#3,#13`（mux1 字段）写逻辑 `0x1ffa`；
   - `0x38680c`：`ubfiz w2,w22,#6,#10`（mux2）写 `0x1ffa`；
   - `0x386824`：`ubfiz w2,w22,#9,#7`（mux3）写 `0x1ffa`；
   - `0x38683c`：mux0 写 `0x1ffa` bits0-2；
   - `0x386884`：`lsl w2,w20,#2; sub w2,w2,w20`（=mux×3）；`mov x3,#7`；写逻辑 `0x1ffc`；对应 mux4（bits 12-14）或按跳表分支的 `0x1ffc` 字段。
   - 掩码/移位覆盖 0、3、6、9、12 五个 3-bit 字段。
2. `HAL_GOP_InitMux 0x3864c8`：`HAL_GOP_Write16Reg(x0, 0x1ffc, 0x4688, 0xffff)` → `0x4688` 解为 bits[2:0]=0、[5:3]=1、[8:6]=2、[11:9]=3、[14:12]=4（identity mux0..4→GOP0..4）。
3. `HAL_GOP_SetGOPEnable2Mode1 0x386c70`：`HAL_GOP_Read16Reg(0x1ffc)` 后 `and 0x7`、`ubfx #3,#3`、`ubfx #6,#3`、`ubfx #9,#3`、`ubfx #12,#3` 逐字段比较 GOP index（`cmp` 5 次），再写 `0x102fb6` 的对应字段。
4. `HAL_GOP_SetGOPEnable2SC 0x387918`：读取 `0x1ffc` 并扫描 5 个字段（与 0x1F260018 的 5 个 mux 位对应）。

**结论**：GOP_MUX 为 **5 个 3-bit field**，mux0..4，寄存器物理地址 `0x1F2405F8`。`0x42`（Linux）低 3 字段解码为 mux0=GOP2、mux1=GOP0、mux2=GOP1（第三字段=2）；`0x81`（Android）为 mux0=GOP1、mux1=GOP0、mux2=GOP2（与 `00`/`06` 解读一致，不以本报告为准的数值解读可按字段展开）。`01`/`02` 的“只有 mux0..2/3 字段”说法**错误**。

**遗留**：env `GOP_SET_MUX=2:0:1:3` 给出 4 对 `(2,0),(0,1),(1,2),(3,3)`，若全部写入 5 字段寄存器应得 `0x642`，但运行态/环境读回是 `0x42`。可能原因：(a) 该次启动 env 与 12-04 dump 不同；(b) 第 4 对（GOP3）被 HAL/驱动过滤或只对前 3 个有效 mux；(c) 后续阶段重写。静态证据不能区分。**待动态/启动期读取确认**。[?]

---

## 7. HWC / MI_OSD 层与 GOP/window 的映射：静态能确认到什么程度

### 7.1 已确认（静态）

1. **layer→GOP**：`MI_OSD_LayerCreate` 的 `config[0]` 是 GOP index（0..4 合法），直接传给 `MApi_GOP_GWIN_SwitchGOP`；GOP 选择不由 OsdConfig zorder 反推。[V]
2. **window 分配**：`MI_OSD_WindowCreate` 调用 `MApi_GOP_GWIN_CreateWin_Assign_32FB`，其内部 `SwitchGOP → GetFreeWinID → Map32FB2Win`；window 是动态分配，不是固定 window0。[V]
3. **fbdev 层配置**：`mstar_fbdev_mi` 的 `[FBDEV0]` 解析出 `FB_LAYER_ID=1`、`FB_WINDOW_*`、`FB_MMAP_ID=364`；`mstar_FB_LayerCreate` 把对象 `+4` 首字作为 config[0] 传 `MI_OSD_LayerCreate`。[V]
4. **运行态**：Android normal 只看到 GOP0 win0 enabled（format5、blending、`W_RBLK=0x30244000`）；GOP0 win1、GOP1 win0、GOP2 win0 均 disabled（`0x0060`/未使能）。GOP_MUX=0x81。SC1 mux=0x0C、SC1 window=0x0630、SC window enable=0x2C01。[R]
5. **用户态路径存在**：`libmi3` 通过 `/dev/mik!osd` 发 `MI_OSD_LayerCreate` ioctl；`libmi3` 依赖 `libutopia`；`libutopia` 打开 `/dev/gflip`、`/dev/miomap`；ftrace 记录到 `MApi_GOP_SetConfigEx ← _MI_OSD_WindowReSize ← MI_OSD_LayerSetAttr ← MI_DEV_UserCopyIoctl`（`graphic_mi_work` 任务）[R]，证明存在用户态 MI_OSD layer 操作。

### 7.2 未确认（缺库/缺调用者）

1. **HWC 实际实现**：`vendor.hwcomposer-2-3` 二进制、service rc、`/system/etc/hwcomposer13.ini` 未取得；`mstar.hardware.hwcomposer.composer@2.3.so` 只是 HIDL 传输层。**无法确认 HWC 创建了哪些 layer、每个 layer 的 config[0] 是哪一 GOP、window 号是多少**。
2. **HWC ↔ MI_OSD 哪个进程调用**：ftrace 只有 `graphic_mi_work`、`MI_DEV_UserCopyIoctl` 的记录，未抓到用户进程/executable。
3. **vendor FBDEV0 → GOP1 的最后一步**：模块内只有 `[parent+0x880]` 的 load，无 `+0x880`/对象 `+4` 的 store 可直接证明（解析 helper 可能通过键表写入）；`FB_LAYER_ID=1` → GOP1 为**强推断**，不是已确认。
4. **`MI_OSD_LayerCreate` 的 `config[0]` 在真实 HWC 调用中取值**：`libmi3` 有封装，但传入 config 的构造过程在未取得的 HWC 实现/配置中？未确认。
5. **可见 GOP0 win0 的最终写者**：MI_OSD 路径（基于 `MI_OSD_WindowCreate` 的 32FB 绑定）是主要候选，但 built-in GFLIP 可能通过 `_MDrv_GFLIP_*` 参与翻转/窗口更新，不能排除；静态不能唯一定位 `0x30244000` 的写入函数。
6. **MIUR/Win 的 `GOP` 序号与 `FB_LAYER_ID` 是否被 bootlogo GOP 跳过逻辑影响**：`mi_osd_InitHW` 会跳过 bootlogo GOP（`w25` 与配置字节），`FB_LAYER_ID=1` 与 `BOOTLOGO_GOPINDEX=2` 不同；但 `MI_OSD_LayerCreate` 不跳过 bootlogo GOP（其 config 由调用方决定），需动态确认 HWC 是否给 bootlogo GOP 建层。
7. **`MI_OSD_Init` 的实际首个调用者**：fbdev 回调路径、dtv_driver 路径均存在；`MI_OSD_Init` 有全局已初始化检查，谁先触发未确认。

---

## 8. 复核既有说法：错误 / 冲突 / 需修正

| # | 既有说法/位置 | 复核结论 | 正确证据 |
|---|---|---|---|
| 1 | `01`/`02`：GOP_MUX 是“3 个 3-bit field（mux0..2）” | **错误**，应为 5 个 3-bit field | utpa2k `HAL_GOP_GWIN_SetMUX 0x386700` 对 mux0..4 用 bits 0/3/6/9/12；`HAL_GOP_InitMux` 写 `0x4688`；`HAL_GOP_SetGOPEnable2Mode1 0x386c70` 读 `0x1ffc` 按 5 个 3-bit 字段比较 [V] |
| 2 | `01`/`02`：GOP_SET_MUX 解析出的 4 对 `(2,0),(0,1),(1,2),(3,3)` 应完整反映到寄存器（推断 `0x642`） | **不能这样推**：运行态/环境为 `0x42`，0x642 只是按 4 个 field 写入时的理论值；第 4 对未生效原因未确认 | env `GOP_SET_MUX=2:0:1:3`、Android `0x1F2405F8=0x81`、Linux `=0x42`；`HAL_GOP_InitMux 0x4688` 说明 init 会覆盖为 identity [V][R][?] |
| 3 | 现有机制图：`mstar_fbdev_mi probe → mstar_FB_InitContext → MI_OSD_Init` | **不精确**：probe 只做 ini 解析/`register_framebuffer`/`mstar_FB_RegisterCallback`；`mstar_FB_InitContext` 只被 `_fb_ParseOsdcINI` 条件调用，实际路径经 bootlogo 回调 `0x2640` → helper `0x2348` → `0x2050` → `_fb_ParseOsdcINI` → `InitContext` | mstar_fbdev_mi 反汇编：probe `.init.text+0` 调 `mstar_FB_RegisterCallback`（`0x500`），`mstar_FB_InitContext 0x3780` 被 `.text 0x3648` 调用；回调指针 `.text+0x2640` 由 `.data+0x800` 重定位 [V] |
| 4 | `07`/审计：`libutopia` “只有 MDrv_/HAL_，无导出 MApi_” | **错误**（该说法在 `06` 中出现）；`libutopia` 导出 3,481 个 `MApi_*`；具体 `MApi_GOP_SetGOPEnable2Mode1` 不存在，但 `HAL_GOP_SetGOPEnable2Mode1` 存在 | `nm -D` 计数；`libutopia` 符号含 `HAL_GOP_SetGOPEnable2Mode1 0x566758` [U] |
| 5 | 既有分析：`FB_LAYER_ID=1 → GOP1` | **强推断，未确认**（最后一步指针/store 未闭合） | 本报告 §3.6(c)、§7.2(3) [I][?] |
| 6 | 既有分析：`0x1F2405F8` GOP_MUX 为 5 个字段，但 `02` 仍按 3 字段使用 | `02` 内部自相矛盾，应按 5 字段修正；运行态 `0x81`/`0x42` 的低字段解读可保留 | 同上 [V][R] |
| 7 | 既有分析：“`mstar_fbdev_mi` 的 xcker `EnableOverDrive` 调 `MApi_PNL_MOD_OutputChannelOrder`” | `EnableOverDrive 0xe568` 只调 `MApi_PNL_OverDriver_Enable`；`OutputChannelOrder` 在同模块的 PNL helper（`0xe91c`/`0xe9a8`）中 | xcker 反汇编调用表 [V] |
| 8 | 既有分析：`MI_OSD_LayerCreate` 地址写作 `0x17f3f8` | `0x17f3f8` 是函数内读 `config[0]` 的指令；函数入口是 **`0x17f320`**（`MI_OSD_LayerCreate` 符号） | `readelf -sW mik.ko` [V] |
| 9 | 既有分析：`MI_OSD_Init` 的 `mi_osd_InitHW` 在 `0x1812a8` | 正确；`0x181330` 是 `MI_OSD_Init` 内调用、取 `0x900/0x902` 后进入 `mi_osd_InitHW` 的 helper；`0x180338` 是 GOP 循环 helper | mik 反汇编 `0x1818b0`/`0x181330`/`0x1812a8`/`0x180338` [V] |
| 10 | 既有分析：“`utpa2k` 不涉及 GFLIP” | **不准确**：utpa2k import 15 个 `_MDrv_GFLIP_*`，`MDrv_GOP_GFLIP_*`/`GOPOpen` 调 built-in GFLIP 驱动 API | 符号表与重定位（`MDrv_GOP_GFLIP_Init 0x373110`、`MDrv_GOP_GFLIP_SetGwinInfo 0x373930` 等）[V] |
| 11 | `06`：`MI_AN_RECOVERY_BUF` 覆盖 `MI_GOP_GWIN_RB`/`MI_LINUX_FBDEV_BUF` “前部” | **措辞错误**：`0x2D100000..0x2F100000` 完整覆盖两者 | MMAP 头 `MI_AN_RECOVERY_BUF_LEN=0x2000000`、`MI_GOP_GWIN_RB_LEN=0x1000000`、`MI_LINUX_FBDEV_BUF_LEN=0x1000000` [C] |
| 12 | `02`：`/dev/mion` | **笔误**，实际 `/dev/miomap` | `libutopia.so` 字符串（`07` 已指出）[U] |
| 13 | 可见窗口 `0x30244000` 被当作固定值 | 只是本次快照值；历史 `0x2F100000`，逐帧/逐次变化 | `07` §3.6、`confirmed-facts.md:511` [R] |
| 14 | `06`：`pan_display` 用 `strcmp`/“只有相等” | 在板为 `strlen`+`strncmp` 前缀匹配（`02` 正确） | Android Image `0x88f28a8`/`0x88f28bc` [K] |
| 15 | 既有文档：`mstar_fbdev_mi` “独立 fbdev = fb1” | **fbN 未确认**（无 `/proc/fb` 原始抓取）；只能推断 built-in 先注册 | 本报告 §3.6(d)、`07` §3.4 |

---

## 9. 已确认 / 推断 / 未确认

### 9.1 已确认（本报告直接验证）

1. 五个模块的 md5、vermagic、重复副本一致性；`utpa2k/mik/xcker/dtv_driver` 同 `srcversion`。（§1.1、§2）
2. `utpa2k` GOPIoctl 的命令分发：cmd 0→`Ioctl_GOP_Init`、4→`Ioctl_GOP_SetProperty`、8→`Ioctl_GOP_SetMux`、0xC03→`Ioctl_GOP_Select`；`MApi_GOP_InitByGOP` 用 `UtopiaOpen(5)`+`UtopiaIoctl`；`MApi_GOP_GWIN_SwitchGOP` 用 cmd 0xC03；`CreateWin_Assign_32FB` 调 SwitchGOP→GetFreeWinID→Map32FB2Win（cmd 0x202）。（§3.3）
3. `Ioctl_GOP_Init` 的主要调用序列（`MDrv_GOP_Init/HAL_GOP_Init`、`SetDram_Addr`、`SetIPSel2SC`、`SetGOPEnable2SC`、`SetGOPClk`、`InitMux` 等）。（§3.3(b)）
4. **GOP_MUX 为 5 个 3-bit field**，寄存器 `0x1F2405F8`；`SetMUX`/`InitMux`/`SetGOPEnable2Mode1` 三处一致。（§6）
5. HAL 逻辑寄存器→物理地址映射的关键样例（`0x1ffc→0x1F2405F8`、`0x102fb6→0x1F26216C`、`0xb80/0xb82/0xb86→0x1F201700/704/70C`、`0x2f0c→0x1F260018`、`0x2f0a→0x1F260014`）。（§3.3(c)、§5）
6. Mode1 静态路径：`Ioctl_GOP_SetProperty` property 0x0A → `MDrv_GOP_SetGOPEnable2Mode1` → `HAL_GOP_SetGOPEnable2Mode1`，仅此一个 `MDrv` 调用点；`MApi_GOP_SetConfigEx` 的 type 9→property 0x25，与 Mode1 无关。（§3.3(a)、§5）
7. `MI_OSD_Init` 链：`0x1818b0 → 0x181330(0x900/0x902) → 0x1812a8 → 0x180338`；helper 取 `0x16c`/`0x125` layout、`0x244` config、`mi_hwcaps_GetOsdCaps`、`_MI_OSD_GetMmapMiu`，遍历 GOP 并调 `MApi_GOP_InitByGOP`/`EnableMultiAlpha`/`MIUSel`/`SetGOPDst(9)`。（§3.4(a)）
8. `MI_OSD_LayerCreate 0x17f320` 用 `config[0]` 作为 GOP index（0..4）；`MI_OSD_WindowCreate 0x169460` 用 `CreateWin_Assign_32FB`；`_MI_OSD_GetMmapMiu 0x17f238` 读 `0x16c` layout 的 field+4 为 MIU id。（§3.4）
9. `mstar_fbdev_mi`：probe 在 `.init.text+0`（注册 platform driver/device 的 `init_module` 在 `.init.text+0x840`）；probe 解析 ini、`register_framebuffer`、注册回调（`mstar_FB_RegisterCallback 0x47d0`）；`mstar_FB_InitContext 0x3780` 只被 `_fb_ParseOsdcINI`（`0x3648`）条件调用；回调为 `.text+0x2640`，经 `0x2348` 建层/建窗后调 `0x2050`。（§3.6）
10. `[FBDEV0]` 的配置值；`mstar_FB_LayerCreate` 透传 `MI_OSD_LayerCreate`；`mstar_FB_WindowCreate` 透传 `MI_OSD_WindowCreate`；`FB_LAYER_ID` 位于对象 `+4`，当前 timing 写 `+0x1c/+0x20`。（§3.6）
11. `dtv_driver` 是 MI_OSD/MI_DISP 的第三使用方（`MTGOSD_Init`/`MTGVDO_Init` 等调用点）；不注册 fbdev。（§3.7）
12. `utpa2k` 导入并调用 built-in GFLIP 的 `_MDrv_GFLIP_*`（GFLIP 边界）。（§3.3(g)、§3.8）
13. `xcker` 的入口与下游：`InitPanel→MApi_PNL_SetSTRInfo` 等；`Init_EX→MApi_XC_EX_Mux_Init`；`SetConnect_EX→Mux_CreatePath/EnablePath/SetInputSource`；`EnableWindow_EX→EnableMainWindow/EnableSubWindow/SetDispWinToReg`；`EnableOverDrive→MApi_PNL_OverDriver_Enable`；PNL OutputChannelOrder/OutputConfig_User 的调用点位于同模块未命名 helper。（§3.5）
14. 运行态值：`GOP_MUX=0x81`、OSD enable `0xF800`、`0x1F26216C=0xC2`、SC1 `0x0C/0x0630/0x2C01`、PNL channel order `0x89AB/0x4567/0x0123/0x00DC`；GOP0 win0=`0x4051`、GOP1 win0/GOP2 win0 disabled。（§5）

### 9.2 推断（有证据但未闭环）

1. `FB_LAYER_ID=1` → vendor FBDEV0 的 `MI_OSD` layer 选择 **GOP1**（对象 `+4` 传 `MI_OSD_LayerCreate` 首字）；缺少 `+0x880`/`+4` 写入点的直接证据。
2. built-in `mstar_fb` 先注册 → 通常 fb0；vendor `mstar_fbdev_mi` 后注册 → 下一个空闲 fbN（通常 fb1）。无 `/proc/fb` 原始抓取。
3. `MI_OSD_Init` 的实际首个调用方：可能是 dtv_driver 或其它早启路径，也可能是 fbdev 回调路径；`mik` 的全局已初始化检查表明有多个入口会幂等返回。
4. `MI_OSD_LayerCreate` 后 GOP_MUX 被重新写回 `0x81`（而非停在 `0x4688`）说明有后续 `SetMux` 路径；由 mik 的 `_MI_OSD_SetGopMux`/MI_OSD_Init 或用户态调用，具体调用者待确认。
5. `mstar_fbdev_mi` 的 `0x2348` 中“先建层、后 InitContext”的静态顺序，实际因 `MI_OSD` 已初始化而可能无副作用；不能据此断言真实启动顺序。
6. GOP0 win0 的 `W_RBLK=0x30244000` 来源属于 HWC/MI_OSD（或 GFLIP）动态提供的缓冲；`0x30244000` 落在 `MI_AN_FBDEV_GOP_BUF` 区间 `0x2F100000..0x30F00000` 内，支持“来自 fbdev/HWC GOP 缓冲”的推断，不能证明属主。

### 9.3 未确认

1. **HWC 实际实现**（`vendor.hwcomposer-2-3`、service rc、`hwcomposer13.ini`）未取得：无法确认 HWC 层 → GOP/窗口映射、`config[0]` 取值、窗口号。
2. **fbN 实际编号**与 `/dev/fb*` 对应关系；built-in vs vendor 的注册结果。
3. **Mode1 `0xC0`、CSC `0x30`** 的最终写者/来源。
4. **正常可见 GOP0 win0 的最终写者**：MI_OSD/HWC vs built-in GFLIP vs 其他；`0x30244000` 的写入函数。
5. `MI_OSD_Init` 首个调用者与真实调用时序（fbdev 回调 vs dtv）。
6. `/dev/gflip` 用户态实际使用者与 GFLIP 对 GOP window 的影响（另一代理范围）。
7. `bootcmd` 将 boot 读到 `0x25000000` 与 `MI_BOOTLOGO_BUF`（`0x24E00000..0x25E00000`）重叠的实际影响；env 可能非原厂值。
8. `MI_OSD` 层 `config` 的完整字节布局（`+0x08..+0x28`）与 `OsdConfig.ini` 字段的精确对应（`MI_OSD_LayerCreate` 已显示各字段，但未与 ini 键逐一关联）。
9. `0x16c` layout 在运行态的实际 MIU id 与 RB 地址值（只有结构偏移，无运行态内存转储）。

---

## 10. 遗留缺口 / 建议动态验证（板恢复后）

| 验证项 | 最小动作 | 目标 |
|---|---|---|
| MI_OSD 首个初始化 | ftrace/kprobe `MI_OSD_Init`、`mstar_FB_InitContext`、`MI_OSD_LayerCreate`，带栈与 pid | 确认 fbdev 回调 vs dtv 的先后、实际 GOP 与 window |
| vendor FBDEV0 → GOP | 读 `[parent+0x880]` 指向对象的 `+4` 值；ftrace `MApi_GOP_GWIN_SwitchGOP` 参数 | 闭合 `FB_LAYER_ID=1→GOP1` |
| HWC | 取得 `vendor.hwcomposer-2-3`、service rc、`hwcomposer13.ini`；ftrace `MI_OSD_LayerCreate` 的 `config[0]` | 确认 HWC layer→GOP/window 映射 |
| GOP_MUX 字段 | 读 `0x1F2405F8`；kprobe `HAL_GOP_GWIN_SetMUX`/`HAL_GOP_InitMux`；对比 env | 确认 5 字段与 `0x42`/`0x81` 的来源 |
| Mode1 | ftrace `HAL_GOP_SetGOPEnable2Mode1`/`MDrv_GOP_SetGOPEnable2Mode1`；读 `0x1F26216C` 时标 | 定位 `0xC0` 写者 |
| CSC | ftrace `MHal_GOP_GWIN_SetColorMatrix`/`_HAL_GOP_SetGwinInfo`；读 `0x1F240880` | 定位 `0x30` 写者 |
| fbN | `cat /proc/fb`、`/sys/class/graphics/fb*/name`、`/proc/cmdline` | 确认 built-in/vendor 的 fb 编号 |
| GOP0 窗口写者 | 连续读 `0x1F240600..0x1F240644`；kprobe `MApi_GOP_GWIN_SetWinInfo`/`MHal_GOP_GWIN_SetColorMatrix`/`_MDrv_GFLIP_SetGwinInfo` | 区分 MI_OSD 与 GFLIP |
| MI_OSD 0x16c | 读 `MI_SYS_GetMmapLayout(0x16c)` 返回结构各字段；对照 MMAP 头 | 确认 MIU/RB 实际值 |
| 0x125 | 同样读 layout（不影响主结论） | 第二块 RB 的实际用途 |
| 保留内存 | 读 Android boot DTB `reserved-memory`/`/proc/device-tree`；确认 `0x2D100000` 被排除 | 内存安全 |
| `0x25000000` boot 覆盖 | 读原厂 env、boot 期读 `0x25000000`/bootlogo 区 | 确认 bootcmd 风险 |

---

## 11. 报告内引用与复现命令

```bash
# 模块 md5 / 版本
md5sum m7642/tools/tv/kernel-lab/vendor-modules/modules/{utpa2k,mik,xcker,mstar_fbdev_mi,dtv_driver}.ko
for f in utpa2k mik xcker mstar_fbdev_mi dtv_driver; do
  strings -a m7642/tools/tv/kernel-lab/vendor-modules/modules/$f.ko | grep -E '^(vermagic|srcversion|description)='
done

# 符号/反汇编（AArch64）
A=/home/emfox/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-objdump
$A -dr --start-address=0x386700 --stop-address=0x386954 m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko
$A -dr --start-address=0x386c70 --stop-address=0x386e7c .../utpa2k.ko
$A -dr --start-address=0x35b718 --stop-address=0x35ba50 .../utpa2k.ko
$A -dr --start-address=0x35a238 --stop-address=0x35b000 .../utpa2k.ko
$A -dr --start-address=0x17f320 --stop-address=0x180220 .../mik.ko
$A -dr --start-address=0x1818b0 --stop-address=0x181970 .../mik.ko
$A -dr --start-address=0x180338 --stop-address=0x180900 .../mik.ko
$A -dr -j .init.text m7642/tools/tv/kernel-lab/vendor-modules/modules/mstar_fbdev_mi.ko

# 运行态/配置
sed -n '1,40p' m7642-build/tmp/tvconfig-extract/config/OSD/OsdDefine.ini
grep -nE 'MI_AN_RECOVERY_BUF|MI_LINUX_FBDEV_BUF|MI_AN_FBDEV_GOP_BUF' \
  m7642-build/tmp/tvconfig-extract/config/MMAP/MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h
cat m7642-build/analysis/android-gop-dump.txt
```

---

**结尾说明**：本报告只完成 vendor 内核模块范围内的静态确认；HWC 实现、动态写者、fbN、运行态 MIU/RB 值等仍缺证据，不能当作已确认。建议在获得 `vendor.hwcomposer-2-3` 及相关运行态抓取后再更新本报告。
