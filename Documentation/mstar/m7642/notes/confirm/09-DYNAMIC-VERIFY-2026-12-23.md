# 2026-12-23 动态验证（显示线）— 板卡恢复后首轮

> 板卡状态：2026-12-23 18:40 已恢复 stock Android 9 normal；adb
> `192.168.10.61:5555`、串口 `/dev/ttyUSB1`（115200 8N1）均可用。  
> 本轮只做运行时读取、运行时 ftrace 和临时模块读取，不改 `/vendor`、`/boot`、`/data`，
> 不整盘写 eMMC。ftrace 已关闭、filter 已清空。
>
> 配套静态证据：[11-HWC-MI_OSD-STATIC-2026-12-23.md](11-HWC-MI_OSD-STATIC-2026-12-23.md)
> （HWC/MI_OSD 反汇编）与 [12-PORT-PREP-DETAIL-2026-12-23.md](12-PORT-PREP-DETAIL-2026-12-23.md)
> （移植准备详细稿）。

## 0. 方法

- 普通 shell：adb `192.168.10.61:5555`。
- 需要 cap 的运行态：板内 `tvroot` init service（完整 caps），或
  `/factory/su -p`（euid 0，用于普通 root 读/写 tracefs 中允许的文件）。
- 物理寄存器：已存在的 `/data/local/tmp/probeRW.ko`（`op=r`，只读）。
- 内核函数：`tracefs` function / function_graph；用 `tvroot` 执行的自触发脚本
  （脚本内自己发 `input keyevent 3` / `am start settings`），避免主机触发与 trace
  窗口错开。脚本和日志都在 `m7642-build/exp/`、`m7642-build/logs/`。
- 原始 DTB：`adb` 通过 `tvroot` 读取 `/sys/firmware/fdt`，本地用 `dtc` 反编译。

## 1. 已动态确认

### 1.1 `/proc/fb` 与 fbN（P0.1）

`cat /proc/fb`：

```text
0 MStar FB
1 MStar FB0
```

sysfs：

```text
fb0/name=MStar FB        virtual_size=1920,1080   bits_per_pixel=32   stride=7680
fb1/name=MStar FB0       virtual_size=1280,2160   bits_per_pixel=32
```

结论：

- **fb0 = built-in `MStar FB`**；**fb1 = vendor `mstar_fbdev_mi` 的 `MStar FB0`**。
- fb0 1920×1080、32bpp、stride 7680，和 built-in 可见路径的尺寸一致。
- fb1 的 `virtual_size=1280,2160` 明确的 `yres_virtual=2160`；与
  `FB_WINDOW_WIDTH=1280/FB_WINDOW_HEIGHT=720` 结合，强烈提示 **3 个 720 行缓冲**
  （`3×720=2160`）；这比此前只看 `1280×720` 的静态记录更精确。该“3 buffers”解释需
  在下一步用 vendor fbdev 的 var/fix ioctl 确认其 buffer count，但只剩这一层核对。

### 1.2 正常运行 Android 的 cmdline / DTB 内存（P0.1、P0.7）

`/proc/cmdline`（实际运行值，非 DTB `chosen/bootargs`）：

```text
root=/dev/mmcblk0p22 init=/init ... delaylogo=true ...
tcon_type_pmu=CS602 tcon_type_gamma=CS602 ... GOPDst=3 ...
tcon_type_extend=ST6451D02-5 total_memory=3145728 ...
recovery_fbaddr=0x2D100000 ...
LX_MEM=0x21600000
LX_MEM2=0x54400000,0x49600000
LX_MEM3=0x180000000,0x40000000
CMA0=RETURN,miu=0,hid=22,sz=0x4000000,st=0x7400000
CMA1=OTHERS_RETURN,miu=0,hid=23,sz=0x1000000,st=0x34400000
```

注意：`/proc/device-tree/chosen/bootargs` 仍然是 `root=/dev/ram0 ... LX_MEM=0x03000000`
这类旧 recovery DTB 字符串，**不能**拿它当 normal 的运行参数；normal 以
`/proc/cmdline` 为准。

live DTB 反编译（`m7642-build/logs/android-normal.dts`）：

- 无标准 `reserved-memory` 节点。
- `memory@20200000 { reg = <0x0 0x20200000 0x0 0x08000000>; }`（仅列 128 MiB）；
  而 `/proc/cmdline` 的 `LX_MEM=0x21600000` 才是 Linux 内核实际使用的主区描述。
