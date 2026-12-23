# M7642 显示模块机理与移植蓝图

> **2026-12-23 全流程确认报告：[confirm/00-FULL-FLOW-CONFIRMATION.md](confirm/00-FULL-FLOW-CONFIRMATION.md)；审计：[confirm/07-audit.md](confirm/07-audit.md)；寄存器/内存 CSV：[confirm/05-register-inventory.csv](confirm/05-register-inventory.csv)、[confirm/05-memory-map.csv](confirm/05-memory-map.csv)。**
>
> **2026-12-23 19:xx 动态复核（板卡已恢复）：[confirm/09-DYNAMIC-VERIFY-2026-12-23.md](confirm/09-DYNAMIC-VERIFY-2026-12-23.md)；移植准备：[confirm/10-PORT-PREP-2026-12-23.md](confirm/10-PORT-PREP-2026-12-23.md)。本文中把 GFLIP 当作可见 W_RBLK 写者候选、把 HWC 实现列为未知的静态判断，应以 09 的动态结果为更新：可见 GOP0 window 的每帧配置由 MI_OSD（`graphic_mi_work`）完成；GFLIP 在 stock normal 仅提供 GetVsync。**

日期：2026-12-23。基于在板 Android 二进制（built-in Android 内核、mik.ko、
utpa2k.ko、xcker.ko）、在板 mboot.bin、在板 `init.fusion.rc.orig` 以及已有的
android/Linux 寄存器快照整理。通用 rastack mboot 源码只作行为模式参考，不作
最终判据。

详细证据和逐条反汇编见
[DISPLAY-SCAN-STATIC-2026-12-22.md](DISPLAY-SCAN-STATIC-2026-12-22.md)，
本文只做结构化的机理/移植总览。

---

## 1. 层次与主要控制点

M7642 的可见显示输出可拆为四层：

```text
DRAM 中的 frame buffer / OSD surface
        |
        v
GOP 实例 (GOP0..GOP2) 的 window / scaler / CSC / alpha
        |  GOP_MUX + GOP->SC 连接
        v
SC / OSDC / 主窗口选择
        |  SC mainwin mux / SC window enable
        v
TCON/TG -> PNL (VBY1 等)
```

已定位的关键控制点：

| 控制点 | 寄存器/入口 | 已验证含义 |
|---|---|---|
| GOP 实例数 | `MDrv_GOP_GetMaxGOPNum` 返回 3 | GOP0/1/2 |
| GOP 全局实例寄存器 | GOP0 `0x1F240400`、GOP1 `0x1F240A00`、GOP2 `0x1F241000` | per-GOP global bank（+0x600/实例） |
| GOP_MUX | `0x1F2405F8` | 5 个 3-bit field，把 mux0..4 绑到 GOP0..4 |
| OSD enable | `0x1F260018` | mux0..4 的 `bit(15-mux)`；Android normal `0xF800` |
| GOP→SC 输入选择 | `0x1F260014` | `HAL_GOP_SetIPSel2SC` 写入；与 0x1F260018 独立 |
| VOP path / Mode1 | `0x1F26216C` | bits[1:0] VOP path；bits[4..9,12..15] Mode1 enable 类状态 |
| GOP window bank | SDK 驱动 `gop_write16` 的 bank 模型 3×instance+1 | window 为每实例独立 bank |
| window 分配 | `MApi_GOP_GWIN_CreateWin_Assign_32FB` → `GetFreeWinID` → `Map32FB2Win` | 运行时动态分配，不固定 window0 |
| SC1 mainwin mux | `0x1F201754` | DTV/xcker 输出路由；正常 Android `0x0C` |
| SC1 window | `0x1F205C04` | 正常 Android `0x0630` |
| SC window enable | `0x1F264040` | 正常 Android `0x2C01`；recovery 基线 `0x2001` |

PNL/TCON 时序/通道相关寄存器在 Android normal 与 Linux recovery 无模块快照中
相同，下半屏差异不在 PNL/TCON 基线，而在 SC/GOP/OSD 的运行时路由配置。

---

## 2. 启动顺序

依据在板 `/vendor/etc/init/init.fusion.rc.orig`
（备份 md5 `8e6eaea0a31e2509227591dbcaa60880`）：

```text
bootloader (mboot)
  -> 初始化一个 bootlogo GOP：正常路径 GOP2；recovery 路径 GOP0
Android built-in fbdev
  -> mstar_fb_probe 固定初始化 GOP0（fb0）
early-init
  -> insmod kdrv_platform / kdrv_xc / ... / utpa2k / xcker / mik
pre-bspko
  -> start hwcomposer-2-3 / surfaceflinger / bootvideo
early-boot
  -> insmod mstar_fbdev_mi.ko
  -> insmod dtv_driver.ko
  -> mstar_fbdev_mi probe -> mstar_FB_InitContext -> MI_OSD_Init
       -> mi_osd_InitHW -> 遍历 GOP0..2，跳过 bootlogo GOP
       -> 对每个非 bootlogo GOP 调 MApi_GOP_InitByGOP
  -> HWC/SF 通过 MI_OSD_LayerCreate/WindowCreate 建立层
```

