# 07 · 独立审计（第 2 版：含 03 / 04 / 05 / 08）

- 审计时间：2026-12-23 16:50（静态；板卡当前不可达，本审计未执行 adb / 串口 / 网络 / 动态测试）
- 本版覆盖上一版（16:09）的“03/04/05 缺失”记录。**审计时 01–06、08 全部已落盘，03/04/05/08 已完成抽查；00 也存在。** 上一版写于这些报告落盘之前；本文件覆盖写入，原文件未保留旧内容。
- 审计范围：`notes/confirm/` 下 00–08 报告及 CSV；重点复核新落盘的 [`03-vendor-kmods.md`](m7642/Documentation/mstar/m7642/notes/confirm/03-vendor-kmods.md)、[`04-panel-sc-tcon.md`](m7642/Documentation/mstar/m7642/notes/confirm/04-panel-sc-tcon.md)、[`05-memory-register-map.md`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-register-map.md)（含两个 CSV）、[`08-android-gflip-path.md`](m7642/Documentation/mstar/m7642/notes/confirm/08-android-gflip-path.md)。
- 审计方法：`md5sum`、`readelf -sW/-rW/-SW`、`nm`、`strings`、`dtc`、AArch64/ARM32 `objdump`、以及对 mboot 既有 asm 文本的逐条地址核对。参考源码只作机制参考，不直接作为结论。
- 本文件只写本报告；未修改 [`00-FULL-FLOW-CONFIRMATION.md`](m7642/Documentation/mstar/m7642/notes/confirm/00-FULL-FLOW-CONFIRMATION.md)、01/02/03/04/05/06/08 或 [`CURRENT.md`](m7642/Documentation/mstar/m7642/CURRENT.md)、[`DISPLAY-MECHANISM-MAP.md`](m7642/Documentation/mstar/m7642/notes/DISPLAY-MECHANISM-MAP.md)、[`DISPLAY-SCAN-STATIC-2026-12-22.md`](m7642/Documentation/mstar/m7642/notes/DISPLAY-SCAN-STATIC-2026-12-22.md)。

> **重要：00 已过时。** `00-FULL-FLOW-CONFIRMATION.md`（mtime 16:18）早于 03（16:32）、04（16:27）、05（16:33）、08（16:45）落盘；它仍把 03/04/05 标为缺失（§0.3、§1.4、§11），且未把 08 纳入报告清单。本审计不修改 00；lead 在最终合并前必须刷新它。详见 §2.5、§7.2。

## 0. 摘要与关键裁决

### 0.1 总体

1. **报告齐备性**：03/04/05/08 现在都可审；上一版的“缺失”结论作废。本审计已抽查 03 的 vendor 模块地址、04 的 PNL/TCON 地址与配置、05 的地址/内存表、08 的 GFLIP 调用链。
2. **核心机制结论不变**：
   - Android normal 可见 GOP0 win0（format5/`0x4051`、`W_RBLK` 快照 `0x30244000`、CSC `0x30`）**不是 built-in `mstar_fb`/系统 fb0 的窗口**；built-in 的窗口更新受 `current->comm` 的 `"recovery"` 前缀门控，使用 format7 与 `0x2D100000`。见 §3.5、§4.2。
   - **Android 内置 GFLIP 路径确实存在，且可以写 `W_RBLK`/`SUB_RBLK`/TLB 地址；但不能写 format5、CSC、几何、alpha、blending。** 可见窗口的 format/CSC/几何另有写者（MI_OSD/HWC/直接 GOP 用户路径等），具体调用者仍未确认。见 §3.5、§2.4。
   - **GOP_MUX 是 5 个 3-bit field**（不是 01/02 的 3 个）；03/04/05/06/00 一致，本审计直接在 utpa2k 的 `HAL_GOP_GWIN_SetMUX`/`HAL_GOP_SetGOPEnable2Mode1` 反汇编中复核到 shifts 0/3/6/9/12。`GOP_SET_MUX=2:0:1:3` 的 4 对输入与运行态 `0x42`/`0x81` 的关系仍未闭合（见 §3.4）。
   - **fbN、HWC 真实实现、Android normal DTB/reserved-memory、可见窗口最终写者、Mode1 `0xC0`/CSC `0x30` 写者、MI_OSD `FB_LAYER_ID=1→GOP1` 的最后步骤**仍是未确认项，详见 §6。
3. **新报告的重要更正**：
   - 04 的 PNL 地址 `0x27476F28` 和“`0x27474B28` 在日志 helper 内”是 asm/VA 混用，**错误**。正确 VA 是 `0x27474B28`（asm `0x27476F28`）；05 正确；04 的“mboot 无 `MsDrv_PNL_Init` 字符串”也错误。见 §3.1。
   - 04 的 xcker 地址 `0xE90C`、`0x2A2B8` 分别不是 `EnableOverDrive`、`SetConnect_EX` 的入口。正确入口为 `0xE568`、`0x2AF40`（03/05 正确）；`0x2A2B8` 是 `Init_EX`。见 §3.2。
   - 实际面板是 **ID183 / TCON183**，不是任务清单中的 ID108 / TCON66；ID183 与 ID108 的 timing 相同，只改 TCON/LDM。04 正确；02/06/05/00 的证据表仍有 `ID108` 路径，需按实际配置改正（02/06 的数值结论不受影响）。见 §3.3。
   - 05 §2.3 说“参考头 `widx<<5` 隐含 0x40 步距、不适用”的**解释错误**：在本板 HAL 的寄存器索引是 4 字节步距，`widx<<5` 恰好得到 0x80；05 的 0x80 结论本身正确。见 §3.6。
4. **上一版 07 对 GFLIP 的说法要修订**：上一版把“当前 Linux `mstar-gflip` 写 format5/CSC”作为 Android 内置 GFLIP 可能写完整窗口的论据，08 已证明不适用：Android built-in GFLIP 与当前 Linux 驱动是不同实现。GFLIP 只保留 `W_RBLK` 地址类写者的候选资格。见 §3.5。

### 0.2 严重度排序（本版）

| 等级 | 事项 | 涉及 |
|---|---|---|
| 高 | 04 的 PNL helper、xcker 函数地址错误；04 的“无 `MsDrv_PNL_Init` 字符串”错误 | 04（05/03/01 正确） |
| 高 | `00` 仍将 03/04/05 标为缺失、未纳入 08 | 00（lead 需刷新） |
| 高 | GOP_MUX 0x42 vs 0x642 因果未闭合；01/02 的 3 字段错误 | 01、02（03/04/05/06/00 已纠正；08 未涉及字段数） |
| 中 | 可见窗口地址快照被固定为 `0x30244000`（历史 `0x2F100000`） | 02、06、03、05 语境 |
| 中 | 04 的 `0x27474B28`/`0x27476F28` 混用会影响 PNL/TCON 后续 | 04 |
| 中 | 05 §2.3 对参考头 `widx<<5` 的 0x40 解释错误（结论 0x80 正确） | 05 |
| 中 | fbN、GFLIP 实际调用者、HWC 实现、Android DTB、Mode1/CSC 写者仍未确认 | 01–08 |
| 低 | 05 证据表仍用 `ID108` 作为“任务文件”（已注明实际选择）；02/06 同样使用 ID108 路径 | 02/05/06 |

## 1. 证据清单（本审计本轮实际读取并复核）

### 1.1 报告与 CSV

