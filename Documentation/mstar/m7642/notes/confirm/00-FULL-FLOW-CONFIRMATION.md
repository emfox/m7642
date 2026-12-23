# 00 · M7642 显示模块全流程机制确认（最终综合报告）

- 日期：2026-12-23（第二次综合，覆盖 16:18 的初稿；静态确认，板卡不可达，未尝试 adb / 串口 / 网络 / 动态测试）
- 范围：mboot → Android 内核 built-in `mstar_fb` / 内置 GFLIP → vendor 内核模块（utpa2k / mik / xcker / mstar_fbdev_mi / dtv_driver）→ HWC/MI_OSD / 用户态库 → GOP → SC / TCON / panel。
- 输入：`01-mboot-fullflow.md`、`02-android-kernel-fb0.md`、`03-vendor-kmods.md`、`04-panel-sc-tcon.md`、`05-memory-register-map.md`（含 `05-register-inventory.csv`、`05-memory-map.csv`）、`06-fbdev-hwc-userspace.md`、`08-android-gflip-path.md`，以及第 2 版 `07-audit.md`（已审 03/04/05/08）。**本报告以 07 v2 的裁决为准**，不沿用 04 的错误地址。
- 约束：通用/参考代码（mboot 源码、`kernel_mstar-main`、`ref/m7642-hal`、当前 Linux `mstar-gflip`/`mstar-pnl`）只作机制参考，不作最终判据。最终判据是在板 `mboot.bin`、Android 内核 Image、vendor `.ko`、Android 用户态 `.so`、寄存器运行态快照、env/DTB/tvconfig。
- 只写本文件；未修改 01–08、`CURRENT.md`、`DISPLAY-MECHANISM-MAP.md`、`DISPLAY-SCAN-STATIC-2026-12-22.md` 或其他代理的报告。

> **2026-12-23 19:xx 动态复核补记（本报告的静态结论由此更新）**：板卡已恢复 stock
> Android normal。新增 [09-DYNAMIC-VERIFY-2026-12-23.md](09-DYNAMIC-VERIFY-2026-12-23.md)
> 与 [10-PORT-PREP-2026-12-23.md](10-PORT-PREP-2026-12-23.md)；静态底稿
> [11-HWC-MI_OSD-STATIC-2026-12-23.md](11-HWC-MI_OSD-STATIC-2026-12-23.md)
> 与 [12-PORT-PREP-DETAIL-2026-12-23.md](12-PORT-PREP-DETAIL-2026-12-23.md)。
> 主要覆盖：HWC 实现已取得，HWC 进程加载 `hwcomposer.m7642.so` + `libmi3` +
> `libutopia`，`/vendor/etc/hwcomposer13.ini` 设定 `HWC_GOP_IN_HWWINDOW0=0`；
> 静态确认 top-level class 是 `HWComposerOSD`（内含 `HWComposerDisplayHalMiOsd`
> 与 `HWComposerMiWrapper`），`HWC_GWIN_IN_HWWINDOW0` 字符串不存在因而该 ini
> 行无效；
> visible window 每帧由 MI_OSD worker 的 `DLC_adp_Init → MDrv_GOP_GWIN_SetGwinInfo`
> 与 `WindowReSize → MApi_GOP_SetConfigEx` 更新；GFLIP 只用于 GetVsync，不是
> visible W_RBLK writer；Mode1 bits `0xC0` 由 HWC 启动写入（冷启动 final
> `0xC2`，低 2 位来源未闭合）；CSC `0x30` 的写者仍未闭合，HWC 启动/per-frame
> 的 `MDrv_GOP_SetCSCCtrl`/`MHal_GOP_GWIN_SetColorMatrix` 均为 0 次；
> 可见 W_RBLK 落在 FBDEV GOP pool（0x2F100000..0x30F00000），不是 HWC_GOP
> pool；fbN 已实测为 fb0=built-in MStar FB、fb1=vendor MStar FB0。**§8 动态 P0 项中，fbN、可见
> 窗口写者、GFLIP 角色、Mode1 启动路径、SC/PNL 基线已部分/大量闭合；Mode1
> 低 2 位与 CSC 0x30 写者仍待。** 下文保留静态时的原始判断，遇到冲突以 09 为准。

---

## 0. 最终权威结论

### 0.1 一句话总览

**Android normal 唯一使能的显示窗是 GOP0 win0（format5 / ARGB8888、1920×1080、blending=1；本次快照 `W_RBLK=0x30244000`、CSC 控制字 `0x30`）。它不是 Android 内核 built-in `mstar_fb`（系统 fb0）配置出来的窗口，也不是内置 GFLIP 单独配置出来的完整窗口。**

- **built-in `mstar_fb`** 是提前注册的 **recovery/legacy fbdev**：probe 只做 GOP0 全局初始化；窗口更新函数 `_fb_gwin_update` 使用 format7 + 固定 `0x2D100000`，且 `pan_display`/`blank` 受 `current->comm` 前缀 `"recovery"` 门控；normal 下不产生窗口寄存器副作用。**[K][R]**
- **内置 GFLIP** 是 `/dev/gflip` 对应的内核驱动，可写 `W_RBLK` / `SUB_RBLK` / TLB 地址与 bank 选择；**不写 format、CSC、几何、alpha、blending、GOP_MUX**。它是可见窗口**动态地址**的合法候选写者，不是完整窗口配置的写者。**[K][R]**
- **可见窗口的 format/geometry/CSC** 由非 built-in fb0 的另一条路径提供；候选是 HWC / MI_OSD / 用户态 GOP 库（`MApi_GOP_GWIN_SetWinInfo` 等）。**具体调用者未确认**。**[K][V][U][?]**
- **vendor `mstar_fbdev_mi`** 是另一套 fbdev（`Mstar-fbdev`、`MStar FB%d`），解析 `[FBDEV0]`（`FB_LAYER_ID=1`、1280×720、format8、`FB_MMAP_ID=0x16C`）。其 MI_OSD layer 指向 GOP1 是**强推断**（最后一步 `[parent+0x880]` store 未定位）；运行态 GOP1 win0 disabled，**不是当前可见 UI**。**[V][C][R][?]**
- **mboot 正常 p8** 配置 bootlogo 对应的 **GOP2**（env `bootlogo_gopidx=2`、缓冲 `0x24E00000`），不是 GOP0；GOP0 全局初始化由 Android built-in fb probe 完成，窗口最终由 Android 用户态/MI_OSD 路径形成。**recovery** 强制 gopidx=0。**[B][K][C]**
- **实际面板 = ID183 / TCON183**（不是 ID108 / TCON66）；V-by-One 8-lane 10-bit、双口、2×DCLK、3840×2160。mboot 的 PNL 输出配置 helper 为 **VA `0x27474B28`**（asm `0x27476F28`），不是 04 所报的 0x27476F28。PNL/TCON 的 19 个基线寄存器在 Android normal 与 Linux 无模块 recovery 中完全相同；SC1 mux/window 是 Android 特有差异，但 SC1 mainwin 已证明是 source `0x64` 的主视频，**GOP/OSD 到 SC 的专用路由仍未闭合**。**[B][C][R][V]**
- **GOP_MUX 是 5 个 3-bit 字段**（不是 3 个）。Android `0x81`、Linux `0x42`；env `GOP_SET_MUX=2:0:1:3` 按 5 字段应为 `0x642`，与两者都不一致；**0x42/0x642 的因果仍未闭合**。**[B][V][R][?]**
- **Mode1 `0xC0` 与 CSC `0x30` 的写者未确认**：Android 侧存在完整静态路径（`GOPIoctl cmd 4 → Ioctl_GOP_SetProperty 0x0A → MDrv_GOP_SetGOPEnable2Mode1 → HAL_GOP_SetGOPEnable2Mode1`）；GFLIP 不写这两项；实际调用者/时机未抓。**[V][K][U][R][?]**

### 0.2 证据等级

| 标记 | 含义 | 用法 |
|---|---|---|
| **[B]** | 在板 mboot 二进制/反汇编 | 最终判据 |
| **[K]** | 在板 Android 内核 Image/符号表 | 最终判据 |
| **[V]** | 在板 vendor 内核模块 | 最终判据 |
| **[U]** | 在板 Android 用户态库 | 最终判据 |
| **[R]** | 在板运行态寄存器快照 | 最终判据（快照值，不代表恒定） |
| **[C]** | env / bootargs / DTB / tvconfig / MMAP / init 脚本 | 配置证据 |
| **[S]** | 参考源码/当前 Linux 构建树 | 只作机制参考 |
| **[I]** | 由上述证据推出的机制判断 | 推断，需动态复核 |
| **[?]** | 静态无法闭合 | 未确认 |

### 0.3 报告齐备性、审计基准与本次修订

- 01–08 已全部落盘；03（vendor）、04（panel/SC/TCON）、05（memory/register，含 2 个 CSV）、08（GFLIP）均已完成；07 v2 已对 03/04/05/08 做抽查。**本报告覆盖 00–08 全部报告，不再把 03/04/05 视为未审范围。**
- **审计基准**：07 v2（2026-12-23 16:50）取代 16:09 的 v1。关键裁决：
  1. PNL helper 正确 **VA `0x27474B28`**（asm `0x27476F28`）；04 的地址是 asm/VA 混用，04 的“无 `MsDrv_PNL_Init` 字符串”也不成立（字符串 VA `0x276841BD`/`0x27685972`）。
  2. xcker：`MI_DISP_IMPL_XC_EnableOverDrive=0xE568`、`SetConnect_EX=0x2AF40`、`0x2A2B8` 是 **`Init_EX`**；04 的 0xE90C/0x2A2B8 标签错误。
  3. 实际面板 **ID183 / TCON183**；ID108/TCON66 未使用；两者 timing 相同，仅 `TCON_FILE`/`LDM_ini_path` 不同。
  4. **GOP_MUX 5 个 3-bit 字段**；01/02 的 3 字段错误。
  5. GFLIP 只写 `W_RBLK`/`SUB_RBLK`/TLB/bank，不写 format/CSC/几何/alpha/blending；libutopia 有 **mode=1 vs mode≠1** 双路径；当前 Linux `mstar-gflip` **不能**作为 Android built-in GFLIP 行为的替代。
  6. 07 v1 用“当前 Linux mstar-gflip 写 format5/CSC”来加强“Android GFLIP 可写完整窗口”的论据**已撤回**。
- 与 07 v2 一致，本报告保留“时间/快照不对齐”的限制，并且不把 03/04/05/08 的“候选/强推断”升级为已确认。
- 07 v2 曾指出 00 早于 03/04/05/08 落盘、未纳入 08；该状态问题已由本次 16:58 重写解决：本报告已将 03/04/05/08 全部纳入并更新了报告清单、内存/寄存器表与 GFLIP 流程。

### 0.4 时间与快照限制（必须在所有因果判断前阅读）

- mboot bin：2026-11-17；env：2026-12-04；Android GOP/SC dump：2026-12-22；静态读值：2026-12-23；Linux 对照：2026-12-23（另一轮启动）；本地 Linux DTS：当前构建树。
- **没有证据证明这些快照来自同一次启动**。因此：
  - env `GOP_SET_MUX=2:0:1:3` → 运行态 `0x42`/`0x81` 只能是跨快照推断；
  - `bootcmd` 的 `0x25000000` 与 `MI_BOOTLOGO_BUF` 的重叠、面板 ID183 的选择、`0x1F260018` 的 boot-path 差异等，均需同拍重取；
  - 本报告“Android vs Linux 不同”的对比是 12-23 同轮 PNL/SC 快照的对比；跨轮 env 只作线索。

### 0.5 关键裁决速查

| 事项 | 结论 |
|---|---|
| 可见窗口是否为 built-in fb0 | **否**；built-in 是 recovery/legacy，format7/`0x2D100000`，comm 前缀门控 |
| 可见窗口 format/CSC/几何写者 | **未确认**；候选 HWC/MI_OSD/用户态 GOP 库；GFLIP 已排除 |
| 可见窗口地址写者 | GFLIP 是候选（W_RBLK/SUB_RBLK/TLB）；实际是 kernel GFLIP、libutopia 直接 MMIO 还是 MI_OSD，未确认 |
| vendor FBDEV0 GOP | **GOP1 强推断**（`FB_LAYER_ID=1`→`MI_OSD_LayerCreate config[0]`），非可见层 |
| GFLIP 写集 | `W_RBLK`/`SUB_RBLK`/TLB/bank；不写 `W_CTRL0`/CSC/几何/SIZE/ALPHA/GOP_MUX |
| libutopia GFLIP 双路径 | mode=1 → `/dev/gflip` ioctl；mode≠1 → 直接 MMIO；两种都 open `/dev/gflip` |
| 当前 Linux mstar-gflip | 仅参考；不等于 Android built-in GFLIP |
| GOP_MUX 字段数 | **5 个 3-bit** |
| GOP_MUX 0x42/0x81 | 观测值确认；0x642 理论值与 0x42 的差异未闭合 |
| 实际面板 | **ID183/TCON183**；VBY1 8-lane 10-bit、双口、2×DCLK、3840×2160 |
| PNL helper | **VA 0x27474B28**；asm 0x27476F28 |
| xcker 入口 | `EnableOverDrive=0xE568`、`SetConnect_EX=0x2AF40`、`Init_EX=0x2A2B8` |
| PNL/TCON 基线 | Android/Linux 无模块 19 项相同；MOD_4A=0、0x4B0=0x0D、VBY1 training=0xAAE |
| SC1 mux/window | Android `0x0C/0x0630`、Linux `0/0`；SC1 mainwin source `0x64` 是主视频，**不是 GOP OSD** |
| Mode1/CSC 写者 | 未确认；Android-side property 路径存在；GFLIP 不写 |

---

## 1. 证据清单

### 1.1 在板二进制与镜像