注意：`init.fusion.rc.orig` 只证明了 `start hwcomposer/surfaceflinger` 放在
`on pre-bspko`、`insmod mstar_fbdev_mi.ko/dtv_driver.ko` 放在 `on early-boot`；
`pre-bspko` 与 `early-boot` 这两个自定义/标准 trigger 的精确先后还需其它
init 脚本确认。不能据此断言 HWC 一定在 MI_OSD_Init 之前或之后完成初始化。

mi_osd_InitHW 的 GOP 循环读取 `MApi_GOP_GWIN_GetMaxGOPNum()`（在板返回 3），
`MI_DISP_IMPL_XC_GetBootLogoFlag()`，以及 `mi_hwcaps_GetOsdCaps()` 的 13 字节
capability（byte7 用于某个配置下的 bootlogo GOP 跳过判断）。详见
DISPLAY-SCAN-STATIC §114、§121。

---

## 3. GOP 初始化机制

### 3.1 API 层

在板 utpa2k：

```text
MApi_GOP_InitByGOP
  -> UtopiaOpen(5) + GOP ioctl
  -> Ioctl_GOP_Init
```

`Ioctl_GOP_Init`（0x35a238）不是只写窗口；其静态调用序列至少包含：

```text
SetIOMapBase
PerClientInit:
    GFLIP_Init        (GOP 中断)
    SetRegDMA         (bank+0x1f0c/1f0e/1f3e)
    GWIN_UpdateReg
SetForceWrite / SetBnkForceWrite
SetVOPNBL(0)          -> 0x1F26208C bit5=0, 0x1F261EAC bit6=1
palette options
MDrv_GOP_Init:
    HAL_GOP_Init      (21 个 HAL_GOP_Write16Reg 调用点)
    HAL_GOP_SetDram_Addr × 2
    17 个额外 HAL_GOP_Write16Reg 调用点
    GWIN_UpdateReg
SetStretchWin         -> 0x1F2404C0/C4/C8/CC/D0/D4/D8 等
SetIPSel2SC(3)        -> 0x1F260014
EnableTransClr
SetGOPEnable2SC       -> 0x1F260018 中当前 GOP 的 mux 位
EnableProgressive / AlphaInverse / SetDstPlane
SetGOPClk             -> 0x1F201700/0x1F201704
逐窗口 EnableGwin / SetBlending
InitMux(条件)         -> 可能写 GOP_MUX=0x4688
```

细节见 §113、§117、§118、§119、§120。

### 3.2 HAL/MDrv 初始化寄存器

`HAL_GOP_Write16Reg` 的 RIU base 为 `0x1F200000`。关键地址/位：

- `_GetBnkOfstByGop`：GOP0=0，GOP1=0x30000，GOP2=0x60000；
- GOP global bank：`0x1F240400 + 0x600*gop`；
- 0xbxx 固定组：`0x1F201700/704/70C/710/714/758/7FC`；按 M7642 HAL 头，
  0xB80=GOP_GOPCLK（GOP0/1）、0xB82=GOP_GOP2CLK、0xB86=GOP_SRAMCLK、
  0xB88=GOP_SCLCLK、0xB8A=GOP_LB_SRAMCLK；`HAL_GOP_Init` 自身会清这些
  时钟寄存器中的 disable bits（Linux 驱动目前没有这一组写）。
- 高参数 `0x22fbe` → `0x1F26057C`，`0x3d2f1a` → `0x1F267A34`；
- `HAL_GOP_Init` 写 per-GOP CTRL0/RATE/BW 及多个固定寄存器；
- `MDrv_GOP_Init` 另有 GOP0 专用的 `0x11f1c/0x11f5c` 清零循环和两轮
  `HAL_GOP_SetDram_Addr`（实际最多 4 次）；
- `MDrv_GOP_SetGOPEnable2SC` 根据 GOP_MUX 写 0x1F260018 的 OSD 位；
- `HAL_GOP_SetGOPEnable2Mode1` 根据 GOP_MUX field 写 0x1F26216C 的 Mode1 组。

### 3.3 OSD enable 与 GOP_MUX

Android normal `GOP_MUX=0x81`，5 个 field = [1,0,2,0,0]：

```text
GOP0 -> mux1, mux3, mux4
GOP1 -> mux0
GOP2 -> mux2
```