| 报告 | md5（16:50 复核） | 状态 / 本审计使用 |
|---|---|---|
| [`00-FULL-FLOW-CONFIRMATION.md`](m7642/Documentation/mstar/m7642/notes/confirm/00-FULL-FLOW-CONFIRMATION.md) | `165ca85e052e47d7e40a6fcd6aa33fc9` | **过时**：早于 03/04/05/08；仍列 03/04/05 缺失、未纳入 08；本审计只读不改 |
| [`01-mboot-fullflow.md`](m7642/Documentation/mstar/m7642/notes/confirm/01-mboot-fullflow.md) | `f5defa7ea086604e187c2abbee8f49b1` | mboot；GOP_MUX **3 字段表述错误**，其余地址经复核 |
| [`02-android-kernel-fb0.md`](m7642/Documentation/mstar/m7642/notes/confirm/02-android-kernel-fb0.md) | `0029739d13fb1ffaaffa65e7958849b3` | built-in fb0；GOP_MUX 3 字段/`mux0..2` 表述错误；PNL 证据用 ID108 |
| [`03-vendor-kmods.md`](m7642/Documentation/mstar/m7642/notes/confirm/03-vendor-kmods.md) | `2cf0b108b46cf2bcce8d517d8ebd68e6` | vendor 模块；本审计抽查关键地址/符号/导入 |
| [`04-panel-sc-tcon.md`](m7642/Documentation/mstar/m7642/notes/confirm/04-panel-sc-tcon.md) | `788dff16d2a3bf86d3921d17124f63db` | panel/TCON；PNL helper 与 xcker 入口有地址错误 |
| [`05-memory-register-map.md`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-register-map.md) | `d8c36cc9d0f1e8d7278527992cec77f1` | 统一内存/寄存器；本审计抽查并校验关键地址 |
| [`05-register-inventory.csv`](m7642/Documentation/mstar/m7642/notes/confirm/05-register-inventory.csv) | `6c87d4c78a46ad7119236e40d1939b2c` | 寄存器 CSV；抽查 GOP_MUX、OSD、CSC、Mode1 行与正文一致 |
| [`05-memory-map.csv`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-map.csv) | `baf9cf18095618e2c7c60c2d1cdd7fef` | 内存 CSV；抽查 GOP bank、MI_AN_RECOVERY_BUF、fb0 |
| [`06-fbdev-hwc-userspace.md`](m7642/Documentation/mstar/m7642/notes/confirm/06-fbdev-hwc-userspace.md) | `4c7064a1e7445713dd281c96384dcfa1` | HWC/MI_OSD；pan 门控写 `strcmp` 错误；ID108 证据路径 |
| [`08-android-gflip-path.md`](m7642/Documentation/mstar/m7642/notes/confirm/08-android-gflip-path.md) | `d63932a1c7229dab414554843e227f0f` | GFLIP；本审计复核关键结论 |
| 本文件 `07-audit.md` | — | 本版覆盖上一版 16:09 版本 |

### 1.2 在板二进制 / 模块 / 用户态库

| 证据 | md5 | 用途 |
|---|---|---|
| [`mboot-part-full-2026-11-17.bin`](m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin) | `2db7eb81c0209e18a1b5d15a79bb2cf9` | mboot 原始；头部 `0x2400/0x27400000/0x276d0040/0x2d2440` 复核 |
| [`mboot-2026-12-05.asm`](m7642-attic/artifacts/mboot-2026-12-05.asm) | `9dfb50abb0ab3c3123a7eab6c7407c90` | asm 地址 = VA + 0x2400 |
| [`android-kernel.bin`](m7642-build/tmp/android-kernel.bin) | `6c650b9c2ffcfa43d1e11615d1bb286a` | Android Image；`VA = 0xffffff8008080000 + file_offset` |
| [`m7642-android-kernel-symbols.txt.gz`](m7642/Documentation/mstar/m7642/reference/m7642-android-kernel-symbols.txt.gz) | `6c0ca492976757c7b0dadde6f473700d` | 内核符号 |
| [`utpa2k.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko) | `4a31f2e8f4ea962b89bc63577ab7ac1a` | GOP/PNL/SC |
| [`mik.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/mik.ko) | `b359a428e281612cb03f315475581935` | MI_OSD/MI_DISP |
| [`xcker.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/xcker.ko) | `1683036713986bdfb3fe61019de197e3` | PNL/SC 编排；symbol 校验 |
| [`mstar_fbdev_mi.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/mstar_fbdev_mi.ko) | `5b67f5d94d9b1321064aa878e7e33cd6` | vendor FBDEV0 |
| [`dtv_driver.ko`](m7642/tools/tv/kernel-lab/vendor-modules/modules/dtv_driver.ko) | `9d7135c07c3732ae7c2702d697a93f48` | MI_OSD 第三使用方 |
| [`libutopia.so`](m7642-build/analysis/libutopia.so) | `ba4c29b0401bf87ce5b0e46a078a3af5` | user GOP/GFLIP 库 |
| [`libmi3.so`](m7642-build/analysis/libmi3.so) | `b853fefdb41072b8e59d379d8fed2d6d` | user MI_OSD/MI_DISP |
| [`libimgdisp.so`](m7642-build/analysis/libimgdisp.so) | `181df4043ef4a01de3be74b37f341dac` | ImageDisp |
| [`mstar.hardware.hwcomposer.composer@2.3.so`](m7642-build/analysis/android-libs/mstar.hardware.hwcomposer.composer@2.3.so) | `4cba0ed8d25f938583eefb839634dda2` | HIDL 接口层 |
| [`mstar.hardware.imgdisp@1.0-impl.so`](m7642-build/analysis/android-libs/mstar.hardware.imgdisp@1.0-impl.so) | `c466ce730d6d64c5a424abbbf58cffbb` | imgdisp wrapper |
| [`mstar.hardware.mmdisp@1.0-impl.so`](m7642-build/analysis/android-libs/mstar.hardware.mmdisp@1.0-impl.so) | `7d6ba0537f4b711a4a73df9552770b6d` | mmdisp wrapper |

### 1.3 配置 / 运行态 / 面板文件