| 文件 | md5（本轮/07 v2 复核） | 用途 |
|---|---|---|
| [`mboot-part-full-2026-11-17.bin`](m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin) | `2db7eb81c0209e18a1b5d15a79bb2cf9` | mboot 分区；头 `0x2400 / 0x27400000 / 0x276d0040 / 0x2d2440` |
| [`mboot-2026-12-05.asm`](m7642-attic/artifacts/mboot-2026-12-05.asm) | `9dfb50abb0ab3c3123a7eab6c7407c90` | **asm 地址 = VA + 0x2400** |
| [`android-kernel.bin`](m7642-build/tmp/android-kernel.bin) | `6c650b9c2ffcfa43d1e11615d1bb286a` | Android 内核 Image（Linux 4.9.118+） |
| [`m7642-android-kernel-symbols.txt.gz`](m7642/Documentation/mstar/m7642/reference/m7642-android-kernel-symbols.txt.gz) | `6c0ca492976757c7b0dadde6f473700d` | 内核符号表 |
| [`utpa2k.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko) | `4a31f2e8f4ea962b89bc63577ab7ac1a` | GOP/XC/PNL 低层 |
| [`mik.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/mik.ko) | `b359a428e281612cb03f315475581935` | MI_OSD/MI_DISP |
| [`xcker.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/xcker.ko) | `1683036713986bdfb3fe61019de197e3` | PNL/SC 编排 |
| [`mstar_fbdev_mi.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/mstar_fbdev_mi.ko) | `5b67f5d94d9b1321064aa878e7e33cd6` | vendor FBDEV0 |
| [`dtv_driver.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/dtv_driver.ko) | `9d7135c07c3732ae7c2702d697a93f48` | MI_OSD/MI_DISP 第三使用方 |
| [`libutopia.so`](m7642-build/analysis/libutopia.so) | `ba4c29b0401bf87ce5b0e46a078a3af5` | GOP/GFLIP 用户态；3,481 个 `MApi_*` |
| [`libmi3.so`](m7642-build/analysis/libmi3.so) | `b853fefdb41072b8e59d379d8fed2d6d` | MI_OSD/MI_DISP 用户库 |
| [`libimgdisp.so`](m7642-build/analysis/libimgdisp.so) | `181df4043ef4a01de3be74b37f341dac` | ImageDisp/GOP |
| [`mstar.hardware.hwcomposer.composer@2.3.so`](m7642-build/analysis/android-libs/mstar.hardware.hwcomposer.composer@2.3.so) | `4cba0ed8d25f938583eefb839634dda2` | HIDL 接口层，**不是 HWC 实现** |
| [`mstar.hardware.imgdisp@1.0-impl.so`](m7642-build/analysis/android-libs/mstar.hardware.imgdisp@1.0-impl.so) | `c466ce730d6d64c5a424abbbf58cffbb` | imgdisp wrapper |
| [`mstar.hardware.mmdisp@1.0-impl.so`](m7642-build/analysis/android-libs/mstar.hardware.mmdisp@1.0-impl.so) | `7d6ba0537f4b711a4a73df9552770b6d` | mmdisp wrapper |

### 1.2 运行态快照

| 文件 | md5 | 用途 |
|---|---|---|
| [`android-gop-dump.txt`](m7642-build/analysis/android-gop-dump.txt) | `0a4b3f56424902cb11fdda4101f7c652` | Android GOP0/1/2 |
| [`android-sc-dump.txt`](m7642-build/analysis/android-sc-dump.txt) | `574d16e4fb8ca17dee347e32a2be6f1e` | Android SC/OSD/Mode1 |
| [`display-android-sctg-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-android-sctg-2026-12-23.txt) | `103e4259f0cadbe0c4a715f2bc246cea` | Android SC/TG/OSD |
| [`display-android-pnl-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-android-pnl-2026-12-23.txt) | `0797e7803fb87413e9a283c8f0a891fe` | Android PNL |
| [`display-android-scmux-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-android-scmux-2026-12-23.txt) | `2794d5f0ffb851e2892b7d58a4a0401a` | Android SC mux |
| [`display-linux-scmux-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-linux-scmux-2026-12-23.txt) | `509a156338c0c1248b2abab9fa739a48` | Linux 对照：GOP_MUX=0x42、Mode1=0x02 |
| [`display-linux-pnl-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-linux-pnl-2026-12-23.txt) | `7cc85059a0f4d26413fb9570387dae07` | Linux PNL |
| [`android-ftrace-routing2-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/android-ftrace-routing2-2026-12-23.txt) | `8e260dacaa63e63a33d06d3ee4d9415c` | MI_OSD→GOP set config 栈 |
| [`android-ftrace-runtime-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/android-ftrace-runtime-2026-12-23.txt) | `16f0deeb971beb02a81669838f23ccfa` | MI_OSD 运行态旁证 |

### 1.3 env / DTB / tvconfig / MMAP / 脚本

| 文件 | md5 / 关键值 | 用途 |
|---|---|---|
| [`env-20261204-233433-primary.bin`](m7642-build/backups/env-20261204-233433-primary.bin) | `84933171c3a275002d5ae01b65662ef8` | `GOP_SET_MUX=2:0:1:3`、`bootlogo_gopidx=2`、`GOPDst=3`、`MIRROR=0`、`recovery_fbaddr=0x2D100000`、`MI_*`、`customer_ini_path=.../Customer_183.ini` |
| [`env-20261204-233433-backup.bin`](m7642-build/backups/env-20261204-233433-backup.bin) | 同上 | 与 primary 相同 |
| [`dtb.img`](m7642-build/backups/dtb.img) | `b3e1886db49b2299e363bf1f611e7d97` | **Linux recovery DTB**（`root=/dev/ram0`、`memory@20200000` 128MB）；不能作 Android normal DTB |
| [`OsdDefine.ini`](m7642-build/tmp/tvconfig-extract/config/OSD/OsdDefine.ini) | `38ecb1c8e6a7a9b6dcf7482a7d904eb3` | `[MBOOTLOGO]`、`[FBDEV0]`、`[MI]` |
| [`OsdConfig.ini`](m7642-build/tmp/tvconfig-extract/config/OSD/OsdConfig.ini) | `532727177891cf396b9330a65b7236e8` | zorder/dst/VQ |
| [`Customer_183.ini`](m7642-build/tmp/tvconfig-extract/config/model/Customer_183.ini) | `b83dc2489ea95dd58db7ad184de2476f` | **实际面板选择**：`m_pPanelName=.../ID183...ini`；`PQBinPathName` 仍写 ID108 |
| [`ID183_UD_VB1_8LANE_CSOT_URSA.ini`](m7642-build/tmp/tvconfig-extract/config/panel/ID183_UD_VB1_8LANE_CSOT_URSA.ini) | `830a948eb45c44b922e2520d377bdb3a` | 实际面板：`TCON183.bin`、3840×2160、OSD 1920×1080 |
| [`TCON183.bin`](m7642-build/tmp/tvconfig-extract/config/tcon/TCON183.bin) | `868062134ef051090959a6da1fb95c4e` | 实际 TCON 表（13,799 B） |
| [`ID108_UD_VB1_8LANE_CSOT_URSA.ini`](m7642-build/tmp/tvconfig-extract/config/panel/ID108_UD_VB1_8LANE_CSOT_URSA.ini) | `8eed62ab9c8ecdddeab4b3e47da452b9` | 旧/任务路径：`TCON66.bin`；timing 同 ID183，仅 TCON/LDM 不同 |
| [`TCON66.bin`](m7642-build/tmp/tvconfig-extract/config/tcon/TCON66.bin) | `f1b8e563552688a00610d15aece70b5d` | 未使用 |
| [`MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h`](m7642-build/tmp/tvconfig-extract/config/MMAP/MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h) | `e82ddb7b9dd720ed873b64f1c7898579` | 保留 RAM/对齐（与 `config/MMAP_MI.h` 同 md5） |
| [`init.fusion.rc.orig`](m7642-build/tmp/init.fusion.rc.orig) | `8e6eaea0a31e2509227591dbcaa60880` | insmod/HWC/SF/bootvideo、`restorecon /dev/gflip` |

### 1.4 报告与 CSV

| 报告/CSV | md5（07 v2 / 本轮） | 说明 |
|---|---|---|
| [`01-mboot-fullflow.md`](m7642/Documentation/mstar/m7642/notes/confirm/01-mboot-fullflow.md) | `f5defa7ea086604e187c2abbee8f49b1` | mboot；GOP_MUX 3 字段表述已被 03/05/07 纠正 |
| [`02-android-kernel-fb0.md`](m7642/Documentation/mstar/m7642/notes/confirm/02-android-kernel-fb0.md) | `0029739d13fb1ffaaffa65e7958849b3` | built-in fb0；ID108 证据路径需替换为 ID183 |
| [`03-vendor-kmods.md`](m7642/Documentation/mstar/m7642/notes/confirm/03-vendor-kmods.md) | `2cf0b108b46cf2bcce8d517d8ebd68e6` | vendor 模块 |
| [`04-panel-sc-tcon.md`](m7642/Documentation/mstar/m7642/notes/confirm/04-panel-sc-tcon.md) | `788dff16d2a3bf86d3921d17124f63db` | panel/SC/TCON；PNL/xcker 地址错误以 07 v2 修正 |
| [`05-memory-register-map.md`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-register-map.md) | `d8c36cc9d0f1e8d7278527992cec77f1` | 统一内存/寄存器 |
| [`05-register-inventory.csv`](m7642/Documentation/mstar/m7642/notes/confirm/05-register-inventory.csv) | `6c87d4c78a46ad7119236e40d1939b2c` | 55 条寄存器/字段 |
| [`05-memory-map.csv`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-map.csv) | `baf9cf18095618e2c7c60c2d1cdd7fef` | 51 条内存/缓冲/配置 |
| [`06-fbdev-hwc-userspace.md`](m7642/Documentation/mstar/m7642/notes/confirm/06-fbdev-hwc-userspace.md) | `4c7064a1e7445713dd281c96384dcfa1` | 双 fbdev/用户态；`strcmp` 错误；ID108 证据路径 |
| [`07-audit.md`](m7642/Documentation/mstar/m7642/notes/confirm/07-audit.md) | `659636e5b4960f4a78227119c52357c5` | **第 2 版审计**（本报告基准） |
| [`08-android-gflip-path.md`](m7642/Documentation/mstar/m7642/notes/confirm/08-android-gflip-path.md) | `d63932a1c7229dab414554843e227f0f` | built-in GFLIP |

### 1.5 关键函数地址（统一 VA；vendor 为模块内 `.text` 偏移）

| 域 | 函数 | 地址 |
|---|---|---|
| mboot | `MstarProcess` / 正常命令表 | `0x2763ED74` / `0x2748F2A4` |
| mboot | `do_bootcheck` / `boot_mode_recovery` | `0x2741C530` / `0x2741B564` |
| mboot | `do_bootlogo` / `showLogo` | `0x27402AB4` / `0x2740233C` |
| mboot | `MsApi_GetLogoAddrs` | `0x27401DEC` |
| mboot | `MsApiDisplay_Logo` | `0x27441184` |
| mboot | `MsDrvGOP_Init` / `MsDrvGOP_Show` | `0x2744F350` / `0x2744F6D8` |
| mboot | `panel_pre_init` | `0x2743FC70` |
| mboot | **PNL 输出配置 helper** | **`0x27474B28`**（asm `0x27476F28`） |
| mboot | PNL 下发 wrapper | `0x2753DA4C` |
| mboot | `HAL_GOP_SetGOPEnable2Mode1` | `0x2750DEC8` |
| mboot | `MApi_GOP_SetProperty`（无直接 `bl` 调用者） | `0x274F94A8` |
| Android | `mstar_fb_init` / `probe` / `remove` | `0xFFFFFF80090DEDA0` / `0xFFFFFF80090DEA00` / `0xFFFFFF80088F2720` |
| Android | `mstar_fb_pan_display` / `_fb_gwin_update` / `mstar_fb_blank` | `0xFFFFFF80088F2868` / `...88F27A8` / `...88F26D0` |
| Android | `_mstar_fb_mmap` | `0xFFFFFF80088F25F8` |
| Android | `_HAL_GOP_Init` / `_HAL_GOP_SetGwinInfo` | `0xFFFFFF80088F3024` / `...88F3984` |
| Android | `MHal_GRAPHIC_IsInit` / `InitGopPart` | `0xFFFFFF80088F4440` / `...88F4614` |
| Android | `_MDrv_GOP_SetGwinInfo` | `0xFFFFFF80088F2B68` |
| Android | `_MDrv_GFLIPIO_ModuleInit` / `_MDrv_GFLIPIO_IOCtl` | `0xFFFFFF80088EB35C` / `...88EB7A0` |
| Android | `_MDrv_GFLIP_SetGwinInfo` / `_MDrv_GFLIP_SetFlipInfo` | `0xFFFFFF80088EBE1C` / `...88ED468` |
| Android | `_MDrv_GFLIP_FlipBufWithTimer` | `0xFFFFFF80088EC65C` |
| Android | `MHal_GFLIP_SetFlipToGop` / `MHal_GFLIP_SetTLBFlipToGop` | `0xFFFFFF80088F13DC` / `...88F1660` |
| Android | `MHal_GFLIP_WriteGopReg` | `0xFFFFFF80088F0CFC`（part.1 `...88F0B2C`） |
| vendor | `mik MI_OSD_Init` / `MI_OSD_LayerCreate` / `MI_OSD_WindowCreate` | `0x1818B0` / `0x17F320` / `0x169460` |
| vendor | `mik` helper `0x180338` / `MI_OSD_WindowDisableScroll` | `0x180338` / `0x174C08` |
| vendor | `mik MI_SYS_GetMmapLayout` | `0x1FF7B0` |
| vendor | `utpa2k GOPIoctl` / `Ioctl_GOP_Init` | `0x361FD8` / `0x35A238` |
| vendor | `utpa2k Ioctl_GOP_SetProperty` / `Ioctl_GOP_SetMux` | `0x35B718` / `0x35DC50` |
| vendor | `utpa2k MApi_GOP_InitByGOP` / `SwitchGOP` / `SetMux` | `0x36B380` / `0x367E78` / `0x367890` |
| vendor | `utpa2k CreateWin_Assign_32FB` / `SetWinInfo` | `0x36D040` / `0x366AA4` |
| vendor | `utpa2k HAL_GOP_GWIN_SetMUX` / `HAL_GOP_InitMux` | `0x386700` / `0x3864C8` |
| vendor | `utpa2k HAL_GOP_SetGOPEnable2Mode1` / `MDrv_GOP_SetGOPEnable2Mode1` | `0x386C70` / `0x3769D0` |
| vendor | `utpa2k HAL_GOP_SetGOPEnable2SC` / `HAL_GOP_Write16Reg` | `0x387918` / `0x385598` |
| vendor | `utpa2k MApi_GOP_GWIN_SetWinInfo` / `HAL_GOP_Init` | `0x366AA4` / `0x385C08` |
| vendor | `utpa2k MHal_GOP_GWIN_SetColorMatrix` / `MHal_GOP_VOP_Path_Sel` | `0x38A928` / `0x389D88` |
| vendor | `utpa2k Hal_SC_mux_set_mainwin_ip_mux` / `Hal_SC2_mux_set_mainwin_ip_mux` | `0x222B40` / `0x222F90` |
| vendor | `utpa2k Hal_SC_enable_window` | `0x260DA0` |
| vendor | `xcker MI_DISP_IMPL_XC_InitPanel` / `Init_EX` / `SetConnect_EX` | `0xFEE0` / `0x2A2B8` / `0x2AF40` |
| vendor | `xcker EnableWindow_EX` / `SetWin_EX` / **`EnableOverDrive`** | `0x12998` / `0x32F60` / **`0xE568`** |
| vendor | `mstar_fbdev_mi init_module` / `InitContext` / `LayerCreate` | `.init.text+0x840` / `0x3780` / `0x37E0` |
| userspace | `libmi3 MI_OSD_LayerCreate` / `WindowCreate` | `0x5A7D1` / `0x5C335` |
| userspace | `libutopia HAL_GOP_SetGOPEnable2Mode1` / `HAL_GOP_GWIN_SetMUX` | `0x566758` / `0x565CEC` |
| userspace | `libutopia GOPIoctl` / `GOP_SwitchByAddr` / `GOP_SwitchByFBID` | `0x1E33B8` / `0x1D20DC` / `0x1D2588` |
| userspace | `libutopia MDrv_GOP_GFLIP_Init` / `SetFlipInfo` / `SetGwinInfo` | `0x308468` / `0x308988` / `0x308E70` |