- 有 MStar 专用 `buf_tag` 节点，内含堆配额，如
  `directfb_frame1 max_size=0x1200000`、`directfb_frame0 max_size=0x8000000`、
  `mali_gop max_size=0x19000000` 等；它们是 **heap 配额**，不是固定物理 `no-map`。
- `0x2D100000`、`0x2F100000`、`0x30244000` 都在 `LX_MEM` 覆盖的主区内；Android
  没有用标准 DTB 把它们标记为 reserved。因此 Linux 移植必须自己显式保留这些区间
  （或改为使用自己的、不会冲突的内存），不能假设 Android DTB 已经替我们保留了。

### 1.3 HWC 运行实例与配置（P0.2/P0.15）

- 板内 HWC 服务：
  `/vendor/bin/hw/mstar.hardware.hwcomposer.composer@2.3-service`，
  运行 PID 2791；它加载了：
  `/vendor/lib/hw/hwcomposer.m7642.so`、`libmi3.so`、`libutopia.so`、
  `libhwc2onfbadapter.so`、`libhwc2on1adapter.so` 等。
- HWC 进程有 `/dev/mik!osd`、`/dev/gflip` 等 fd；HWC 线程中有
  `hwcVsyncThread` 与 `graphic_mi_work`（后者是 HWC 自己命名的
  `graphic_mi_workthread`，comm 被截成 15 个字符）以及若干 Mali 线程。
- `/vendor/etc/hwcomposer13.ini` 与 `/system/etc/hwcomposer13.ini` **完全相同**
  （md5 `b03a33a3cac9e703e6792402da28de0e`）：

```ini
[hwcomposer]
HWC_GOP_IN_HWWINDOW0 = 0;
HWC_GWIN_IN_HWWINDOW0 = 0;
```

- HWC 动态导入 `MI_OSD_LayerCreate`、`MI_OSD_WindowCreate`、
  `MI_OSD_LayerSetAttr`、`MI_OSD_WindowSetRect`、`MI_OSD_WindowFlipByExternSurface`
  等 libmi3 接口。
- HWC 静态调用图（细则见 [11](11-HWC-MI_OSD-STATIC-2026-12-23.md)）：主显示构造
  **`HWComposerOSD`**（`HWCDisplayDevicePrimary::loadHardWareModules` 0x255c0），
  其 `+4` 为 **`HWComposerDisplayHalMiOsd`**，后者 `+4` 内嵌
  **`HWComposerMiWrapper`**，再由 wrapper 调 libmi3/MI_OSD。三者是同一路径的
  层次，不是可选替代类。
- `hwcomposer:HWC_GOP_IN_HWWINDOW%d` 被
  `HWComposerDisplayHalMiOsd::init` 读取（0x3ad3c–0x3ad48，默认 255 为
  sentinel；`HWC_GOP_IN_HWWINDOW0=0` 被接受并转换到
  `HWCMIWinInfo.eLayerId`）。`HWC_GWIN_IN_HWWINDOW` 字符串在
  `hwcomposer.m7642.so` 中**完全不存在**，所以 ini 的 GWIN 行对本 HWC 无效，
  GWin0 是从“单 primary 窗口 + 运行态 GOP0/win0”推断的。
- HWC 的 `/dev/gflip` 打开/调用点在 `HWComposerDevice::eventWorkThread`
  （`__open_2("/dev/gflip"); ioctl(fd, 0xC0043214, ...)`），
  `0xC0043214` 即 GetVsync；HWC 二进制没有 SetFlip/SetTLB/SetGwin 的 GFLIP 导入。

### 1.4 可见窗口的实际写入路径：MI_OSD，不是 GFLIP（P0.2/P0.3，重要修正）

**GFLIP 侧**

运行时 function trace（`m7642-build/logs/ftrace_calls.out`，UI 触发窗口）：

- `hwcVsyncThread` 每帧调用 `_MDrv_GFLIPIO_IOCtl`（约 60 Hz）；
- 同一过滤器里 `MHal_GFLIP_SetFlipToGop`、`MHal_GFLIP_SetTLBFlipToGop`、
  `_MDrv_GFLIP_SetGwinInfo` 均为 **0 次**。

`gflip_graph_active.out` 的 function_graph（根 `_MDrv_GFLIPIO_IOCtl`）显示子调用：

```text
_MDrv_GFLIPIO_IOCtl
  _MDrv_GFLIPIO_IOC_GetVsync
    MDrv_GFLIP_WaitForVsync
      (schedule_timeout / wait)
```

