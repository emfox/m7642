# 04 · 面板 / TCON / SC / XC 输出与颜色路由确认

- 报告日期：2026-12-23
- 范围：PNL/TCON 初始化与输出配置、LVDS/VBY1、panel timing、MOD_4A/VOP_21、MFT/dual-port、
  通道顺序、SC/XC 的 mux/window/enable、SC 命令队列/OP-TEE pipe、GOP→SC→PNL 路由、
  CSC/OutputColor/Mode1、颜色与通道最终结论、下半屏候选的已排除/仍存项、面板/TCON/SC 内存映射。
- 方式：**只做静态确认**。板子当前不可达；未做 adb、串口、网络、insmod、寄存器写入或动态测试。
- 判据等级：

| 标记 | 含义 |
|---|---|
| **[B]** | 在板 `mboot` 二进制/反汇编直接确认 |
| **[V]** | 在板 vendor 内核模块（`utpa2k.ko`/`mik.ko`/`xcker.ko` 等）确认 |
| **[K]** | 在板 Android 内核 Image 确认 |
| **[U]** | 在板 Android 用户态库确认 |
| **[R]** | 既有在板运行态快照（转引，非本轮新采） |
| **[C]** | 在板配置（env/tvconfig/DTB/MMAP 头） |
| **[S]** | 参考源码，只作机制参考，不作最终依据 |
| **[T]** | 既有在板静态分析转引（本轮未全量重新反汇编） |
| **[I]** | 由上述证据推出的机制判断 |
| **[?]** | 静态无法闭合 |

> 本报告只写本文件；未修改 `CURRENT.md`、`DISPLAY-MECHANISM-MAP.md`、
> `DISPLAY-SCAN-STATIC-2026-12-22.md` 或 `confirm/` 下其他报告。

---

## 0. 结论速览

1. **实际面板配置是 ID183 / TCON183，不是初始任务清单里的 ID108 / TCON66**。[C]
   env 明确给出 `customer_ini_path=/tvconfig/config/model/Customer_183.ini`、
   `tcon_type_pmu/gamma=CS602`、`pmu_path/gamma_path=.../tcon/tcon_183/...`；
   `Customer_183.ini` 的 `m_pPanelName` 指向
   `ID183_UD_VB1_8LANE_CSOT_URSA.ini`，该文件 `TCON_FILE=TCON183.bin`。
   ID183 与 ID108 的 **timing 完全相同**，只差 `TCON_FILE` 和 `LDM_ini_path`；因此
   “ID108 的 timing 数据”可作参考，但**不能**把 ID108/TCON66 称为本机实际配置。
2. **mboot 的 PNL 输出配置确实执行**，输出配置结果与 Android/Linux 继承值一致：
   `0x1F223C00=0x5555`、`0x1F223C04=0x0055`。[B][R]
   但既有文档把 `MsDrv_PNL_Init` 函数定位到 `0x27474b28` 是**错误**：该地址在
   一个按字节输出日志的 helper 内（函数入口 `0x27474ac4`）。本报告找到的、被
   `panel_pre_init` 两条 helper 调用的 PNL 输出配置候选函数是 **`0x27476f28`**，
   内含 `0x5555/0x555/0x5500/0x500` 分支和对 `0x2753da4c` 的调用。见 §3、§11。
3. **面板接口不是 LVDS，而是 V-by-One**：`m_ePanelLinkType=10` + `m_ePanelLinkExtType=51`
   （`LINK_VBY1_10BIT_8LANE`），`m_bPanelDualPort=1`、`m_bPanelDoubleClk=1`、
   10-bit、VESA、8-lane；`m_ucSwap=0x72`。[C]
4. **PANEL/TCON 基线寄存器在 Android normal 与 Linux recovery（无显示模块）中完全相同**：
   已对照的 19 个 PNL/TCON/output 寄存器逐项相等，包括 `MOD_4A=0x1F206494=0`、
   `0x1F2064B0=0x0D`、`0x1F206580=0x0AAE`、`0x1F223C00/04=0x5555/0x55`。[R]
   因此下半屏问题**不在这些 PNL/TCON 基线值**上。
5. **VOP_21/MOD_4A 的“双口位”不是已证实原因**：[C] 面板 ini 的 `m_bPanelDualPort=1`
   在旧 `apiPNL.h` 注释中对应 `VOP_21[8]`/`MOD_4A[1]`，但本机 Android 与 Linux 的
   `MOD_4A[1]` 都是 **0**，而 Android 正常是全屏。VOP_21 的物理地址尚未闭合；
   候选 `0x1F206404` 在两边都是 `0x0FF0`（bit8=1），也不能形成差异。
   低层 `MApi_PNL_Init` 会读取 dual-port 位并算出 MFT mode，但最终落到哪个硬件寄存器
   仍未确认；link-ext 51 的主路径不写 `MOD_4A`。
6. **通道顺序不是差异项**：`0x1F206420..42C=0x89AB/0x4567/0x0123/0x00DC`
   在 Android normal 和 Linux recovery（无模块）中相同。[R]
   Android 的 xcker `USER` 路径确实会写这四个值，但 Linux 无模块基线已经继承同一组
   值，因此它对当前下半屏没有区分度。
7. **SC1 主窗口 mux/window 是明确的 Android 差异，但不是已证实根因**：
   Android `0x1F201754=0x0C`、`0x1F205C04=0x0630`；Linux normal/recovery 都为
   `0/0`。SC2 `0x1F201594=0x21`、`0x1F205D84=0` 两边相同。[R]
   既有回放实验只得到右侧粉红竖条，没有得到全屏。[T/R]
8. **SC 命令队列与 OP-TEE pipe 不是普通 UI 的必需路径**：仅当
   `MDrv_XC_OPTEE_IsAnyPipe_Active` 为真时，窗口 RMW 才进入 OP-TEE 命令块；
   mux 寄存器始终直写。`xcker`/`mik` 无 OPTEE 符号，普通显示链不会置 active；
   但运行态两个 active 字节未读，仍留动态验证项。[V][T]
9. **颜色路径的最终结论**：
   - GOP 全局 `OutputColor` bit10：Android 运行态 GOP0/1/2 都为 0（RGB），
     Linux 驱动也清 bit10，**不是差异项**。[R][S]
   - window CSC：Android GOP0/GOP1 `=0x30`，GOP2 `=0x0D`；
     当前 Linux `mstar-gflip` 对所有实例写 `0x000D`，会把 GOP0 的 `0x30` 覆盖掉。
     但 `0x30` 的写者尚未找到（已知 vendor SetColorMatrix 路径只产生 `0x001D`/
     `0xE010` 或只清 bit4）；CSC 属于颜色/格式，不是扫描几何，不能据此认定下半屏原因。
   - `Mode1`：`0x1F26216C` 低 2 位 VOP path 两边都是 2；Android 独有的
     bits[6:7] `=0xC0`（总 `0xC2`），Linux normal/recovery 都是 `0x02`。
     因此 `0xC0` **不是 bootable 路径（GOP0/GOP2）造成的**，而是 Android 启动之后
     写入/恢复的；但具体调用者仍未定。
10. **GOP→SC→PNL 的完整路由有一段未闭合**：GOP 侧 `GOP_MUX=0x1F2405F8` 和
    `OSD enable=0x1F260018` 有明确静态链；SC1 主窗口的 `3/3` 已被运行态 ftrace
    定位到 `SetConnect_EX → Mux_CreatePath_U2 → Hal_SC_mux_set_mainwin_ip_mux`，
    但其 source 是 `0x64`（主视频输入源），**不能直接等同为 GOP/OSD overlay 路由**。
    因此“哪条 SC mux 把 GOP OSD 送到面板”仍未完全证实。[V][T]
11. **下半屏仍存的第一批候选**：SC1 mux/window 与 SC window enable 的整套 Android
    输出路由、`GOP_MUX/OSD enable` 的 Android 多 GOP 初始化、Mode1 `0xC0`、
    GOP→SC OSD 路由、TCON183/PNL 低层序列（含 MFT/dual-port 与可能的第二输出通道）、
    以及可见 GOP 窗口的动态 buffer/写者归属（GFLIP vs MI_OSD/其它）。
    已排除项见 §8。

---

## 1. 证据清单

### 1.1 在板二进制

| 文件 | md5 | 用途 |
|---|---|---|
| `/home/emfox/coding/m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin` | `2db7eb81c0209e18a1b5d15a79bb2cf9` | mboot 分区全量；头：`0x2400` 头长、加载 `0x27400000`、末 `0x276d0040` |
| `/home/emfox/coding/m7642-attic/artifacts/mboot-2026-12-05.asm` | `9dfb50abb0ab3c3123a7eab6c7407c90` | objdump 文本；**asm 地址 = VA + 0x2400** |
| `/home/emfox/coding/m7642-build/tmp/android-kernel.bin` | `6c650b9c2ffcfa43d1e11615d1bb286a` | Android Image；**VA = 0xffffff8008080000 + file_offset** |
| `/home/emfox/coding/m7642/Documentation/mstar/m7642/reference/m7642-android-kernel-symbols.txt.gz` | `6c0ca492976757c7b0dadde6f473700d` | Android 内核符号表 |
| `/home/emfox/coding/m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko` | `4a31f2e8f4ea962b89bc63577ab7ac1a` | PNL/TCON/GOP/SC 核心模块 |
| `.../mik.ko` | `b359a428e281612cb03f315475581935` | MI_OSD/MI_DISP |
| `.../xcker.ko` | `1683036713986bdfb3fe61019de197e3` | Android PNL/SC 输出路由层 |
| `.../mstar_fbdev_mi.ko` | `5b67f5d94d9b1321064aa878e7e33cd6` | vendor FBDEV0 |
| `.../dtv_driver.ko` | `9d7135c07c3732ae7c2702d697a93f48` | MI_OSD 另一调用方（旁证） |
| `/home/emfox/coding/m7642-build/analysis/libutopia.so` | `ba4c29b0401bf87ce5b0e46a078a3af5` | 低层 GOP/PNL/XC 用户态 |
| `/home/emfox/coding/m7642-build/analysis/libmi3.so` | `b853fefdb41072b8e59d379d8fed2d6d` | MI_OSD |
| `/home/emfox/coding/m7642-build/analysis/libimgdisp.so` | `181df4043ef4a01de3be74b37f341dac` | ImageDisp |
| `/home/emfox/coding/m7642-build/analysis/android-libs/mstar.hardware.hwcomposer.composer@2.3.so` | `4cba0ed8d25f938583eefb839634dda2` | HIDL 接口/传输层 |
| `.../mstar.hardware.imgdisp@1.0-impl.so` | `c466ce730d6d64c5a424abbbf58cffbb` | imgdisp HIDL wrapper |
| `.../mstar.hardware.mmdisp@1.0-impl.so` | `7d6ba0537f4b711a4a73df9552770b6d` | mmdisp HIDL wrapper |