### 1.6 07 v2 已裁决/需在本报告中体现的修订

1. PNL helper **VA 0x27474B28**；0x27476F28 是 asm 地址。04 的地址/字符串结论错误；05/01 正确。04 的行为描述（`0x5555/0x555`、`bl 0x2753DA4C`）基本正确。
2. xcker `EnableOverDrive=0xE568`、`SetConnect_EX=0x2AF40`、`0x2A2B8=Init_EX`。04 的 0xE90C/0x2A2B8 标签错误。
3. 实际面板 **ID183/TCON183**；02/05/06 证据表用 ID108 需改；两者 timing 相同。
4. GOP_MUX **5 字段**；05 §2.3 的“参考头 0x40”解释错误（结论 0x80 正确）。
5. 08 GFLIP 结论成立：只写 `W_RBLK`/`SUB_RBLK`/TLB/bank；mode 双路径；当前 Linux mstar-gflip 不可替代 Android built-in。
6. 07 v1 关于“Linux mstar-gflip format5/CSC 可作 GFLIP 完整窗口证据”的论据撤回。
7. 本报告另外修正 08 §4.4 的一处算术：`MI_AN_HWC_GOP_BUF` 是 `0x28F3A000..0x2A73A000`（0x1800000），**不覆盖** `0x30244000`；`0x30244000` 只落在 `MI_AN_FBDEV_GOP_BUF`（`0x2F100000..0x30F00000`）内（见 §3.6、§7）。

---

## 2. 端到端调用/数据流程

### 2.1 总图

```text
[mboot]
MstarProcess 0x2763ED74 → 正常命令表 0x2748F2A4
  ├─ bootcheck（非 recovery）
  ├─ panel_pre_init 0x2743FC70
  │    ├─ helper 0x2743F698/0x2743F8AC → PNL helper VA 0x27474B28
  │    │    └─ 0x2753DA4C 下发 PNL 输出配置；TCON 表/时序
  │    └─ 结果：0x1F223C00/04 = 0x5555/0x55（Android/Linux 无模块相同）
  ├─ xc_init / runtime_pm
  ├─ bootlogo（条件；env BootlogoFile）
  │    └─ showLogo → MsApi_GetLogoAddrs（约 0x27401DEC）
  │         ├─ delaylogo=true & !recovery → MI_BOOTLOGO_BUF 0x24E00000
  │         ├─ gopidx = env bootlogo_gopidx=2（recovery 强制 0）
  │         └─ MsApiDisplay_Logo → MsDrvGOP_Init(2) → MsDrvGOP_Show(2)
  │              └─ GOP2 win0：InitByGOP/SwitchGOP/SetMux/Map32FB/Blending/Enable
  └─ bootcmd：mmc read dtb 0x23000000; mmc read boot 0x25000000; bootm

[Android kernel]
early_param recovery_fbaddr/GOPDst/MIRROR
mstar_fb_init → mstar_fb_probe
  ├─ 复制 fix/var（"MStar FB"，1920×1080×32bpp）
  ├─ _MDrv_GRAPHIC_Init(0) → _HAL_GOP_Init(0)   ← GOP0 global 初始化
  ├─ SetGOPDst(0, GOPDst=3) → SetDstPlane → SetPipeDelay（写 HS_PIPE）
  ├─ IsInit(0) 读 HS_PIPE → 真 → 跳过 InitGopPart(0)
  └─ register_framebuffer（通常 fb0；未抓）
built-in GFLIP：
  _MDrv_GFLIPIO_ModuleInit → /dev/gflip；probe 空操作
  SetFlipInfo → 环形队列 → FlipBufWithTimer → MHal_GFLIP_SetFlipToGop
    → 写 W_RBLK/SUB_RBLK/TLB/bank；不写 W_CTRL0/CSC/几何

[Android init / vendor modules]
early-init：insmod utpa2k / mik / xcker / ...
pre-bspko：start vendor.hwcomposer-2-3 / surfaceflinger / bootvideo
early-boot：insmod mstar_fbdev_mi / dtv_driver；restorecon /dev/gflip
  ├─ mstar_fbdev_mi probe：解析 [FBDEV0]，注册 framebuffer + MI_OSD callback
  │    └─ 回调 0x2640 → helper 0x2348 → MI_OSD_LayerCreate/WindowCreate
  │         └─ 0x2050 → _fb_ParseOsdcINI → MI_OSD_Init（条件；或由 dtv 先初始化）
  └─ dtv_driver：MTGVDO_Init→MI_DISP_Init；MTGOSD_Init→MI_OSD_Init；
       MTGOSD_PLA_FlipTo→MI_OSD_LayerCreate/WindowCreate

[Android 用户态]
HWC（真实实现未取得）/ SF / bootvideo
  ├─ libmi3 → /dev/mik!osd → MI_OSD_LayerCreate/WindowCreate/LayerSetAttr
  │    ├─ LayerCreate config[0]=GOP index → SwitchGOP
  │    ├─ WindowCreate → CreateWin_Assign_32FB（动态 free win）
  │    └─ LayerSetAttr→_MI_OSD_WindowReSize→MApi_GOP_SetConfigEx
  └─ libutopia → /dev/gflip / /dev/miomap / GOPIoctl
       ├─ GOP_SwitchByAddr/FBID → MDrv_GOP_SwitchGWIN2Addr → GFLIP SetFlipInfo
       │    ├─ mode=1：/dev/gflip ioctl（0xC0203202/0xC028320F）
       │    └─ mode≠1：HAL_GOP_Write16Reg 直接 MMIO
       └─ libimgdisp：MApi_GOP_GWIN_SetWinInfo/SetBlending/SetGOPDst 等

[硬件]
最终 GOP0 win0：
  W_CTRL0=0x4051（format5/enable/blend）
  W_RBLK=0x30244000（快照，动态）
  HEND/VEND/PITCH=0x780/0x438/0x780；SIZE=0x7E9000；ALPHA=0x80FF
  CSC 控制字=0x30
  GOP_MUX=0x81；OSD enable=0xF800；VOP path=2（Mode1 bits 0xC0）
  → SC1 mainwin mux/window=0x0C/0x0630（source 0x64 主视频）
  → SC window enable=0x2C01
  → GOP/OSD→SC 的专用路由仍待确认
  → PNL/TCON（ID183/TCON183、VBY1 8-lane 10-bit 双口 2×DCLK）
  → panel 3840×2160
```

### 2.2 mboot（normal p8）

- **执行模型**：U-Boot 式命令队列，不是单次 `MsDrvGOP_Init`。正常命令顺序：[B] `bootcheck → wdt_enable → qhb_check → loadcm4 → if_boot_to_pm → frcup → panel_pre_init → unlockcmi → xc_init → runtime_pm → bootlogo（条件）→ mmc slcrelwrchk → readArmFw/readOptee/readKL（条件）→ panel_post_init → bootKL（条件）`；之后 `bootcmd`。
- **bootlogo GOP/Buffer**：`showLogo` 先 `getenv("bootlogo_gopidx")`，否则 misc `m_u8LogoGopIdx`，recovery 时强制 0；本机 `bootlogo_gopidx=2`、`[MBOOTLOGO] BOOTLOGO_GOPINDEX=2` → **GOP2**。`delaylogo` 只由 `MsApi_GetLogoAddrs` 消费：`delaylogo=true` 且非 recovery 时使用 `MI_BOOTLOGO_BUF 0x24E00000` 并校验容量（1KB 对齐），失败回退 `bootlogo_buffer`/PVR；recovery/非 delay 先 id 0x18，失败回退 id 0x10（代码默认 `0x09C77000`）。**[B]**
- **PNL/TCON**：`panel_pre_init` 的两条 helper 调 PNL helper VA `0x27474B28`；该函数含 `0x5555/0x555` 分支并 `bl 0x2753DA4C`。TCON 表/时序由 PNL/表驱动，mboot 二进制包含 `TCON_FILE`、`tcon_type_extend/gamma/pmu`、`TCON_BIN_PATH` 等字符串。运行态结果 `0x1F223C00/04=0x5555/0x55`。**[B][C][R]**
- **env 语义**：`GOP_SET_MUX` 在 `MsDrvGOP_Init` 读；`GOPDst`/`MIRROR` 在 mboot 中不 `getenv`（只作为 bootargs 给内核）；`recovery_fbaddr` 由 mboot `syncMmap2bootargs` 从 `MI_AN_RECOVERY_BUF_ADR=0x2D100000` 派生写入。**[B]**
- **正常启动只配置 GOP2**：`MsDrvGOP_Init` 只对一个 gopIdx 初始化；normal 的 bootlogo 是 GOP2。GOP0 的全局初始化在 Android built-in fb probe 完成。**[B][I]**

### 2.3 Android 内核 built-in `mstar_fb`（系统 fb0）

- **注册**：initcall built-in，platform driver `Mstar-fb`，`fix.id="MStar FB"`；`smem_start=0x2D100000`（来自 early_param `recovery_fbaddr`），`smem_len=0x7E9000`，`line_length=7680`，32bpp。**[K]**
- **probe**：`framebuffer_alloc` → 复制 var/fix → `_MDrv_GRAPHIC_Init(0)`（GOP0 global）→ `GetXCTiming`（第三参数 `GOPDst`）→ `SetGOPDst(0,3,FALSE)`（写 HS_PIPE）→ `IsInit` 只读 HS_PIPE → 条件 `InitGopPart` → `fb_alloc_cmap` + `register_framebuffer`。probe **不调用 `_fb_gwin_update`**，不配置窗口几何/格式/地址。**[K]**
- **窗口更新**：`mstar_fb_pan_display` 先 `strlen(current->comm)` + `strncmp(...,"recovery",len)`（前缀门控）；匹配才 `_fb_gwin_update` + enable；`mstar_fb_blank` 同样门控，不匹配 `-EINVAL`。`_fb_gwin_update` 固定 `clrType=7`、`smem_start`、`MIUSel(0)`、`SetGwinInfo`、`UpdateReg`，唯一直接 caller 是 `pan_display`。**[K]**
- **mmap**：`_mstar_fb_mmap` 使用 `smem_start + 0x20000000 = 0x4D100000`；`screen_base=0`（未 ioremap）。**[K]**
- **结论**：recovery/legacy fbdev；normal 下不驱动可见 UI。**[K][R]**

### 2.4 Android 内置 GFLIP（`/dev/gflip`）

- **注册**：`_MDrv_GFLIPIO_ModuleInit` 创建 class `gflip`、chrdev `GFLIP`、`cdev_add`、`device_create("gflip")`、platform driver `Mstar-gflip`；probe 是空操作；fops 无 mmap。**[K]**
- **ioctl 关键命令**：`0x80043200` Init、`0xC018320C` SetGwinInfo、`0xC0203202` SetFlipInfo、`0xC028320F` Set3DFlipInfo、`0xC00C320B` ClearFlipQueue、`0xC0C1321D` CSC_Calc。**[K]**
- **SetGwinInfo**：只写内部 24 字节影子表（`48*gop+24*win`），不写 GOP 寄存器，不调用 `_HAL_GOP_SetGwinInfo`。**[K]**
- **SetFlipInfo → 队列 → worker**：`_MDrv_GFLIP_SetFlipInfo` 入 40 字节环队列；`_MDrv_GFLIP_FlipBufWithTimer` 调 `MHal_GFLIP_SetFlipToGop`/`SetTLBFlipToGop`。**[K]**
- **写集**：`MHal_GFLIP_SetFlipToGop` 写 `W_RBLK_L/H/EX`（`0x1F240604/608/60C`）、`SUB_RBLK`（`0x1F240674/678/67C`）、`GOP_BANK_SEL`（`0x1F2405FC`）；TLB 路径写 `0x1F240960/962/964/966`。**不写 `W_CTRL0`（0x600）、CSC（0x880）、HEND/VEND/PITCH、SIZE、ALPHA、GOP_MUX**。**[K]**
- **与 built-in fb0 隔离**：`_HAL_GOP_SetGwinInfo` 唯一直接 caller `_MDrv_GOP_SetGwinInfo`，后者唯一 caller `_fb_gwin_update`；GFLIP 不在其中。**[K]**
- **用户态双路径**：`libutopia MDrv_GOP_GFLIP_Init` 两种 mode 都打开 `/dev/gflip`；mode=1 用 ioctl（`0x80043200`/`0xC0203202`/`0xC028320F`），mode≠1 用 `HAL_GOP_Write16Reg/Write32Reg` 直接 MMIO；`GOP_SwitchByAddr/FBID` 经 `MDrv_GOP_SwitchGWIN2Addr` → `MDrv_GOP_GFLIP_SetFlipInfo`。**fd 存在不等于 kernel GFLIP 写了 W_RBLK。****[U][K]**
- **libmi3/libimgdisp**：无 `/dev/gflip` 字符串/GFLIP 导入；libimgdisp 导入 `MApi_GOP_GWIN_SetWinInfo/SetBlending/SetGOPDst` 等。**[U]**
- **限制**：GFLIP 无内核分配、无 mmap；地址来自用户态 `SetFlipInfo` 的 48 位物理地址，无范围/对齐校验。**[K]**