结论：**stock Android normal 中 `/dev/gflip` 的用途是等待 vsync，不是更新可见
窗口地址或窗口配置**。此前把 GFLIP 列为可见 `W_RBLK` 写者候选的说法必须降级；
GFLIP 的 `SetFlipInfo/SetFlipToGop` 路径在 normal 下没有运行。

**MI_OSD 侧**

`m7642-build/logs/gop_ui.out`（2 s，UI 活动）：

```text
graphic_mi_work-3513: MApi_GOP_GWIN_SwitchGOP <- MI_OSD_LayerBeginConfig
graphic_mi_work-3513: MDrv_GOP_GWIN_SetGwinInfo <- DLC_adp_Init
graphic_mi_work-3513: MApi_GOP_GWIN_SwitchGOP <- MI_OSD_LayerApplyConfig
graphic_mi_work-3513: MApi_GOP_SetConfigEx <- _MI_OSD_WindowReSize
```

`m7642-build/logs/gop_attr_ui.out`（同一类触发，2 s）直接抓到 **20 个约 16.7 ms
的周期**：

- `DLC_adp_Init <- Ioctl_GOP_Select`
- `DLC_adp_Init <- GOP_MapFB2Win`（多数周期出现两次）
- `DLC_adp_Init <- GOPOpen`
- `DLC_adp_Init <- DLC_adp_Init`
- `MDrv_GOP_GWIN_SetGwinInfo <- DLC_adp_Init`
- `MApi_GOP_SetConfigEx <- _MI_OSD_WindowReSize`

同一次 trace **没有**出现 `Ioctl_GOP_SetProperty`、`MHal_GOP_GWIN_SetColorMatrix`
或 `MDrv_GOP_SetGOPEnable2Mode1`。这些是每帧 MI_OSD 窗口配置路径，不是一次性
boot 路径。

可见 `W_RBLK` 的实测值（`probeRW`）：

```text
2026-12-23 18:49  gop-snap:  0x30244000
2026-12-23 19:10  probeRW:   0x2f9a2000
2026-12-23 19:12  probeRW:   0x2f100000
2026-12-23 19:14  probeRW:   0x2f100000
```

W_RBLK 明显变化，而同一时期 GFLIP 的 SetFlipToGop/SetTLB/SetGwinInfo 为 0；
这与“**W_RBLK 由 MI_OSD 每帧的 DLC_adp_Init→MDrv_GOP_GWIN_SetGwinInfo 更新**”
一致。后续静态分析（[11](11-HWC-MI_OSD-STATIC-2026-12-23.md)）确认：

- `MApi_GOP_GWIN_SwitchGOP` → GOPIoctl `0xc03` → `Ioctl_GOP_Select` →
  `DLC_adp_Init`；`DLC_adp_Init` 内 5 处调用 `MDrv_GOP_GWIN_SetGwinInfo`。
- `MDrv_GOP_GWIN_SetGwinInfo`（0x37898c）内 **10 处 `HAL_GOP_SetDram_Addr`**
  （W_RBLK 的静态写入口候选）与 5 处 `HAL_GOP_Write16Reg`（format/alpha/
  geometry 等逐窗口字段候选）；`MApi_GOP_SetConfigEx` 走 `GOPIoctl cmd 2`，
  不直接写 DRAM base。
- HWC 的 `doMiOsdWindowFlip` 确实直接调用
  `MI_OSD_WindowFlipByExternSurface`（Thumb→ARM veneer 0x4a8e8 → PLT 0x1e6e4；
  不是间接函数指针）。
- 可见 W_RBLK 值（0x30244000/0x2f9a2000/0x2f100000）落在
  **`MI_AN_FBDEV_GOP_BUF` 池 `0x2F100000..0x30F00000`**，不在 HWC 自己的
  `MI_AN_HWC_GOP_BUF` 池 `0x28F3A000..0x2A73A000` 内；HWC 代码对
  `MI_SYS_GetMmapLayout` 使用的 ID 是 `0x15b`(FBDEV) 与 `0x15c`(HWC)，
  `directfb_frame1` 是 DTB heap 名而不是 HWC 字符串。**可见 buffer 的确切
  供给者（HWC 的 `getFramebufferMemoryInfo`、vendor fbdev 还是别的 MI_SYS
  客户）仍未动态确认**，但“可见 buffer 属于 FBDEV_GOP_BUF 池”这一地址事实
  已足以影响 Linux 内存/缓冲规划。