`HAL_GOP_SetGOPEnable2SC` 对每个已初始化 GOP 把匹配 mux 的 `0x1F260018`
bit(15-mux) 置位：

```text
GOP0 -> bits 14/12/11
GOP1 -> bit 15
GOP2 -> bit 13
合计 -> 0xF800
```

`HAL_GOP_InitMux` 还会把 GOP_MUX 写成 identity `0x4688`；所以完整 GOP 初始化
有可能先留下 0x4688，之后必须由 MI_OSD 的 SetMux 路径重新写回 OsdConfig 的
0x81。移植时顺序不能反。

### 3.4 VOP path / Mode1 的两层位

`0x1F26216C` 被多个层写：

- bits[1:0]：`MHal_GOP_VOP_Path_Sel`（property 0x25 / type9 链）；
  Android 和 Linux 都是 2，解释为同一 VOP path。
- bits[4:5]/[6:7]/[8:9]/[12:13]/[14:15]：
  `HAL_GOP_SetGOPEnable2Mode1`，按 GOP_MUX field 扫描、只改第一个命中 field。
  对 GOP_MUX=0x81，0xC0 是 GOP0 的 mux1 Mode1 enable 位；bit4 对应 GOP1，
  bit8 对应 GOP2。
- `HAL_GOP_PowerState` 可整字 save/restore 0x1F26216C，但 mode1=save（读入
  buffer）、mode2=restore（写回旧值），不能凭空制造 0xC0。

因此 Android 0xC2 / Linux 0x02 的差异主体是 Mode1 enable 类位，不是 VOP path
低 2 位；其最初来源仍可能是 property 0x0A 或 bootloader，运行时需确认。

### 3.5 GOP 实例能力与 Android 实际窗口

在板 `HAL_GOP_GetMaxGwinNumByGOP` 确认：

```text
GOP0 -> 2 个 GWin   (GFLIP_GOP_IDX_2G)
GOP1 -> 2 个 GWin   (GFLIP_GOP_IDX_2GX)
GOP2 -> 1 个 GWin   (GFLIP_GOP_IDX_1G)
```

Android 正常运行态 dump 中只有 **GOP0 win0** 的 `W_CTRL0` bit0 为 1
（`0x4051`）；GOP0 win1（`0x1F240680`）为 `0x0060`（disabled），GOP1/GOP2 window 均为
`0x0060`（disabled）。GOP0 win0 的完整快照：

```text
W_CTRL0=0x4051 (format5, blending=1)
W_RBLK=0x30244000
W_HEND/VEND=0x0780/0x0438 (1920x1080)
W_PITCH=0x0780
W_ALPHA=0x80FF
W_SIZE=0x7E9000 (1920x1080x4)
C_CSC=0x0030 (GOP0；GOP1 也是 0x30，GOP2=0x0D)
```

因此：

- multi-GOP init 只是把 GOP0/1/2 都初始化并各自置 OSD enable 位；
- 实际可见 UI 在 GOP0 win0，不是 GOP1/GOP2；
- Linux 驱动源码把 `gop_instance` 模块参数默认写成 2，但当前 DT 的
  `gflip` 节点设置了 `mstar,gop-instance = <0>`，probe 中 DT 属性覆盖模块参数，
  所以当前 Linux 可见显示路径实际是 **2 GWin 的 GOP0**；`2G/2GX/1G` 与 GWin 数
  2/2/1 对齐，当前不能把它当作已证明的带宽标签。若 DT 缺省，模块参数 2 会落到
  1 GWin 的 GOP2/bootlogo 实例，代码注释与变量初值不一致需要清理。

但还需要区分两条 Android 层创建路径：

- built-in `mstar_fb` 初始化 GOP0 并注册系统 fb0；Android 运行态可见的
  GOP0 win0（ARGB8888）与这条路径相符；
- vendor `mstar_fbdev_mi` 的 `[FBDEV0] FB_LAYER_ID=1` 很可能作为 GOP index 传入
  `MI_OSD_LayerCreate`（vendor MI layer 在 GOP1）；运行态 GOP1 win0 是 disabled，
  说明它不是该快照中的可见 UI 层。

也就是说，**系统 fb0/built-in mstar_fb (GOP0)** 与 **vendor mstar_fbdev_mi 的
FBDEV0 MI layer (GOP1)** 不是同一条路径。注册顺序上，built-in `mstar_fb_init`
在内核阶段先注册 fb 设备（fb0），`mstar_fbdev_mi` 在 early-boot 才 insmod 并
随后 `register_framebuffer`（通常得到下一个空闲 fbN，通常 fb1）；`[FBDEV0]`
是 vendor controller 编号，不等同于 Linux `/dev/fb0`。built-in 参考源码
（`mdrv_graphic_io.c`）的 `_fb_gwin_update()` 硬编码 GOP0/win0、
`E_DRV_GOP_COLOR_ABGR8888`、32bpp；Android Image 有 `MStar FB`/`Mstar-fb`
字符串，运行态 GOP0 win0 为 enabled/32bpp 类格式。移植前要明确目标是哪一条。