### 2.5 vendor 内核模块

- **utpa2k**：GOP/XC/PNL 低层实现；`GOPIoctl` 分发 cmd 0→Init、4→SetProperty、8→SetMux、0xC03→Select、0x202→Map；导入 15 个 `_MDrv_GFLIP_*` 并在 `MDrv_GOP_GFLIP_*`/`GOPOpen` 调 built-in GFLIP 导出 API。**[V]**
- **mik**：MI_OSD/MI_DISP 骨架。`MI_OSD_Init` 入口有已初始化检查；首次初始化经 `0x181330 → 0x1812A8 → helper 0x180338`，读 `0x16C`/`0x125` layout、`0x244` config、`mi_hwcaps_GetOsdCaps`，遍历非 bootlogo GOP 调 `MApi_GOP_InitByGOP`。`MI_OSD_LayerCreate 0x17F320` 的 `config[0]`=GOP index（0..4）；`MI_OSD_WindowCreate 0x169460` 调 `CreateWin_Assign_32FB`（动态 free win）。**[V]**
- **xcker**：PNL/SC 薄编排；`InitPanel 0xFEE0`、`Init_EX 0x2A2B8`、`SetConnect_EX 0x2AF40`、`EnableWindow_EX 0x12998`、`SetWin_EX 0x32F60`、`EnableOverDrive 0xE568`。实际 `MApi_PNL_*`/`MApi_XC_EX_*` 实现均在 utpa2k。**[V]**
- **mstar_fbdev_mi**：probe（`.init.text+0`）解析 ini、`register_framebuffer`、`mstar_FB_RegisterCallback 0x47D0`；**probe 不直接调 `MI_OSD_Init`/`_fb_ParseOsdcINI`**；回调 0x2640 → helper 0x2348 → `LayerCreate`/`WindowCreate`/`SurfaceCreate` → helper 0x2050 → `_fb_ParseOsdcINI`（条件）→ `mstar_FB_InitContext 0x3780` → `MI_OSD_Init`。`mstar_FB_LayerCreate` 把对象 `+4` 作为 `MI_OSD_LayerCreate` 首字。**[V]**
- **dtv_driver**：MI_OSD/MI_DISP 第三使用方（`MTGOSD_Init→MI_OSD_Init`、`MTGVDO_Init→MI_DISP_Init`、`MTGOSD_PLA_FlipTo→LayerCreate/WindowCreate`）；不注册 fbdev。**[V]**
- **MI_OSD_Init 首个调用者未确认**：fbdev 回调路径与 dtv_driver 都可能触发；全局幂等检查使先后顺序无法静态确定。**[V][?]**

### 2.6 HWC / MI_OSD / 用户态

- `libmi3` 通过 `/dev/mik!osd` 调 MI_OSD；`libutopia` 打开 `/dev/gflip`、`/dev/miomap`，导出 3,481 个 `MApi_*`；`libimgdisp` 链接 libutopia/libmi3，含 `hwcomposer:HWC_gop_MMGRAPHICDISP` 与 `/system/etc/hwcomposer13.ini`。**[U]**
- `mstar.hardware.hwcomposer.composer@2.3.so` 只是 HIDL `Bn/Bp/Bs` 传输层，NEEDED 不含 libmi3/libutopia/libimgdisp；真正的 `vendor.hwcomposer-2-3`、service rc、`/system/etc/hwcomposer13.ini` 未取得。**[U][?]**
- 运行态 ftrace 有 `MApi_GOP_SetConfigEx ← _MI_OSD_WindowReSize ← MI_OSD_LayerSetAttr ← MI_DEV_UserCopyIoctl`（`graphic_mi_work`），证明用户态 ioctl 在驱动 MI_OSD layer；**未记录发起进程名**。**[R]**
- 候选分层：
  - **窗口配置（format/geometry/CSC/alpha/blend）**：MI_OSD/HWC 或用户态 GOP 库；GFLIP 已排除。
  - **每帧地址（W_RBLK）**：GFLIP（kernel ioctl 或直接 MMIO）、MI_OSD/GOP 内核路径均可能。
  - **HWC 入口**：`vendor.hwcomposer-2-3` 未取得，无法确认它走 libmi3、libimgdisp 还是直接 GFLIP。**[?]**

### 2.7 GOP → SC → TCON / panel

- GOP 侧：`MI_OSD_LayerCreate/WindowCreate` → `MApi_GOP_*` → GOP0 win0；运行态 `W_CTRL0=0x4051`、`W_RBLK=0x30244000`、1920×1080、`W_SIZE=0x7E9000`。**[V][R]**
- SC 侧：
  - SC1 mainwin mux `0x1F201754`，bits[5:2]=`3` → `0x0C`；SC1 window `0x1F205C04`，bits[7:4]=`3` → `0x0630`；由 `Hal_SC_mux_set_mainwin_ip_mux 0x222B40`（`SetConnect_EX → Mux_CreatePath_U2`）写。
  - 运行态 ftrace 定位 source `0x64`（`PORT0=100`，主视频输入），**不是 GOP/OSD**；因此**GOP/OSD 到 SC 的专用 mux/窗口仍未闭合**。**[V][T]**
  - SC window enable `0x1F264040`：Android `0x2C01`、Linux `0x2001`；`Hal_SC_enable_window 0x260DA0`。**[V][R]**
  - SC2 mux/window 两边相同 `0x21/0`。**[R]**
  - OP-TEE：仅当 `MDrv_XC_OPTEE_IsAnyPipe_Active` 为真时，SC window RMW 走命令块；mux 始终直写。xcker/mik 无 OPTEE 符号，普通 UI 静态上很可能 inactive，但 active 字节未读。**[V][?]**
- PNL/TCON：
  - 实际面板 ID183/TCON183；3840×2160、VBY1 8-lane 10-bit、双口、2×DCLK；timing `HTotal=4400`、`VTotal=2260`、`HStart=110`、`VStart=98`、`DCLK=600`。**[C]**
  - PNL helper VA `0x27474B28`（asm `0x27476F28`）；PNL 输出配置 `0x1F223C00/04=0x5555/0x55`。**[B][R]**
  - 04 记录：link-ext 51 分支在在板传入 `(0x5555, 0, 0)` 而参考源码写 `(0x5555,0x0055)`；运行态 `0x1F223C04=0x55` 说明实参与寄存器不是 1:1，`0x2753DA4C` 的内部扩展/除法尚未完全反汇编。**[B][?]**
  - PNL/TCON 19 个基线寄存器 Android normal 与 Linux 无模块 recovery 完全相同（`0x1F206000=7`、`0x1F206404=0x0FF0`、`0x1F206494=0`、`0x1F2064B0=0x0D`、`0x1F206580=0x0AAE`、`0x1F223C00/04=0x5555/0x55` 等）。**[R]**
  - `MOD_4A[1]=0` 两边相同；`m_bPanelDualPort=1` 但 Android 全屏不依赖该位；VOP_21 物理地址未闭合；MFT mode 落在 PNL 私有 `+0x2F6E`，硬件落点未定。**[R][C][?]**
  - TCON183.bin 内部字节记录/寄存器写入序列未解析。**[?]**

### 2.8 Recovery 路径

| 维度 | 正常 p8 | recovery |
|---|---|---|
| 入口 | `MstarProcess` 命令队列 | `do_bootcheck` → `boot_mode_recovery 0x2741B564` |
| 命令 | 完整正常队列 | 显式 `frcup → panel_pre_init → xc_init → runtime_pm → bootlogo 0 0 1 1 <BootlogoFile>` → `recoverycmd` |
| gopidx | env `bootlogo_gopidx=2`（否则 misc） | **强制 0**（showLogo `0x27402908`） |
| logo 缓冲 | `delaylogo=true` → `MI_BOOTLOGO_BUF 0x24E00000` | 非 delay：先 id 0x18，失败回退 `MI_GOP_GWIN_RB 0x2D100000` |
| panel_post_init | 正常后段执行 | 无 |
| 收尾 | `bootcmd`（读 dtb/boot → bootm） | `recoverycmd`（`ext4load` 到 0x45000000 或 recovery 分区） |
| 内核/驱动 | built-in fb0 + vendor MI_OSD + GFLIP | 若为 Android recovery：built-in fb0 的 `recovery` 前缀门控生效；**当前自建 Linux recovery（7.4）使用 `mstar-gflip`/`simplefb`，不使用 Android built-in fb0 的 comm 门控** |
| 运行态基线（Linux 无模块） | Linux normal p8 旧快照 `GOP_MUX=0x42`、Mode1 `0x02` | Linux recovery `GOP_MUX=0x42`、Mode1 `0x02`、`0x1F260018=0xD800`（normal p8 旧快照 `0xA000`） |

> 说明：recovery 下 mboot 的 bootlogo gopidx=0 与 Android built-in fb0 的 GOP0 共用实例号，但 recovery 画面是否由 fb0 驱动取决于实际 recovery 进程/内核；不能把“gopidx=0”当成“fb0 写出了 recovery 画面”。**[B][K][I]**

### 2.9 交接后寄存器归属（可确认部分）

| 寄存器/状态 | mboot 正常 p8 | Android 最终 | 备注 |
|---|---|---|---|
| GOP2 global/win0 | bootlogo GOP2；缓冲 0x24E00000 | 运行态 `0xC018` / win0 `0x0060` disabled | bootlogo 阶段 |
| GOP0 global | normal mboot 不经 GOP0 | `0x4018` | built-in fb probe 初始化 |
| GOP0 win0 | normal 未配置 | `0x4051`、`W_RBLK=0x30244000`（快照）、CSC `0x30` | MI_OSD/HWC 候选；GFLIP 只可能写地址 |
| GOP1/GOP2 win0 | — | `0x0060` disabled | vendor FBDEV0 的 GOP1 强推断 |
| GOP_MUX | env `2:0:1:3`（5 字段理论 `0x642`） | `0x81` | 0x81 来源未闭合 |
| OSD enable | — | `0xF800` | Linux normal/recovery 分别 `0xA000`/`0xD800` |
| VOP/Mode1 | bootlogo 路径不可达 | `0xC2` | Linux `0x02`；Android-side 路径存在 |
| SC1 mux/window | — | `0x0C/0x0630` | Linux `0/0`；source `0x64` 主视频 |
| SC window enable | — | `0x2C01` | Linux `0x2001` |
| PNL/TCON | mboot PNL 输出配置 | 19 项基线相同 | TCON183 表加载序列未闭合 |

### 2.10 参考源码与在板二进制/模块差异（不能照抄）

| 功能 | 参考 GPL/当前 Linux | 在板 Android | 证据 |
|---|---|---|---|
| `MHal_GRAPHIC_IsInit` | BANK_FWR+HS_PIPE+XC 三条件（GPL） | **只读 HS_PIPE** | [K] |
| `MHal_GRAPHIC_InitGopPart` | 调 `SetPipeDelay` | **不调** | [K] |
| `mstar_fb_blank` | 直接返回 0 | recovery 前缀门控；不匹配 `-EINVAL` | [K] |
| `GetXCTiming` | 两参数 | 三参数，第三参数 `GOPDst` | [K] |
| `_HAL_GOP_SetGwinInfo` CSC | GPL 无分支 | fmt9 置 bit4、fmt8 打印、其余清 bit4 | [K] |
| `mstar_fb_probe` 首参 | — | 只注册回调，不直接 `MI_OSD_Init` | [V] |
| MI_OSD layer GOP | — | `config[0]` 直接决定 GOP index | [V] |
| GFLIP | 当前 Linux `mstar-gflip` 写 format5/CSC | Android built-in GFLIP 只写地址/bank；**两者不同** | [K][S] |
| GFLIP 用户态 | — | libutopia mode=1 ioctl / mode≠1 直接 MMIO | [U] |
| 面板 | ID108/TCON66（旧） | **ID183/TCON183** | [C] |
| PNL helper | 0x27476F28（04 误作 VA） | **VA 0x27474B28** | [B] |
| xcker 地址 | 0xE90C/0x2A2B8（04 误） | **0xE568/0x2AF40；0x2A2B8=Init_EX** | [V] |

---

## 3. 内存部分

> 完整机器可读表见 [`05-memory-map.csv`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-map.csv)（51 条）；本节为正文关键表。

### 3.1 三层地址坐标

```text
CPU 物理地址 / MIU0 偏移：  0x1F240400、0x24E00000、0x2D100000、0x30244000
MIU 总线地址：              物理 + 0x40000000（历史在板结论）
fb0 用户态 mmap：           物理 + 0x20000000（_mstar_fb_mmap）
```

- `W_RBLK`/`W_SIZE`/`fb0.smem_start` 使用第一层；不能把 `0x30244000` 改成 `0x50244000`/`0x70244000` 再写 `W_RBLK`。**[R][S]**
- 历史记录：写窗口地址为 `0x44E00000`（总线形式）会挂死整机；GOP 窗口字段需要 MIU0/物理偏移。**[R]**
- 采集器 `RIU 0xefb80000`/`0xedd80000` 是 ioremap VA，不是物理基址。**[R]**