### 1.2 配置 / 运行态

| 文件 | md5 / 关键值 | 用途 |
|---|---|---|
| `/home/emfox/coding/m7642-build/backups/env-20261204-233433-primary.bin` | `84933171c3a275002d5ae01b65662ef8` | `bootargs`、`bootcmd`、`customer_ini_path`、`GOP_SET_MUX`、`bootlogo_gopidx`、`MI_*` |
| `.../env-20261204-233433-backup.bin` | `84933171c3a275002d5ae01b65662ef8` | 与 primary 完全相同 |
| `/home/emfox/coding/m7642-build/backups/dtb.img` | `b3e1886db49b2299e363bf1f611e7d97` | **Linux recovery DTB**（`root=/dev/ram0`、128MB memory），不能作为 Android normal DTB |
| `.../config/OSD/OsdDefine.ini` | `38ecb1c8e6a7a9b6dcf7482a7d904eb3` | `[FBDEV0]`、`FB_MMAP_ID=364`、`BOOTLOGO_GOPINDEX=2` |
| `.../config/OSD/OsdConfig.ini` | `532727177891cf396b9330a65b7236e8` | layer zorder/dst/VQ |
| `.../config/model/Customer_183.ini` | `b83dc2489ea95dd58db7ad184de2476f` | **实际面板选择**：`m_pPanelName=ID183...` |
| `.../config/panel/ID183_UD_VB1_8LANE_CSOT_URSA.ini` | `830a948eb45c44b922e2520d377bdb3a` | 实际 panel timing/link |
| `.../config/panel/ID108_UD_VB1_8LANE_CSOT_URSA.ini` | `8eed62ab9c8ecdddeab4b3e47da452b9` | 任务清单原文件；与 ID183 只差 `TCON_FILE`/`LDM_ini_path` |
| `.../config/tcon/TCON183.bin` | `868062134ef051090959a6da1fb95c4e` | 实际 TCON 表（13,799 B） |
| `.../config/tcon/TCON66.bin` | `f1b8e563552688a00610d15aece70b5d` | ID108 对应表（15,548 B，本机未用） |
| `/home/emfox/coding/m7642-build/analysis/android-gop-dump.txt` | `0a4b3f56424902cb11fdda4101f7c652` | Android GOP0/1/2 运行态 |
| `/home/emfox/coding/m7642-build/analysis/android-sc-dump.txt` | `574d16e4fb8ca17dee347e32a2be6f1e` | Android SC/TG/OSD 运行态 |
| `.../analysis/normal-sc-dump.txt` | `linux sc` 快照（见 §7） | Linux **normal p8** 基线（GOP2 路径） |
| `.../analysis/linux-sc-dump2.txt` | Linux 快照 | Linux 另一时点/基线 |
| `/home/emfox/coding/m7642/Documentation/.../notes/static/display-android-pnl-2026-12-23.txt` | `0797e7803fb87413e9a283c8f0a891fe` | Android PNL/TCON 读值（12-23） |
| `.../static/display-android-scmux-2026-12-23.txt` | `2794d5f0ffb851e2892b7d58a4a0401a` | Android SC mux/window |
| `.../static/display-android-sctg-2026-12-23.txt` | `103e4259f0cadbe0c4a715f2bc246cea` | Android SC/TG/OSD 另外一组 |
| `.../static/display-linux-pnl-2026-12-23.txt` | 无独立 md5 | Linux recovery 无模块 PNL 读值 |
| `.../static/display-linux-scmux-2026-12-23.txt` | `509a156338c0c1248b2abab9fa739a48` | Linux recovery 无模块 SC/TG 读值 |
| `.../static/android-ftrace-routing2-2026-12-23.txt` | `8e260dacaa63e63a33d06d3ee4d9415c` | MI_OSD→GOP 运行态栈 |
| `.../static/android-ftrace-runtime-2026-12-23.txt` | `16f0deeb971beb02a81669838f23ccfa` | MI_OSD 运行态旁证 |

> **时间相关性警告**：mboot 为 2026-11-17，env 为 2026-12-04，Android GOP/SC dump 为
> 2026-12-22，Linux 12-23 快照为另一轮启动。没有任何证据证明这些快照来自同一次启动。
> 下文的“相同/不同”是**同一轮内**的 Android/Linux 对比；跨轮（如 env 2:0:1:3 与
> 运行态 GOP_MUX）只能作线索，不能做精确因果。

### 1.3 关键函数地址（本报告引用）

| 模块 | 函数/对象 | 地址 | 说明 |
|---|---|---|---|
| mboot | `panel_pre_init` | `0x2743fc70` | 正常/ recovery 都会跑 |
| mboot | 该命令的两条 helper | `0x2743f698`、`0x2743f8ac` | 内部调用 PNL 配置 |
| mboot | **PNL 输出配置候选函数** | **`0x27476f28`** | 含 link-ext 分支、`0x5555/0x555`、调 `0x2753da4c` |
| mboot | PNL 输出配置下发的 wrapper | `0x2753da4c` | 通过命令通道下发，不直接写寄存器 |
| mboot | 被误定位的日志 helper 区间 | `0x27474ac4` 起 | `0x27474b28` 位于该函数内部，不是函数入口 |
| mboot | `MsDrvGOP_Init` | `0x2744f350` | 每路径只初始化一个 GOP |
| mboot | `GOP_SET_MUX` 解析/下发 | `0x2744f4d0..0x2744f63c` | 解析 env，调 `MApi_GOP_GWIN_SetMux` |
| mboot | `HAL_GOP_SetGOPEnable2Mode1` | `0x2750dec8` | 由 `MDrv_*`/`Ioctl_GOP_SetProperty` 链调用，bootlogo 路径不可达 |
| mboot | `MApi_GOP_SetProperty` | `0x274f94a8` | 在本二进制中无直接 `bl` 调用者 |
| xcker | `MI_DISP_IMPL_XC_InitPanel` | `0xfee0`（ARM32） | 薄包装，调 `0xeac8` |
| xcker | PNL 初始化 helper | `0xeac8` | `EnableOverDrive` 内；调用 PNL API |
| xcker | `MI_DISP_IMPL_XC_EnableOverDrive` | `0xe90c` | OutputConfig/ChannelOrder 调用点 |
| xcker | `MI_DISP_IMPL_XC_SetConnect_EX` | `0x2a2b8`（同族） | Mux Create/EnablePath |
| utpa2k | `MHal_PNL_Init_MOD` | `0x338560` | MOD/PNL 寄存器初始化；0x4B0 等写点 |
| utpa2k | `MHal_PNL_VBY1_Hardware_TrainingMode_En` | [T] | 写 `0x1F206580=0xAAE/0xAA6` |
| utpa2k | `MHal_Output_Channel_Order` | `0x327d70` | `USER` 分支写 `0x1F206420..42C` |
| utpa2k | `Hal_SC_mux_set_mainwin_ip_mux` | `0x222b40` | 写 SC1 mux/window |
| utpa2k | `Hal_SC2_mux_set_mainwin_ip_mux` | `0x222f90` | 写 SC2 mux/window |
| utpa2k | `Hal_SC_mux_dispatch` | [T] | 按 source/destination 分派；`w1=0x64,w2=1` → 3/3 |
| utpa2k | `MDrv_XC_OPTEE_IsAnyPipe_Active` | `0x1d6620` | 决定直写还是进 OP-TEE 队列 |
| utpa2k | `MDrv_XC_EnableWindow` / `Hal_SC_enable_window` | [T] | 写 `0x1F264040` |
| utpa2k | `HAL_GOP_SetGOPEnable2SC` | [T]（本轮未重算地址） | 读 GOP_MUX 5 字段，写 `0x1F260018` bit(15-mux) |
| utpa2k | `HAL_GOP_GWIN_SetMUX` | `0x386700` | 5 个 3-bit 字段 |
| utpa2k | `MDrv_GOP_GWIN_OutputColor` | `0x375d5c` | GOP 全局 CTRL0 bit10 |
| utpa2k | `MHal_GOP_GWIN_SetColorMatrix` | `0x38a928` | 窗口 CSC |
| utpa2k | `MHal_GOP_VOP_Path_Sel` | [T] | `0x1F26216C` bits[1:0] |
| utpa2k | `HAL_GOP_SetGOPEnable2Mode1` | `0x386c70` 附近 [T] | `0x1F26216C` bits[4:5]/[6:7]/... |
| Android 内核 | built-in `mstar_fb` | `0xffffff80090dea00` | fb0 probe；窗口更新受 recovery 前缀门控 |
| Linux | `mstar-pnl` | 源码 | 只回放 SC/TG，不碰 0x1F206xxx/0x1F223xxx |
| Linux | `mstar-gflip` | 源码 | 写 GOP 窗口/CSC，当前 `C_CSC=0x000D` |

> mboot 地址按 `VA=0x27400000+(file_offset-0x2400)`；`.asm` 文本地址需再减 `0x2400`。
> 例如 asm `0x27479328` 才是本报告 VA `0x27476f28`。