| 证据 | md5 / 关键值 | 用途 |
|---|---|---|
| [`env-20261204-233433-primary.bin`](m7642-build/backups/env-20261204-233433-primary.bin) | `84933171c3a275002d5ae01b65662ef8` | bootargs、`GOPDst=3`、`MIRROR=0`、`bootlogo_gopidx=2`、`GOP_SET_MUX=2:0:1:3`、`customer_ini_path=.../Customer_183.ini` |
| [`env-20261204-233433-backup.bin`](m7642-build/backups/env-20261204-233433-backup.bin) | `84933171c3a275002d5ae01b65662ef8` | 与 primary 相同 |
| [`dtb.img`](m7642-build/backups/dtb.img) | `b3e1886db49b2299e363bf1f611e7d97` | Linux recovery DTB（`root=/dev/ram0`、`memory@20200000` 128MB）；不是 Android normal DTB |
| [`android-gop-dump.txt`](m7642-build/analysis/android-gop-dump.txt) | `0a4b3f56424902cb11fdda4101f7c652` | Android GOP0/1/2 运行态 |
| [`android-sc-dump.txt`](m7642-build/analysis/android-sc-dump.txt) | `574d16e4fb8ca17dee347e32a2be6f1e` | Android OSD/SC/Mode1 |
| [`display-android-sctg-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-android-sctg-2026-12-23.txt) | `103e4259f0cadbe0c4a715f2bc246cea` | 另一组 Android 读值 |
| [`display-android-pnl-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-android-pnl-2026-12-23.txt) | `0797e7803fb87413e9a283c8f0a891fe` | Android PNL |
| [`display-android-scmux-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-android-scmux-2026-12-23.txt) | `2794d5f0ffb851e2892b7d58a4a0401a` | Android SC mux |
| [`display-linux-scmux-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/display-linux-scmux-2026-12-23.txt) | `509a156338c0c1248b2abab9fa739a48` | Linux 对照：`GOP_MUX=0x42`、`Mode1=0x02` |
| [`android-ftrace-routing2-2026-12-23.txt`](m7642/Documentation/mstar/m7642/notes/static/android-ftrace-routing2-2026-12-23.txt) | `8e260dacaa63e63a33d06d3ee4d9415c` | MI_OSD→GOP set config 栈 |
| [`OsdDefine.ini`](m7642-build/tmp/tvconfig-extract/config/OSD/OsdDefine.ini) | `38ecb1c8e6a7a9b6dcf7482a7d904eb3` | `[FBDEV0]`、`[MBOOTLOGO]` |
| [`OsdConfig.ini`](m7642-build/tmp/tvconfig-extract/config/OSD/OsdConfig.ini) | `532727177891cf396b9330a65b7236e8` | layer zorder/dst |
| [`Customer_183.ini`](m7642-build/tmp/tvconfig-extract/config/model/Customer_183.ini) | `b83dc2489ea95dd58db7ad184de2476f` | **实际面板选择**：`m_pPanelName=.../ID183...ini`；PQ 路径仍写 ID108 |
| [`ID183_UD_VB1_8LANE_CSOT_URSA.ini`](m7642-build/tmp/tvconfig-extract/config/panel/ID183_UD_VB1_8LANE_CSOT_URSA.ini) | `830a948eb45c44b922e2520d377bdb3a` | 实际面板：`TCON183.bin`，3840×2160，OSD 1920×1080 |
| [`ID108_UD_VB1_8LANE_CSOT_URSA.ini`](m7642-build/tmp/tvconfig-extract/config/panel/ID108_UD_VB1_8LANE_CSOT_URSA.ini) | `8eed62ab9c8ecdddeab4b3e47da452b9` | 任务/旧证据路径：`TCON66.bin`；timing 同 ID183，仅 TCON/LDM 不同 |
| [`TCON183.bin`](m7642-build/tmp/tvconfig-extract/config/tcon/TCON183.bin) | `868062134ef051090959a6da1fb95c4e` | 实际 TCON |
| [`TCON66.bin`](m7642-build/tmp/tvconfig-extract/config/tcon/TCON66.bin) | `f1b8e563552688a00610d15aece70b5d` | 未使用 |
| [`MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h`](m7642-build/tmp/tvconfig-extract/config/MMAP/MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h) | `e82ddb7b9dd720ed873b64f1c7898579` | 保留 RAM/对齐 |
| [`init.fusion.rc.orig`](m7642-build/tmp/init.fusion.rc.orig) | `8e6eaea0a31e2509227591dbcaa60880` | `restorecon /dev/gflip`、HWC/insmod 时序 |
| [`confirmed-facts.md`](m7642/Documentation/mstar/m7642/notes/confirmed-facts.md) | — | 历史 `0x2F100000`/`0x30244000`、旧窗口步距 0x40 |
| [`hardware.md`](m7642/Documentation/mstar/m7642/notes/hardware.md) | — | 旧 `/sys/class/graphics/fb0/name=MStar FB` 记录（无原始抓取） |

> 时间线：mboot 11-17、env 12-04、Android GOP/SC dump 12-22、Linux/Android 12-23。报告未证明这些快照来自同一次启动；本审计保留此限制。

## 2. 新报告抽查记录

### 2.1 03（vendor 模块）

已复核并确认：

- utpa2k 5 字段：`HAL_GOP_GWIN_SetMUX 0x386700` 对 mux0..4 使用 3-bit 字段，`HAL_GOP_SetGOPEnable2Mode1 0x386c70` 用掩码 0x7、0x38、0x1c0、0xe00、0x7000 读/匹配；`MApi_GOP_GWIN_SetMux 0x367890`、`HAL_GOP_GWIN_SetMUX` 符号存在。**5 字段确认**。
- utpa2k 导入 15 个 `_MDrv_GFLIP_*`/`MDrv_GFLIP_*`；`MDrv_GOP_GFLIP_Init 0x373110`、`MDrv_GOP_GFLIP_SetGwinInfo 0x373930` 等桥接存在。**GFLIP 桥确认**。
- mik `MI_OSD_LayerCreate 0x17f320` 的 `config[0]`、`uxtb`→`MApi_GOP_GWIN_SwitchGOP` 已复核；`MI_OSD_Init 0x1818b0` 经 `0x181330`/`0x1812a8` 到 `0x180338`，`0x16c`/`0x125` layout 调用与 `MApi_GOP_InitByGOP` 一致。**确认**。
- xcker 符号：`MI_DISP_IMPL_XC_EnableOverDrive=0xE568`、`Init_EX=0x2A2B8`、`SetConnect_EX=0x2AF40`、`InitPanel=0xFEE0`。**03 的地址正确**。
- `MI_OSD_WindowDisableScroll 0x174c08` 确实调用 `MApi_GOP_GWIN_SetMux`（`0x174ef0`/`0x174f3c`）。它可作为 Android GOP_MUX 改为 `0x81` 的**候选路径**；是否实际执行、使用什么配置仍未确认（不能据此把 `0x81` 的来源闭合）。**[V][?]**
- 03 的 `_fb_ParseOsdcINI`/`0x2743...` 等部分没有逐条重反汇编；其 mstar_fbdev_mi `0x2348` helper 与 `x22+4` 调用点已复核，结论（GOP1 强推断）保持不变。

### 2.2 04（PNL/SC/TCON）

已复核并确认：

- **实际面板是 ID183 / TCON183**：12-04 env `customer_ini_path=/tvconfig/config/model/Customer_183.ini`；`Customer_183.ini:12` 的 `m_pPanelName=/vendor/tvconfig/config/panel/ID183_...ini`；ID183 的 `TCON_FILE=/vendor/tvconfig/config/tcon/TCON183.bin`。ID108 的 `TCON_FILE` 是 TCON66；两 ini 的 diff 只有 TCON_FILE 与 `LDM_ini_path`（以及 TCON 相关），timing/OSD 相同。`Customer_183.ini:18` 仍写 `PQBinPathName=/vendor/tvconfig/config/ID108_65S535D_pq/`，这是旧“ID108”称呼的来源。**04 的 ID183/TCON183 判定正确。**
- mboot `panel_pre_init` 两条 helper 调用 `0x2743f698`/`0x2743f8ac`，它们都 `bl 0x27476f28`（asm）；对应 VA **`0x27474B28`**。该函数入口是 `push`，内部有 `0x5555/0x555` 和 `bl 0x2753da4c`。**04 描述的函数行为基本正确，但地址标错**（详见 §3.1）。
- 04 的 TCON/PNL 运行态（`0x1F223C00=0x5555`、`0x1F223C04=0x55`、PNL/channel order 等）与已知快照一致；未发现新的地址/值矛盾。

### 2.3 05（内存/寄存器）

已复核并确认：

- GOP bank/窗口：global `0x1F240400`/`0x1F240A00`/`0x1F241000`；win0 `0x1F240600`/`0x1F240C00`/`0x1F241200`；win1 `0x1F240680`/`0x1F240C80`；CSC 控制 `0x1F240880`/`0x1F240E80`/`0x1F241480`。**窗口 stride 0x80，实例 stride 0x600，子 bank 0x200 确认**。
- `MI_AN_RECOVERY_BUF`（0x2D100000..0x2F100000）**完整覆盖** `MI_GOP_GWIN_RB`（0x2D100000..0x2E100000）与 `MI_LINUX_FBDEV_BUF`（0x2E100000..0x2F100000），不是“前部”。05 已纠正。
- 05 CSV 的 `GOP_MUX` 行明确 5 字段；`GOP0_WIN1_CTRL0=0x0060`、`CSC` 部分确认、`Mode1` 未确认等状态与正文一致。
- 05 的 MMIO/保留 RAM/对齐与 env/MMAP 头一致；`MI_AN_FBDEV_GOP_BUF` 是 0x10000 对齐，其余主要显示区 0x1000，`MI_GOP_REGDMA_BASE` 0x4000；`0x2D100000` 实际 1MiB 对齐但配置 0x1000。**确认。**
- **05 §2.3 的参考头说明错误**：`REG_GOP4G_GWIN_CTRL0(widx)=widx<<5` 在 in-board `MHal_GFLIP_WriteGopReg` 的 4-byte/register 索引换算下给出 0x80，不是 0x40；05 的 0x80 结论正确，但“参考头隐含 0x40”的解释不成立。见 §3.6。