### 3.2 MMIO / RIU

| 区域 | 物理地址 | 说明 | 证据 |
|---|---|---|---|
| display register window (`mstar_pm_base`) | `0x1F000000` | RIU 在 `+0x200000` | [B][K][R] |
| RIU base | `0x1F200000` | GOP/SC/PNL/XC 寄存器空间 | [B][R] |
| GOP0/1/2 instance | `0x1F240400` / `0x1F240A00` / `0x1F241000` | 每实例 `0x600` | [R][V] |
| SC1 mux/window | `0x1F201754` / `0x1F205C04` | 非连续观测点 | [R] |
| SC2 mux/window | `0x1F201594` / `0x1F205D84` | | [R] |
| SC window enable page | `0x1F264000..0x1F26407F` | `0x2C01` | [R] |
| PNL sub-bank selector | `0x1F206000..0x1F20603F` | `0x0007` | [R] |
| PNL MOD page | `0x1F206400..0x1F2065FF` | MOD_4A/0x4B0/VBY1 training | [R] |
| PNL output config page | `0x1F223C00..0x1F223DFF` | `0x5555/0x55` | [R] |
| XC/VOP page | `0x1F262100..0x1F26217F` | VOP/Mode1 `0x1F26216C` | [R] |
| MIU0/1/2 register base | `0x1F202400` / `0x1F200C00` / `0x1F2C4000` | **参考头文件，未在板确认** | [S] |

### 3.3 GOP bank map

- 实例 stride：`0x600`；子 bank 间隔：`0x200`；窗口 stride：**`0x80`**。
- CSC 矩阵起点 `0x1F240800`，CSC 控制字 `0x1F240880`。

| 对象 | GOP0 | GOP1 | GOP2 |
|---|---:|---:|---:|
| global | `0x1F240400` | `0x1F240A00` | `0x1F241000` |
| win0 | `0x1F240600` | `0x1F240C00` | `0x1F241200` |
| win1 | `0x1F240680` | `0x1F240C80` | —（1 GWin） |
| CSC matrix | `0x1F240800` | `0x1F240E00` | `0x1F241400` |
| CSC control | `0x1F240880` | `0x1F240E80` | `0x1F241480` |

- 运行态：GOP0/1 `W_CTRL0` global = `0x4018/0xC008`，GOP2 `0xC018`；GOP1 win0/GOP2 win0 disabled；GOP0 win0 active。**[R]**
- `0x1F240680` win1 `0x0060` 直接证明 stride `0x80`；旧 `confirmed-facts.md:510` 的 `0x40` 错误。**[R]**

### 3.4 保留 RAM / 缓冲区（完整关键表）

| 区域 | 地址 / 长度 | 对齐 | 来源 |
|---|---|---|---:|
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

| 缓冲区 | 地址/大小 | 说明 |
|---|---|---|
| built-in fb0 | `0x2D100000` / `0x7E9000` | 1920×1080×4；`line_length=7680`；`smem_start` 来自 `recovery_fbaddr` |
| fb0 用户态 mmap | `0x4D100000` | 物理 + `0x20000000` |
| bootlogo | `0x24E00000` / `0x1000000` | normal GOP2；`bootlogo_gopidx=2` |
| vendor FBDEV0 | `0x16C` → `directfb_frame1` | 动态 heap，最大 `0x1200000`；不是固定 `MI_GOP_GWIN_RB` |
| 可见 GOP0 win0 | `0x30244000`（本次快照） | `W_SIZE=0x7E9000`；历史 `0x2F100000`；逐帧/逐次变化 |
| HWC GOP 区 | `0x28F3A000` / `0x1800000` | 实际占用者未确认；上界 `0x2A73A000` |
| fbdev GOP 区 | `0x2F100000` / `0x1E00000` | 可见窗口落在此区间内 |

**覆盖/重叠**：

1. `MI_AN_RECOVERY_BUF`（`0x2D100000..0x2F100000`）**完整覆盖** `MI_GOP_GWIN_RB`（`0x2D100000..0x2E100000`）与 `MI_LINUX_FBDEV_BUF`（`0x2E100000..0x2F100000`）；不是“前部”。**[C]**
2. `0x30244000` 只在 `MI_AN_FBDEV_GOP_BUF`（`0x2F100000..0x30F00000`）内；**不在** `MI_AN_HWC_GOP_BUF`（`0x28F3A000..0x2A73A000`）内。08 §4.4 把 HWC 区上界写成 `0x3073A000` 并称两者都覆盖，属算术错误，本报告纠正。**[C]**
3. `bootcmd` 把 boot 读到 `0x25000000` 长 `0x02000000`，与 `MI_BOOTLOGO_BUF`（`0x24E00000..0x25E00000`）的 `0x25000000..0x25E00000` 重叠；该 env 为 12-04 旧值，是否原厂/12-22 仍有效未确认。**[C][?]**
4. 当前 Linux DTS 的 `fb4k@30000000`（`0x30000000..0x32200000`）与可见窗口 `0x30244000`（及 `0x30244000..0x30A2D000`）重叠；这是 Linux 侧保留，**不适用于 Android**，但提醒移植时必须处理冲突。**[S]**
5. `MI_KERNEL_POOL1/2/3`（`0x00200000/0x21600000`、`0x34400000/0x49600000`、`0x80000000/0x40000000`）与 `LX_MEM_SEG1/2/3`（`0x20200000/0x21600000`、`0x54400000/0x49600000`、`0x180000000/0x40000000`）是两套坐标记录；**不要用 `MI_KERNEL_POOL1` 的 `0x00200000..0x21800000` 证明覆盖显示缓冲**。覆盖结论来自 `LX_MEM_SEG1`。**[C]**

### 3.5 bootargs / env / DTB 中的地址

- Android bootargs（12-04 env）：`recovery_fbaddr=0x2D100000`、`GOPDst=3`、`MIRROR=0`、`delaylogo=true`、`customer_ini_path=/tvconfig/config/model/Customer_183.ini`、`tcon_type_pmu=CS602`、`tcon_type_gamma=CS602`、`tcon_type_extend=ST6451D02-5`、`pmu_path/gamma_path=.../tcon_183/...`。**[C]**
- 内存段：`LX_MEM=0x21600000`（第一段长度；Linux 起始 `0x20200000` → 结束 `0x41800000`）、`LX_MEM2=0x54400000,0x49600000`、`LX_MEM3=0x180000000,0x40000000`、`total_memory=3145728`、`CMA0=...,sz=0x4000000,st=0x7400000`。**[C]**
- `LX_MEM` 第一段 `0x20200000..0x41800000` **覆盖** `0x24E00000`、`0x28F3A000`、`0x2D100000`、`0x2F100000`、`0x30244000`。**不能假定这些区域在 Android 内核正常内存之外**；Android normal DTB reserved-memory/memblock 未取得。**[C][?]**
- 提供的 `dtb.img`：Linux recovery DTB，`memory@20200000` 仅 128MB；不能作 Android normal 保留证据。**[C]**
- 本地 Linux DTS：`reserved-memory` 显式保留 `framebuffer@2d100000`（0x7E9000, no-map）、`bootlogo@24e00000`（0x1000000, no-map）、`fb4k@30000000`（0x2200000, no-map）等。这是当前 Linux 的显式处理，不是 Android 既有保留。**[S]**

### 3.6 内存主数据流

```text
env MI_BOOTLOGO_BUF=0x24E00000, bootlogo_gopidx=2
  → mboot GOP2 win0 数据源 0x24E00000

bootargs recovery_fbaddr=0x2D100000
  → Android built-in mstar_fb_probe: GOP0 global init; fb0 smem_start=0x2D100000, len=0x7E9000
  → 窗口更新仅 recovery 前缀；normal 不写

Android vendor mstar_fbdev_mi → MI_OSD_Init
  → MI_SYS_GetMmapLayout(0x16C)=directfb_frame1（动态）
  → GOP_InitInfo RBAdr/RBLen
  → 遍历 GOP0..2（跳过 bootlogo GOP）→ MApi_GOP_InitByGOP

Android 用户态 HWC/SF + libmi3/libutopia
  → MI_OSD_LayerCreate(config[0]=FB_LAYER_ID=1) → GOP1 强推断
  → MI_OSD_WindowCreate → 动态 free win
  → 可见 GOP0 win0: W_RBLK=0x30244000（快照；GFLIP/MI_OSD/其它候选）
```

### 3.7 对齐

- `MI_AN_FBDEV_GOP_BUF`：`0x10000`；`MI_GOP_REGDMA_BASE`：`0x4000`；其余主要显示区：`0x1000`。**[C]**
- `0x2D100000` 实际 1MiB 对齐，但配置对齐写 `0x1000`；不要把实际地址属性当配置要求。**[C]**
- `_HAL_GOP_SetGwinInfo` 地址按 32B 对齐；`0x30244000` 满足；`fix.line_length=7680`、`smem_len=0x7E9000` 与 1920×4/1920×1080×4 一致。**[K][R]**
- GFLIP 自身不做对齐检查；TLB 路径按 4KB 页/8B 单位转换。**[K]**

### 3.8 内存未闭合项

1. Android normal DTB/reserved-memory：`0x2D100000`、`0x2F100000`、`0x30244000` 是否被 memblock 剔除。**[?]**
2. `0x30244000` 的分配者/堆归属（fbdev GOP 区内的静态地址，但分配者未定）。**[?]**
3. `0x16C` 动态地址、`0x125` layout 名称/用途。**[?]**
4. `0x1F240540`、`0x1F2405DC`、`0x1F24060C`（W_RBLK_EX）运行值。**[?]**
5. `0x1F2404C0` 等 scaler 运行值的完整语义（值已采，语义部分推断）。**[?]**
6. MIU0/1/2 寄存器基址（仅参考头）。**[S][?]**
7. `bootcmd` 覆盖 bootlogo 的实际影响；`MI_KERNEL_POOL*` 与 `LX_MEM_SEG*` 的坐标关系说明。**[?]**

---

## 4. 寄存器部分

> 完整 55 条见 [`05-register-inventory.csv`](m7642/Documentation/mstar/m7642/notes/confirm/05-register-inventory.csv)；本节给出关键表。运行态为 Android normal（12-22/23 快照），Linux 列仅对照。

### 4.1 核心寄存器表