### 3.5.1 MI_OSD_LayerCreate 的 GOP 选择

`MI_OSD_LayerCreate` 的第一参数 `layer config` 的 `config[0]` 就是 GOP index；
函数在 0x17f3f8 读取它，检查 5 项 0x68 步长表，0x17fab4 直接调用
`MApi_GOP_GWIN_SwitchGOP(w26)`，后续所有 GOP 操作也使用同一个 `w26`。
`SwitchGOP` 经 GOPIoctl cmd 0xC03 → `Ioctl_GOP_Select` → `MDrv_GOP_Sel(w2)`
确认该参数就是 GOP index。GOP 选择不是由 OsdConfig 的 zorder/GOP_MUX 表反推，
而是调用方提供的 layer config 决定；OsdConfig 的 `[1,0,2]` 表只决定全局
`GOP_MUX`（mux→GOP）。

### 3.6 MI_OSD_Init 的 GOP_InitInfo

`mi_osd_InitHW` 在调用 `MApi_GOP_InitByGOP` 前构造的 GOP_InitInfo（mik
0x180680..0x1807f8，栈上 packed 布局）：

```text
+0x00 u16 PanelWidth       <- IPanel.Width()
+0x02 u16 PanelHeight      <- IPanel.Height()
+0x04 u16 PanelHStr        <- IPanel.HStart()
+0x06 u8  EnableVsyncFlip  = 1
+0x07 u64 RBAdr            <- layout(0x16c).field8 + field16
+0x0f u32 RBLen            <- layout(0x16c).field24
```

`MI_SYS_GetMmapLayout(0x16c)` 输出约 72 字节结构；0x16C=364 与
`OsdDefine.ini [FBDEV0] FB_MMAP_ID=364` 相同。FB_MMAP_ID 到实际 mmap 调用
的路径仍待确认，但 GOP init 的 RB 地址/长度确实取自这个 layout。

---

## 4. OSD 层与 window 模型

MI_OSD 的软件/硬件流程：

```text
MI_OSD_Init
  -> MI_SYS_GetConfigData(0x900, 0x902)
  -> mi_osd_InitHW
       -> 遍历 GOP0..2
       -> 非 bootlogo GOP 调 MApi_GOP_InitByGOP
       -> EnableMultiAlpha / MIUSel / 条件 SetGOPDst(9)
  -> MI_OSD_LayerCreate / WindowCreate
       -> CreateWin_Assign_32FB
       -> SwitchGOP / GetFreeWinID / Map32FB2Win
       -> Set_STRETCHWIN / SetBlending / EnableGwin
```

GOP window 由 `GOP_GWIN_GetFreeWinID` 按实例从运行时表（bss+0x436fd0）动态
分配；不是固定 window0。Linux `mstar-gflip` 的 `GOP_WINDOW=0` 是简化模型。

`MI_OSD_LayerCreate` 的 GOP 选择来自调用方 layer config 的第一个 u32（config[0]）；
OsdConfig 的 zorder/GOP_MUX 只负责 mux→GOP 映射。mstar_fbdev_mi 的
`FB_LAYER_ID=1` 很可能就是该 GOP index，意味着 vendor FBDEV0 MI layer 使用
GOP1；系统 built-in `mstar_fb` 的 fb0/运行态可见 GOP0 win0 是另一条路径。

MI_OSD 的 `0x900` 配置为 OsdConfig（zorder/DST/VQ），`0x902` 为
`ModelConfig_%d:MMAP_PATH` 字符串；`0x901`（OsdDefine `[MI]` 的 UI_HD/UI_SD）
当前只出现在 `MI_CAP_Open` capture 路径，不是主 OSD Init 的 layer→GOP 映射。

但 OsdDefine.ini 的非 `[MI]` 段仍属于主显示配置，由 `mstar_fbdev_mi` 直接读取：

```ini
[MBOOTLOGO]
BOOTLOGO_GOPINDEX = 2
[FBDEV0]
FB_LAYER_ID = 1
FB_WINDOW_WIDTH = 1280
FB_WINDOW_HEIGHT = 720
FB_WINDOW_FORMAT = 8
FB_MMAP_ID = 364          # 0x16c
FB_DFB_RESERVED = 1
```

对应关系：