---

## 2. 实际面板 / TCON 选择与 timing

### 2.1 选择链（在板配置）

```text
env: customer_ini_path=/tvconfig/config/model/Customer_183.ini
     gProject_PID=183
     tcon_type_pmu=CS602 / tcon_type_gamma=CS602
     pmu_path=/vendor/tvconfig/config/tcon/tcon_183/tcon_pmu.bin
     gamma_path=/vendor/tvconfig/config/tcon/tcon_183/tcon_p_gamma.bin
  -> Customer_183.ini [panel]
       m_pPanelName="/vendor/tvconfig/config/panel/ID183_UD_VB1_8LANE_CSOT_URSA.ini"
       TCON_PATH="/vendor/tvconfig/config/tcon/tcon_183/"
  -> ID183_UD_VB1_8LANE_CSOT_URSA.ini
       [TCON_BIN] TCON_FILE="/vendor/tvconfig/config/tcon/TCON183.bin"
       m_pPanelName=ST6451D02-5
```

**确认**：本机实际面板文件是 ID183，TCON 表是 TCON183.bin；ID108/TCON66 是任务给出
的原始路径，不是当前启动链的选择结果。[C]

ID183 与 ID108 的差异（完整 diff 只有以下几项）：

```text
-TCON_FILE = "/vendor/tvconfig/config/tcon/TCON66.bin";
+TCON_FILE = "/vendor/tvconfig/config/tcon/TCON183.bin";
-LDM_ini_path = /vendor/tvconfig/config/ldm_ffalcon/ldm_10x9_65S535D/;
+LDM_ini_path = /system/tclconfig/ldm_ffalcon/ldm_10x9_65S535D/;
```

其余 panel timing、link、URSA、CFD 参数在 ID108 与 ID183 中相同。因此：
**用 ID108 的 timing 来推断面板时序没有数值差异，但实际 TCON 初始化表是 TCON183，
不能把 ID108 的 TCON66 表当作本机数据。**

### 2.2 面板输出参数（ID183 文件）

| 参数 | 值 | 说明 |
|---|---:|---|
| `m_pPanelName` | `ST6451D02-5` | 面板型号 |
| `m_ePanelLinkType` | 10 | ini 注释写 `#LINK_LVDS`；实际由下一项决定为 VBY1 |
| `m_ePanelLinkExtType` | 51 | `LINK_VBY1_10BIT_8LANE` |
| `m_bPanelDualPort` | 1 | 双口 |
| `m_bPanelSwapPort` | 0 | 不交换端口 |
| `m_bPanelDoubleClk` | 1 | 双倍 DCLK |
| `m_bPanelLVDS_TI_MODE` | 0 | 非 TI LVDS 模式 |
| `m_bPanelSwapOdd/Even_*` | 0 | 奇偶通道不交换 |
| `m_ucOutputFormatBitMode` | 0 | `OUTPUT_10BIT_MODE` |
| `m_ucTiBitMode` | 2 | TI 8-bit（LVDS 旧参数，VBY1 分支下参考意义有限） |
| `m_bPanelDoubleClk` / `m_dwPanelDCLK` | 1 / 600 | 2x DCLK 路径 |
| `m_bPanelNoiseDith` | 1 | 噪声抖动 |
| `osdWidth × osdHeight` | 1920 × 1080 | OSD 层分辨率 |
| `mirrorMode/H/V` | 0/0/0 | 不镜像 |
| `m_bPanelDeinterMode` | 0 | 非隔行 |
| `m_ucPanelAspectRatio` | 1 (WIDE) | 宽屏 |

### 2.3 panel timing（ID183）

| 项 | 值 |
|---|---:|
| `m_wPanelWidth` | 3840 |
| `m_wPanelHeight` | 2160 |
| `m_wPanelHTotal` / Max / Min | 4400 / 4500 / 4300 |
| `m_wPanelVTotal` / Max / Min | 2260 / 2360 / 2160 |
| `m_wPanelHStart` | 110 |
| `m_wPanelVStart` | 98 |
| `m_ucPanelHSyncWidth` | 30 |
| `m_ucPanelHSyncBackPorch` | 80 |
| `m_ucPanelVSyncWidth` | 2 |
| `m_ucPanelVBackPorch` | 96 |
| `m_dwPanelDCLK` | 600 |
| `m_dwPanelMaxDCLK` / Min | 610 / 590 |
| `m_bPanelDoubleClk` | 1 |
| `m_ucOutTimingMode` | 2 (`E_PNL_CHG_VTOTAL`) |

`4400×2260×60 ≈ 596.6MHz`，与 `600MHz` 匹配。[C][I]

### 2.4 URSAA / VBY1 侧参数

| 参数 | 值 |
|---|---:|
| `m_PanelBitNums` | 2（10-bit） |
| `m_bTIMode` | 1（VESA） |
| `m_bSwapPol` | 1 |
| `m_bShiftPair` | 1 |
| `m_bSwapPair` | 1 |
| `m_ucSwap` | `0x72` |
| `m_ucSwing` | `0x1F` |

结论：**8-lane、10-bit、VESA、双口、2x DCLK 的 V-by-One 面板**；不是普通 LVDS。
`m_ucSwap=0x72` 是 URSAA 通道交换字段，不等于运行态 `0x1F206420..42C` 的
`0x89AB/0x4567/0x0123/0x00DC`，两者的具体映射尚未闭合。[C][?]

### 2.5 TCON183

- 文件存在，13,799 B，md5 `868062134ef051090959a6da1fb95c4e`。
- 本报告**未解析** TCON183.bin 的字节记录；因此 TCON 表内具体 `VOP_21`/`MOD_4A`/
  panel 输出/时序寄存器写入序列仍是缺口。
- `panel_pre_init` 时 PNL 层可读该表并下发（`MHal_PNL_Init_MOD`、`MDrv_PNL_TCON_*`），
  但表项到物理寄存器的逐条映射未在本报告闭合。

---

## 3. mboot 的 PNL/TCON 初始化

### 3.1 调用路径（在板反汇编复核）

```text
启动命令队列
  panel_pre_init (0x2743fc70)
    ├─ helper 0x2743f698
    │    └─ bl 0x27476f28   (asm 0x27441bf0 -> VA 0x2743f7f0)
    └─ helper 0x2743f8ac
         └─ bl 0x27476f28   (asm 0x27441f44 -> VA 0x2743fb44)
  panel_post_init (正常路径后段，另一命令)
```

`0x27476f28` 的行为（本报告直接复核 asm）：

- 检查传入面板结构的 `[+8] & 0x1e`（link/扩展字段）；
- 对 `==2` 的路径调用 `0x2753da4c(0x5555, 0x555, 0)`；
- 对 `==0x14` 的路径再按 link-ext 分支：
  - `0x33/0x34`（51/52，即本机 51）：调用 `0x2753da4c(0x5555, 0, 0)`；
  - `0x3a/0x3b`（58/59）：调用 `0x2753da4c(0x5555, 0x5555, 0)`；
  - `0x2d/0x30`（45/48）：调用 `0x2753da4c(0x5500, 0, 0)`；
  - `0x2e/0x31`（46/49）与 `0x2f/0x32`（47/50）：调用 `0x2753da4c(0x500, 0, 0)`；
- 这些与参考源码中 `MApi_PNL_MOD_OutputConfig_User(0x5555,0x0055,0)` / 不同 link 类型
  取不同输出配置的机制一致（[S]），但**在板参数组合与参考源码不完全相同**：
  本机 link-ext 51 在在板 mboot 中传的第二参数是 0，而参考源码写 `0x0055`。
  运行态 `0x1F223C04=0x0055` 说明不能把调用实参和寄存器值一一对应；
  `0x2753da4c` 内部如何扩展/除以常量、或后续由谁写入，仍需反汇编该 callee 才能闭合。
  但**结果确认**：mboot 已把输出配置写入，Android/Linux 无模块基线均继承
  `0x1F223C00=0x5555`、`0x1F223C04=0x55`。[B][R]

### 3.2 函数名定位的更正

- 既有文档写“`MsDrv_PNL_Init` 在 `0x27474b28`，内含 `0x5555/0x555`”。
  本报告直接核对：`0x27474b28` 处的指令是 `add r0, pc, r0`，属于从 `0x27474ac4`
  开始的按字节日志 helper（有 `ldrb`、`%02x` 类调用），不是 PNL 初始化函数。
- 在板 mboot 字符串中**没有** `MsDrv_PNL_Init` 这个名字；有
  `MDrv_PNL_Init u32PnlRiuBaseAddr...` 等日志标签。
- 因此，`0x27476f28` 只能称为“PNL 输出配置候选函数/`panel_pre_init` 的 PNL helper”，
  **不能以符号名确认**为 `MsDrv_PNL_Init`。但它的调用点（`panel_pre_init` 的两条 helper）
  和参数/寄存器结果链是确定的。[B][?]

### 3.3 `panel_pre_init` 与 `panel_post_init`

- 正常启动命令表中 `panel_pre_init` 位于 `frcup` 之后、`xc_init` 之前；
  recovery 路径在 `boot_mode_recovery` 中显式跑 `panel_pre_init`。[B/T]
- 正常路径后段有 `panel_post_init`；recovery 没有。该命令的具体寄存器动作在本报告未
  展开；不影响 PNL/TCON 基线共同部分。
- mboot 的 XC/OSD 回调是桩（`0x2744f008/0x2744f010/0x2744f018`），所以 mboot
  不做真实 SC/OSD 合成；它只通过 GOP 直出，PNL 只负责面板输出。[B]

### 3.4 MOD_4A 与 VOP_21

| 项 | 地址/来源 | Android normal | Linux recovery 无模块 | 结论 |
|---|---|---|---:|---|
| `MOD_4A` | `0x1F206494` | `0x0000` | `0x0000` | 相同；bit1=0。**不能作为下半屏差异** |
| `VOP_21` 物理地址 | [?] | — | — | 未闭合 |
| 候选页寄存器 | `0x1F206404` | `0x0FF0` | `0x0FF0` | 相同；bit8=1；**不能仅凭此说 VOP_21[8] 缺失** |