### 2.4 08（GFLIP）

已复核并确认：

- Android Image 内置 GFLIP 驱动并注册 `/dev/gflip`；`_MDrv_GFLIPIO_ModuleInit 0x88eb35c` 的注册链、`probe` 空操作、`fops` 无 mmap：与报告一致（符号表/拆解抽查）。
- `_MDrv_GFLIP_SetGwinInfo 0x88ebe1c` 只写内部 24 字节影子表，无 `str` 到 GOP 窗口寄存器、无对 `_HAL_GOP_SetGwinInfo`/`_MDrv_GOP_SetGwinInfo` 的调用。**确认。**
- `MHal_GFLIP_SetFlipToGop 0x88f13dc` 实际写 `W_RBLK_L/H/EX`（0x1F240604/608/60C）、`SUB_RBLK`（0x674/678/67C）和 `GOP_BANK_SEL`；不写 `W_CTRL0`（0x600）、CSC（0x880）、几何、SIZE、ALPHA。**确认 GFLIP 只能解释 W_RBLK 类状态，不解释 format/CSC/几何。**
- `_HAL_GOP_SetGwinInfo 0x88f3984` 的唯一直接 caller 是 `_MDrv_GOP_SetGwinInfo 0x88f2ba8`；后者唯一直接 caller 是 `_fb_gwin_update 0x88f2850`。**Image 内 GFLIP 不在该链上。**
- libutopia `MDrv_GOP_GFLIP_Init 0x308468` 两种 mode 都打开 `/dev/gflip`；mode=1 用 ioctl `0x80043200`，mode!=1 直接 `MHal_GOP_GFLIP_IntEnable`。`MDrv_GOP_GFLIP_SetFlipInfo 0x308988` 的 mode==1 分支走 ioctl `0xC0203202`/`0xC028320F`，否则走直接 MMIO。**mode 双路径确认。**
- `libmi3.so`/`libimgdisp.so` 无 `/dev/gflip` 字符串/GFLIP 符号；`libutopia.so` 有 `/dev/gflip`、`MDrv_GOP_GFLIP_*`/`GOPIoctl`。`init.fusion.rc` 只有 `restorecon /dev/gflip`、无 `mknod`。**确认。**
- GFLIP 是 `W_RBLK` 翻转的**候选**写者，不是 format/CSC/几何写者；实际调用进程/mode 仍未确认。**本审计接受 08 的这一结论。**

### 2.5 00（综合稿）

00 写于 16:18，早于 03/04/05/08；它仍把 03/04/05 标为缺失（`00:4`、`00:115-117`、`00:739`），并在 §1.4 未列 08。它使用的 PNL 地址 `0x27474B28`、xcker `0xE568` 等与 03/05/本审计一致，**不是**被 04 的错误地址污染；但其“缺失”状态必须由 lead 刷新。本审计不修改 00。

## 3. 重点冲突裁决

### 3.1 PNL helper：0x27474B28 vs 0x27476F28

**裁决：`0x27474B28` 是 PNL 输出配置函数（VA）；`0x27476F28` 是 asm 文本地址，不是 VA。05/01 正确，04 错误。**

证据（在板 mboot/asm）：

- `panel_pre_init` 的两条 helper 在 asm `0x27441bf0`/`0x27441f44` 各有一条 `bl 0x27476f28`；asm `0x27476f28` 是函数入口（`push {r4,r5,r6,r7,r9,sl,fp,lr}`），内部有 `movw r0,#0x5555`/`movw r1,#0x555` 和 `bl 0x2753da4c`。按 asm=VA+0x2400，该入口 VA = **`0x27474B28`**。
- 04 报的“VA `0x27476F28`”若按 VA 处理，对应 asm `0x27479328`；该地址处是数据（`eoreq` 指令字），不是函数。04 的“asm `0x27479328` 才是 VA `0x27476F28`”同样指到了数据。
- 04 说的“日志 helper 从 `0x27474ac4` 起、`0x27474b28` 在其内部”也混用了 asm/VA：VA `0x27474ac4` 对应 asm `0x27476ec4`，该处也是数据；真正的作为日志 helper 的函数在 asm `0x27474ac4`（VA `0x274726c4`），与 PNL helper 不是同一个地址。
- 04 声称“mboot 字符串中无 `MsDrv_PNL_Init`”错误：`strings` 在二进制的 VA `0x276841bd` 与 `0x27685972` 找到该字符串；对 `0x27474B28` 函数体内 PC-relative 引用的扫描也命中 `0x276841bd`。01 的“日志标签 MsDrv_PNL_Init”说法因此得到支持。
- 04 的函数行为描述（`0x5555/0x555`、`bl 0x2753da4c`）与 `0x27474B28` 函数一致；应改正地址/字符串结论，保留行为描述。

### 3.2 xcker 地址：0xE90C vs 0xE568，0x2A2B8 vs 0x2AF40

**裁决：`MI_DISP_IMPL_XC_EnableOverDrive` 入口 = 0xE568，`MI_DISP_IMPL_XC_SetConnect_EX` = 0x2AF40；03/05 正确，04 的 0xE90C/0x2A2B8 标签错误。**

`readelf -sW xcker.ko`：

- `MI_DISP_IMPL_XC_EnableOverDrive` = `0xE568`，size 216；`0xE90C` 位于未命名的 helper 函数（起点 `0xE670`）内，是 `MApi_PNL_MOD_OutputChannelOrder` 调用点（`0xE91C`）附近的一条 `ldrh`，不是该 API 的入口。
- `MI_DISP_IMPL_XC_Init_EX` = `0x2A2B8`；`MI_DISP_IMPL_XC_SetConnect_EX` = `0x2AF40`。04 将 0x2A2B8 记为 `SetConnect_EX` 是错的。
- 03 的 xcker 表与 05 §8 第 14 条已指出 04 的这两个地址错误；本审计再次用 `readelf` 独立确认。

### 3.3 TCON183 vs ID108

**裁决：本机实际配置 = ID183 / TCON183。ID108 / TCON66 未被使用。**

- env `customer_ini_path=/tvconfig/config/model/Customer_183.ini`；`Customer_183.ini:12` → `ID183_UD_VB1_8LANE_CSOT_URSA.ini`；该 ini 的 `TCON_FILE=/vendor/tvconfig/config/tcon/TCON183.bin`。
- ID108/ID183 的 diff 仅在 `TCON_FILE`（TCON66 vs TCON183）和 `LDM_ini_path` 等；`m_wPanelWidth/Height=3840/2160`、`osdWidth/Height=1920/1080` 相同。因此 02/06 用 ID108 的 timing 数据得出的分辨率结论不改变，但应在证据表中改成实际 ID183/TCON183（或明确“ID108=同 timing 的旧文件”）。
- 05 证据表仍列 ID108 但注明“task file; actual selection see 00”，应补入 ID183/TCON183 文件；02/06 的 ID108 证据路径应更正。

### 3.4 GOP_MUX 5 字段

- **5 字段确认**（03/04/05/06/00 一致；08 未涉及字段数）：utpa2k `HAL_GOP_GWIN_SetMUX 0x386700` 对 mux0..4 使用 3-bit 字段；`HAL_GOP_SetGOPEnable2Mode1 0x386c70` 读取 `0x1ffc` 的五段 3-bit；`HAL_GOP_InitMux 0x3864c8` 写 identity `0x4688`。mboot 中形态相同的函数也支持 5 字段（asm 0x2750fe1c/0x2750fc6c）。
- 01:41/316 与 02 的“3 个 3-bit field/mux0..2”是**错误**；必须改为 5 字段。01/02 仍把 `GOP_MUX=0x42` 的 3 字段解释当作结论，这是陈旧的。
- **仍未闭合**：`GOP_SET_MUX=2:0:1:3` 的 4 对（`(2,0),(0,1),(1,2),(3,3)`）按 5 字段应编码 `0x642`，实测为 `0x42`（Linux）/`0x81`（Android）。03/05 都把原因列为未确认。可能：(a) 12-04 env 与 12-22/23 运行态不同；(b) GOP3 无效被过滤；(c) 后续阶段改写。**静态不能裁决**。`MI_OSD_WindowDisableScroll` 的 `MApi_GOP_GWIN_SetMux` 路径（03 指出，本审计确认调用存在）是 Android 改写 `0x81` 的候选，但本次没有 ftrace 证明它实际执行、也没有读出配置值。