- `BOOTLOGO_GOPINDEX=2` 被 fbdev 模块用于识别 bootlogo GOP（与 bootloader
  env `bootlogo_gopidx=2` 一致）；
- `FB_LAYER_ID=1` 是 vendor `mstar_fbdev_mi` FBDEV0 的 OSD layer 1；
- `FB_MMAP_ID=364=0x16C` 与 `MI_OSD_Init` 的 `MI_SYS_GetMmapLayout(0x16C)`
  相同，关联 GOP_InitInfo 的 RBAdr/RBLen；
- `1280x720/format 8` 是 fbdev 初始窗口配置。
- `_fb_miosd_init` 会在 layer create 前把当前 timing 的 width/height 写到该
  fbdev 对象偏移 `+28/+32`，然后把对象 `+4`（`FB_LAYER_ID`）传给
  `MI_OSD_LayerCreate`；后者 config 的 `+0` 就是 GOP index。字段偏移对齐见
  DISPLAY-SCAN-STATIC §128。

---

## 5. 运行态对照（Android normal vs Linux recovery/无模块）

已有快照：

| 寄存器 | Android normal | Linux recovery |
|---|---:|---:|
| `0x1F2405F8` GOP_MUX | `0x81` | `0x42` |
| `0x1F260018` OSD enable | `0xF800` | `0xD800` |
| `0x1F260014` IPSel2SC | `0x0808` | `0x0808`（同一值） |
| `0x1F26216C` VOP/Mode1 | `0x00C2` | `0x0002` |
| `0x1F201754` SC1 mainwin mux | `0x000C` | `0x0000` |
| `0x1F205C04` SC1 window | `0x0630` | `0x0000` |
| `0x1F264040` SC window enable | `0x2C01` | `0x2001` |
| `0x1F223C00/04` PNL 0x5555/0x55 | 相同 | 相同 |
| PNL/TCON 主要基线 | 相同 | 相同 |

注意：该 Linux 快照是 recovery（GOP0 基线），Android 是 normal（GOP2 基线），
所以 GOP_MUX/OSD 的部分差异也可能是 boot 路径差异，不应全部归因于 xcker。
PNL/TCON 与面板输出路径相同的结论较稳。

---

## 6. Linux `mstar-gflip` 当前覆盖与缺口

当前驱动（`mstar-gflip.c`）：单实例、固定 `GOP_WINDOW=0`、`mstar_gflip_init`
/ `set_dst_op0` / `blending_off` / `enable` / `show` / `scaler` / flip timer；
当前 DT `gflip` 节点设 `mstar,gop-instance=<0>`，probe 中 DT 属性覆盖模块参数
（`gop_instance` 源码默认 2、旁边注释写 default0，需清理）。

### 6.1 built-in GOP0/fb0 主路径

`mstar_gflip_init` 对 GPL `_HAL_GOP_Init` 的覆盖，与 vendor built-in
`_MDrv_GRAPHIC_Init()` 等价；`set_dst_op0`、`blending_off`、`scaler`、
32bpp/format5 与 `_fb_gwin_init`/`_fb_gwin_update` 对应（§131/§132）。明确缺口：

- 未显式清 CTRL0 bit12/13（H/V mirror）；当前 bootloader/runtime 为 0，属健壮性；
- 未实现 `MDrv_GRAPHIC_InitGopPart(GOP0)` 的 `IsInit(0)`/HS_PIPE 条件分支；
  在板二进制会置 CTRL0 bit15、MULTI_ALPHA bit10、BANK_FWR bit7、清 GOP clock
  disable、按 mux0..2 置 OSD enable（没有 SetPipeDelay）。运行态 GOP0
  HS_PIPE=0x11c 非零、CTRL0=0x4018 bit15=0，说明 Android 自身跳过了
  InitGopPart；当前 Linux 不调用 InitGopPart 与该正常路径一致。仅当 HS_PIPE=0
  时才需实现该组初始化。
- EnableTransClr(false) 在当前驱动是 enable 时清，vendor `_fb_gwin_init` 在 probe
  init 就清，时序不同但最终状态一致；
- 当前驱动 `mstar_gflip_blending_off` 最终把 window `W_CTRL0` bit14 清 0，
  而 Android 最终 GOP0 win0 为 bit14=1、`W_ALPHA=0x80FF`；W_ALPHA 高字节 0x80
  目前依赖 bootloader 遗留，驱动只写低字节 0xFF。这是显式状态差异，但早先
  “开 blending + alpha=0x80”测试未修复下半屏，不是已证实根因；