- `m_bPanelDualPort=1` 来自 ini，但 Android 全屏时 `MOD_4A[1]=0`。
- 低层 `MApi_PNL_Init` 的 helper `0x314078/0x314080` 会读 panel private 的 bit5 并调
  `_MAPI_PNL_SetMFTMode`；返回 mode 存到 private `+0x2F6E`。[T]
- link-ext 51 的主路径落在 `0x3392d4`，若 `[private+0xc]==0xf00` 会写
  `0x1F2064B0=0x22`，再回 `0x338984`；该路径不写 `MOD_4A`。[T]
- 实测 `0x1F2064B0=0x0D` 而不是 `0x22`，说明该条件分支在实际启动中未按预期成立，
  或其值被后续覆盖；在板代码中没有直接写 `0x0D` 的常数点。此项目前仍是“PNL 内部
  状态/初始化序列未闭合”，**不是已证实的下半屏原因**。[T][?]
- 结论：**MFT mode / dual-port 的最终硬件落点尚未确定；任何“Linux 漏了 MOD_4A[1]
  或 VOP_21[8]”的说法目前都不能作为最终结论。**

### 3.5 通道顺序（Channel Order）

- mboot 的 PNL 输出配置/后续 PNL 初始化会把通道顺序寄存器写成
  `0x1F206420..42C`；Android 运行态与 Linux 无模块 recovery 均为
  `0x89AB/0x4567/0x0123/0x00DC`。[R]
- Android `xcker` 的 `EnableOverDrive` 在 `[panel_ctx+153]==1` 时取
  `[+160]/[+158]/[+156]/[+154]` 作为四个参数，调
  `MApi_PNL_MOD_OutputChannelOrder`，走 `MHal_Output_Channel_Order` 的 **USER 分支**，
  直接写 `0x1F206420/424/428/42C`。[V]
- 因为 Linux 无模块基线已经相同，所以**当前下半屏不是“Linux 没有写 channel order”**；
  它最多说明 Android 用户态与 bootloader 都收敛到同一组值。channel order 的
  `m_ucSwap=0x72` ↔ 四个寄存器的精确关系仍可后续核对，但不影响当前差异结论。

---

## 4. Android 侧 xcker / utpa2k 的 PNL/TCON/SC 路由

### 4.1 xcker 的输出/面板初始化

xcker 是 Android 侧 `MI_DISP` 面板初始化的薄层，主要链路（[V]/[T]）：

```text
MI_DISP_IMPL_XC_InitPanel (0xfee0)
  -> helper 0xeac8 / EnableOverDrive (0xe90c)
     -> MApi_PNL_MOD_OutputConfig_User
     -> MApi_PNL_MOD_OutputChannelOrder
     -> MApi_PNL_Init_Ex / Init_MISC / SetFilePath / SetLPLLTypeExt / SetPanelTiming
MI_DISP_IMPL_XC_SetConnect_EX
  -> Mux Create / EnablePath -> Hal_SC_mux_set_mainwin_ip_mux
MI_DISP_IMPL_XC_SetWin_EX / EnableWindow_EX
  -> window enable / SC window
MI_DISP_IMPL_XC_Init_EX / Init2_EX
  -> MApi_XC_EX_Mux_Init
```

- `MI_DISP_IMPL_XC_InitPanel` 是 0x30 字节的薄包装，真正 PNL 初始化在无符号 helper
  `0xeac8`；`Init_EX`/`Init2_EX` 也调用它。[T]
- `EnableOverDrive` 走 `MApi_PNL_MOD_OutputConfig_User`/`OutputChannelOrder` 的 USER
  分支；其中 OUTPUT config 的实参来自 panel 结构，当前运行值最终与 bootloader 相同。
- xcker 的 `SetWin_EX`/`EnableWindow_EX` 调 `MDrv_XC_EnableWindow`/相关 EX API；
  `SetConnect_EX` 调 Mux Create/EnablePath。[T]

### 4.2 PNL/TCON 的 utpa2k 实现边界

- `MHal_PNL_TCON_Init` 在 M7642 的 utpa2k 中基本是直接返回的空实现；TCON 初始化
  通过表驱动/`MDrv_PNL_TCON_*` 间接发生。[T]
- `MHal_PNL_Init_MOD`（0x338560）负责 MOD 寄存器页（基址 `0x1F206400`）的初始化；
  `MHal_PNL_Haps_Patch` 等对 `0x1F2064B0` 另有写点。[T]
- `MHal_PNL_VBY1_Handshake`/`Hardware_TrainingMode_En` 做 VBY1 训练/握手，操作
  `0x1F206400..0x1F2065xx` 页；`0x1F206580` 运行值为 `0x0AAE`（另一训练值可能为
  `0x0AA6`）。[T][R]
- `MDrv_PNL_Init`/`MApi_PNL_Init_U2` 会按 `m_bPanelDualPort` 计算 MFT mode，但
  结果存于 private `+0x2F6E`；其硬件落点未闭合（见 §3.4）。[T]

### 4.3 SC/XC mux / window / enable 写入者

| 功能 | 写入函数（utpa2k） | 寄存器 | 位域 | 说明 |
|---|---|---|---|---|
| SC1 主窗口 mux | `MDrv_XC_Mux_SetMainWin_IPMux`/`Hal_SC_mux_set_mainwin_ip_mux` (0x222b40) | `0x1F201754` | `bits[5:2]` = mux | 运行态 mux=3 |
| SC1 主窗口 window | 同上 | `0x1F205C04` | `bits[7:4]` = window | 运行态 window=3 |
| SC2 主窗口 mux | `Hal_SC2_mux_set_mainwin_ip_mux` (0x222f90) | `0x1F201594` | `bits[5:2]` = mux | 运行态 0x21 |
| SC2 主窗口 window | 同上 | `0x1F205D84` | `bits[7:4]` = window | 运行态 0 |
| SC 窗口 enable | `Hal_SC_enable_window` / `MDrv_XC_EnableWindow` | `0x1F264040` | enable/窗口基址 | Android 0x2C01 / Linux 0x2001 |
| GOP_MUX | `HAL_GOP_GWIN_SetMUX` | `0x1F2405F8` | 5 × 3-bit | Android 0x81 / Linux 0x42 |
| OSD enable | `HAL_GOP_SetGOPEnable2SC` | `0x1F260018` | bit(15-mux) | Android 0xF800 / Linux recovery 0xD800 |
| GOP→SC enable | `Ioctl_GOP_Init` 内部 | 同上 | 读 GOP_MUX 字段 | 由 GOP init 路径调用 |

`Hal_SC_mux_set_mainwin_ip_mux` 的行为（[V]/[T]）：

```text
if (MDrv_XC_OPTEE_IsAnyPipe_Active()) {
    将 0x1F205C04 的 RMW 描述符写入 OP-TEE 命令块，延迟提交；
} else {
    直接写 0x1F201754（mux）和 0x1F205C04（window）；
}
```

**mux 位不在 OP-TEE 队列中，始终直接写；队列只覆盖 window 字节。**

### 4.4 SC1 运行态 0x0C / 0x0630 的来源

- 运行态 ftrace 已抓到：
  `mi_disp_SetFreeze → MI_DISP_ApplySetting → MI_DISP_IMPL_XC_SetConnect_EX →
  Mux_CreatePath_U2 → Hal_SC_mux_set_mainwin_ip_mux`。[T][R]
- `Hal_SC_mux_dispatch` 内只有 `w1(source)=0x64, w2(dest)=1` 的分支
  调用 `Hal_SC_mux_set_mainwin_ip_mux(3,3)`，与实测 `0x1F201754` 的
  `bits[5:2]=3`、`0x1F205C04` 的 `bits[7:4]=3` 一致。[T]
- source 0x64 来自 xcker 的 input-source→port 表/`board.ini [BOARD_INPUT_MUX_TABLE]`
  中的 DTV/Storage/KTV/JPEG 项（`PORT0=100=0x64`）。因此这条 **SC1 mainwin**
  路由是主视频输入，不是 GOP/OSD overlay 的专用路由。[T]
- 这留下一个关键空白：**GOP/OSD 经过哪条 SC mux 进入面板，尚未从运行态追踪到。**
  不能把 0x0C/0x0630 直接当作“GOP OSD 输出路由”，也不能因为它与 Android 不同就
  断言它就是下半屏根因。

### 4.5 SC1/SC2 与 OP-TEE pipe

- SC2 mux/window 在 Android normal 与 Linux 基线中相同（0x21/0）。SC2 不是当前可见差异。
- `MDrv_XC_OPTEE_IsAnyPipe_Active` 读取 private 两个 pipe active 字节。
  `xcker`/`mik` 均无 OPTEE 符号；只有通过 OP-TEE control 启动 secure pipe 的客户端
  （安全视频/DRM 等）才可能置位。[V][T]
- 普通 UI 上该标志**静态上很可能为 0**，因此 mux/window 走“直接写”分支；
  运行态字节未读，列为动态验证项。
- 即使 active=1，队列只延迟 SC window 的 RMW；mux 仍直写。故“只写 SC mux/window
  没有变化”不能归因于没走 OP-TEE 队列。

### 4.6 GOP→SC→PNL 路由（能确认与不能确认）

能确认的部分：

```text
MI_OSD LayerCreate/WindowCreate（mik）
  -> GOP index 由 layer config[0] 决定
  -> MApi_GOP_GWIN_SwitchGOP / SetMux
  -> GOP_MUX 0x1F2405F8（5×3-bit）
  -> Ioctl_GOP_Init -> HAL_GOP_SetGOPEnable2SC
  -> OSD enable 0x1F260018 bits(15-mux)
  -> GOP0 window0 0x1F240600...
       W_CTRL0=0x4051（enable+format5+blend）
       RBLK=0x30244000（快照，动态）
       HEND/VEND=0x780/0x438，PITCH=0x780，SIZE=0x7E9000
  -> SC（SC1/SC2）— 中间映射未闭合
  -> PNL/TCON（0x1F206xxx / 0x1F223xxx）
  -> VBY1 8-lane 10-bit / 2-port / 3840×2160 面板
```