| 物理地址 | 字段/bit | 写入函数/API | 时机 | Android | Linux | 证据 |
|---:|---|---|---|---:|---:|---|
| `0x1F2405F8` | GOP_MUX，5×3-bit `[14:0]` | mboot `MApi_GOP_GWIN_SetMux`；utpa2k `HAL_GOP_GWIN_SetMUX 0x386700`；`HAL_GOP_InitMux 0x3864C8` 写 identity `0x4688`；mik `MI_OSD_WindowDisableScroll` | bootlogo init；Android MI_OSD | `0x81` | `0x42` | [B][V][R] |
| `0x1F260018` | OSD enable，bit(15−mux) → bits[15:11] | `HAL_GOP_SetGOPEnable2SC 0x387918`；`InitGopPart`（条件） | GOP init | `0xF800` | `0xD800`（normal p8 旧快照 `0xA000`） | [V][K][R] |
| `0x1F260014` | GOP→SC 输入选择 | `HAL_GOP_SetIPSel2SC`（`Ioctl_GOP_Init`） | GOP init | `0x0808` | `0x0808` | [V][R] |
| `0x1F26216C` | VOP path bits[1:0] | `MHal_GOP_VOP_Path_Sel 0x389D88` | property/ioctl | `0xC2`（低 2 位=2） | `0x02` | [V][R] |
| `0x1F26216C` | Mode1 组 bits[4:5]/[6:7]/[8:9]/[12:13]/[14:15] | `Ioctl_GOP_SetProperty 0x0A → MDrv_GOP_SetGOPEnable2Mode1 0x3769D0 → HAL_GOP_SetGOPEnable2Mode1 0x386C70` | 实际调用者未确认 | 差 `0xC0` | 0 | [B][V][R][?] |
| `0x1F240400` | GOP0 CTRL0：bit0 reset、bit10 output color、bit12/13 mirror、bit15 init-part | `_HAL_GOP_Init` / `InitGopPart` | built-in fb probe | `0x4018` | — | [K][R] |
| `0x1F240404` | GOP0 CTRL1 | `_HAL_GOP_Init` | probe | `0x0002` | — | [R] |
| `0x1F24043C` | HS_PIPE | `MHal_GOP_SetPipeDelay`（经 SetGOPDst） | probe | `0x011C` | — | [K][R] |
| `0x1F24047C` | MIU_SEL | `MIUSel(0)` / `MApi_GOP_MIUSel` | recovery pan / init | `0x1000` | — | [K][R] |
| `0x1F2404F0` | MULTI_ALPHA bit10 | `InitGopPart`（条件） | 仅 IsInit=false | `0x1790` | — | [K][R] |
| `0x1F240540` | BANK_FWR | `MDrv_GOP_GWIN_SetBnkForceWrite` / InitGopPart | GOP init | 未抓 | — | [V] |
| `0x1F2405FC` | GOP_BANK_SEL/UpdateReg | `UpdateReg`；GFLIP `GOP_FWR` bit9 脉冲 | 提交/flip | `0x1000` | — | [K][V][R] |
| `0x1F2404C0/4C4/4D4/4D8` | STRCH_HSZ/VSZ/HSTR/VSTR | `SetStretchWin` | GOP init | `0x03C0/0x0438/0x0800/0x0800` | — | [V][R] |
| `0x1F240600` | win0 W_CTRL0：bit0 enable、[7:4] format、bit14 blend | built-in `_fb_gwin_update`（仅 recovery，format7）；`MApi_GOP_GWIN_SetWinInfo`（MI_OSD）；GFLIP **不写** | Android 用户态 | `0x4051` | — | [K][V][R] |
| `0x1F240604/608/60C` | win0 W_RBLK L/H/EX | `MApi_GOP_GWIN_SetWinInfo`；`HAL_GOP_SetDram_Addr`；GFLIP `MHal_GFLIP_SetFlipToGop` 候选 | 每帧/建窗 | L/H=`0x4000/0x3024`→`0x30244000`；EX 未抓 | — | [V][K][R] |
| `0x1F240674/678/67C` | win0 SUB_RBLK EX/L/H | GFLIP `MHal_GFLIP_SetFlipToGop`（sub≠0） | flip | 未抓 | — | [K] |
| `0x1F240614/620/624` | HEND/VEND/PITCH | `SetWinInfo` | 用户态 | `0x0780/0x0438/0x0780` | — | [R] |
| `0x1F240628` | W_ALPHA | probe `SetBlending` 只写低 8 位 `0xFF`；窗口 alpha | probe/用户态 | `0x80FF` | — | [K][R] |
| `0x1F240640/644` | W_SIZE（`0x7E9000`） | `SetWinInfo` | 用户态 | `0x9000/0x007E` | — | [R] |
| `0x1F240680` | win1 W_CTRL0 | — | — | `0x0060` disabled | — | [R] |
| `0x1F240420` | GOP_INT | GFLIP 中断使能/清 IRQ | init/IRQ | `0x00BA` | — | [K][R] |
| `0x1F240880/0E80/1480` | CSC control（bit4=YUV，bit5 未解释） | `_HAL_GOP_SetGwinInfo` bit4；`MHal_GOP_GWIN_SetColorMatrix 0x38A928`；GFLIP **不写** | 窗口更新 | `0x30/0x30/0x0D` | — | [K][V][R] |
| `0x1F262010/14/18/1C` | XC timing | 时序配置（writer 未定位） | boot | `0x00A8/0x0FA7/0x0027/0x0896` | — | [R] |
| `0x1F201700/704/70C` | GOP0/1、GOP2、SRAM clk | `HAL_GOP_SetGOPClk 0x3870E8` | GOP init | `0x0000`/`0x0100`/— | — | [V][R] |
| `0x1F201754` | SC1 mainwin mux（bits[5:2]） | `Hal_SC_mux_set_mainwin_ip_mux 0x222B40`；`HAL_SC_ip_set_ipmux` | 路由 | `0x0C`（mux=3） | `0x00` | [V][R] |
| `0x1F205C04` | SC1 window（bits[7:4]） | 同上 | 路由 | `0x0630`（window=3） | `0x0000` | [V][R] |
| `0x1F201594` | SC2 mainwin mux | `Hal_SC2_mux_set_mainwin_ip_mux 0x222F90` | 路由 | `0x0021` | `0x0021` | [V][R] |
| `0x1F205D84` | SC2 window | 同上 | 路由 | `0x0000` | `0x0000` | [V][R] |
| `0x1F264040` | SC window enable | `Hal_SC_enable_window 0x260DA0` / `MDrv_XC_EnableWindow` | 路由 | `0x2C01` | `0x2001` | [V][R] |
| `0x1F206000` | PNL/TCON sub-bank selector | `MHal_PNL_Read_TCON_SubBank` / `TCON_Patch` | PNL 访问 | `0x0007` | `0x0007` | [V][R] |
| `0x1F206404` | PNL MOD 间接访问/lane | `MHal_PNL_Init_MOD 0x338560` | PNL 访问 | `0x0FF0` | `0x0FF0` | [V][R] |
| `0x1F206494` | PNL MOD_4A（bit1 dual-port） | `MHal_PNL_Init_MOD` | PNL 初始化 | `0x0000` | `0x0000` | [V][R] |
| `0x1F2064B0` | PNL link-ext 分支值 | `MHal_PNL_Init_MOD` | PNL 初始化 | `0x000D` | `0x000D` | [V][R] |
| `0x1F206580` | VBY1 training mode | `MHal_PNL_VBY1_Hardware_TrainingMode_En` | PNL 初始化 | `0x0AAE` | `0x0AAE` | [V][R] |
| `0x1F206420..2C` | PNL channel order | `MHal_Output_Channel_Order 0x327D70`（USER）；xcker `EnableOverDrive 0xE568` | 面板初始化 | `0x89AB/0x4567/0x0123/0x00DC` | 相同 | [V][R] |
| `0x1F223C00/04` | PNL output config | `OutputConfig_User` / xcker | 面板初始化 | `0x5555/0x0055` | 相同 | [R] |
| `0x1F223D1C` | PNL output config | — | — | `0x0900`（旧快照曾 `0x0100`） | `0x0900` | [R] |

> 注意：`0x1F206400=0x0000` 与 `0x1F206404=0x0FF0` 是两份 12-23 快照的值；旧表把 `0x0FF0` 记在 `0x1F206400` 上，偏移 4 字节（05 §8 #5）。`0x1F2064B0=0x0D` 的原因仍未知。
>
> GOP_MUX 解码（5 字段，bits 0/3/6/9/12）：`0x81` → mux0=GOP1、mux1=GOP0、mux2=GOP2、mux3/4=GOP0；`0x42` → mux0=GOP2、mux1=GOP0、mux2=GOP1、mux3/4=GOP0；`0x4688` 是 identity（mux0..4=GOP0..4）；env `2:0:1:3` 按 5 字段为 `0x642`（mux3=GOP3）。

### 4.2 GFLIP 寄存器写集

| 物理地址 | 名称 | 运行态 | GFLIP 是否写 |
|---|---:|---:|---|
| `0x1F240604` | W_RBLK_L | `0x4000` | **是** |
| `0x1F240608` | W_RBLK_H | `0x3024` | **是** |
| `0x1F24060C` | W_RBLK_EX | 未抓 | **是**（mask `0xC000`） |
| `0x1F240674/678/67C` | 3DOSD_SUB_RBLK EX/L/H | 未抓 | **是**（sub 路径） |
| `0x1F240960/962/964/966` | TLB main/sub addr | 未抓 | **是**（TLB 路径） |
| `0x1F2405FC` | GOP_BANK_SEL/GOP_FWR | `0x1000` | **是**（bit9 脉冲/bank） |
| `0x1F240420` | GOP_INT | `0x00BA` | **是**（中断） |
| `0x1F240600` | W_CTRL0 | `0x4051` | **否** |
| `0x1F240880` | CSC control | `0x30` | **否** |
| `0x1F240614/620/624` | HEND/VEND/PITCH | `0x780/0x438/0x780` | **否** |
| `0x1F240640/644` | W_SIZE | `0x7E9000` | **否** |
| `0x1F240628` | W_ALPHA | `0x80FF` | **否** |
| `0x1F2405F8` | GOP_MUX | `0x81` | **否** |

### 4.3 写入链（分层）

| 域 | 入口 | 关键写点 | 时机 | 证据 |
|---|---|---|---|---|
| mboot | `do_bootlogo`/`MsDrvGOP_Init` | GOP2 global/win0、`GOP_MUX`、PNL/TCON | bootlogo | [B] |
| Android built-in fb0 | `mstar_fb_probe` → `_HAL_GOP_Init` → SetGOPDst/SetPipeDelay | GOP0 global、HS_PIPE、MIU_SEL、MULTI_ALPHA/BANK_FWR（条件） | probe | [K] |
| Android GFLIP | `/dev/gflip` SetFlipInfo/worker | W_RBLK/SUB_RBLK/TLB/bank | 每帧/定时 | [K] |
| vendor MI_OSD | `MI_OSD_Init`/`LayerCreate`/`WindowCreate` | GOP0/1/2 global、GOP_MUX（候选）、OSD enable、窗口 format/geometry/CSC/alpha | early-boot/运行态 | [V] |
| vendor xcker | `InitPanel`/`Init_EX`/`SetConnect_EX`/`SetWin_EX`/`EnableOverDrive` | PNL/SC/XC 输出路由 | 启动/路由 | [V] |
| userspace | HWC/SF → libmi3/libutopia/libimgdisp | 通过 ioctl/MMIO 触发上述 | 运行态 | [U] |
| Linux 当前 | `mstar-gflip`/`mstar-pnl` | 单实例、固定 win0、CSC `0x000D` | 参考 | [S] |

### 4.4 PNL/TCON/panel 运行态对照

- 19 项 PNL/TCON/output 寄存器 Android normal 与 Linux 无模块 recovery **完全相同**：`0x1F206000=7`、`0x1F206400=0`、`0x1F206404=0x0FF0`、`0x1F206420..2C=0x89AB/0x4567/0x0123/0x00DC`、`0x1F206480=0x4005`、`0x1F206488=0x0F00`、`0x1F206494=0`、`0x1F206498=0x0F00`、`0x1F2064B0=0x0D`、`0x1F2064D0=0x8800`、`0x1F206580=0x0AAE`、`0x1F206588=0x8000`、`0x1F223C00/04=0x5555/0x55`、`0x1F223D1C=0x0900`、`0x1F223CE0=0x001F`。**[R]**
- 差异集中在 SC/TG/GOP：SC1 mux/window、SC window enable、GOP_MUX、Mode1 `0xC0`。**[R]**
- `0x1F260018` OSD enable：Linux normal p8 旧快照 `0xA000`、Linux recovery `0xD800`、Android `0xF800`；至少部分受 boot 路径影响，不能直接归因 xcker。**[R]**
- `0x1F262014` 旧 Linux 快照曾 `0x0001` 与 `0x0FA7`，需同拍全页确认。**[R][?]**

### 4.5 寄存器未闭合

1. `GOP_MUX` 的 `0x42` 与 env 5 字段 `0x642` 差异原因。
2. Mode1 `0xC0` 的实际调用者/时机。
3. CSC `0x30` 的写者与 bit5 语义。
4. 可见窗口 `W_RBLK` 的实际写者（GFLIP kernel vs libutopia 直接 MMIO vs MI_OSD）。
5. `InitGopPart` 是否真实执行；`CTRL0 bit15`/OSD 位由谁清/覆盖。
6. TCON183 表内序列、MFT/dual-port/VOP_21 最终硬件落点。
7. `0x1F240540`、`0x1F2405DC`、`0x1F24060C` 运行值。
8. SC1/SC2 输出到 TCON 的完整路由；GOP/OSD 专用 SC 输入。

---

## 5. built-in fb0、vendor fbdev、GFLIP 的边界与 target A/B

### 5.1 四条路径对比

| | built-in `mstar_fb` / fb0 | vendor `mstar_fbdev_mi` FBDEV0 | built-in GFLIP `/dev/gflip` | Android normal 可见 GOP0 win0 |
|---|---|---|---|---|
| 驱动 | Image built-in，`Mstar-fb`，`MStar FB` | `.ko`，`Mstar-fbdev`，`MStar FB%d` | Image built-in，`GFLIP`/`gflip` | MI_OSD/HWC/用户态 GOP 路径 |
| 注册 | initcall，先于用户态 | early-boot insmod，后注册 | initcall/char 设备 | 用户态启动后 |
| fbN | 通常 fb0（未抓） | 通常 fb1+（未抓） | 不注册 fbdev | 非 fbdev 编号 |
| GOP/缓冲 | GOP0；`0x2D100000`/`0x7E9000`；format7（pan） | GOP1 强推断；format8；`0x16C`=`directfb_frame1` 动态 | 可用 GOP/window（SetGwinInfo 校验 gop≤2/win≤1）；仅地址 | GOP0 win0；format5；`0x30244000` 快照 |
| 配置源 | bootargs `recovery_fbaddr` + 固定 1920×1080×32 | `[FBDEV0]` | 用户态 `SetFlipInfo`/`SetGwinInfo` | MI_OSD/HWC |
| normal 可见 | 否 | 否 | 否（只写地址） | 是 |
| 用途 | recovery/legacy fbdev | vendor fbdev/MI layer | 每帧 W_RBLK/SUB_RBLK/TLB 翻转 | normal UI |

### 5.2 目标 A / B / C 定义

- **目标 A（主目标）**：对齐 Android normal 的可见 GOP0 win0。建议拆为：
  - **A1（窗口配置路径）**：GOP0、format5、enable、blending、`W_ALPHA=0x80FF`、`W_SIZE=0x7E9000`、pitch 1920、几何、CSC；来源 MI_OSD/HWC/用户态 GOP 库。
  - **A2（每帧翻转路径）**：`W_RBLK` 动态更新；来源 GFLIP（kernel ioctl 或直接 MMIO）或 MI_OSD。
  - SC/PNL/TCON 配套：SC1 mux/window 与 SC window enable、GOP_MUX 5 字段、OSD enable、VOP path/Mode1、PNL/TCON 基线。
- **目标 B**：复刻 built-in `mstar_fb`/recovery fbdev：GOP0、format7、固定 `0x2D100000`、`line_length=7680`、mmap `+0x20000000`、recovery 前缀门控。**B 不是 normal 可见 UI 的等价实现。**
- **目标 C**：复刻 vendor `[FBDEV0]`/MI_OSD：GOP1 强推断、1280×720、format8、`directfb_frame1`；仅在需要 vendor fbdev 层仿真时使用。
- 当前 Linux `mstar-gflip` 是单实例、固定 win0、写 format5 和 `C_CSC=0x000D` 的**另一实现**；它不能替代 Android built-in GFLIP 的 `W_RBLK` 翻转语义，也不能自动补齐 A1 的 format/CSC/SC 配置。

### 5.3 目标 A/B 移植矩阵

| 维度 | A（normal 可见） | B（built-in fb0） | C（vendor FBDEV0） |
|---|---|---|---|
| GOP/窗口 | GOP0 win0 | GOP0 win0 | GOP1 win0（强推断） |
| 窗口配置来源 | MI_OSD/HWC/用户态 GOP | built-in probe 仅 global；pan recovery 前缀 | MI_OSD |
| 格式 | format5 ARGB8888 | format7 ABGR8888 | format8 |
| 分辨率 | 1920×1080 | 1920×1080 | 1280×720（ini 初始；当前 timing 覆盖） |
| 源缓冲 | 动态；快照 `0x30244000` | 固定 `0x2D100000` | `0x16C` 动态 |
| 翻转/地址 | A2：GFLIP 候选 | 固定/恢复 pan | MI_OSD/32FB |
| CSC | `0x30`（写者未闭合） | fmt7 清 bit4（若 pan） | `SetGwinInfo`/vendor |
| GOP_MUX | `0x81`（5 字段） | 由 bootloader 决定 | MI_OSD |
| OSD/SC | `0xF800`、SC1 `0x0C/0x0630/0x2C01` | — | MI_OSD |
| 配置源 | 运行态/HWC | bootargs + misc | `[FBDEV0]` |
| 适用 | normal UI | recovery/legacy | vendor fbdev 仿真 |
| 主要风险 | 写者未闭合、SC/OSD 路由、reserved | 不能显示 normal | GOP1 最后指针未闭合 |