### 3.5 GFLIP vs MI_OSD：可见窗口写者

- **GFLIP**：能写 `W_RBLK`/`SUB_RBLK`/TLB 地址、`GOP_BANK_SEL`；**不能**写 `W_CTRL0`(format/enable/blending)、CSC、几何、SIZE、ALPHA。`_HAL_GOP_SetGwinInfo` 的唯一链是 `_fb_gwin_update→_MDrv_GOP_SetGwinInfo`，GFLIP 不在其中。
- **MI_OSD/HWC**：`MI_OSD_LayerCreate(config[0])`、`WindowCreate`、`MApi_GOP_GWIN_SetWinInfo`、`MApi_GOP_SetConfigEx` 等路径存在；它们是 format/CSC/几何的**候选**写者，但没有实际调用证据。ftrace 的 `MI_OSD_LayerSetAttr→_MI_OSD_WindowReSize→MApi_GOP_SetConfigEx` 只证明运行时存在 MI_OSD 活动，不证明它创建了可见 GOP0 win0；该 trace 也没有用户进程名。
- **结论**：GFLIP 与 MI_OSD 不是互斥的两条路：MI_OSD 可能建窗口（format/CSC/几何），GFLIP 可能逐帧更新 `W_RBLK`。**现状只能确认“可见窗口不是 built-in fb0；GFLIP 仅能解释动态地址；format/CSC/几何的写者和最终用户态调用者都未确认”。** 08 的结论成立。
- 08 的“Android built-in GFLIP ≠ 当前 Linux `mstar-gflip`”正确。上一版 07 用当前 Linux 驱动的 format5/CSC 行为来推断 Android built-in GFLIP 能写完整窗口的论据不成立，本版撤回。

### 3.6 窗口 stride 与 05 参考头说明

- 在板：win0 `0x1F240600`、win1 `0x1F240680`，stride **0x80**；实例 stride 0x600；子 bank 0x200。**确认**。
- 05 §2.3 的参考头解释错误。in-board `MHal_GFLIP_WriteGopReg` 反汇编（`0x88f0b2c` 起）显示 `reg` 索引每个单位映射 4 字节（`w1 = reg*2 + ...; [base + w1*2]`），因此 `REG_GOP4G_GWIN_CTRL0(widx)=(widx<<5)` 的 0x20 索引单位 = **0x80 字节**，与运行态一致，并非 0x40。05 的 0x80 结论正确，但 §2.3 的“ref 头隐含 0x40/不适用”应删除。此错误不影响 03/06 的 stride 结论。

### 3.7 Mode1 0xC0 与 CSC 0x30 写者

- **Mode1**：Android `0x1F26216C=0xC2`，Linux `0x02`；低 2 位 VOP path=2 两边相同，`0xC0` 是 bits[6:7]。mboot bootlogo 路径静态不可达；Android 侧存在完整静态路径 `GOPIoctl cmd 4 → Ioctl_GOP_SetProperty`（property 0x0A）→ `MDrv_GOP_SetGOPEnable2Mode1` → `HAL_GOP_SetGOPEnable2Mode1`，utpa2k `0x386c70` 在 5 字段中按 GOP_MUX 匹配 GOP0→mux1 后写 `0x102fb6` 的 bits[6:7]。**写者路径存在；实际调用者/调用时机未确认**（03 也如此标注）。04 认为这是 Android 启动后（不是 bootloader）；06 的 bootloader 倾向证据不足。GFLIP 不写该位。
- **CSC 0x30**：GOP0/GOP1=0x30，GOP2=0x0D；GFLIP 不写 CSC；已知 utpa2k `MHal_GOP_GWIN_SetColorMatrix` 完整表路径写 0x001D/0xE010 或清 bit4，无已知路径写出 0x30；05 标 `partially_confirmed` 并指出 bit5 来源未解。**仍未确认**；06 的“bootloader 遗留”只是猜测，GFLIP 被排除。

## 4. 寄存器 / 内存复核摘要（05 为主，本审计抽查）

### 4.1 GOP / 显示寄存器

| 地址 | 内容 | 运行态 | 写者/候选 |
|---|---:|---|---|
| `0x1F2405F8` | GOP_MUX，5×3-bit | Android `0x81`；Linux `0x42` | 5 字段确认；0x42/0x642 来源未闭合 |
| `0x1F24043C` | HS_PIPE | `0x11C` | built-in fb probe 的 SetGOPDst→SetPipeDelay（推断）；运行态 |
| `0x1F2404F0` | MULTI_ALPHA bit10 | `0x1790` | InitGopPart（条件）/其它 |
| `0x1F240600` | W_CTRL0 | `0x4051`（format5/enable/blend） | 非 GFLIP；非 built-in fb0；MI_OSD/HWC 候选 |
| `0x1F240604/608/60C` | W_RBLK L/H/EX | L/H=`0x4000/0x3024`；EX 未抓 | GFLIP 可写（L/H/EX）；也可 MI_OSD/用户 |
| `0x1F240614/620/624` | HEND/VEND/PITCH | `0x780/0x438/0x780` | 窗口配置路径；非 GFLIP |
| `0x1F240628` | W_ALPHA | `0x80FF` | 非 GFLIP |
| `0x1F240640/644` | W_SIZE | `0x9000/0x7E` | 非 GFLIP |
| `0x1F240680` | win1 W_CTRL0 | `0x0060` disabled | 布局确认 |
| `0x1F240880`/`0x1F240E80`/`0x1F241480` | CSC 控制 | `0x30/0x30/0x0D` | 0x30 写者未知；GFLIP 不写 |
| `0x1F260018` | OSD enable | `0xF800`（Linux 视快照 `0xD800`/`0xA000`） | SetGOPEnable2SC/InitGopPart/多源 |
| `0x1F26216C` | VOP path/Mode1 | `0xC2`（Linux `0x02`） | Android-side property 路径存在，调用者未确认 |
| `0x1F262010..1C` | XC timing | `0xA8/0xFA7/0x27/0x896` | 只读 |
| `0x1F201754`/`0x1F205C04` | SC1 mux/window | `0x0C`/`0x0630` | xcker/utpa2k SC 路径 |
| `0x1F264040` | SC window enable | `0x2C01` | SC 路径 |

### 4.2 内存 / 保留区 / 对齐

- RIU base `0x1F200000`，`mstar_pm_base=0x1F000000`；GOP0/1/2 实例 `0x1F240400/0x1F240A00/0x1F241000`，实例 stride 0x600；`W_RBLK` 是物理/MIU0 偏移，不是 CPU 总线地址的高位形式；fb0 用户 mmap 另加 `0x20000000`。**05 与旧实验记录一致；05 的 MIU 基址仍只有参考头来源（未在板确认）。**
- 内存主区：`MI_BOOTLOGO_BUF=0x24E00000/0x1000000`；`MI_GOP_GWIN_RB=0x2D100000/0x1000000`；`MI_AN_RECOVERY_BUF=0x2D100000/0x2000000`；`MI_LINUX_FBDEV_BUF=0x2E100000/0x1000000`；`MI_AN_FBDEV_GOP_BUF=0x2F100000/0x1E00000`；`MI_AN_HWC_GOP_BUF=0x28F3A000/0x1800000`；`MI_GOP_REGDMA_BASE=0x24010000/0x2000`。[`05-memory-map.csv`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-map.csv) 与 env/MMAP 头一致。
- `MI_AN_RECOVERY_BUF` 完整覆盖 `MI_GOP_GWIN_RB` 与 `MI_LINUX_FBDEV_BUF`（不是前部）。
- `0x2D100000` 实际 1MiB 对齐，配置对齐 0x1000；`MI_AN_FBDEV_GOP_BUF` 0x10000；`MI_GOP_REGDMA_BASE` 0x4000；其余 0x1000。
- 可见窗口 `0x30244000` 仅本次快照；历史 `0x2F100000`，逐帧/逐次变化；落在 `MI_AN_FBDEV_GOP_BUF` 静态区间内，但不能证明分配者。`0x1F24060C`（EX）未抓取，因此 48 位地址假设 EX=0。见 08 §4.1、05 §0.2。
- `bootcmd` 将 boot 读到 `0x25000000`（32MB），与 `MI_BOOTLOGO_BUF` 后 14MB 重叠；该 env 为 12-04 旧值，是否原厂/是否在 12-22 仍有效未确认。
- Android normal DTB/reserved-memory 未取得；提供的 `dtb.img` 是 Linux recovery DTB。**不能确认 `0x2D100000`/`0x2F100000`/`0x30244000` 已被 memblock 排除。**