### 1.5 当前 Android normal 的 GOP/SC/PNL 关键寄存器（P0.5/P0.6）

`probeRW` 读 4 字节（以实际字节序小端读；原始日志见
`m7642-build/logs/android-normal-gop-a.txt`、`-b.txt`、
`android-normal-sc-pnl-1.txt`、`-2.txt`）：

```text
GOP0 全局 CTRL0 (0x1F240400) = 0x4018          (gop-snap)
GOP0 win0 CTRL0 (0x1F240600) = 0x4051          format5, enable, blend bit14
GOP0 win0 W_RBLK (0x1F240604/608) = 动态，见上
GOP0 win0 HEND (0x1F240614) = 0x0780
GOP0 win0 VEND (0x1F240620) = 0x0438
GOP0 win0 PITCH (0x1F240624) = 0x0780
GOP0 win0 ALPHA (0x1F240628) = 0x80FF
GOP0 win0 W_SIZE (0x1F240640/644) = 0x9000/0x007E  (0x7E9000)
GOP0 CSC control (0x1F240880) = 0x0030
GOP0 W_RBLK_EX (0x1F24060C) = 0
GOP0 BANK_FWR (0x1F240540) = 0
0x1F2405DC = 0
GOP_MUX (0x1F2405F8) = 0x0081
GOP→SC input select (0x1F260014) = 0x0808
GOP enable (0x1F260018) = 0xF800
VOP/Mode1 (0x1F26216C) = 0x00C2
0x1F262014 = 0x0FA7
SC1 mainwin mux (0x1F201754) = 0x000C
SC1 window (0x1F205C04) = 0x0630
SC window enable (0x1F264040) = 0x2C01
PNL sub-bank selector (0x1F206000) = 0x0007
PNL INDIRECT/MOD (0x1F206404) = 0x0FF0
PNL MOD_4A (0x1F206494) = 0x0000
PNL link-ext (0x1F2064B0) = 0x000D
PNL output config (0x1F223C00/04) = 0x5555/0x0055
```

说明/更正：

- `0x1F26216C` 当前为 `0x00C2`，低 2 位=2、bits[7:6]=3；这与报告表中
  “Android Mode1 差 0xC0” 不冲突，实际完整值为 0xC2。
- 动态确认 `0x1F24060C=0`、`0x1F240540=0`、`0x1F2405DC=0`（此前 P1 未抓）。
- 动态确认 `0x1F262014=0x0FA7`（此前 `0x0001`/`0x0FA7` 有争议，normal 运行态
  为 0x0FA7；仍需 boot 同拍确认它何时变化）。
- SC/PNL 值与报告 §4.1 的 Android normal 值一致。

### 1.6 Mode1 / CSC 的时序边界

- 60 Hz 的每帧 MI_OSD 路径中没有 `MDrv_GOP_SetGOPEnable2Mode1`、
  `HAL_GOP_SetGOPEnable2Mode1`、`Ioctl_GOP_SetProperty` 或
  `MHal_GOP_GWIN_SetColorMatrix`。
- 因此 **Mode1/CSC 不是每帧由 MI_OSD 重新写的**。
- `utpa2k.ko` 静态调用关系已看到：
  `Ioctl_GOP_SetProperty -> MDrv_GOP_SetGOPEnable2Mode1 -> HAL_GOP_SetGOPEnable2Mode1`；
  `MDrv_GOP_GWIN_SetGwinInfo` 内部有 `MHal_GOP_GWIN_SetColorMatrix` 分支。
  也就是说，Mode1 只能走 GOP property 0x0A 路径；CSC matrix 只有在
  `MDrv_GOP_GWIN_SetGwinInfo` 的特定分支才会被调用，不是每个窗口更新都写。
- 这还不能区分：Mode1/CSC 是 HWC/MI_OSD 启动时写、其他 Android 启动服务写，
  还是 bootloader 写。静态调用图（谁调用 `GOPIoctl`/`MI_OSD_Init`）和 HWC
  重启 trace 是下一步；当前只确认“不是每帧”。

### 1.7 HWC 服务重启：Mode1 初始化路径（P0.4）

做法：`tvroot` 运行时 trace 打开后，直接 `kill -9 2791` 旧 HWC 进程，让 init
自动 respawn；`onrestart restart surfaceflinger` 使 SF 一起重启。期间 adb 短暂
offline，重启完成后自动恢复。**没有整机重启**（uptime 连续），板子未受影响。

结果（`m7642-build/logs/hwc_restart_kill.out`）：