### 5.4 Target A 的实现清单

| 项 | 必须/可选 | 备注 |
|---|---|---|
| GOP0 win0 format5/enable/blend/geometry | 必须 | 参考运行态 `0x4051`、`0x780/0x438/0x780`、`0x7E9000`、`0x80FF` |
| 动态缓冲（不硬编码 0x30244000） | 必须 | 快照值；历史 `0x2F100000` |
| A2 翻转（W_RBLK 更新） | 必须 | 需确认 GFLIP/MMIO/MI_OSD 的实际路径；至少保证地址切换无撕裂 |
| SC1 SC window/OSD 输出链 | 必须 | Android `0x0C/0x0630/0x2C01`；SC1 mainwin source 0x64 是主视频，需另找 OSD 路由 |
| GOP_MUX 5 字段正确排布 | 必须 | Android 0x81；不可使用 3 字段假设 |
| OSD enable/GOP→SC 输入选择 | 必须 | `0xF800`、`0x0808` |
| Mode1/VOP path | 需确认 | 低 2 位=2；0xC0 写者未知 |
| CSC 0x30 | 需确认 | 语义/bit5 未解；不要直接抄 0x000D |
| PNL/TCON | 保持/确认 | mboot 已做 PNL 输出配置；TCON183 表加载未闭合 |
| reserved-memory | 必须 | 覆盖全部实际 buffer；当前 Linux DTS `fb4k` 与 0x30244000 冲突 |

### 5.5 移植建议

1. **先动态闭合 §8 的 P0**：fbN、reserved-memory、可见窗口写者（GFLIP vs MI_OSD vs 直接 MMIO）、Mode1/CSC。
2. **内存先落地**：Linux DTB 显式 `no-map` 保留实际使用的全部区域（0x24E00000、0x2D100000、0x2F100000、0x30244000 等）；当前 Linux DTS 的 `fb4k@30000000` 与 0x30244000 冲突，必须在移植前处理。
3. **A1 与 A2 分离实现**：A1 写窗口 format/geometry/CSC/alpha/blend/SC；A2 只做地址翻转。不要把两者都压到一个 `SetGwinInfo` 调用，也不要只靠 `W_RBLK` 更新。
4. **不要照抄 built-in fb0**：其 format7/固定地址/comm 前缀门控只适用于 recovery/legacy。不要照抄当前 Linux `C_CSC=0x000D`。
5. **GFLIP 只复刻地址语义**：Android built-in GFLIP 不写 format/CSC；当前 Linux `mstar-gflip` 是不同实现。若 Linux 移植想用 GFLIP 机制，需要自己提供窗口配置来源与 SC 路由。
6. **SC/PNL/TCON 优先级**：PNL/TCON 19 项基线已相同，说明问题更可能在 SC/GOP/TG 输出路由与 TCON183/dual-port；先闭合 SC1/SC2 到 PNL/TCON 的完整路径，再谈 GOP 窗口。
7. **验证顺序**：单帧静态寄存器对齐 → 连续帧 W_RBLK 变化/无撕裂 → SC 上屏 → 面板 3840×2160 全屏（含双口/第二通道） → HWC/层行为。

---

## 6. 已确认 / 推断 / 未确认 / 争议

### 6.1 已确认（在板二进制/模块/运行态可直接支持）

1. 01–08 报告与 2 个 CSV 均已落盘；本报告以 07 v2 为审计基准。**[报告状态]**
2. mboot：命令队列、bootlogo GOP2、recovery 强制 gopidx=0、`delaylogo` 只影响缓冲、`recovery_fbaddr` 由 `MI_AN_RECOVERY_BUF_ADR` 派生。**[B]**
3. PNL helper VA `0x27474B28`；PNL 输出配置结果 `0x5555/0x55`；TCON183/ID183 实际选择。**[B][C]**
4. built-in fb0：initial/probe/注册、`smem_start=0x2D100000`、1920×1080×32、`IsInit` 仅 HS_PIPE、`pan`/`blank` 前缀门控、`_fb_gwin_update` format7/固定地址。**[K]**
5. GFLIP：`/dev/gflip` 注册、probe 空、无 mmap；SetGwinInfo 只写影子表；SetFlipInfo→队列→worker→`SetFlipToGop`；只写 W_RBLK/SUB_RBLK/TLB/bank；不写 format/CSC/几何/alpha/blend；与 `_HAL_GOP_SetGwinInfo` 链隔离。**[K]**
6. libutopia GFLIP mode 双路径；libmi3/libimgdisp 无 GFLIP；HWC 接口库非实现。**[U]**
7. vendor：`MI_OSD_LayerCreate config[0]`=GOP index；`MI_OSD_WindowCreate` 动态 window；`MI_OSD_Init` 链与 0x16C/0x125；`mstar_fbdev_mi` probe 注册 callback（不直接 InitContext）；xcker 薄层地址（0xE568/0x2AF40/0x2A2B8）。**[V]**
8. GOP_MUX 5 个 3-bit 字段；`HAL_GOP_InitMux` 写 `0x4688`；Android `0x81`/Linux `0x42`。**[B][V][R]**
9. 运行态 GOP0 win0：`0x4051`、`W_RBLK=0x30244000`（快照）、`W_SIZE=0x7E9000`、`W_ALPHA=0x80FF`、CSC `0x30`；GOP1/GOP2 win0 disabled。**[R]**
10. PNL/TCON 19 项 Android/Linux 无模块相同；MOD_4A=0；SC1 mux/window 是 Android 特有；SC1 source 0x64 是主视频，不是 GOP OSD。**[R][V]**
11. 内存区段/对齐、`LX_MEM` 覆盖显示缓冲、Android reserved 未确认。**[C][?]**
12. 面板：ID183/TCON183、VBY1 8-lane 10-bit、双口、2×DCLK、3840×2160。**[C]**
13. 核心归因：normal 可见 GOP0 win0 不是 built-in fb0；GFLIP 只解释 W_RBLK；format/CSC/几何写者未确认。**[K][R]**

### 6.2 推断（证据强但未闭合）

1. fb0 先注册、vendor 后注册 → built-in 通常 fb0、vendor 通常 fb1+。
2. probe 时 GOP_MUX 含 GOP0 → HS_PIPE 非零 → `IsInit` 真 → `InitGopPart` 跳过。
3. 可见窗口 format/geometry/CSC 来自 MI_OSD/HWC/用户态 GOP 库；具体调用者未确认。
4. `FB_LAYER_ID=1` → vendor layer → GOP1（字段/调用级强；缺 `[parent+0x880]` store）。
5. 可见窗口 W_RBLK 变化与 GFLIP 机制一致；GFLIP 是合法候选；实际路径未确认。
6. libutopia GOP switch-by-address 在正常栈中很可能被调用（mode=1 → `/dev/gflip`）。
7. mboot normal bootlogo GOP2 的 16bpp/geometry 记录来自本地 DTS 注释（2026-12-06 实测），本轮未独立同拍确认。
8. 面板 ID183/TCON183 为实际选择；ID108 仅作为同 timing 的旧文件。
9. `0x30244000` 来自 `MI_AN_FBDEV_GOP_BUF` 类的 fbdev/HWC GOP 缓冲；分配者未定。

### 6.3 未确认（缺动态证据/静态无法闭合）

1. fbN 实际编号、`/proc/fb`、`/sys/class/graphics/fb*`、built-in/vendor fb 名称与 `fix/var` 运行值。
2. 可见窗口最终写者：MI_OSD/HWC/直接 GOP/ GFLIP 的 W_RBLK 路径无法区分；`0x30244000` 分配者/堆记录。
3. HWC 真实实现（`vendor.hwcomposer-2-3`、service rc、`hwcomposer13.ini`）及其 layer→GOP/win 映射。
4. `FB_LAYER_ID=1→GOP1` 的最后 `[parent+0x880]` store；vendor FBDEV0 的实际 GOP/win。
5. Mode1 `0xC0`、CSC `0x30` 的实际写者；CSC bit5 语义。
6. Android normal DTB/reserved-memory；0x2D100000/0x2F100000/0x30244000 是否被 memblock 剔除。
7. `0x16C`/`0x125` 实际地址/布局；`W_RBLK_EX`；`0x1F24060C`。
8. MI_OSD_Init 首个调用者（fbdev 回调 vs dtv_driver）；MI_OSD 与 HWC 的先后/竞争。
9. `/dev/gflip` 实际调用进程、per-GOP mode 字节、kernel ioctl vs 直接 MMIO。
10. TCON183 内部字节记录/寄存器序列、VOP_21 物理地址、MFT/dual-port/第二通道；`0x1F2064B0` 运行 `0x0D` 与代码分支可能产生的 `0x22/0x10/0x45` 不一致的原因。
11. SC1/SC2 到 PNL/TCON 的完整路由；GOP/OSD 的专用 SC 输入。
12. OP-TEE active 字节；SC window 队列是否启用。
13. Android GFLIP 是否通过 utopia 导出表被外部 `.ko` 调用；`_HAL_GOP_SetGwinInfo` 的外部导出消费。
14. `0x1F240540`、`0x1F2405DC` 运行值；MIU0/1/2 寄存器基址。
15. 当前 Linux DTS 与 Android 遗留窗口的冲突处理（fb4k@30000000 vs 0x30244000）。

### 6.4 争议与裁决

| # | 争议 | 裁决 |
|---|---|---|
| 1 | GOP_MUX 3 字段（01/02）vs 5 字段（03/04/05/06/00） | **5 字段**；01/02 错误。`0x42` 观测值确认，0x642 来源未闭合。 |
| 2 | PNL helper 0x27474B28（01/05）vs 0x27476F28（04） | **VA 0x27474B28**；0x27476F28 是 asm；04 错误。 |
| 3 | xcker EnableOverDrive 0xE90C/SetConnect_EX 0x2A2B8（04）vs 0xE568/0x2AF40（03/05） | **0xE568/0x2AF40**；0x2A2B8 是 Init_EX。 |
| 4 | 面板 ID108（02/05/06 证据路径）vs ID183（04/07 v2） | **ID183/TCON183**；ID108 只作同 timing 参考。 |
| 5 | pan 门控 strcmp（06）vs 前缀（02） | **前缀** `strlen+strncmp`；06 错误。 |
| 6 | libutopia 无 MApi 导出（06）vs 3,481 个（07） | **3,481 个 `MApi_*`**；具体 `MApi_GOP_SetGOPEnable2Mode1` 不存在。 |
| 7 | `MI_AN_RECOVERY_BUF` 覆盖“前部” | **完整覆盖**。 |
| 8 | GFLIP 是否能写 format/CSC（07 v1 倾向）vs 只写地址（08） | **只写 W_RBLK/SUB_RBLK/TLB/bank**；07 v1 论据撤回。 |
| 9 | 当前 Linux mstar-gflip 能否代表 Android GFLIP | **不能**；不同实现，Linux 驱动只作移植对照。 |
| 10 | Mode1 0xC0 归属（01 倾向 Android / 06 倾向 bootloader） | **未确认**；Android-side 路径存在；06 的 bootloader 倾向证据不足。 |
| 11 | 可见窗口地址固定 0x30244000 | **仅快照值**；历史 0x2F100000，逐帧变化。 |
| 12 | 05 参考头 0x40 解释 | **错误**；4B/reg 换算同样得 0x80；05 结论 0x80 正确。 |
| 13 | 08 称 0x30244000 同时在 HWC 区 | **算术错误**；HWC 区上界 0x2A73A000，不覆盖 0x30244000。 |
| 14 | 03/06 对 `_fb_ParseOsdcINI` 是否 `[FBDEV0]` 解析函数 | **未裁决**；07 v2 未单列。`[FBDEV0]` 解析代码存在、调用链存在；函数名归属待定，不影响主链。 |
| 15 | 05 的 MI_KERNEL_POOL1 使用说明 | 与 LX_MEM_SEG1 是两套坐标；覆盖结论以 LX_MEM_SEG1 为准，不能混用。 |

---

## 7. 对既有文档/报告的勘误汇总