- Android GOP0/1 的 CSC=0x30，GOP2=0x0D；当前 `mstar_gflip_show` 对任何实例都
  写 C_CSC=0x000D，即使 DT 指向 GOP0 也会把 0x30 覆盖成 0x0D。built-in
  `_fb_gwin_update` 使用 ABGR8888/format7 并清 CSC bit4，运行态却是
  format5+CSC0x30；§137 在板二进制又确认 `_fb_gwin_update` 用 format7 且
  `mstar_fb_pan_display` 只在 comm=="recovery" 时调用，因此 normal 可见
  window 必由 MI_OSD/HWC 设置。§137.4 进一步确认在板 `mstar_fb_probe` 调用图
  没有 `_fb_gwin_update`，probe 只做 GOP0 全局 init/注册 fb0。
  这是需要动态确认的格式/CSC 差异（不一定与下半屏相关）。按 vendor 只清 bit4
  的语义，GOP0 候选值是 0x20（从 0x30 清 bit4），当前驱动写的是 GOP2 的 0x0D；
  板恢复后应比较 0x0D/0x20/0x30 三种值。§139 进一步确认 utpa2k
  `MHal_GOP_GWIN_SetColorMatrix` 的两条完整表路径控制字为 0x001D / 0xE010，
  bit4-only 路径从 0x30 只会得到 0x20；已知路径都不产生 0x30，运行态 0x30 更
  可能是 bootloader 保留或跳过 SetColorMatrix 的路径，优先考虑保留而不是硬写
  0x0D。GOP 全局 OutputColor bit10（RGB/YUV 输出）是另一条路径，当前
  `mstar_gflip_init` 已清 bit10；不要与 window 输入 CSC 混淆（§135.4）。
  模块参数默认 2/未使用的 `GOP_INSTANCE` 宏与注释“Default 0”不一致，也应清理，
  避免 DT 缺失时回退到 GOP2。
- 对 built-in GOP0 主路径，**不需要**把 vendor `Ioctl_GOP_Init` 的 21+17 次写
  全部加入；这些属于 vendor MI_OSD path。
- 但需区分两个窗口目标（§137）：(A) Android normal 可见 UI 窗口
  = HWC/MI_OSD 设置的 format5/CSC0x30/blending；(B) built-in `mstar_fb` 自身
  `_fb_gwin_update` 窗口 = format7/ABGR，且仅 recovery 进程名会更新。当前
  `mstar-gflip` 写 format5，属于 A 的窗口格式，但 GOP0 全局初始化沿用
  built-in；若走 A，CSC/alpha/blending 要按 A 对齐；若走 B，需改为 format7。

### 6.2 vendor MI_OSD/HWC 多层路径（可选）

以下缺口不是 built-in GOP0/fb0 主路径的前置条件；只有目标包含 vendor MI
layer/HWC 多层输出时才需要补齐：

| 缺口 | Android/在板等价物 | 影响 |
|---|---|---|
| 只初始化一个 GOP | (`MI_OSD_Init`) 循环 GOP0..2 调 `MApi_GOP_InitByGOP` | vendor MI layer 需要多实例 |
| 不完整 `Ioctl_GOP_Init` | 在板 HAL_GOP_Init 21 写 + MDrv 17 额外写 + DRAM/clock 等 | vendor MI layer 状态不完整 |
| 无 GOP clock | 0x1F201700/704（GOP0/1/2 分支） | 仅 bootloader 遗留实例可用 |
| OSD enable 只设当前实例 | 每个 GOP 的 SetGOPEnable2SC 按 GOP_MUX 置 5 位 | 0x1F260018 不能达到 0xF800 |
| 无 IPSel2SC | 0x1F260014 | GOP→SC 输入选择不完整 |
| 无动态 window 分配 | GetFreeWinID / Map32FB2Win | 固定 window0 与 vendor/Android 不符 |
| 无 MI_OSD Layer/Window 模型 | MI_OSD_LayerCreate / WindowCreate | 无 OSD 层语义 |
| 无 SC/xcker 路由 | SC1 mux/window、0x1F264040、0x1F260018 | 多层输出路由缺失 |
| 无 HWC/SF 用户态 | hwcomposer + SurfaceFlinger + MI_OSD | fbdev 简单显示与 Android UI 合成不同 |
| 不读取 OsdDefine 非 `[MI]` 段 | `mstar_fbdev_mi` 读取 BOOTLOGO_GOPINDEX/FB_LAYER_ID/FB_MMAP_ID/1280x720/format8 | vendor MI layer 与 bootlogo GOP 的配置关联缺失 |

---

## 7. 移植路线建议

### 7.0 目标 A/B 与当前驱动差异矩阵

> A = Android normal 可见 GOP0 window（由 MI_OSD/HWC 更新）
> B = built-in `mstar_fb` 自身 GOP0 window（`_fb_gwin_update`，仅 recovery pan_display）