不能确认的部分：

1. GOP OSD 输出到 SC1/SC2 的哪一路 mux（SC1 mainwin 已证明是 source 0x64 的主视频，
   不是 OSD 专用）。
2. SC 的 OSD/背景/第二窗口路径是否真的存在独立 mux；`0x1F201594=0x21` 在两边相同。
3. TCON183 表、MFT mode、dual-port 的第二输出通道是否由 `MOD_4A` 或其它寄存器控制。
4. `0x1F260018` 的 bit 语义是否就是每 mux/gop 的 OSD enable（静态链支持，但完整
   枚举未做）。

因此，“从 layer/window 到面板的全链路寄存器/功能块”在 GOP 侧已比较完整，
在 **SC 输入选择到 PNL/TCON 第二输出通道** 这一段仍有实质缺口。

---

## 5. 运行态寄存器对照：Android normal ↔ Linux recovery 无模块

以下为 **12-23 同轮**快照的对比（除非另注）。`Linux no-modules` 指没有加载
`mstar-pnl`/`mstar-gflip`/`mstar-fcie` 的 recovery 启动。

### 5.1 PNL/TCON/输出配置（全部相同）

| 寄存器 | Android normal | Linux recovery 无模块 | 结论 |
|---|---:|---:|---|
| `0x1F206000` | `0x0007` | `0x0007` | 同；TCON/PNL sub-bank selector 候选 |
| `0x1F206400` | `0x0000` | `0x0000` | 同 |
| `0x1F206404` | `0x0FF0` | `0x0FF0` | 同；VOP_21 候选位 bit8=1 |
| `0x1F206420` | `0x89AB` | `0x89AB` | 同；通道顺序 |
| `0x1F206424` | `0x4567` | `0x4567` | 同 |
| `0x1F206428` | `0x0123` | `0x0123` | 同 |
| `0x1F20642C` | `0x00DC` | `0x00DC` | 同 |
| `0x1F206480` | `0x4005` | `0x4005` | 同 |
| `0x1F206488` | `0x0F00` | `0x0F00` | 同 |
| `0x1F206494`（MOD_4A） | `0x0000` | `0x0000` | 同；bit1=0 |
| `0x1F206498` | `0x0F00` | `0x0F00` | 同 |
| `0x1F2064B0` | `0x000D` | `0x000D` | 同 |
| `0x1F2064D0` | `0x8800` | `0x8800` | 同 |
| `0x1F206580` | `0x0AAE` | `0x0AAE` | 同；VBY1 training |
| `0x1F206588` | `0x8000` | `0x8000` | 同 |
| `0x1F223C00` | `0x5555` | `0x5555` | 同；PNL output config |
| `0x1F223C04` | `0x0055` | `0x0055` | 同 |
| `0x1F223D1C` | `0x0900` | `0x0900` | 同 |
| `0x1F223CE0` | `0x001F` | `0x001F` | 同 |

原始：[`display-android-pnl-2026-12-23.txt`](../static/display-android-pnl-2026-12-23.txt)（实际文件见 §1.2）、
[`display-linux-pnl-2026-12-23.txt`](../static/display-linux-pnl-2026-12-23.txt)。
结论：**这 19 个 PNL/TCON/output 寄存器无差异；下半屏不在这些基线值。**

> 限制：只覆盖 PNL 页的一小部分。整个 `0x1F206xxx`/`0x1F223xxx` 页并非全量 dump；
> TCON183 内部表、VBY1 链路状态、DCLK/LPLL 配置未全量验证。但这些页在 Linux
> 无模块路径中未被 `mstar-pnl`（只回放 SC/TG）改写，且 `mstar-gflip` 也不碰这些页，
> 所以交接后的差异更可能在 SC/GOP/时序侧（见 §5.2）。

### 5.2 SC/TG/OSD/GOP 差异

| 寄存器 | Android normal | Linux recovery 无模块 | Linux normal p8（旧快照） | 判定 |
|---|---:|---:|---:|---|
| `0x1F201754`（SC1 mainwin mux） | `0x000C` | `0x0000` | `0x0000` | Linux 两个基线相同 → **Android 特有** |
| `0x1F205C04`（SC1 mainwin window） | `0x0630` | `0x0000` | `0x0000` | 同上 |
| `0x1F201594`（SC2 mux） | `0x0021` | `0x0021` | `0x0021` | **三方相同** |
| `0x1F205D84`（SC2 window） | `0x0000` | `0x0000` | `0x0000` | **三方相同** |
| `0x1F264040`（SC window enable/base） | `0x2C01` | `0x2001` | `0x2001` | Linux 两个基线相同 → **Android 特有** |
| `0x1F260018`（OSD enable） | `0xF800` | `0xD800` | `0xA000` | **随 boot 路径变化**（至少部分）；不能直接归因 xcker |
| `0x1F2405F8`（GOP_MUX） | `0x0081` | `0x0042` | `0x0042` | Linux 两个基线相同 → **Android 特有** |
| `0x1F26216C`（VOP path/Mode1） | `0x00C2` | `0x0002` | `0x0002` | Linux 两个基线相同；低 2 位相同，`0xC0` 为 Android 特有 |
| `0x1F262010/14/18/1C` | `0xA8/0xFA7/0x27/0x896` | 未在 12-23 全采 | 旧快照 `0xA8/0xFA7/0x27/0x896`（其中另一旧 Linux 快照 `0x1F262014=0x0001`） | 有无差异需同拍确认；`0x1F262014` 曾出现 0x0001 vs 0x0FA7 |

（“Linux normal p8”旧快照来自 2026-12-22 的 `normal-sc-dump.txt`；它不是 12-23 同轮，
且可能带有不同的模块加载/测试状态，仅用于区分 GOP0/GOP2 路径的影响。）

**关键判定**：

1. **可以归为“Android 启动后建立”的差异**：SC1 mux/window、SC window `0x0C00` 位、
   GOP_MUX `0x81`、Mode1 `0xC0`。它们在 Linux normal（GOP2）和 recovery（GOP0）
   两个基线中都保持 0x0000/0x2001/0x42/0x02，说明不是单纯 bootloader GOP 选择造成。
2. **至少部分来自 boot 路径的差异**：`0x1F260018` OSD enable（Linux normal `0xA000`、
   recovery `0xD800`）。Android `0xF800` 是第三个值，说明 Android 侧也有额外置位；
   不能用 `0xF800 vs 0xD800` 直接给 xcker 定罪。
3. **未确认**：`0x1F262014` 等 TG timing 值在不同快照中出现 0x0001/0xFA7，可能来自
   测试状态或 boot 路径；没有同轮全量数据。
4. **PNL/TCON 无差异** → 仍指向 SC/TG/GOP 的 Android 输出路由和初始化序列，
   而非面板输出配置本身。

---

## 6. 颜色 / CSC / OutputColor / Mode1

### 6.1 GOP 全局 OutputColor（bit10）

- 寄存器：GOP 全局控制字（GOP0 `0x1F240400`、GOP1 `0x1F240A00`、GOP2 `0x1F241000`）。
- 写函数：`MDrv_GOP_GWIN_OutputColor`（utpa2k `0x375d5c`）→ `HAL_GOP_Write16Reg`，
  对 GOP 实例的全局控制字 bit10（mask `0x400`）置/清。
- 语义：GOP 输出颜色空间（RGB/YUV），与 window CSC 的 bit4 是两条独立路径。
- 运行态（Android）：
  - GOP0 `0x1F240400=0x4018` → bit10=0
  - GOP1 `0x1F240A00=0xC008` → bit10=0
  - GOP2 `0x1F241000=0xC018` → bit10=0
- 当前 Linux `mstar-gflip` 初始化也清 bit10（`OutputColor(RGB)`）。
- 结论：**三实例输出均为 RGB；Android/Linux 无已知差异，不是下半屏原因。**

### 6.2 Window CSC / per-GOP CSC

- 控制字地址：GOP0 `0x1F240880`，GOP1 `0x1F240E80`，GOP2 `0x1F241480`。
- Android 运行态：`0x30 / 0x30 / 0x0D`。
- 当前 Linux `mstar-gflip_show`：对所有实例写 `C_CSC=0x000D`（全 mask）。
  若使用 DT `gop-instance=0`，会把 GOP0 的 `0x30` 改成 `0x0D`。
- 已知 vendor 路径：
  - `MHal_GOP_GWIN_SetColorMatrix` 有两条完整 CSC 表路径，控制字分别为
    `0x001D` 和 `0xE010`；其它分支只以 mask `0x10` 清 bit4。[T]
  - built-in `mstar_fb` 的 `_fb_gwin_update` 固定 `clrType=7`，若执行，只走
    fmt7/清 bit4 路径。[K]
  - 没有一条已识别路径直接产生 `0x30`。
- 结论：
  - **运行态事实确认**：GOP0/1=0x30、GOP2=0x0D。
  - **写者未确认**：0x30 更可能是 bootloader 初值或未取得的用户态/raw ioctl 路径，
    不是当前已知 `SetColorMatrix` 常量路径的结果；这仍是开放问题。
  - CSC 是颜色/输入格式控制，不是扫描几何；**不能仅凭 CSC 差异断言下半屏原因**。
  - 但它是移植时确定存在的差异，需在目标 A 对齐（保留/显式写 0x30 或清 bit4 后的
    0x20，取决于最终语义），不要照抄 `0x000D`。

### 6.3 Mode1 / VOP path（不是 CSC，但属于 GOP 输出使能）