- 旧 HWC PID 2791，新 HWC PID 16958；SF 2792 → 16956。证明重启成功。
- 新 HWC 启动阶段 trace 到 **16 次**
  `Ioctl_GOP_SetProperty <-GOPIoctl`，其中 **3 次**
  `MDrv_GOP_SetGOPEnable2Mode1 <-Ioctl_GOP_SetProperty`
  → `HAL_GOP_SetGOPEnable2Mode1 <-MDrv_GOP_SetGOPEnable2Mode1`。
  调用线程既有 HWC 主线程，也有 `graphic_mi_work`。
- 因而，**Mode1 组 bits（本次写后结果为 0xC0）由 HWC/MI_OSD 初始化路径通过
  GOP property 0x0A 写入**；不是只有 bootloader 才写。
- 重启前 `0x1F26216C=0xC2`，重启后 `0xC0`；低 2 位（VOP path=2）没有被这次
  HWC 重启恢复。说明 fresh-boot 的 0xC2 还叠加了另一个**非本次 HWC 启动路径**
  的写入（bootloader 或 HWC 启动后的一次性 init 服务）；`0xC0` 本身已确认
  来自 HWC/MI_OSD 启动。
- 同一次 HWC 重启 trace 中 `MHal_GOP_GWIN_SetColorMatrix` 为 **0 次**；
  `MDrv_GOP_GWIN_SetGwinInfo <-DLC_adp_Init` 为 75 次。重启前/后
  `0x1F240880` 都是 `0x30`，没有被清除或重写（至少没有经过该 ColorMatrix
  API）。
- 补做第二轮 HWC 重启（PID 2794 → 9742），并在 filter 中显式加入
  `MDrv_GOP_SetCSCCtrl` / `MHal_GOP_SetCSCCtrl`：
  - `Ioctl_GOP_SetProperty <-GOPIoctl` 16 次；
  - `MDrv_GOP_SetGOPEnable2Mode1 <-Ioctl_GOP_SetProperty` 3 次；
  - **`MDrv_GOP_SetCSCCtrl` = 0、`MHal_GOP_SetCSCCtrl` = 0、
    `MHal_GOP_GWIN_SetColorMatrix` = 0**（`m7642-build/logs/hwc_restart_csc.out`）。
  - 因而 **CSC 0x30 也不是 HWC/ MI_OSD 启动经这些 GOP/CSC API 写的**；它的
    候选进一步收窄到 bootloader/更早的一次性初始化或不在这些命名函数里的
    低层路径。精确写者仍未闭合。
- HWC 重启后屏幕仍正常：`screencap` 成功取得完整 1920×1080 图像（TCL 首页、
  各栏目封面和文字均正常；见 `m7642-build/logs/after-hwc-restart-thumb.png`）。
  `/sys/class/graphics` 与隐藏 UI 层未在这一步重新验证。

补充：`setprop ctl.restart vendor.hwcomposer-2-3` 在 tvroot 的 shell SELinux
context 下被 property service 拒绝；可用的运行时重启方式是 **kill HWC 进程让
init respawn**。这不会出串口、不必重启整机，但会导致短暂 adb/SF 断线。

随后做了一次**冷 powercycle**（智能插座断电/上电 + IR POWER）验证基线：
uptime 归零、HWC 2794/SF 2795 重新启动、`sys.boot_completed=1`，Mode1 恢复
`0xC2`、CSC 保持 `0x30`、GOP_MUX `0x81`、GOP enable `0xF800`，W_RBLK 为新的
动态值（`0x2f9a2000`）；tracefs 保持 `nop` / `tracing_on=0`。说明 HWC 重启
造成的 `0xC0` 是运行态覆盖，冷启动仍恢复 stock 基线。

第二轮 HWC 重启（CSC 控制函数补 trace）后再次冷 powercycle：HWC 2794 /
SF 2797，`sys.boot_completed=1`，Mode1 `0xC2`、CSC `0x30`、W_RBLK `0x2f9a2000`
再次复现；板卡最终留在 stock Android normal。以上两次冷启动都未见显示/启动
回归，说明 run-time trace + HWC 重启没有留下持久改变。

## 2. 仍未闭合（不要写成结论）