| 项目 | 目标 A：Android normal 可见 | 目标 B：built-in `mstar_fb` | 当前 Linux `mstar-gflip`（DT gop0） | 结论 |
|---|---|---|---|---|
| GOP0 全局 init | built-in `_HAL_GOP_Init`；InitGopPart 因 HS_PIPE=0x11C 非零跳过 | 同 A 的 `_fb_gwin_init` | `mstar_gflip_init` + dst/blending；未显式 mirror/InitGopPart | 基本对齐；补 mirror off 与 IsInit 判断 |
| window format | `W_CTRL0` format=5（ARGB8888） | `_fb_gwin_update` 置 `w3=7`（ABGR8888，format7） | 32bpp 写 format5 | 当前更接近 A；若走 B 要改 format7 |
| window blending | bit14=1 | `_fb_gwin_init` blending off（bit14=0） | `blending_off` bit14=0 | 当前更像 B，不是 A |
| W_ALPHA | 0x80FF | 初始 alpha 由 `_fb_gwin_init` 写低字节 0xFF | 只写低字节 0xFF，高字节依赖 bootloader | A 目标需明确高字节/全字 |
| window CSC | GOP0=0x30 | RGB 路径通常只清 bit4（可能 0x20 或需保留） | 固定写 `0x000D`（GOP2 值） | A/B 都需复核；不要直接沿用 GOP2 值 |
| 分辨率/地址 | 1920x1080；buffer 0x30244000 | fbvar 1920x1080；fb 地址 | simplefb/DT 的 1920x1080 buffer | 尺寸/缩放可对齐；地址由 Linux framebuffer 决定 |
| scaler | STRCH_HSZ=0x3C0、VSZ=0x438、H/VSTRCH=0x800 | 同一套 `_fb_strewin_update` | `mstar_gflip_scaler` 计算 960/1080/0x800 | 已对齐 |
| GOP_MUX | 0x81 | bootloader env `GOP_SET_MUX=2:0:1:3` → 0x42 | 不写 GOP_MUX，继承 bootloader（约0x42） | A 目标需写入 0x81 |
| OSD enable | `0x1F260018=0xF800` | built-in InitGopPart 跳过时由 boot/外部提供 | `osd_mux_enable` 只置当前实例 mux0..2 对应位（GOP0 只 bit14） | A 目标缺 bit12/11/其它实例位 |
| VOP/Mode1 `0x1F26216C` | 0xC2（VOP=2，Mode1 bit0xC0） | bootloader/未明 | 不写；Linux recovery 快照 0x02 | A 目标需确认 0xC0 来源 |
| 更新机制 | MI_OSD/HWC per-frame | `mstar_fb_pan_display` 仅 comm=recovery | 自行 flip timer/commit/show | 与 A/B 都不同，但 Linux 可接受 |

结论：当前驱动是 **A 的 window format/geometry/scaler + built-in 的全局 init + B 的 blending off + GOP2 的 CSC**，是混合状态。下一步移植必须先选定 A 或 B，再按对应列补齐；不能把两列的值混用。

> 补充（confirm/08）：Android normal 可见 GOP0 win0 的 **W_RBLK 动态地址**还可由 Android 内置 GFLIP（`/dev/gflip`）写入；GFLIP 只写 `W_RBLK`/`SUB_RBLK`/TLB/bank，不写 `format`/`CSC`/几何/`alpha`/`blending`/`GOP_MUX`。实际是内核 GFLIP ioctl 还是 libutopia 直接 MMIO（mode!=1）仍未确认。

### 阶段 A：主可见 GOP0 全局初始化与窗口目标

1. 保持 DT `mstar,gop-instance=<0>`；GOP0 全局初始化对齐 built-in
   `_HAL_GOP_Init`/`_fb_gwin_init`；
2. **先明确窗口目标 A/B（§137）**：
   - A = Android normal 可见 GOP0 window：MI_OSD/HWC 设置，format5、
     CSC0x30、blending1、alpha0x80FF；当前驱动 format5 更接近 A，但 CSC 写
     0x000D、blending 被清，需对齐/验证；
   - B = built-in `mstar_fb` 自身 window：format7/ABGR8888，且只有
     `mstar_fb_pan_display` 在 comm=="recovery" 时更新；若选 B 需把驱动改为
     format7并实现自己的更新路径；
3. 对照 vendor `_fb_gwin_init`，补显式 mirror off、`InitGopPart(GOP0)` 的
   IsInit/HS_PIPE 条件分支、EnableTransClr(false) 初始化时序；
4. 先验证 GOP0 全局 CTRL / window0 / scaler / 目标 format 与运行态一致；
5. `gop_instance` 源码默认 2 / 注释 default0 的不一致要清理，防止 DT 缺失时退回 GOP2。