`0x1F26216C`（逻辑 ID `0x102fb6`）有两种写者层：

| 位 | 写者 | 语义 | Android | Linux |
|---|---|---:|---:|
| `bits[1:0]` | `MHal_GOP_VOP_Path_Sel` | VOP path | 2 | 2 |
| `bits[4:5]` / `[6:7]` / `[8:9]` / `[12:13]` / `[14:15]` | `HAL_GOP_SetGOPEnable2Mode1` | Mode1 enable 类状态 | `0xC0`（组 bits[6:7]） | 0 |
| 整字 | `HAL_GOP_PowerState` mode2 | STR restore（只搬旧值） | 可能 | 可能 |

- Android `0xC2`，Linux normal/recovery `0x02`。**低 2 位完全一致**；差异为 `0xC0`。
- `MDrv_GOP_SetGOPEnable2Mode1` 的唯一调用点是 `Ioctl_GOP_SetProperty` 的 property 0x0A
  分支（utpa2k `0x35ba3c`）；`MApi_GOP_SetProperty` 在 mboot 无直接 `bl`，在已查的
  built-in 内核/用户态库中也未找到启动期调用者。[V][K][U][T]
- mboot 的 `HAL_GOP_SetGOPEnable2Mode1` 只有 `MDrv_*`/property 链可达；bootlogo 路径
  不调用它。[B]
- Linux normal（GOP2）与 recovery（GOP0）均为 0x02，而 Android normal 为 0xC2，
  强化了“**0xC0 是 Android 交接后写入/恢复**”的判断；但 PowerState 只搬运旧值，
  不能制造 0xC0，因此仍需找到 Android 侧实际调用者或 bootloader 之后的 raw 写。
- 结论：**0xC2 的 `0xC0` 是真实的 Android-only 差异，写者未确认；与 CSC 无关，不是
  颜色路径，但可能属于 GOP 输出/使能路由。**

### 6.4 通道顺序与颜色矩阵小结

- 通道顺序 `0x1F206420..42C` 两边相同，**不是颜色/通道差异**。
- OutputColor bit10 三实例为 0，**不是差异**。
- CSC per-GOP 0x30 vs 0x0D 是 **源码级确认的 Linux 可能覆盖**，但运行态捕获是在
  未加载 Linux 显示模块的基线上做的；加载 `mstar-gflip` 后的实际值未被同轮捕获。
- 结论：**颜色路径没有已证实的下半屏根因**；CSC 写者和 `0x30` 语义仍是未闭合项。

---

## 7. 面板下半屏：已排除项与仍存项

### 7.1 已排除（有在板静态/运行态或既有实验支持）

| 候选 | 依据 | 判定 |
|---|---|---|
| PNL/TCON 的 19 个基线寄存器（MOD_4A、0x4B0、VBY1 training、0x5555/0x55 等） | Android 与 Linux 无模块 recovery 完全相同 | **排除** |
| 通道顺序 `0x1F206420..42C` | 两边相同 `0x89AB/.../0x00DC` | **排除** |
| GOP 全局 OutputColor bit10 | Android 三 GOP 均 0；Linux 驱动清 bit10 | **排除** |
| SC2 mux/window | Android 与 Linux 均 `0x21/0` | **排除** |
| OP-TEE 命令队列作为普通 UI 的必要条件 | xcker/mik 无 OPTEE 符号；active=0 时直写；mux 从不入队 | **基本排除（动态 active 字节待读）** |
| MIU dual / dual framebuffer；DualAID | utpa2k 中 MIU dual/dual FB 为空实现；DualAID 是 420/GE 路径 | **排除（不相关）** |
| VOP path 低 2 位 | 两边均为 2 | **排除** |
| 只把 Android 的 SC1 mux/window 直接写入 | 既有实验无可见变化/仅粉红竖条，非全屏 | **单独不够；不是充分条件** |
| GOP2/GOP0 window 地址/alpha/blending 的单项调整 | 既有多次实验未修复 | **单项已排除（转引）** |
| built-in `mstar_fb` 的 recovery-only 窗口 | normal 下 `pan_display` 前缀门控不命中 | **不是 normal 可见窗口写者** |
| `mstar-pnl` 覆盖 PNL/TCON 页 | 表只写 `0x1F201xxx`/`0x1F260xxx-0x1F267xxx` | **不是差异来源** |

> “既有实验”是 12-22/23 的动态测试（用户可见结果、DIP capture 等），不在本轮静态复测
> 范围内；这里作为候选筛选的辅助证据，转引 [T/R]。

### 7.2 仍存候选（按当前证据强度）

1. **SC1 输出/窗口使能的整套 Android 路由**：SC1 mux/window 0x0C/0x0630、
   SC window `0x2C01` 的 `0x0C00` 位，加上其相关的 TG timing 页；已有回放只出
   右侧粉红竖条，说明需要整套几何/时序而非单个寄存器。
2. **GOP→SC OSD 路由未闭合**：目前追踪到的是 source 0x64 的主视频 mainwin，
   不是 GOP/OSD；GOP OSD 走哪条 SC 输入/窗口、是否走 SC2/第二通道，未验证。
3. **GOP_MUX / OSD enable 的 Android 侧多 GOP 初始化**：Android `0x81` + `0xF800`
   （多 GOP init）与 Linux `0x42` + `0xD800/0xA000` 的差异；OSD enable 还受 boot 路径
   影响，需同拍、逐 GOP 分解。
4. **Mode1 `0xC0`**：Android-only，写者未定；可能需要 `HAL_GOP_SetGOPEnable2Mode1`
   或 PowerState/raw ioctl；当前无调用者证据。
5. **per-GOP CSC `0x30`**：运行态确认，写者未定；虽属颜色，但若它同时影响
   GMUX/格式判定，不能完全排除；至少是移植必须对齐项。
6. **TCON183/VOP_21/MFT/dual-port/第二通道**：PANEL 19 项相同不代表 TCON183 表、
   MFT mode 最终写入、第二端口使能/训练完全一致；`MOD_4A[1]=0` 说明不是该位，
   但 `VOP_21` 物理地址未定、MFT mode 硬件落点未定、双口通道是否都由 SC 供数未证明。
7. **VBY1 link 训练/链路状态**：只采了 `0x1F206580/588` 两个值；完整训练完成标志、
   第二 lane 状态未知。
8. **可见 GOP 窗口的动态 buffer 与写者归属**：`0x30244000` 只是快照，历史有
   `0x2F100000`；GFLIP vs MI_OSD/其它未定。若第二帧/第二 half 的 buffer 未正确
   翻转，可能产生局部条纹。
9. **TG timing 页未全量同拍**：`0x1F262014` 在不同 Linux 快照有 `0x0001` 与
   `0x0FA7`，可能来自测试/模块状态，需要同拍全页 diff。
10. **SC1/SC2 时钟/复位/输出使能**：0x1F2017xx 等时钟寄存器未在 12-23 全量对比。

### 7.3 关于“下半屏”的一个机制性提醒

- 面板是 3840×2160、VBY1 8-lane、双口；GOP0 window 是 1920×1080（pitch 1920），
  说明系统至少经过 2× 放大和可能的双口拆分。
- 若双口按上下/左右拆分，只有一路输出时确实会表现为“半屏”；但当前没有证据证明
  本机的双口拆分方向或第二路数据源。**不能仅凭 `m_bPanelDualPort=1` 和半屏现象
  就把原因归到双口位**，因为 Android 全屏时 `MOD_4A[1]=0`、PANEL 19 项与 Linux
  完全相同。
- 更值得优先验证的是：**SC 输出窗口/时序是否把完整的 3840×2160（或两个半幅）送到
  TCON**，以及 TCON183 表是否启用了正确的 lane/port 映射。

---

## 8. 面板/TCON/SC 的内存映射

### 8.1 MMIO / 寄存器窗口

| 区域/对象 | 物理地址范围（观测/推算） | 说明 |
|---|---|---|
| RIU 总窗口 | `0x1F200000..0x1F27FFFF`（`mstar-pnl` 映射 span `0x80000`） | GOP/SC/PNL/XC 均在 RIU 窗口内 |
| SC mux 页 | `0x1F201500..0x1F2017FF` | SC1 `0x1F201754`；SC2 `0x1F201594`；XC clk `0x1F20174C/760` 等 |
| SC window 页 | `0x1F205C00..0x1F205DFF` | SC1 `0x1F205C04`；SC2 `0x1F205D84` |
| PNL/TCON 页 | `0x1F206000..0x1F2065FF` | `0x1F206000` 选择/索引候选；`MOD_4A=0x1F206494`；channel order `0x1F206420..42C`；VBY1 training `0x1F206580/588`；`0x1F2064B0` 等 |
| PNL output config 页 | `0x1F223C00..0x1F223DFF` | `0x1F223C00/04=0x5555/0x55`；`0x1F223D1C`、`0x1F223CE0` |
| GOP0 | `0x1F240400..0x1F2405FF` | global `0x1F240400`；GOP_MUX `0x1F2405F8`；HS_PIPE `0x1F24043C` |
| GOP0 win0 | `0x1F240600..0x1F24067F` | CTRL0 `+0x00`、RBLK `+0x04/06`、HEND `+0x14`、VEND `+0x20`、PITCH `+0x24`、ALPHA `+0x28`、SIZE `+0x40/44` |
| GOP0 win1 | `0x1F240680..0x1F2406FF` | 运行态 CTRL0=0x60（disabled） |
| GOP0 CSC | `0x1F240800..0x1F2408FF` | 矩阵起点 `0x800`，控制字 `0x1F240880` |
| GOP1 | `0x1F240A00..0x1F240FFF` | global `0x1F240A00`；win0 `0x1F240C00`；CSC `0x1F240E80` |
| GOP2 | `0x1F241000..0x1F2415FF` | global `0x1F241000`；win0 `0x1F241200`；CSC `0x1F241480` |
| SC/TG/OSD 页 | `0x1F260000..0x1F267FFF` | OSD enable `0x1F260018`；XC timing `0x1F262010..1C`；VOP/Mode1 `0x1F26216C`；SC window enable `0x1F264040`；GOP2CLK `0x1F201704` |