## 5. 报告间 / 既有文档矛盾与勘误（本版合并）

| # | 冲突/错误 | 位置 | 裁决/证据 |
|---|---|---|---|
| 1 | GOP_MUX 3 字段 | [`01:41`](m7642/Documentation/mstar/m7642/notes/confirm/01-mboot-fullflow.md#L41)、[`01:316`](m7642/Documentation/mstar/m7642/notes/confirm/01-mboot-fullflow.md#L316)、02 的 mux0..2 | **错误**；5 字段（03:20、05 CSV:2、06:616、08、00:51；utpa2k 0x386700/0x386c70 反汇编） |
| 2 | PNL helper 地址 | [`04:39`](m7642/Documentation/mstar/m7642/notes/confirm/04-panel-sc-tcon.md#L39)、[`04:151`](m7642/Documentation/mstar/m7642/notes/confirm/04-panel-sc-tcon.md#L151)、[`04:320-323`](m7642/Documentation/mstar/m7642/notes/confirm/04-panel-sc-tcon.md#L320-L323)；[`05:102`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-register-map.md#L102) 正确 | 正确 VA **0x27474B28**；0x27476F28 是 asm；04 错，05/01 对。04:323 “无 MsDrv_PNL_Init 字符串”也错（VA 0x276841bd/0x27685972） |
| 3 | xcker `EnableOverDrive`/`SetConnect_EX` 地址 | 04:160-161 vs 03:122/125、05 §8 #14 | 正确 **0xE568 / 0x2AF40**；0xE90C 是 helper 0xE670 内调用点，0x2A2B8 是 Init_EX；04 错 |
| 4 | 面板 ID108 vs ID183 | 02/05/06 证据表有 ID108；00 也一度用 ID108 | 实际 **ID183/TCON183**（04、Customer_183、ID183 diff）；ID108/TCON66 未使用；仅 TCON/LDM 不同，timing 相同 |
| 5 | 05 ref 头 stride “0x40”解释 | [`05:161`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-register-map.md#L161)、[`05:174`](m7642/Documentation/mstar/m7642/notes/confirm/05-memory-register-map.md#L174) | 结论 0x80 正确；参考头在 4B/reg 换算下同样得 0x80，05 的 0x40 解释错误 |
| 6 | `pan_display`/`blank` 门控写成 `strcmp`/相等 | [`06:288`](m7642/Documentation/mstar/m7642/notes/confirm/06-fbdev-hwc-userspace.md#L288) | 在板 `strlen`+`strncmp` 前缀；02 正确，06 错（不变） |
| 7 | `libutopia` “只有 MDrv_/HAL_，无 MApi_ 导出” | [`06:618`](m7642/Documentation/mstar/m7642/notes/confirm/06-fbdev-hwc-userspace.md#L618)、[`06:625`](m7642/Documentation/mstar/m7642/notes/confirm/06-fbdev-hwc-userspace.md#L625) | 3,481 个 MApi_* 导出；具体 `MApi_GOP_SetGOPEnable2Mode1` 不存在、HAL 存在；06 需精确 |
| 8 | `MI_AN_RECOVERY_BUF` 覆盖“前部” | [`06:555`](m7642/Documentation/mstar/m7642/notes/confirm/06-fbdev-hwc-userspace.md#L555) | 完整覆盖；05 亦纠正 |
| 9 | `/dev/mion` | [`02:102`](m7642/Documentation/mstar/m7642/notes/confirm/02-android-kernel-fb0.md#L102)、[`02:661`](m7642/Documentation/mstar/m7642/notes/confirm/02-android-kernel-fb0.md#L661) | 实际 `/dev/miomap`，无 `mion` |
| 10 | `par` 清零地址 | [`02:230`](m7642/Documentation/mstar/m7642/notes/confirm/02-android-kernel-fb0.md#L230) | 实为 `0x90dea80`，02 写 `0x90dea84` |
| 11 | 旧窗口步距 0x40 | [`confirmed-facts.md:510`](m7642/Documentation/mstar/m7642/notes/confirmed-facts.md#L510) | 应为 0x80；05 §2.3 已改（但参考头解释另见 #5） |
| 12 | 可见窗口地址固定 `0x30244000` | 02/06/03/05 多处 | 仅快照；历史 `0x2F100000`，逐帧变化；05/08 已注明 |
| 13 | Mode1/CSC 写者 | 01（Android 侧倾向）/06（bootloader） | 03/04/05 确认 Android-side 路径存在、GFLIP 不写；实际调用者/CSC 写者仍未知 |
| 14 | env/runtime 时间不对齐 | 01/02/06/03/04/05 均用 12-04 env 解释 12-22/23 运行态 | 未证明同一启动；0x42/0x642、bootcmd 现时性需同拍确认 |
| 15 | 00 仍写 03/04/05 缺失 | [`00:4`](m7642/Documentation/mstar/m7642/notes/confirm/00-FULL-FLOW-CONFIRMATION.md#L4)、[`00:115-117`](m7642/Documentation/mstar/m7642/notes/confirm/00-FULL-FLOW-CONFIRMATION.md#L115-L117)、[`00:739`](m7642/Documentation/mstar/m7642/notes/confirm/00-FULL-FLOW-CONFIRMATION.md#L739) | 04/05/08 已落盘；00 需 lead 刷新（本审计不改 00） |
| 16 | 04 的 TCON/ID108 更正本身正确；但 04 §3.2/§10 的 PNL 更正错误 | 04 | 见 #2；04 §9.1 第 4 条/§10 第 2 条应立即撤回 |

## 6. 缺口（报告齐备后仍缺的**证据**）

1. **fbN 与 fbdev 运行态**：没有 `/proc/fb`、`/sys/class/graphics/fb*/name`、`smem_start/smem_len`、`/dev/fb*`；built-in fb0/vendor fb1 仅由注册顺序推断。旧 `confirmed-facts.md:486`/`hardware.md:108` 有 `MStar FB` 的旧记录，但无原始抓取，且不能排除来自 Linux 简单 fb 实验。
2. **可见窗口最终写者**：MI_OSD/HWC/直接 GOP 用户态/GFLIP 的 `W_RBLK` 路径均未动态区分；`0x30244000` 的分配者/堆记录未定。GFLIP 只覆盖地址类写者，format/CSC/几何写者未知。
3. **HWC 真实实现**：`vendor.hwcomposer-2-3`、service rc、`/system/etc/hwcomposer13.ini` 未取得；HWC 的 layer→GOP/win 映射及是否使用 libutopia/GFLIP 未确认。
4. **MI_OSD→GOP1**：`FB_LAYER_ID=1` 进入 `MI_OSD_LayerCreate config[0]` 的最后 `[parent+0x880]` store 未找到；GOP1 是强推断；vendor FBDEV0 的真实 GOP/win 未确认。
5. **Mode1/CSC**：Android-side property 路径存在但实际调用者未抓；CSC `0x30` 的写者和 bit5 未解释。
6. **Android normal DTB/reserved-memory**：现有 `dtb.img` 是 Linux recovery；`0x2D100000`/`0x2F100000`/`0x30244000` 是否保留未确认。
7. **Android 实际内存**：`directfb_frame1`/`0x16C`/`0x125` 的运行时地址/用途、`0x1F24060C`（W_RBLK_EX）、`W_RBLK` 逐帧变化未直接观察。
8. **MI_OSD/MI_DISP 的首个初始化调用者**：fbdev 回调、dtv_driver、其他早启路径均存在；`MI_OSD_Init` 的全局已初始化检查使先后顺序未定。
9. **TCON183 表加载/寄存器序列、MFT/dual-port/VOP_21**：04 已指出但未闭合；`MOD_4A[1]=0`、`VOP_21` 物理地址、`0x1F2064B0=0x0D` 的原因仍在；PNL/TCON 内部表项仍缺。
10. **00 文档状态**：不是证据缺口，而是综合报告陈旧；需 lead 更新。
11. **`05` 的 MIU0/1/2 基址、部分非显示寄存器**：参考头来源，未在板确认。
12. **`mstar_fb` 运行态 `fix/var`**：`xoffset=1`、`line_length=7680`、`smem_len=0x7E9000` 目前来自静态模板/逻辑；未有运行值。
13. **跨报告引用的 07 v1 章节号**：04 §10/§8 的“07 §3.2”、08 §9 的“07 §8.1/§6.3 第 7 条”、00:36 的“07 §5”都是针对 07 第 1 版；本版将 GOP_MUX 裁决移到 §3.4、GFLIP 移到 §3.5/§3.7。lead 合并时需同步改这些引用；本审计不改别家的文件。

## 7. 四类清单

### 7.1 已确认（在板二进制/运行态直接复核）

1. **报告与主要证据 md5 一致**（§1）；03/04/05/08 落盘且已抽查；05 两个 CSV 存在，表头与正文 reconcile。
2. **GFLIP 核心机制**：Android built-in GFLIP 存在并注册 `/dev/gflip`；`/dev/gflip` 无 mmap；`_MDrv_GFLIP_SetGwinInfo` 仅影子表；`MHal_GFLIP_SetFlipToGop` 写 `W_RBLK`/`SUB_RBLK`/`GOP_BANK_SEL`；不写 format/CSC/几何。
3. **GFLIP 与 built-in fb0 的隔离**：`_HAL_GOP_SetGwinInfo` 唯一直接 caller `_MDrv_GOP_SetGwinInfo`，后者唯一 caller `_fb_gwin_update`；GFLIP 不在其中。
4. **mode 双路径**：libutopia `MDrv_GOP_GFLIP_Init` 两 mode 都打开 `/dev/gflip`；mode=1 用 ioctl `0x80043200`/`SetFlipInfo`，mode!=1 走直接 `MHal_GFLIP_IntEnable`/MMIO。`MDrv_GOP_GFLIP_SetFlipInfo` 的 mode 分支在反汇编中确认。
5. **libutopia/libmi3/libimgdisp 的 GFLIP 边界**：libutopia 有 `/dev/gflip`/`MDrv_GOP_GFLIP_*`，libmi3/libimgdisp 无；`init.fusion.rc` 只有 `restorecon /dev/gflip`。
6. **GOP_MUX 5 个 3-bit field**：utpa2k 0x386700/0x386c70 反汇编与符号确认；`HAL_GOP_InitMux` 写 0x4688；`MI_OSD_WindowDisableScroll` 确实有 `MApi_GOP_GWIN_SetMux` 调用（路径存在，非实际执行证明）。
7. **PNL helper**：`panel_pre_init` 两条 helper 调 asm 0x27476f28 = VA **0x27474b28**；`0x27476F28`/`0x27474B28` 的 asm/VA 关系及 msdrv 字符串（0x276841bd/0x27685972）确认；04 的地址/字符串更正错误。
8. **xcker 符号**：`EnableOverDrive=0xE568`、`Init_EX=0x2A2B8`、`SetConnect_EX=0x2AF40`；04 的 0xE90C/0x2A2B8 标签错误。
9. **实际面板**：Customer_183→ID183/TCON183；ID108/TCON66 未用；ID183 与 ID108 timing 一致，仅 TCON/LDM 不同。
10. **内存/寄存器主值**：GOP bank、stride 0x80/实例 0x600、CSC 值、OSD/Mode1/SC 值、`MI_AN_RECOVERY_BUF` 完整覆盖、fb0/recovery/bootlogo 地址、`0x2F100000..0x30F00000` 区间等与 env/MMAP/CSV 一致。
11. **GFLIP 只解释 W_RBLK，不解释 format/CSC/几何；MI_OSD/HWC/其他路径是 format/CSC/几何的候选**；GFLIP 不是 CSC 0x30 写者，也不是 format5 写者。
12. **前版审计仍成立的项**：`pan_display`/`blank` 前缀门控；`_fb_gwin_update` clrType=7、smem_start；IsInit 仅 HS_PIPE；SetGopPart 条件；CSC fmt9/8/其余分支；libutopia MApi 导出 3,481；`/dev/miomap` 非 `mion`；`00` 尚未更新。
13. **GFLIP 候选性而非已证**：机制上可以写 `0x30244000`/`0x2F100000` 的 L/H/EX，但实际是 GFLIP kernel、libutopia 直接 MMIO，还是 MI_OSD/HWC 未确认。

### 7.2 有争议（需 lead/报告修订）

1. **GOP_MUX 0x42 vs 0x642**：env 12-04 与运行态 12-23 的时间关系未证明；4 对输入与 5 字段编码的理论值 `0x642` 不一致。01/02 的 3 字段解释已明确错误；03/05 也把原因列为未确认。需要同拍 env/寄存器验证。
2. **Mode1 `0xC0` 写者归属**：01 倾向 Android side，06 倾向 bootloader；03/04/05 证明 Android-side 路径存在、GFLIP 不写，但实际调用者未确认。不能把 bootloader 作为已证。
3. **可见窗口地址固定化**：02/06/03/05 反复引用 `0x30244000`；历史 `0x2F100000`，旧记录逐帧变化；应统一写作“本次快照值”。
4. **05 §2.3 参考头 0x40 解释**：应删除；与 05 自己的 0x80 结论及 in-board GFLIP 4-byte index 换算矛盾。
5. **04 的 PNL/xcker 更正本身**：`0x27474B28`/`0xE568`/`0x2AF40` 是正确的；04 的相反结论应撤回。
6. **00 的状态**：写“缺失”已过期，且未列 08；不是证据错误而是文档版本错误。
7. **ID108 证据路径**：02/05/06 证据表与任务清单使用 ID108；实际 ID183。数值相同不改变结论，但路径需修订。

### 7.3 未确认

1. 全部 §6 缺口的动态部分：fbN、visible writer、HWC、reserved-memory、实际 `0x30244000` 归属、MI_OSD→GOP1 的最后 store、Mode1/CSC 写者、MI_OSD 首个初始化者、`0x1F24060C`、`directfb_frame1` 地址、`W_RBLK_EX`。
2. GFLIP 实际使用：哪个进程、哪个 mode 值、kernel ioctl 还是 utpa2k 桥接/直接 MMIO。
3. HWC 的 `vendor.hwcomposer-2-3`/`hwcomposer13.ini`、`libmi3`/`libimgdisp` 的实际调用图。
4. `MI_OSD`/`dtv_driver`/HWC 之间的先后/竞争；`MI_OSD_Init` 在 fbdev 回调与 dtv 路径之间的实际首个调用者。
5. TCON183 内部写序列、MFT/VOP_21、`MOD_4A`/`0x1F2064B0` 的实际含义；PNL helper 的符号名是否就是 `MsDrv_PNL_Init`（字符串存在但无 ELF symbol）。
6. 05 的 MIU0/1/2 基址、未抓到的寄存器/位（`0x1F240540`、`0x1F2405DC` 等）。
7. Android normal DTB 与 `mstar,gflip` DT 节点（char 设备注册不依赖 DT probe，故不能由现有 `dtb.img` 证明）。
8. 00 的全面重新综合（需要 lead）。

### 7.4 需要动态验证的最小计划（P0 优先）

> 只在板恢复后执行；本审计未执行。每项都应带 `current->comm`、pid、gop/win/addr 和调用栈，且尽量同一次启动/同一帧上下文。

**P0（最少，足以裁决主要未确认项）**

1. **fbN + 内存边界**：
   - `cat /proc/fb`; `for f in /sys/class/graphics/fb*/name; do ...; done`; `cat /proc/cmdline`; `ls -l /dev/fb*`；
   - 读 `/proc/device-tree/memory*`、`/proc/device-tree/reserved-memory`（或 Android boot DTB），确认 `0x2D100000`/`0x2F100000`/`0x30244000` 是否排除。
2. **可见窗口写者（GFLIP vs MI_OSD vs 直接 MMIO）**：
   - ftrace/kprobe：`MI_OSD_LayerCreate`/`MI_OSD_WindowCreate`、`MApi_GOP_GWIN_SetWinInfo`、`MApi_GOP_GWIN_SetMux`、`MHal_GFLIP_SetFlipToGop`、`_MDrv_GFLIP_SetFlipInfo`、`_HAL_GOP_SetGwinInfo`、`_MDrv_GOP_SetGwinInfo`；
   - 同拍连续读 `0x1F240600/604/608/60C/614/620/624/628/640/644/880`；
   - 判定：若 `MHal_GFLIP_SetFlipToGop` 事件与 `W_RBLK` 同步变化 → GFLIP kernel 写；若只有 `HAL_GOP_Write16Reg`/`MApi_GOP_GWIN_SetWinInfo` 且非 GFLIP → MI_OSD/直接 GOP；若均无 → 其他路径。
3. **Mode1 / CSC 写者**：
   - kprobe `MDrv_GOP_SetGOPEnable2Mode1`、`HAL_GOP_SetGOPEnable2Mode1`、`Ioctl_GOP_SetProperty`、`MHal_GOP_GWIN_SetColorMatrix`、`_HAL_GOP_SetGwinInfo`；
   - 同时读 `0x1F26216C`、`0x1F240880`；记录调用栈/comm/参数。用于区分 property 0x0A 路径、GFLIP、built-in fb0、其他。
4. **`/dev/gflip` 的实际使用**：
   - `lsof /dev/gflip`；`strace -f -e ioctl` 过滤 `0x80043200`/`0xC018320C`/`0xC0203202`/`0xC028320F`；
   - 读每 GOP 的 mode 字节（若可经调试接口）；确认是 mode=1 还是 mode!=1。仅看到 fd 不等于 GFLIP kernel 写。
5. **GOP_MUX / 时间对齐**：
   - 同一次启动读取 `/proc/cmdline`、bootloader env（`GOP_SET_MUX`）、`0x1F2405F8`（至少 boot 早期与 UI 稳定后各一次）；
   - kprobe `HAL_GOP_GWIN_SetMUX`/`HAL_GOP_InitMux`/`MI_OSD_WindowDisableScroll`，确认 `0x42`/`0x81`/`0x4688` 的来源与时机；验证 env 4 对与 `0x642` 的理论差异。
6. **PNL/TCON 实际加载**：
   - 读实际 panel/TCON 配置/寄存器（`0x1F206000/400/494/4B0/580/410` 等）与 `0x1F223C00/04`；确认运行确实加载 ID183/TCON183；抓 `MsDrv_PNL_Init`/`0x27474B28` 函数体寄存器写（若 boot 期可抓）。

**P1（P0 之后）**

7. 闭合 `FB_LAYER_ID=1→GOP1`：读 `[parent+0x880]` 指向对象的 `+4`、kprobe `MI_OSD_LayerCreate` 的 `config[0]`；确认 vendor FBDEV0 的 GOP/win。
8. `0x16C`/`0x125` layout 的实际地址/MIU；`MI_OSD_Init` 首个调用者（fbdev vs dtv）。
9. `0x1F24060C` EX、动态 buffer 的 ION/gralloc/directfb 分配记录；`W_RBLK` 逐帧变化。
10. 面板 MFT/VOP_21/dual-port 与 `0x1F2064B0=0x0D` 的机制；TCON183 表内部序列（需 PNL/TCON 源码/表格式）。
11. 更新 00 和 04/05/06 的地址/证据路径（文档工作，不是板测试）。

## 8. 结论

- **审计范围已覆盖 03/04/05/08**，报告齐备性缺口已关闭；当前剩余的是**在板运行态证据缺口**，不是报告缺失。
- **新报告裁决**：05/01 的 PNL `0x27474B28` 正确，04 地址错误；03/05 的 xcker `0xE568`/`0x2AF40` 正确，04 标签错误；04 的 ID183/TCON183 正确，02/05/06 的 ID108 证据路径应改；GOP_MUX 5 字段正确确认，01/02 需改。
- **GFLIP**：08 的结论成立：GFLIP 能解释 `W_RBLK`/`SUB_RBLK`/TLB 地址，不解释 format5/CSC/几何/alpha/blending；有 mode 双路径；`/dev/gflip` 用户态打开/ioctl 路径在 libutopia，实际调用者/模式未确认。
- **不能作为最终结论的项**：fbN、可见窗口最终写者、MI_OSD→GOP1 最后步骤、Mode1/CSC 写者、Android reserved-memory、HWC 实现、`0x30244000` 归属、0x42/0x642 的因果。
- **00 仍过时**：lead 必须把 00 中 03/04/05 “缺失”的章节、§11 以及报告清单刷新，并纳入 08；本审计不改 00。
- 不要将本审计的“裁决”或 08 的“候选”当作新的板上实测；动态计划在 §7.4 完成后才能升级为最终结论。

---

### 附：本审计关键复核命令（可复现）

```bash
# new reports / evidence
md5sum m7642/Documentation/mstar/m7642/notes/confirm/0{3,4,5,8}-*.md \
       m7642/Documentation/mstar/m7642/notes/confirm/05-*.csv \
       m7642/Documentation/mstar/m7642/notes/confirm/00-FULL-FLOW-CONFIRMATION.md
strings -a -t x m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin | grep MsDrv_PNL_Init
grep -nE '^27441bf0:|^27441f44:' m7642-attic/artifacts/mboot-2026-12-05.asm
# 27476f28 is the asm address of VA 0x27474b28; 0x27479328 is data
readelf -sW m7642/tools/tv/kernel-lab/vendor-modules/modules/xcker.ko | \
  grep -E 'MI_DISP_IMPL_XC_(EnableOverDrive|Init_EX|SetConnect_EX)'
readelf -sW m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko | \
  grep -E 'HAL_GOP_GWIN_SetMUX|HAL_GOP_SetGOPEnable2Mode1'
readelf -sW m7642/tools/tv/kernel-lab/vendor-modules/modules/mik.ko | \
  grep -E 'MI_OSD_WindowDisableScroll|MApi_GOP_GWIN_SetMux'
# GFLIP
nm -D m7642-build/analysis/libutopia.so | grep -E 'MDrv_GOP_GFLIP|GOPIoctl'
strings -a m7642-build/analysis/libutopia.so | grep -E '/dev/gflip'
# panel
grep -nE 'm_pPanelName|TCON_FILE|PQBinPathName' \
  m7642-build/tmp/tvconfig-extract/config/model/Customer_183.ini \
  m7642-build/tmp/tvconfig-extract/config/panel/ID183_UD_VB1_8LANE_CSOT_URSA.ini
# in-board register math (GFLIP 4-byte reg index)
# (readelf/objdump on 0x88f0b2c and 0x27474b28 as described in §3)
```

（完）