### 阶段 B：vendor MI_OSD/GOP1 与 HWC 多层路径（按需）

1. 只有当目标需要模拟 vendor `mstar_fbdev_mi`/HWC 多层时，才实现 GOP0..2 的
   `MI_OSD_Init` 多实例初始化和 `FB_LAYER_ID=1`/GOP1 的 FBDEV0 layer；
2. 补齐在板 `Ioctl_GOP_Init` 的 `HAL_GOP_Init` 21 写、MDrv 17 额外写、DRAM/clock；
3. 按 `GOP_MUX` 写 OSD enable（0x1F260018）并在初始化后恢复 OsdConfig 的最终
   GOP_MUX（本机 Android 0x81），不能停留 0x4688。

### 阶段 C：OSD 层/window 与 SC/xcker

1. 采用 `GetFreeWinID` 动态分配 window；
2. 实现 `Map32FB2Win`/32FB 绑定和 `MI_OSD_LayerCreate`/`WindowCreate` 语义；
3. 补齐 SC1 mainwin mux / SC1 window / SC window enable（仅在需要多层路由时）；
4. 最终以 Android normal 与 Linux normal **同路径**快照对照，而不是
   Android normal vs Linux recovery。

### 阶段 D：验证

- 板子恢复后首先读取 0x1F240400..、0x1F260000..、0x1F262000.. 和 SC1 页；
- 先对无模块/GOP 小修改做 diff，再逐项写；
- 每次修改保留可以回滚的寄存器快照。

---

## 8. 尚需运行时确认的开放问题

1. `0x1F26216C` 的 0xC0 位由 property 0x0A/Mode1 路径、bootloader，还是
   STR save/restore 留下；需要 ftrace 或上电寄存器时标；
2. `MI_OSD_Init` 中 `w25` 对应的 OsdCaps 选中项在本板的实际值，以及
   bootlogo GOP 的跳过索引；
3. 下半屏条纹的最终归因：是 GOP 实例初始化、SC 路由、OSD window 分配，
   还是用户态 layer 配置；目前是候选而不是结论。已排除/降级候选：PNL/TCON
   19 项基线（含 channel order 0x89AB/0x4567/0x0123/0x00DC）在 Linux 恢复/
   无模块基线与 Android 相同（§136）；
4. `mik` 的 `MI_OSD_LayerCreate` 的 0x900/0x902 配置和 mmap layout 到
   GOP_InitInfo 字段的精确对应；
5. HWC/SF 实际创建的 layer 到 GOP index/window 的映射；
6. 在板 mboot 选择 `bootlogo_gopidx`/recovery 的上游函数（0x274028c4、
   0x27426220 字符串引用附近）；
7. Android `MI_OSD_Init` 的 GOP 初始化与 `InitMux` 0x4688 的确切时序。

---

## 9. 证据索引

- 完整静态分析：[DISPLAY-SCAN-STATIC-2026-12-22.md](DISPLAY-SCAN-STATIC-2026-12-22.md)
  - §88/§91/§103：SC/xcker 输出路由与运行时 ftrace
  - §109：Android built-in fbdev GOP0 init
  - §110/§111/§112：MI_OSD Init/LayerCreate/WindowCreate 与动态 window
  - §113-§120：在板 GOP init 完整 API/寄存器序列
  - §121：Android 模块加载顺序
  - §122：RIU base 校正与 VOP/Mode1 两层写入者
  - §123-§124：Mode1 调用者、GOP 能力/window 数
  - §125-§128：OsdDefine FBDEV 配置、GOP_InitInfo/0x16C、LayerCreate GOP 选择
  - §129-§132：built-in mstar_fb（GOP0）与 vendor mstar_fbdev_mi（GOP1）双路径
  - §133-§136：InitGopPart/HS_PIPE、CSC 与 OutputColor、channel-order USER 路径
  - §137：在板二进制确认 built-in fb pan_display 仅 recovery、窗口目标 A/B
  - §138-§139：Mode1 调用点收敛、SetColorMatrix 的 CSC 表路径/控制字
- **2026-12-23 完整确认报告**：[notes/confirm/00-FULL-FLOW-CONFIRMATION.md](confirm/00-FULL-FLOW-CONFIRMATION.md)
  - 独立审计：[07-audit.md](confirm/07-audit.md)（v2，已审 03/04/05/08）
  - 寄存器/内存 CSV：[05-register-inventory.csv](confirm/05-register-inventory.csv)、[05-memory-map.csv](confirm/05-memory-map.csv)
  - GFLIP 专报：[08-android-gflip-path.md](confirm/08-android-gflip-path.md)
- 运行速查与下一步：`CURRENT.md`