窗口/GOP/CSC 的步距：

```text
GOP 实例 stride     0x600（GOP0 0x1F240400 → GOP1 0x1F240A00 → GOP2 0x1F241000）
GOP window stride   0x80（0x20 个 16-bit 寄存器）
GOP 子 bank         global / window / CSC 间隔 0x200
GOP CSC 控制字      CSC 矩阵起点 + 0x80
```

以上地址来自在板运行态 dump 和/或既有 `mstar-gflip` 寻址公式；`0x1F200000` RIU 基址
由 mboot 立即数、Android `IsInit` 读址和运行态 probe 三方一致。[B][K][R]

### 8.2 保留 RAM / 缓冲区（地址、大小、对齐）

| 区域 | 地址 | 大小 | 对齐/来源 | 用途 |
|---|---:|---:|---:|---|
| `MI_AN_HWC_GOP_BUF` | `0x28F3A000` | `0x1800000` (24MiB) | `0x1000` MMAP | HWC GOP buffer |
| `MI_GOP_REGDMA_BASE` | `0x24010000` | `0x2000` | `0x4000` MMAP | GOP RegDMA |
| `MI_BOOTLOGO_BUF` | `0x24E00000` | `0x1000000` (16MiB) | `0x1000` | bootlogo 目标/源缓冲 |
| `MI_GOP_GWIN_RB` | `0x2D100000` | `0x1000000` (16MiB) | `0x1000` | GOP 回退/RB |
| `MI_AN_RECOVERY_BUF` | `0x2D100000` | `0x2000000` (32MiB) | `0x1000` | **完整覆盖** `MI_GOP_GWIN_RB` + `MI_LINUX_FBDEV_BUF` |
| `MI_LINUX_FBDEV_BUF` | `0x2E100000` | `0x1000000` (16MiB) | `0x1000` | Linux fbdev buffer |
| `MI_AN_FBDEV_GOP_BUF` | `0x2F100000` | `0x1E00000` (30MiB) | `0x10000` | 可见 GOP 窗口的动态 buffer 所在池；快照 `0x30244000` |
| fb0 窗口 | `0x2D100000` | `0x7E9000` (1920×1080×4) | `recovery_fbaddr` | built-in `mstar_fb` fix.smem_start |
| 可见 GOP0 win0 RBLK | `0x30244000`（本次）；`0x2F100000`（历史） | `0x7E9000` | 32B 对齐 | **逐帧/逐次可变，不可硬编码** |
| bootlogo 源 | `0x24E00000` / `MI_BOOTLOGO_BUF` | `0x1000000` | `0x1000` | GOP2 bootlogo（正常路径） |
| vendor FBDEV0 mmap | `0x16C` → `directfb_frame1` | 动态，最大 `0x1200000` | DTB/mik | `[FBDEV0]` 1280×720/format8 |
| `MI_MBOOT_MEM_USAGE` | `0x07400000` | `0x2400000` | env | mboot 内存使用区 |
| `MI_MENULOAD_BUF` | `0x23FB8000` | `0x20000` | env | menu load |
| `MI_DISP_AUTO_DOWNLOAD` | `0x25E0C000` | `0x32E000` | env | display auto download |
| `MI_DISPOUT_DEMURA` | `0x2C93C000` | `0x300000` | env | demura |
| `MI_DISP_FRC_R2` | `0x31D03000` | `0x500000` | env | FRC |
| `MI_VE_FRAME_BUF` | `0x24A39000` | `0x260000` | env | VE frame |
| `MI_CM4_VOICE` | `0x30F00000` | `0x200000` | env | CM4 voice |

注意：

- `0x2D100000` 实际是 1MiB 对齐，但 MMAP 配置仅要求 `0x1000`；不要把 1MiB 当作配置要求。
- `MI_AN_RECOVERY_BUF` 不是“覆盖前部”，而是从 `0x2D100000` 到 `0x2F100000` 的完整
  32MiB，完整覆盖 `MI_GOP_GWIN_RB` 和 `MI_LINUX_FBDEV_BUF`。
- 可见窗口地址 `0x30244000` 是运行态快照；既有记录出现 `0x2F100000` 且明确“逐帧变化”。
- 面板/SC/TCON 没有发现独立的固定 RAM 缓冲；TCON183.bin 作为 tvconfig 文件存在
  （13,799 B），但**没有证据给出它被加载到哪个物理内存/内部 SRAM**。
- Android normal 的 reserved-memory 未确认：提供的 DTB 是 Linux recovery DTB
  （`root=/dev/ram0`、128MB memory），不能用来证明 Android normal 的保留区。

### 8.3 env/bootargs/DTB 中的相关地址

在板 env（12-04 快照）：

```text
bootargs=... delaylogo=true ... GOPDst=3 ... MIRROR=0 ...
         tcon_type_pmu=CS602 tcon_type_gamma=CS602 ...
         pmu_path=/vendor/tvconfig/config/tcon/tcon_183/tcon_pmu.bin
         gamma_path=/vendor/tvconfig/config/tcon/tcon_183/tcon_p_gamma.bin
         tcon_type_extend=ST6451D02-5 ...
         customer_ini_path=/tvconfig/config/model/Customer_183.ini
         recovery_fbaddr=0x2D100000
         LX_MEM=0x21600000 LX_MEM2=0x54400000,0x49600000
         LX_MEM3=0x180000000,0x40000000
         total_memory=3145728
bootlogo_gopidx=2
GOP_SET_MUX=2:0:1:3
MI_BOOTLOGO_BUF_ADR=0x24E00000 MI_BOOTLOGO_BUF_LEN=0x1000000
MI_GOP_GWIN_RB_ADR=0x2D100000 MI_GOP_GWIN_RB_LEN=0x1000000
MI_AN_RECOVERY_BUF_ADR=0x2D100000 MI_AN_RECOVERY_BUF_LEN=0x2000000
MI_GOP_GWIN_RB_ADR=0x2D100000
MI_MBOOT_MEM_USAGE_ADR=0x07400000 MI_MBOOT_MEM_USAGE_LEN=0x2400000
```

- `recovery_fbaddr=0x2D100000` 来自 mboot `syncMmap2bootargs` 对
  `MI_AN_RECOVERY_BUF_ADR` 的派生写入，不是 Android cmdline 独立来源。[B/T]
- `GOPDst=3`、`MIRROR=0` 由 Android/Linux 消费；mboot 自身不读它们（mboot 用
  misc 的 mirror 和内部 GOPDst）。[B]
- `LX_MEM` 分段说明 Linux 内存布局与 0x2D100000/0x2F100000/0x30244000 区域存在重叠
  风险；Linux 侧必须显式保留，不能用默认 `size` 覆盖。Android normal 的保留未确认。
- 提供的 `dtb.img` 为 Linux recovery DTB；其 `memory@20200000` 仅 128MB、
  `chosen/bootargs=root=/dev/ram0 ...`；`directfb_frame0/1` 有最大 size 记录。
  不能作为 Android normal DTB 或 Android reserved-memory 证据。

---

## 9. 已确认 / 推断 / 未确认（汇总）

### 9.1 已确认

1. 实际面板文件为 `ID183_UD_VB1_8LANE_CSOT_URSA.ini`，TCON 为 `TCON183.bin`；
   不是 ID108/TCON66。[C]
2. 面板是 3840×2160、VBY1 8-lane 10-bit、VESA、双口、2x DCLK；timing 见 §2.3。[C]
3. mboot `panel_pre_init` 的 helper 调 `0x27476f28`，执行 PNL 输出配置；
   运行结果 `0x1F223C00/04=0x5555/0x55` 在 Android/Linux 无模块基线一致。[B][R]
4. `0x27474b28` 不是 PNL 初始化函数入口；该地址在日志 helper 内。本报告不采用
   “`MsDrv_PNL_Init=0x27474b28`”这一既有定位。[B]
5. PNL/TCON 19 个对照寄存器（含 MOD_4A、0x4B0、VBY1 training）Android normal 与
   Linux recovery 无模块完全相同。[R]
6. `m_bPanelDualPort=1` 但运行态 `MOD_4A[1]=0`；Android 全屏不依赖该位。[R][C]
7. 通道顺序 `0x89AB/0x4567/0x0123/0x00DC` 两边相同；Android xcker USER 路径写同值。[R][V]
8. SC1 mux/window 0x0C/0x0630 是 Android 特有价值（Linux 两个基线都是 0/0）；
   SC2 相同（0x21/0）；SC window 0x2C01 vs 0x2001；GOP_MUX 0x81 vs 0x42；
   Mode1 0xC2 vs 0x02。[R/T]
9. `0x1F260018` OSD enable 随 boot 路径至少部分变化（Linux normal 0xA000 vs
   recovery 0xD800）；不能把 0xF800 vs 0xD800 直接归到缺少 xcker 初始化。[R/T]
10. `OutputColor` bit10 在 Android 三个 GOP 都为 0；不是颜色差异。[R]
11. GOP0/1 CSC=0x30、GOP2 CSC=0x0D；当前 Linux 会写 0x000D。[R][S]
12. OP-TEE pipe active 才使用 SC window 队列；xcker/mik 无 OPTEE 符号；mux 从不入队。[V]
13. Linux `mstar-pnl` 只改写 SC/TG 页，不覆盖 PNL/TCON/output 页。[S]
14. `0x2D100000` 实际地址 1MiB 对齐，但 MMAP 配置对齐为 0x1000；
   `MI_AN_RECOVERY_BUF` 完整覆盖 `MI_GOP_GWIN_RB` 与 `MI_LINUX_FBDEV_BUF`。[C]

### 9.2 推断（证据强但未闭合）