1. **Mode1：** HWC 进程启动已确认会写 bits `0xC0`；fresh-boot 的
   `0x1F26216C=0xC2` 中低 2 位（VOP path=2）由哪条更早/一次性路径补上，
   仍未闭合。**CSC `0x30`：** HWC 启动、每帧、HWC 重启都没有调用
   `MDrv_GOP_SetCSCCtrl` / `MHal_GOP_SetCSCCtrl` /
   `MHal_GOP_GWIN_SetColorMatrix`；写者更可能是 bootloader/更早一次性初始化
   或未命名低层路径，需要 mboot/更早 boot 阶段 trace。
2. **HWC 类已闭合，剩余的是 MI_OSD 内部映射：** top-level 为
   `HWComposerOSD`，下含 `HWComposerDisplayHalMiOsd` 和
   `HWComposerMiWrapper`；`HWC_GOP_IN_HWWINDOW0=0` 被读并映射到称为
   `HWCMIWinInfo.eLayerId`，`HWC_GWIN_IN_HWWINDOW0` 未被读。**GWin0 与
   `eLayerId→GOP/GWin` 的 MI_OSD 内部字段映射**仍只有运行态/单窗口推断，
   未动态闭合。
3. **W_RBLK 的静态路径已到函数级：** `Ioctl_GOP_Select → DLC_adp_Init →
   MDrv_GOP_GWIN_SetGwinInfo`，其中 10 处 `HAL_GOP_SetDram_Addr`；具体
   哪一个/哪些调用在所有帧写 W_RBLK、以及每条分支条件仍未逐指令解码。
4. **可见 buffer 的供给组件：** 可见 W_RBLK 地址落在 FBDEV GOP pool
   `0x2F100000..0x30F00000`，不在 HWC_GOP pool `0x28F3A000..0x2A73A000`；
   HWC 使用了 `MI_SYS_GetMmapLayout` ID 0x15b/0x15c。HWC 的
   `getFramebufferMemoryInfo`/vendor fbdev/其他 MI_SYS 客户中，究竟谁提供可见
   地址，尚未动态确认。
5. **fb1 `yres_virtual=2160` 是否就是 3 个 720 行 buffer**；需 var/fix 或
   vendor 驱动源码确认。
6. **下半屏条纹根因**：本轮的写者/每帧路径修正没有直接证明条纹来源；
   SC/TG/TCON/Mode1/GOP_MUX 的全部最终对齐关系仍未闭合。

## 3. 复现路径

```text
# HWC 进程/线程/fd（需要 root/cap）
adb shell /factory/su -p -c 'cat /proc/2791/task/*/comm | sort | uniq -c'
adb shell /factory/su -p -c 'ls -l /proc/2791/fd | grep -E "gflip|mik|osd"'

# fbN
adb shell /factory/su -p -c 'cat /proc/fb'
adb shell /factory/su -p -c 'cat /sys/class/graphics/fb0/name /sys/class/graphics/fb1/name'

# cmdline / DTB
adb shell /factory/su -p -c 'cat /proc/cmdline'
adb shell /factory/su -p -c 'cat /sys/firmware/fdt' > android-normal.dtb
dtc -I dtb -O dts -o android-normal.dts android-normal.dtb

# 物理寄存器（示例；完整命令在日志对应的脚本中）
tvroot.sh 'rd(){ ... probeRW.ko ... }; rd 0x1F240600; ...'

# ftrace 日志
m7642-build/logs/ftrace_calls.out         # 4 个 GFLIP 函数，UI 触发
m7642-build/logs/gflip_graph_active.out   # function_graph, GetVsync
m7642-build/logs/gop_ui.out               # MI_OSD LayerSwitching/SetWinInfo
m7642-build/logs/gop_attr_ui.out          # 20 个 16.7ms 周期的 MI_OSD 路径
```

## 4. 下一步动态测试（按优先级）

1. **HWC 重启 trace**：启用 trace 后重启 `vendor.hwcomposer-2-3` / 重新初始化
   MI_OSD，抓 `Ioctl_GOP_SetProperty`、Mode1 函数、ColorMatrix 函数、以及
   `MI_OSD_LayerCreate/WindowCreate` 的调用；重启前后读
   `0x1F26216C`、`0x1F240880`。目的是闭合 Mode1/CSC 的启动时机与 HWC 初始化
   trace 路径。注意：该动作会短暂重启 SurfaceFlinger/HWC，执行前记录当前显示
   状态并准备冷 powercycle 回退。
2. 等待/复核 HWC→MI_OSD 静态调用图（子任务 `hwc-static` 报告）。
3. 与移植计划一起开一个最小 Linux 迭代（见 porting 文档），不要在此前继续
   做更多会淹掉 trace buffer 的高频函数过滤。