| # | 位置 | 旧说法 | 正确/补充 | 证据 |
|---|---|---|---|---|
| 1 | 01 §0.6/§4.2、02 `mux0..2` | GOP_MUX 3 个 3-bit 字段 | **5 个 3-bit 字段**（0/3/6/9/12） | [B][V] |
| 2 | 04 §0/§3.2/§10 | PNL helper VA `0x27476F28`；`0x27474B28` 是日志 helper；无 `MsDrv_PNL_Init` 字符串 | **VA `0x27474B28`**（asm `0x27476F28`）；`MsDrv_PNL_Init` 字符串存在（VA `0x276841BD`/`0x27685972`） | [B]；07 v2 |
| 3 | 04 §4.1 | xcker `EnableOverDrive=0xE90C`、`SetConnect_EX=0x2A2B8` | **0xE568/0x2AF40**；`0x2A2B8=Init_EX` | [V]；07 v2 |
| 4 | 02/05/06 证据表 | 使用 ID108/TCON66 | 实际 **ID183/TCON183**；ID108=同 timing 旧文件 | [C]；07 v2 |
| 5 | 05 §2.3 | 参考头 `widx<<5` 隐含 0x40，不适用 | 4B/reg 换算同样得 **0x80**；0x40 解释错误；0x80 结论正确 | [K]；07 v2 |
| 6 | 06 §3.1 | `strcmp`/只有相等 | `strlen` + `strncmp(...,"recovery",len)` 前缀 | [K] |
| 7 | 06 §5/§7.7 | libutopia 无 `MApi_` 导出 | 3,481 个 `MApi_*`；具体 `MApi_GOP_SetGOPEnable2Mode1` 不存在，HAL `0x566758` 存在 | [U] |
| 8 | 06 §4.2 | `MI_AN_RECOVERY_BUF` 覆盖“前部” | **完整覆盖** `MI_GOP_GWIN_RB` 与 `MI_LINUX_FBDEV_BUF` | [C] |
| 9 | 02 两处 | `/dev/mion` | `/dev/miomap` | [U] |
| 10 | 02 §2.3 | `par` 在 `0x90dea84` 清 0 | 实际 `0x90dea80` | [K] |
| 11 | `confirmed-facts.md:510` | 窗口步距 0x40 | **0x80** | [R] |
| 12 | 02/06/03/05 | 0x30244000 当作固定“当前值” | 仅本次快照；历史 0x2F100000；逐帧变化 | [R] |
| 13 | 04 / 05 §8 #5 | `0x1F206400=0x0FF0` | `0x1F206400=0x0000`、`0x1F206404=0x0FF0` | [R]；05 |
| 14 | 01/02 的 0x42 解释 | 3 字段导出 0x42 | 5 字段下 env `2:0:1:3` 应 0x642；0x42 来源未闭合 | [B][V][R] |
| 15 | 旧文 | `delaylogo` 决定 gopidx | 只影响 logo 缓冲/容量 | [B] |
| 16 | 旧文 | `recovery_fbaddr` 来自 cmdline | 由 mboot `syncMmap2bootargs` 从 `MI_AN_RECOVERY_BUF_ADR` 派生写入 | [B] |
| 17 | 旧文 | mboot 初始化 SC/OSD 合成 | mboot XC/OSD 回调是桩；SC/OSD 由 Android 侧初始化 | [B] |
| 18 | 旧文 | 系统 fb0 可见 → GOP0 ARGB enabled | **不成立**；built-in 窗口路径 normal 不可达 | [K][R] |
| 19 | 旧文 | Android final GOP0 按 fb0 32bpp/0x30244000 初始化 | **错误归因**；0x30244000 不是 fb0 缓冲；built-in pan 是 format7 | [K][R] |
| 20 | 旧文 | 0x16C = MI_GOP_GWIN_RB | 0x16C=`directfb_frame1` 动态 heap | [V] |
| 21 | 旧摘要 | MI_OSD_Init 不初始化 GOP | 会对非 bootlogo GOP 调 `MApi_GOP_InitByGOP` | [V] |
| 22 | 既有机制图 | `mstar_fbdev_mi probe → InitContext → MI_OSD_Init` | probe 只注册 callback；InitContext 经 `_fb_ParseOsdcINI` 条件调用；实际首个调用者未定 | [V] |
| 23 | 04 §2.2/§10 | `m_bPanelLinkType=10` 是 LVDS | 实际 `m_ePanelLinkExtType=51` = VBY1 8-lane 10-bit；`LVDS_TI_MODE=0` | [C] |
| 24 | 04 / 既有 | VOP_21[8]/MOD_4A[1] 是下半屏已证实原因 | MOD_4A[1]=0 两边相同；VOP_21 地址未定；**未证实** | [R][C] |
| 25 | 04 | SC1 0x0C/0x0630 就是 GOP OSD 路由 | 已被 ftrace 定位为 source 0x64 的主视频 mainwin；GOP/OSD 路由未闭合 | [V][T] |
| 26 | 04 | OP-TEE 队列是普通 UI 必需 | 仅 active 时 SC window 队列；mux 直写；普通 UI 静态上很可能 inactive | [V][?] |
| 27 | 07 v1 | 用 Linux mstar-gflip 推断 Android GFLIP 可写 format/CSC | **撤回**；Android built-in GFLIP 只写地址/bank | [K]；08/07 v2 |
| 28 | 08 §4.4 | `0x30244000` 同时落在 `MI_AN_HWC_GOP_BUF` | HWC 区是 `0x28F3A000..0x2A73A000`；**不覆盖**；只在 `MI_AN_FBDEV_GOP_BUF` 内 | [C]（本报告新增算术修正） |
| 29 | 05 证据表 | 仍用 ID108 | 实际 ID183/TCON183；ID108 仅同 timing 参考 | [C] |
| 30 | 05 的 MI_KERNEL_POOL1 说明/CSV usage | 混用为“覆盖所有显示缓冲” | 以 `LX_MEM_SEG1` 为准；`MI_KERNEL_POOL*` 与 `LX_MEM_SEG*` 是两套坐标 | [C] |

---

## 8. 需要动态验证的项目

> 只在板恢复后执行；本报告未执行。每项应带 `current->comm`、pid、gop/win/addr 和调用栈；尽量同一次启动/同一帧上下文。

### P0（最少，足以裁决主要未确认项）

1. **fbN + 内存边界**：`cat /proc/fb`；`/sys/class/graphics/fb*/name`；`/proc/cmdline`；`ls -l /dev/fb*`；`/proc/device-tree/memory*`、`/proc/device-tree/reserved-memory`。确认 built-in/vendor fbN、fix/var、0x2D100000/0x2F100000/0x30244000 是否被剔除。
2. **可见窗口写者**：ftrace/kprobe `MI_OSD_LayerCreate`/`WindowCreate`、`MApi_GOP_GWIN_SetWinInfo`、`MApi_GOP_GWIN_SetMux`、`MHal_GFLIP_SetFlipToGop`、`_MDrv_GFLIP_SetFlipInfo`、`_HAL_GOP_SetGwinInfo`；同拍连续读 `0x1F240600/604/608/60C/614/620/624/628/640/644/880`；`lsof /dev/gflip`；strace ioctl `0xC0203202`/`0xC028320F`/`0x80043200`。
3. **GFLIP mode/调用者**：用户态 trace `MDrv_GOP_SwitchGWIN2Addr`/`_GFLIP_Init`/`_SetFlipInfo`；读 per-GOP mode 字节；区分 kernel ioctl vs 直接 MMIO。
4. **Mode1/CSC 写者**：kprobe `MDrv_GOP_SetGOPEnable2Mode1`/`HAL_...`/`Ioctl_GOP_SetProperty`/`MHal_GOP_GWIN_SetColorMatrix`；读 `0x1F26216C`/`0x1F240880`；记录 comm/参数。
5. **GOP_MUX/OSD enable 时序**：同一次启动读 `/proc/cmdline`、env、boot early 与 UI 稳定后的 `0x1F2405F8`/`0x1F260018`；kprobe `HAL_GOP_GWIN_SetMUX`/`HAL_GOP_InitMux`/`MI_OSD_WindowDisableScroll`；验证 0x42/0x642/0x81/0x4688。
6. **PNL/TCON/SC 实际路由**：读实际 panel/TCON 配置；`0x1F206000/404/494/4B0/580`、`0x1F223C00/04`；ftrace `Hal_SC_mux_set_mainwin_ip_mux`、`Hal_SC_enable_window`、`HAL_GOP_SetGOPEnable2SC`；找 GOP/OSD 的 SC 输入。
7. **Android reserved/内存**：Android boot DTB 或 `/proc/device-tree`；确认显示区保留；核对 `fb4k@30000000` 与 0x30244000 的 Linux 移植冲突。

### P1（P0 之后）

8. 闭合 `FB_LAYER_ID=1→GOP1`：读 `[parent+0x880]` 对象 `+4`；kprobe `MI_OSD_LayerCreate config[0]`；确认 vendor FBDEV0 的 GOP/win。
9. `0x16C`/`0x125` layout 实际地址/MIU；`MI_OSD_Init` 首个调用者（fbdev vs dtv）。
10. `0x1F24060C` EX、`0x1F240540`、`0x1F2405DC`；动态 buffer 的 ION/gralloc/directfb 分配记录；W_RBLK 逐帧变化。
11. 面板 MFT/VOP_21/dual-port 与 `0x1F2064B0=0x0D` 的机制；TCON183 表内部序列（需 PNL/TCON 源码/表格式）。
12. GFLIP 的 utopia 导出表/外部 `.ko` 消费；`_HAL_GOP_SetGwinInfo` 的 EXPORT_SYMBOL 消费。
13. `0x1F262014` 的 0x0001/0x0FA7 差异；同拍全页 TG timing。
14. OP-TEE active 两字节；SC window 队列是否启用。
15. HWC：`vendor.hwcomposer-2-3`、service rc、`/system/etc/hwcomposer13.ini`、libmi3/libutopia/libimgdisp 调用图。

---

## 9. 下一步 porting 建议（按优先级）

1. **保留现状与回退能力**：当前 Linux `mstar-gflip` 的 format5/CSC 0x000D 只是单实例参考，不可作为 Android built-in GFLIP 行为的替代；移植时不要把 GFLIP 的地址翻转与窗口配置混为一个接口。
2. **内存安全优先**：Linux DTB 显式保留 `0x24E00000`、`0x2D100000`、`0x2F100000`、`0x30244000` 等实际使用区；解决当前 `fb4k@30000000` 与可见窗口的冲突。不要用默认 `LX_MEM` 覆盖或假设 Android reserved。
3. **实现 A1（窗口配置）**：GOP0 win0 format5/enable/blend、`W_ALPHA=0x80FF`、`W_SIZE=0x7E9000`、pitch 1920、几何、CSC（0x30 语义待确认）；SC1 mux/window/SC window enable/OSD enable/GOP_MUX 5 字段。
4. **实现 A2（地址翻转）**：独立于 A1；至少支持每帧 W_RBLK 更新且无撕裂；若用 GFLIP 语义，需实现 mode 双路径或明确选择一条，并确认实际调用者。
5. **SC/TCON 链路**：PNL/TCON 基线已相同，问题更可能在 SC/GOP/TG 输出路由与 TCON183/dual-port；先闭合 SC1/SC2 到 TCON 的路由，再验证 3840×2160 全屏/双口。
6. **不要复刻 built-in fb0 到 normal**：format7/固定 0x2D100000/recovery 前缀门控仅适合 recovery；B 只做 recovery/legacy。
7. **验收顺序**：单帧寄存器对齐 → W_RBLK 变化无撕裂 → SC 输出 → TCON183/面板全屏 → HWC/MI_OSD 层语义。

---

## 10. 附：关键地址与复现命令

```bash
# 证据 md5
md5sum m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin \
       m7642-build/tmp/android-kernel.bin \
       m7642/tools/tv/kernel-lab/vendor-modules/modules/{utpa2k,mik,xcker,mstar_fbdev_mi,dtv_driver}.ko

# mboot 头
od -An -tx4 -N16 m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin

# Android recovery 前缀门控
.../aarch64-buildroot-linux-gnu-objdump -D -b binary -m aarch64 \
  --adjust-vma=0xffffff8008080000 \
  --start-address=0xffffff80088f2880 --stop-address=0xffffff80088f28d0 \
  m7642-build/tmp/android-kernel.bin

# utpa2k GOP_MUX 5 字段
.../aarch64-buildroot-linux-gnu-objdump -d \
  m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko | \
  sed -n '/<HAL_GOP_GWIN_SetMUX>:/,/^$/p'

# libutopia GFLIP / GOP
nm -D --defined-only m7642-build/analysis/libutopia.so | \
  grep -E 'MDrv_GOP_GFLIP|GOPIoctl|HAL_GOP_SetGOPEnable2Mode1|MApi_GOP_GWIN_SetMux'
strings -a m7642-build/analysis/libutopia.so | grep -E '/dev/(gflip|miomap)'

# 面板选择
grep -nE 'm_pPanelName|TCON_FILE|PQBinPathName' \
  m7642-build/tmp/tvconfig-extract/config/model/Customer_183.ini \
  m7642-build/tmp/tvconfig-extract/config/panel/ID183_UD_VB1_8LANE_CSOT_URSA.ini

# PNL helper: asm 0x27476f28 = VA 0x27474b28；0x27479328 是数据
grep -n 'bl.*27476f28' m7642-attic/artifacts/mboot-2026-12-05.asm

# xcker 符号
readelf -sW m7642/tools/tv/kernel-lab/vendor-modules/modules/xcker.ko | \
  grep -E 'MI_DISP_IMPL_XC_(EnableOverDrive|Init_EX|SetConnect_EX)'

# 运行态
cat m7642-build/analysis/android-gop-dump.txt
cat m7642-build/analysis/android-sc-dump.txt
```

---

## 11. 最终结论

1. **报告与证据**：01–08 已齐备，07 v2 已审 03/04/05/08；本报告以 07 v2 的裁决为准，并已完成对 04 错误地址、02/05/06 的 ID108 路径、05 参考头解释的统一修正。
2. **核心机制**：Android normal 可见 GOP0 win0 不是 built-in fb0；built-in fb0 是 recovery/legacy。GFLIP 只解释 `W_RBLK`/`SUB_RBLK`/TLB 的动态地址，不解释 format/CSC/几何/alpha/blending；可见窗口的 format/CSC/几何写者、GOP→SC OSD 路由、Mode1/CSC 写者、fbN、HWC 实现、Android reserved-memory 仍未确认。
3. **mboot/面板**：正常 p8 配 GOP2 bootlogo（0x24E00000，gopidx=2），recovery 强制 gopidx=0；PNL helper VA `0x27474B28`；实际面板 ID183/TCON183，VBY1 8-lane 10-bit 双口，3840×2160。PNL/TCON 19 项基线 Android/Linux 相同；SC1 mux/window 是 Android 特有，但 SC1 mainwin source 0x64 是主视频，不是 GOP OSD。
4. **移植方向**：以 A 为主（A1 窗口配置 + A2 地址翻转分离）；B 仅 recovery；C 仅 vendor FBDEV0。不要照抄 built-in fb0 的 format7/固定 0x2D100000，不要照抄当前 Linux `C_CSC=0x000D`，不要把 `0x30244000` 写死；先闭合 SC/TCON 与 reserved-memory。
5. **仍不可确认**：fbN、可见窗口最终写者、HWC、MI_OSD→GOP1 最后 store、Mode1/CSC 写者、`0x30244000` 归属、Android normal DTB/reserved-memory、TCON183 内部序列、VOP_21/MFT/dual-port、GFLIP 实际 mode/进程、`0x16C` 动态地址、`0x1F24060C` 等；需按 §8 动态验证后才能升级为最终板上结论。

（完）