1. `0x27476f28` 可对应参考源码中的 PNL 顶层层 `MsDrv_PNL_Init`，但其在板符号名和
   每个子步骤（ForceSetPanelDCLK/Init_MISC）尚未逐条恢复。[B][I]
2. 可见 GOP0 win0 的最终写者不是 built-in fb0，而是 MI_OSD/HWC/可能的 GFLIP；
   具体归属未定。[K][V]
3. CSP/Mode1 差异属于 Android 启动后建立；但具体调用路径尚未抓到。[R][T]
4. VBY1 双口第二通道/TCON183 表是仍存候选；目前只知与 `MOD_4A[1]` 无关。[C]
5. `0x1F206000=0x0007` 很可能是 TCON/PNL 子 bank/索引，但未确认。[R]

### 9.3 未确认 / 静态无法闭合

1. **TCON183.bin 的实际字节格式**及其对 PNL/TCON 寄存器的完整写入序列。
2. **VOP_21 的物理地址**；`MOD_4A` 以外的 dual-port/MFT 最终硬件落点。
3. **MFT mode** 在私有 `+0x2F6E` 的计算值，以及为什么 `0x1F2064B0` 运行值是 `0x0D`
   而不是代码中某些分支的 `0x22/0x10/0x45`。
4. **GOP→SC OSD 路由**：SC1 mainwin 已定位为 source 0x64 的主视频，不是 OSD；
   OSD/GOP 走哪条 SC mux/窗口未定。
5. **SC1 mux/window/SC window 使能**为什么只产生右侧粉红竖条而非全屏；缺少整套
   几何/时序的静态映射。
6. **Mode1 0xC0 的写者**（Android 用户态? 未取得的 raw ioctl? PowerState 之前的值?）。
7. **per-GOP CSC 0x30 的写者**和 bit5 语义。
8. **可见窗口动态 buffer 的分配者/翻转者**（GFLIP? MI_OSD/HWC? gralloc?）；
   `0x30244000`/`0x2F100000` 归属。
9. **Android normal DTB/reserved-memory**；Linux 需要为 0x2D100000/0x2F100000/
   0x30244000 显式 `no-map`。
10. **OP-TEE pipe active 两个字节的实际值**（普通 UI）。
11. **GFLIP**（Android built-in 与 `/dev/gflip`）对 GOP0 窗口的完整贡献；本报告
    没有把 GFLIP 纳入 TCON/PNL 写者，但它可能是窗口写者，不能从下半屏候选中排除。
12. **完整 PNL/TCON 页、TG timing 页** 的同拍全量 diff；目前只比较了局部寄存器，
    `0x1F262014` 等旧快照已出现 0x0001/0x0FA7 差异。

---

## 10. 对既有文档/报告的具体勘误（本范围）

| # | 既有说法 | 本报告结论 | 证据 |
|---|---|---|---|
| 1 | 面板文件用 `ID108_UD_VB1_8LANE_CSOT_URSA.ini`，TCON66 | 实际是 `ID183...` / `TCON183.bin`；ID108 仅作 timing 参考 | env + Customer_183.ini + ID183/ID108 diff [C] |
| 2 | `MsDrv_PNL_Init` = `0x27474b28`，内含 0x5555/0x555 | `0x27474b28` 是日志 helper 内部地址；PNL 输出配置候选函数是 `0x27476f28` | 直接 objdump [B] |
| 3 | link-ext 51 的参考源码调用 `(0x5555,0x0055)`，在板也按此写 | 在板 `0x27476f28` 的 51/52 分支传 `(0x5555, 0, 0)`；寄存器 `+4` 仍为 0x55，说明实参与寄存器不是 1:1，需反汇编 callee | [B] + [R] |
| 4 | “缺少 VOP_21[8]/MOD_4A[1] 双口位”可作为下半屏已证实原因 | MOD_4A[1] 两边都是 0；VOP_21 地址未定；Android 全屏不依赖该位 → **未证实** | [R][C] |
| 5 | GOP_MUX 只有 3 个 3-bit 字段（01/02 报告） | 在板 HAL 支持 5 个 3-bit 字段；`0x42` 的“4 对输入”来源未闭合（env 0x2:0:1:3 按 5 字段本应为 0x642） | [B][V]（见 07 审计 §3.2） |
| 6 | `0x1F26216C` 的 VOP path 写入解释 0xC2/0x02 | 只解释 bits[1:0]=2；`0xC0` 为 Mode1/其他路径，bootloader bootlogo 路径不可达 | [B][V][R] |
| 7 | “Linux normal/recovery 的 SC/TG 差异都来自 xcker” | OSD enable `0x1F260018` 至少部分来自 boot 路径（0xA000 vs 0xD800）；SC1/SC window/Mode1/GOP_MUX 才是 Android 特有 | [R] |
| 8 | 通道顺序来自 xcker 的 USER 路径，因此可能是缺失项 | 机制正确，但 Linux 无模块基线已相同，**不是差异项** | [R][V] |
| 9 | `C_CSC=0x000D` 可直接作为目标 | 仅 GOP2 值；Android GOP0/1 为 0x30，写者未定，应保留/显式对齐 | [R][S] |
| 10 | `m_bPanelLinkType=10` 注释为 LVDS，故说是 LVDS | 实际 ext=51 是 VBY1 8-lane 10-bit；`m_bPanelLVDS_TI_MODE=0` | [C] |

---

## 11. 板子恢复后的最小动态验证清单（本报告未执行）

| 优先级 | 验证项 | 最小动作 | 目标 |
|---|---|---|---|
| P0 | 实际 panel/TCON | 读取实际加载的 panel ini/TCON 文件、`tcon_type_*`、`panel_pre_init` 日志/寄存器 | 闭合 ID183/TCON183 选择链与 TCON 表 |
| P0 | 完整 PNL/TCON 页 | 同轮 dump `0x1F206000..0x1F2065FF`、`0x1F223C00..0x1F223DFF` 全页 | 找出未采样的 PNL/TCON 差异 |
| P0 | TCON 子 bank/选择 | 读/试写 `0x1F206000`，配合 `MHal_PNL_Read_TCON_SubBank` | 定位 VOP_21/MFT mode 的访问入口 |
| P0 | TCON183 表 | 在同一次启动中对比 Android/Linux 的 TCON 表加载/寄存器序列 | 闭合 TCON 初始化 |
| P0 | SC1 主窗口/SC window | ftrace `Hal_SC_mux_set_mainwin_ip_mux`、`Hal_SC_enable_window`；读 `0x1F201754/0x1F205C04/0x1F264040` | 确认完整路由 |
| P0 | GOP→SC OSD 路由 | ftrace `HAL_GOP_SetGOPEnable2SC`、MI_OSD `SetMux`、SC2 mux | 找 OSD/GOP 对应的 SC 输入 |
| P0 | 可见窗口写者 | ftrace `MI_OSD_LayerCreate/WindowCreate`、`_MDrv_GFLIP_*`、GOP `SetGwinInfo`；记录 comm | 判断 GFLIP/MI_OSD/HWC |
| P1 | Mode1 0xC0 | kprobe `HAL_GOP_SetGOPEnable2Mode1`/`MApi_GOP_SetProperty`；开机早期读 `0x1F26216C` | 找 0xC0 写者 |
| P1 | CSC 0x30 | kprobe `MHal_GOP_GWIN_SetColorMatrix`、`_HAL_GOP_SetGwinInfo`；读 `0x1F240880` | 找 0x30 写者 |
| P1 | OP-TEE active | 读 private `+0x5000+0x176/+0x2da` 或 kprobe 返回值 | 确认普通 UI 的队列分支 |
| P1 | VBY1/TCON 第二通道 | 读 link 状态/训练别、检查两端口数据 | 闭合双口/半屏 |
| P2 | 完整 TG timing | 同拍全量 dump `0x1F262000` 页 | 解释 0xFA7 vs 0x0001 |
| P2 | Android reserved-memory | 读 Android `/proc/device-tree/reserved-memory` 或取 Android DTB | 确认 0x2D100000/0x2F100000/0x30244000 保留 |
| P2 | fbN/fbdev | `cat /proc/fb`、`/sys/class/graphics/fb*` | 区分 built-in/vendor fbdev |
| P2 | 面板 timing 生效 | 读/核对 DCLK、HTotal/VTotal、PNL 初始化日志 | 确认 panel 输出 timing |

---

## 12. 本报告使用的主要复核命令

```bash
# 面板选择
strings -a m7642-build/backups/env-20261204-233433-primary.bin | \
  grep -E 'customer_ini_path|tcon_type|pmu_path|gamma_path'
grep -n 'm_pPanelName\|TCON' \
  m7642-build/tmp/tvconfig-extract/config/model/Customer_183.ini
diff -u \
  m7642-build/tmp/tvconfig-extract/config/panel/ID108_UD_VB1_8LANE_CSOT_URSA.ini \
  m7642-build/tmp/tvconfig-extract/config/panel/ID183_UD_VB1_8LANE_CSOT_URSA.ini

# mboot PNL 输出配置（asm 地址 = VA + 0x2400）
grep -n 'bl.*27476f28' m7642-attic/artifacts/mboot-2026-12-05.asm
sed -n '120300,120470p' m7642-attic/artifacts/mboot-2026-12-05.asm \
  | grep -E '27476f28|3050555|3001555|3000c55|2753da4c'

# 运行态对比
grep -E '1f206494|1f206404|1f223c00|1f223c04|1f201754|1f205c04|1f260018|1f2405f8|1f26216c|1f264040' \
  m7642-build/analysis/android-sc-dump.txt \
  m7642-build/analysis/linux-sc-dump2.txt \
  m7642-Documentation/mstar/m7642/notes/static/display-linux-scmux-2026-12-23.txt

# 当前 Linux 覆盖范围
grep -n 'C_CSC\|W_CTRL0\|OutputColor\|gop_instance' \
  m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-gflip.c
grep -n '0x1F206\|0x1F223' \
  m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-pnl-tables.h
```

（完）
