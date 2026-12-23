# 06 — Android 用户态/HWC/fbdev 与 built-in/vendor 双路径边界

日期：2026-12-23（静态确认；板当前不可达，未做 adb/串口/网络/动态测试）

范围：built-in `mstar_fb`/系统 fb0 与 vendor `mstar_fbdev_mi`/FBDEV0 的注册、fbN、
设备节点、`FB_LAYER_ID`、`FB_MMAP_ID`、GOP index、内存映射和用户态访问；
HWC/composer/imgdisp/mmdisp/libmi3/libutopia 的可用性与导入/导出关系；
从用户态到 `MI_OSD_LayerCreate`/`WindowCreate`/`MApi_GOP_GWIN_SetWinInfo` 的
证据链；目标 A（normal 可见 GOP0 window）与目标 B（built-in fb0 自身窗口）；
以及对既有 dual-fbdev、channel-order、CSC0x30/Mode1 C0 结论的复核。

本文的“在板二进制”指题目给出的 Android Image、vendor `.ko`、Android 用户态
`.so`、`android-gop-dump.txt`/`android-sc-dump.txt` 运行态快照和 ftrace。
`kernel_mstar-main`、`mstar-4.9`、当前 Linux `mstar-gflip`/`mstar-pnl` 只作
机制参考，不能单独作为最终结论。

---

## 0. 必答结论（先给答案）

### 0.1 Android normal 的可见 GOP0 window 由谁建立？静态能确认到什么程度？

**已确认：不是 built-in `mstar_fb`/系统 fb0 的窗口。**

证据链（全部来自在板二进制/运行态）：

1. built-in `_fb_gwin_update()`（Image `0xffffff80088f27a8`）在写
   `_MDrv_GOP_SetGwinInfo` 前把 `clrType` 设为 **7**（`E_DRV_GOP_COLOR_ABGR8888`，
   见 `0xffffff80088f281c: mov w3,#7`）。
   运行态 `GOP0 win0 W_CTRL0=0x4051`，bits[7:4] = 5 = `E_DRV_GOP_COLOR_ARGB8888`，
   不是 7。
2. built-in fb0 的 `smem_start` 来自 early_param `recovery_fbaddr`，env bootargs
   中 `recovery_fbaddr=0x2D100000`；运行态可见窗口 `W_RBLK=0x30244000`，
   与 0x2D100000 不同，也不在 fb0 的 `smem_len=0x7E9000` 范围内。
3. 在板 `mstar_fb_pan_display`（`0xffffff80088f2868`）先比较
   `current->comm` 与字符串 `recovery`；只有匹配才调用 `_fb_gwin_update` 并
   使能窗口。在板 `mstar_fb_blank`（`0xffffff80088f26d0`）也比对 `recovery`，
   不匹配返回 `-EINVAL`。正常 Android 的 surfaceflinger/hwcomposer 不匹配，
   故 built-in fb0 **在 normal 不更新窗口、blank 也不生效**。
4. 因此 normal 可见 GOP0 win0 的格式/地址**不是 built-in fb0 的写入结果**；
   在确认 bootlogo GOP=GOP2 的前提下，最合理的解释是 bootloader 之后由另一条
   厂商用户态/MI_OSD 路径写入（不能排除 bootloader 本身留下初值，但
   `W_RBLK=0x30244000` 与 bootlogo 固定缓冲不同）；它与 `MI_OSD` 的
   ARGB8888 32FB 窗口模型一致。

**已确认：内核侧存在 `MI_OSD` 路径，且运行态确有用户态通过 `/dev/mik!osd`
访问它。**

- 在板 `mik.ko` 的 `MI_OSD_LayerCreate`（模块内 `0x17f320`）：
  - `0x17f3f8: ldr w22,[x21]` 取第一个参数 `config[0]`；
  - 要求 `<=4`，`0x17f498: uxtb w26,w22`；
  - `0x17fab4: bl MApi_GOP_GWIN_SwitchGOP`，参数就是 `w26`。
  即 **`config[0]` 就是 GOP index**。
- 在板 `mik.ko` 的 `MI_OSD_WindowCreate`（`0x169460`）调用
  `MApi_GOP_GWIN_CreateWin_Assign_32FB`（调用点 `0x169e7c`）。
- 在板 `utpa2k.ko` 导出并实现 `MApi_GOP_GWIN_SwitchGOP`（`0x367e78`）、
  `MApi_GOP_GWIN_CreateWin_Assign_32FB`（`0x36d040`）、
  `MApi_GOP_InitByGOP`（`0x36b380`）。
- 运行态 ftrace（`android-ftrace-routing2-2026-12-23.txt`）抓到：
  `MApi_GOP_SetConfigEx <- _MI_OSD_WindowReSize <- MI_OSD_LayerSetAttr <-
  MI_DEV_UserCopyDoSetAttr <- MI_DEV_UserCopyIoctl <- compat_SyS_ioctl`
  （任务 `graphic_mi_work`），即确有一条用户态 ioctl 在运行时驱动 MI_OSD layer。
  但该 trace 没有记录发起 ioctl 的**用户进程名**。

**未确认：究竟是哪一个用户态进程/库调用
`MI_OSD_LayerCreate`/`MI_OSD_WindowCreate` 建出了 GOP0 win0。**

- 在板启动脚本 `init.fusion.rc.orig` 只给出 `start vendor.hwcomposer-2-3`、
  `start surfaceflinger`，没有给出 `vendor.hwcomposer-2-3` 的 service 定义
  和可执行文件；该实现二进制未取得。
- 题目给出的 `mstar.hardware.hwcomposer.composer@2.3.so` 只是 HIDL 接口/传输层
  （`Bn/Bp/Bs` 与 `IComposer` 生成代码），**不链接** `libmi3.so`、
  `libutopia.so`、`libimgdisp.so`，不是 HWC 实现。
- `libimgdisp.so` 中存在 `hwcomposer:HWC_gop_MMGRAPHICDISP` 与
  `/system/etc/hwcomposer13.ini`，且 `mstar.hardware.imgdisp@1.0-impl.so`
  会 `dlopen` 它；但 `/system/etc/hwcomposer13.ini` 未取得，无法确认 HWC
  是否、以及怎样用这条 GOP 直写路径。
- 运行态 ftrace 滤波了 `MI_OSD_LayerCreate`/`MI_OSD_LayerDestroy` 但当时没有
  命中（routing3），没有 boot-time 的 `MI_OSD_LayerCreate` 调用栈。

**结论的准确表述：**

> normal 可见 GOP0 win0 **不是 built-in fb0 的窗口**，这是静态已确认的；
> 它不可能是 built-in fb0 在 normal 的写入结果；更可能是 bootloader 之后的
> 厂商用户态路径写入，其中最可能是 HWC 服务
> （`vendor.hwcomposer-2-3`）经 `libmi3` 的 MI_OSD 层创建（运行态 MI_OSD
> ioctl 和 ftrace 支持），或者经 `libimgdisp`/`libutopia` 的 GOP 直写路径
> （`libimgdisp` 的字符串与导入支持）；**具体用户态入口和目标 window 的
> 创建函数，因 HWC 实现和 `hwcomposer13.ini` 缺失，不能静态下定论。**

### 0.2 系统 fb0 与 vendor FBDEV0 的区别（一句话版）

| | 系统 fb0 / built-in `mstar_fb` | vendor `mstar_fbdev_mi` FBDEV0 |
|---|---|---|
| 驱动 | Android Image built-in，platform driver 名 `Mstar-fb`，`MStar FB` | `mstar_fbdev_mi.ko`，platform driver `Mstar-fbdev`，名字 `MStar FB%d` |
| 注册时间 | 内核 built-in init（在用户态之前） | `on early-boot` 的 `insmod` |
| 编号 | 通常 fb0 | 后注册，通常 fb1（未抓 `/sys` 复核） |
| 配置来源 | bootargs `recovery_fbaddr` + 1920x1080 固定变量 | `OsdDefine.ini [FBDEV0]`：`FB_LAYER_ID=1`、1280x720、format 8、`FB_MMAP_ID=364`、`FB_DFB_RESERVED=1` |
| GOP | 硬编码 GOP0 win0 | 由 `MI_OSD_LayerCreate config[0]=FB_LAYER_ID` 推出；本板为 GOP1（字段级/调用级强证据，见 §4） |
| 格式 | `_fb_gwin_update` 用 ABGR8888(7) | window 配置 format 8（RGB555YUV422） |
| 缓冲 | `recovery_fbaddr=0x2D100000`，`0x7E9000` | `FB_MMAP_ID=0x16C` 查 `MI_SYS_GetMmapLayout`；mik 名称表 0x16C = `directfb_frame1` |
| 正常 Android 可见性 | `pan_display`/`blank` 被 `comm==recovery` 门控，normal 不更新 | 运行态 GOP1 win0 disabled；不是当前可见 GOP0 层 |
| 用户态访问 | `/dev/fb0` + mmap（物理 `smem_start+0x20000000`），但 normal 不显示 | 经 MI_OSD layer/window/surface；注册 fbN 并 `remap_pfn_range` |

### 0.3 因缺失库/文件而无法确认的项

1. **HWC 真实实现**：`vendor.hwcomposer-2-3` 的可执行文件（及其 service rc）未取得，
   无法确认 HWC 用哪条路径（libmi3 MI_OSD / libimgdisp / 直写 `/dev/gflip`）。
2. **`/system/etc/hwcomposer13.ini`** 未取得，无法确认
   `hwcomposer:HWC_gop_MMGRAPHICDISP` 指向哪个 GOP，也无法确认
   `libimgdisp` 是否参与可见 UI。
3. **`mstar.hardware.imgdisp@1.0.so`**、**`mstar.hardware.mmdisp@1.0.so`**
   （impl 的 NEEDED 接口库）未在证据中。
4. **HWC service 的 `.rc`/可执行文件** 未取得；只能从 `init.fusion.rc.orig`
   知道 `start vendor.hwcomposer-2-3`。
5. **运行态 `/sys/class/graphics/fb*`、`/proc/fb`** 未取得，故 fbN 编号只能推断。
6. **`[parent+0x880]` 指针赋值点**（mstar_fbdev_mi 中把解析表项接到
   layer-config 对象的 store）未定位；见 §4 的限定。
7. **`MI_OSD_LayerCreate` 的 boot-time 调用者** 未抓到；ftrace 只有运行态
   `LayerSetAttr`，没有 LayerCreate/WindowCreate 的调用栈。
8. **`/dev/gflip` 的实际用户** 未确认：该节点存在且 `init.fusion.rc` 有
   `restorecon /dev/gflip`，`libutopia.so` 含 `/dev/gflip` 与 `GOPIoctl`，
   但不能静态证明 HWC/bootvideo 使用了它。

### 0.4 移植时选 A 还是 B？

**目标 A（normal 可见 GOP0 window）才是 Android normal 的实际可见路径，也应作为
“对齐 Android normal 显示”的主目标。**

依据：

- 运行态唯一 enabled window 是 GOP0 win0，`W_CTRL0=0x4051`（enable=1、
  format=5 ARGB8888、blending=1），`W_SIZE=0x7E9000`，`W_ALPHA=0x80FF`；
- built-in fb0 自身的窗口是 format7、地址 `0x2D100000`，且 `pan_display`/
  `blank` 在 normal 进程名下均不生效；因此 B 不是当前可见 UI 的等价实现；
- `GOP1 win0`/`GOP2 win0` 在快照中 disabled，vendor `[FBDEV0]` 的 format8/
  FB_LAYER_ID=1 与可见的 format5/GOP0 也不符；
- 当前 Linux `mstar-gflip` 的 `mstar_gflip_show` 写 format5（32bpp）并默认
   `gop-instance` 被当前 Linux DT 的 `mstar,gop-instance=<0>` 覆盖为 GOP0
   （`m7642-build/kernel/linux-full/arch/arm64/boot/dts/mstar/m7642-tcl-65s535d.dts`
   第 334-335 行），方向与 A 一致；
  但它在 `mstar_gflip_show` 固定写 `C_CSC=0x000D`，与 A 的运行态 `CSC=0x30`
  不同，需要按 A 修正/复核。

**选择 B 仅适用于：** 目标是复刻 built-in `mstar_fb`/recovery fbdev 的语义、
或只做 recovery 环境的 static fbdev；它不能作为 normal Android 可见 UI 的
替代。若为了快速点亮而先做 B，必须明确它不会自动得到 normal 的 format5/
CSC0x30/blending/动态 buffer 与 HWC 层行为。

---

## 1. 证据清单

### 1.1 在板二进制、配置与运行态快照

| 文件 | md5 | 用途 |
|---|---|---|
| `m7642-build/tmp/android-kernel.bin` | `6c650b9c2ffcfa43d1e11615d1bb286a` | Android Image；built-in `mstar_fb`/`mstar-gflip`、`MStar FB`/`Mstar-fb`/`recovery_fbaddr`/`recovery` 串 |
| `m7642/Documentation/mstar/m7642/reference/m7642-android-kernel-symbols.txt.gz` | `6c0ca492976757c7b0dadde6f473700d` | Android Image 符号表；`mstar_fb_probe/init`、`_fb_gwin_update`、`mstar_fb_pan_display/blank/mmap`、`platform_device_register` 等 |
| `m7642/tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko` | `4a31f2e8f4ea962b89bc63577ab7ac1a` | GOP/XC/PNL kernel API；`/proc/utopia` |
| `.../mik.ko` | `b359a428e281612cb03f315475581935` | MI_OSD/MI_DISP kernel API；`/dev/mik!*`、`MI_OSD_LayerCreate/WindowCreate` |
| `.../xcker.ko` | `1683036713986bdfb3fe61019de197e3` | PNL/MI_DISP_IMPL_XC；channel-order 的写者 |
| `.../mstar_fbdev_mi.ko` | `5b67f5d94d9b1321064aa878e7e33cd6` | vendor FBDEV0；`[FBDEV0]` 解析、MI_OSD layer、`register_framebuffer` |
| `.../dtv_driver.ko` | `9d7135c07c3732ae7c2702d697a93f48` | 另一条 MI_OSD/MTGOSD 调用方（本报告只作旁证） |
| `m7642-build/analysis/libutopia.so` | `ba4c29b0401bf87ce5b0e46a078a3af5` | MStar SDK 用户态低层库；`/proc/utopia` |
| `m7642-build/analysis/libmi3.so` | `b853fefdb41072b8e59d379d8fed2d6d` | MI API 用户态实现；`/dev/mik!osd` |
| `m7642-build/analysis/libimgdisp.so` | `181df4043ef4a01de3be74b37f341dac` | ImageDisp/GOP 直写路径；`hwcomposer:HWC_gop_MMGRAPHICDISP` |
| `m7642-build/analysis/android-libs/mstar.hardware.hwcomposer.composer@2.3.so` | `4cba0ed8d25f938583eefb839634dda2` | HIDL 接口/传输层，不是 HWC 实现 |
| `m7642-build/analysis/android-libs/mstar.hardware.imgdisp@1.0-impl.so` | `c466ce730d6d64c5a424abbbf58cffbb` | HIDL impl；`dlopen(libimgdisp.so)` |
| `m7642-build/analysis/android-libs/mstar.hardware.mmdisp@1.0-impl.so` | `7d6ba0537f4b711a4a73df9552770b6d` | HIDL impl wrapper |
| `m7642-build/analysis/android-libs/libmmdisp.so` | `f5f1aaa8f912d519f90a7dfa79656510` | mmdisp HIDL 客户端 wrapper |
| `m7642-build/backups/dtb.img` | `b3e1886db49b2299e363bf1f611e7d97` | DTB：`gflip` 节点、`directfb_frame0/1`、`buf_tag`、`chosen/bootargs` |
| `m7642-build/backups/env-20261204-233433-primary.bin` | `84933171c3a275002d5ae01b65662ef8` | env/bootargs：`recovery_fbaddr`、`MI_*`、`bootlogo_gopidx` |
| `.../env-20261204-233433-backup.bin` | `84933171c3a275002d5ae01b65662ef8` | 与 primary 相同 |
| `m7642-build/tmp/tvconfig-extract/config/OSD/OsdDefine.ini` | `38ecb1c8e6a7a9b6dcf7482a7d904eb3` | `[MBOOTLOGO]`、`[FBDEV0]` |
| `.../config/OSD/OsdConfig.ini` | `532727177891cf396b9330a65b7236e8` | layer zorder/dst/VQ |
| `.../config/panel/ID108_UD_VB1_8LANE_CSOT_URSA.ini` | `8eed62ab9c8ecdddeab4b3e47da452b9` | 面板 3840x2160，OSD 1920x1080 |
| `.../config/MMAP/MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h` | `e82ddb7b9dd720ed873b64f1c7898579` | 3G Android MMAP：`MI_AN_HWC_GOP_BUF` 等 |
| `m7642-build/tmp/init.fusion.rc.orig` | `8e6eaea0a31e2509227591dbcaa60880` | 启动顺序：`insmod mstar_fbdev_mi.ko`、`start vendor.hwcomposer-2-3` |
| `m7642-build/analysis/android-gop-dump.txt` | `0a4b3f56424902cb11fdda4101f7c652` | 运行态 GOP0/1/2 寄存器 |
| `m7642-build/analysis/android-sc-dump.txt` | `574d16e4fb8ca17dee347e32a2be6f1e` | 运行态 `0x1F260018`、`0x1F26216C` 等 |
| `m7642/Documentation/mstar/m7642/notes/static/android-ftrace-routing2-2026-12-23.txt` | `8e260dacaa63e63a33d06d3ee4d9415c` | 运行态 `MI_OSD_LayerSetAttr→...→MApi_GOP_SetConfigEx` |
| `.../android-ftrace-runtime-2026-12-23.txt` | `16f0deeb971beb02a81669838f23ccfa` | MI_DISP/MI_OSD 相关 ftrace（未命中 LayerCreate） |
| `.../display-android-scmux-2026-12-23.txt` | `2794d5f0ffb851e2892b7d58a4a0401a` | 运行态 `0x1F201754=0x0C`、`0x1F205C04=0x0630` |

### 1.2 参考源码（只作机制参考）

- `m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/drv/graphic/mdrv_graphic_io.c`
- `m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/drv/graphic/mdrv_graphic.c`
- `m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/hal/m7322/graphic/mhal_graphic.c`
- `m7642-build/ref/m7642-hal/graphic/mhal_graphic.c`
- `m7642-build/ref/m7642-hal/gflip/mhal_gflip_reg.h`
- `m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-gflip.c`
- `m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-pnl.c`

参考源码已多次与在板 Image 不一致，不能替代在板二进制结论（例如：

- 参考 `mstar_fb_blank` 直接 `return 0`；在板 Image `mstar_fb_blank`
  `0xffffff80088f26d0` 有 `comm=="recovery"` 门控，不匹配返回 `-EINVAL`。
- 参考 `_fb_gwin_update` 与在板 Image 的 `clrType=7` 一致，但当前 Linux
  `mstar-gflip.c` 的 `mstar_gflip_show` 用 format5 并写 `C_CSC=0x000D`，
  与在板参考路径又不相同。
）

---

## 2. 用户态库与 HIDL/fbdev 的实现边界

### 2.1 库性质总表

| 库 | md5 | NEEDED（关键） | 性质 | 关键事实 |
|---|---|---|---|---|
| `libutopia.so` | `ba4c29b0…` | `libcutils`/`liblog`/`libc++`/`libc`/`libm`/`libdl`（无其它厂商 NEEDED） | **真实低层实现** | `UtopiaOpen 0x6f7180`；打开 `/proc/utopia`，ioctl 命令 `0xC00C5501`；导出 `MApi_GOP_*`/`MDrv_GOP_*`/`HAL_GOP_*`；也含 `/dev/gflip` 与 `GOPIoctl 0x1e33b8` |
| `libmi3.so` | `b853fefd…` | `libutopia` | **真实 MI API 实现** | 导出 `MI_OSD_*`/`MI_DISP_*`；字符串 `/dev/mik!osd`；`MI_OSD_LayerCreate 0x5a7d1` 发 ioctl `0xC0241403`（32 字节 config）；`MI_OSD_WindowCreate 0x5c335` |
| `libimgdisp.so` | `181df404…` | `libutopia`、`libmi3` | **真实 GOP/ImageDisp 实现** | 导出 `ImageDisp_*`、`OSD_SurfaceCreate`；导入 `MApi_GOP_GWIN_Create32FBFrom3rdSurf`、`MApi_GOP_GWIN_SetWinInfo`、`MI_OSD_*`；读 `/system/etc/hwcomposer13.ini`，串 `hwcomposer:HWC_gop_MMGRAPHICDISP` |
| `mstar.hardware.hwcomposer.composer@2.3.so` | `4cba0ed8…` | 仅 HIDL 库（`graphics.common@1.0/1.1`、`composer@2.1/2.2`、`libhidl*`、`libhwbinder`、`libc++`…） | **HIDL 接口/传输层（非实现）** | 只有 `BnHwComposer`/`BpHwComposer`/`BsComposerClient`/`IComposer` 生成代码；**NEEDED 不含** `libmi3`/`libutopia`/`libimgdisp`；自定义方法 `getCurTiming`、`getOsdWidth`、`getOsdHeight`、`getVendorUsage` |
| `mstar.hardware.imgdisp@1.0-impl.so` | `c466ce73…` | `mstar.hardware.imgdisp@1.0.so`、`libhidl*` | **HIDL wrapper** | `HIDL_FETCH_IImgDisp`；导入 `dlopen`/`dlsym`；字符串 `libimgdisp.so` 与 `ImageDisp_init/open/...` |
| `mstar.hardware.mmdisp@1.0-impl.so` | `7d6ba053…` | `mstar.hardware.mmdisp@1.0.so`、`libhidl*`、`libvsyncbridge` | **HIDL wrapper** | 导出 `MmDisp` 实现类；`mmDispInit/Open/Flip/Wait/...`；不直接链接 `libmmdisp.so` |
| `libmmdisp.so` | `f5f1aaa8…` | `mstar.hardware.mmdisp@1.0.so`、`libhidl*` | **客户端 wrapper** | 字符串 `Fail to IMmDisp::getService()`；`mmDispGetCmd/GetState/Init` 等 HIDL 客户端 |

### 2.2 用户态到内核的分界

```text
libmi3  --(/dev/mik!osd ioctl)-->  mik.ko  --(MApi_GOP_* imports)-->  utpa2k.ko  --> GOP/OSD 寄存器
libutopia --(UtopiaOpen: /proc/utopia, ioctl 0xC00C5501)--> utpa2k.ko
libutopia --(/dev/gflip GFLIPIO 路径)--> built-in mstar-gflip 驱动（在板 Image）
libimgdisp --(链接)--> libutopia + libmi3；自身再读写 /system/etc/hwcomposer13.ini
imgdisp HIDL impl --(dlopen libimgdisp.so)--> ImageDisp_*
```

关键确认：

- 在板 `utpa2k.ko` 的 `init_module`（`.init.text`）调用 `proc_create_data` 创建
  `/proc/utopia`（串 `utopia`）和 `/proc/utopia2k/mpoolinfo`；与
  `libutopia.so` 的 `UtopiaOpen` 打开路径互相印证。
- `libmi3.so` 的 MI_OSD 代码走 `/dev/mik!osd`；`mik.ko` 的设备层把请求交给
  `MI_DEV_UserCopy*`（ftrace 栈可见）。
- `libutopia.so` 的 `MApi_GOP_*` 在用户态实现，但最终仍通过
  `GOPIoctl`/`UtopiaIoctl` 与 kernel 侧（utpa2k）交互；kernel 侧
  `utpa2k.ko` 导出 `MApi_GOP_*` 实现供 `mik.ko` 等模块调用。
- `libimgdisp.so` 不是 HWC：它只提供 image/GOP 显示功能；`mstar.hardware.imgdisp
  @1.0-impl.so` 是它的 HIDL 包装。
- 题目给出的 HWC `.so` 是**接口**而不是 HWC 服务；不能把它当成
  `vendor.hwcomposer-2-3` 的实现。

### 2.3 缺失/未取得的厂商库与文件

- `vendor.hwcomposer-2-3` 的可执行文件/service rc（实际 HWC 实现）。
- `/system/etc/hwcomposer13.ini`（`libimgdisp` 的 GOP 选择配置）。
- `mstar.hardware.imgdisp@1.0.so`、`mstar.hardware.mmdisp@1.0.so`
  （impl 的 NEEDED 接口库；未出现在证据目录）。
- `libmutils.so`、`libiniparser.so`、`libteec.so`（`libimgdisp`/`libmi3`
  NEEDED 中可见，未取得）。
- `libvsyncbridge.so`（mmdisp impl NEEDED）。
- 运行态 `/sys/class/graphics/fb*`、`/proc/fb`、`/dev/fb*` 列表。

---

## 3. 端到端调用/数据流程

### 3.1 内核 built-in 路径（在板 Image 确认）

```text
early_param("recovery_fbaddr", MDrv_SYS_SetGraphicAddr)
  └─ mstar_fb_fix.smem_start = 0x2D100000
     (env bootargs 中 recovery_fbaddr=0x2D100000)

mstar_fb_init (0xffffff80090deda0)
  ├─ __platform_driver_register("Mstar-fb" driver)
  └─ platform_device_register

mstar_fb_probe (0xffffff80090dea00)
  ├─ framebuffer_alloc
  ├─ 复制 fix/var（"MStar FB" 固定结构；默认 1920x1080，32bpp）
  ├─ _MDrv_GRAPHIC_GetXCTiming / MDrv_GRAPHIC_GetPixelModeSupport
  ├─ _fb_buf_init(pinfo, 0x2D100000)
  ├─ _fb_gwin_init → _MDrv_GRAPHIC_Init(GOP0)/HMirror/VMirror/OutputColor/SetGOPDst/...
  ├─ fb_alloc_cmap
  └─ register_framebuffer → 系统 fb（通常 fb0）
```

- `_fb_gwin_update`（`0xffffff80088f27a8`）：
  - `0xffffff80088f2808` `_MDrv_GRAPHIC_MIUSel(GOP0,0)`；
  - `0xffffff80088f281c` `mov w3,#7`（`clrType=ABGR8888`）；
  - `0xffffff80088f2840..2854` 填 H/V/Pitch 后调
    `_MDrv_GOP_SetGwinInfo(GOP0,0,..)`、`_MDrv_GRAPHIC_UpdateReg(GOP0)`。
- `mstar_fb_pan_display`（`0xffffff80088f2868`）：
  - `bl strcmp(current->comm, "recovery")`；只有相等才调
    `_fb_gwin_update` 和 `_fb_gwin_enable`。
- `mstar_fb_blank`（`0xffffff80088f26d0`）：同样的 `comm` 门控；不匹配返回
  `-EINVAL`。
- `_mstar_fb_mmap`（`0xffffff80088f25f8`）：
  - 取 `pinfo->fix.smem_start`，加 `MIU0_BUS_OFFSET`（在板为 `0x20000000`）
    后 `>> PAGE_SHIFT`，设置 `vma->vm_pgoff`，再 `remap_pfn_range`；
  - 即 `/dev/fb0` 的 mmap 映射物理 `0x2D100000 + 0x20000000` 的
    `smem_len=0x7E9000` 区域。

注：上面 `_fb_buf_init`/`_fb_gwin_init` 是参考源码函数名；在板 `mstar_fb_probe`
中对应逻辑被内联，符号表中没有独立符号。在板可直接确认的是
`_MDrv_GRAPHIC_Init`/`GetXCTiming`/`SetGwinInfo`/`UpdateReg` 等调用和
`register_framebuffer`。

### 3.2 vendor mstar_fbdev_mi 路径（在板模块确认）

```text
init_module (0x840)
  └─ __platform_driver_register("Mstar-fbdev") + platform_device_register
     (probe 在 .init.text，读 OsdDefine.ini，失败则 probe 返回)

mstar_FB_InitContext (0x3780)
  └─ MI_OSD_Init (调用点 0x37b0) → mik.ko MI_OSD_Init (0x1818b0)

vendor [FBDEV0] 解析 helper（.text 0x920 起；注意不是 0x1d78 的 `_fb_ParseOsdcINI`）
  ├─ 读 OsdDefine.ini [FBDEV0]
  │    FB_LAYER_ID=1            -> controller+0x04
  │    FB_WINDOW_WIDTH=1280     -> controller+0x14，并复制到 +0x1c
  │    FB_WINDOW_HEIGHT=720     -> controller+0x18，并复制到 +0x20
  │    FB_WINDOW_FORMAT=8       -> (u8) 格式字段
  │    FB_MMAP_ID=364 (0x16C)   -> controller+0x6e；随后
  │        MI_SYS_GetMmapLayout(0x16C, &layout)  (调用点 .text+0xd28)
  │        controller+272 = layout.field8 + layout.field16
  │        controller+280 = layout.field24
  │        controller+284 = layout.field4 (MIU?)
  └─ 以 "MStar FB%d" 生成每控制器名（.text+0x9f8 的 snprintf）

helper at module .text+0x2348（既有文档称 `_fb_miosd_init`；调用者传入
x0 = [parent+0x880]，即对象 x22）
  ├─ mstar_FB_getCurTiming -> 当前 timing
  ├─ [x22+28] = current width, [x22+32] = current height
  ├─ mstar_FB_LayerCreate(x0=x22+4, x1=&handle)
  │    -> MI_OSD_LayerCreate(config=x22+4, ...)
  │       此时 config[0] = *(u32*)(x22+4) = FB_LAYER_ID = 1
  ├─ mstar_FB_WindowCreate(x0=x22, ...) -> MI_OSD_WindowCreate
  └─ mstar_FB_SurfaceCreate(x0=x22+0x78, ...) -> MI_OSD_SurfaceCreate

register_framebuffer 调用点 .text+0x614
  (对 fbdevControllers 数组逐个 register; 本板仅 [FBDEV0] 一个控制器)
```

**GOP index 证据：**

- 上述 `mstar_FB_LayerCreate` 的第一实参是 `x22+4`（模块 `.text+0x23bc`），
  不是随便的层对象；`x22` 的 +28/+32 被当前 timing 覆盖，与解析表项的
  FB_WINDOW_WIDTH/HEIGHT 字段偏移一致。
- `mik.ko MI_OSD_LayerCreate` 将 `config[0]` 经 `uxtb` 后送给
  `MApi_GOP_GWIN_SwitchGOP`（`0x17fab4`）。
- 故在“解析表项与 x22 为同一控制器对象”的前提下，
  `FB_LAYER_ID=1 → MI_OSD_LayerCreate config[0]=1 → GOP1`。
- **限定**：`x22` 来自 `[parent+0x880]`；我们在模块 `.text` 中没有定位到
  初始化该指针的 `str`（只有多处 `ldr`），且无法从静态代码 100% 证明
  `[parent+0x880]` 指向解析表项本身。字段偏移一致、`FB_LAYER_ID` 的写入点、
  `BOOTLOGO_GOPINDEX` 比较等多重证据非常强，但该指针赋值仍是最后未闭合点。
  这被标为“强推断/部分确认”，不是绝对确认。

**fbN 与设备节点：**

- built-in `mstar_fb` 在内核 init 阶段先调用 `register_framebuffer`；
  vendor `mstar_fbdev_mi` 在 early-boot `insmod` 后才注册。
- 因此如果 built-in 的 probe 成功（smem_start 来自 env，非 0），
  vendor 的 fb 编号通常为 fb1；但**未抓运行态 `/sys/class/graphics/fb*`**，
  不能排除其他 fb 注册/顺序变化。`[FBDEV0]` 是 vendor 自己的 controller 编号，
  与 Linux `/dev/fb0` 不是同一概念。
- vendor 模块导入 `remap_pfn_range`/`__ioremap`，`mstar_fb_mmap` 的字符串也表明
  它是物理地址重映射模型；模块在解析 `FB_MMAP_ID` 后调用
  `MI_SYS_GetMmapLayout`，因此 fbdev 的物理地址/长度高度可能来自该 layout，
  而不是固定常量。**单独的 `pinfo->fix.smem_start` 赋值点未逐指令确认**
  （本报告把它列为推断）。

### 3.3 用户态到 MI_OSD/Window 的确认链（在板二进制）

```text
libmi3.so MI_OSD_LayerCreate (0x5a7d1)
  ├─ 校验并拷贝用户 config 32 字节到栈缓冲
  └─ ioctl(fd, 0xC0241403, ...) -> /dev/mik!osd -> mik.ko
       (libmi3 字符串 "/dev/mik!osd"；mik ftrace 的 MI_DEV_UserCopy* 证明)

mik.ko MI_OSD_LayerCreate (0x17f320)
  ├─ mi_hwcaps_GetOsdCaps
  ├─ MApi_GOP_GetChipCaps
  ├─ MApi_GOP_GWIN_GetGwinNum
  ├─ w26 = uxtb(config[0])        (0x17f3f8/0x17f498)
  ├─ MApi_GOP_GWIN_SwitchGOP(w26) (0x17fab4)
  ├─ MApi_GOP_GWIN_SetGOPDst / Set_HSCALE / Set_VSCALE / Set_STRETCHWIN
  └─ MApi_GOP_GWIN_OutputColor / SetBlending ...

mik.ko MI_OSD_Init (0x1818b0)
  └─ 0x181330 → mi_osd_InitHW wrapper (0x1812a8) → 实现 helper (0x180338)
       ├─ MI_SYS_GetMmapLayout(0x16C) (0x1806e4)
       ├─ MI_SYS_GetMmapLayout(0x125) (0x180734)
       └─ MApi_GOP_InitByGOP (0x1807f8)

mik.ko MI_OSD_WindowCreate (0x169460)
  ├─ MApi_GOP_GWIN_GetGwinNum
  ├─ MApi_GOP_GWIN_CreateWin_Assign_32FB (调用点 0x169e7c)
  ├─ MApi_GOP_GWIN_Switch2Gwin
  ├─ MApi_GOP_GWIN_SetBlending
  └─ MI_OS_CreateQueue / ...

utpa2k.ko
  ├─ MApi_GOP_GWIN_SwitchGOP (0x367e78)
  ├─ MApi_GOP_GWIN_CreateWin_Assign_32FB (0x36d040)
  │     = SwitchGOP + GetFreeWinID + Map32FB2Win
  ├─ MApi_GOP_GWIN_SetWinInfo (0x366aa4)
  ├─ MApi_GOP_GWIN_SetGOPDst (0x367fa8)
  └─ MApi_GOP_InitByGOP (0x36b380)
```

- **在板 `libutopia.so` 的 `MApi_GOP_GWIN_CreateWin_Assign_32FB`（0x1c404c）/
  `MApi_GOP_GWIN_SetWinInfo`（0x1c3148）/ `MApi_GOP_GWIN_SwitchGOP`（0x1c42a0）**
  与 kernel 侧 `utpa2k` 同名导出形成用户态-内核边界。
- `MApi_GOP_GWIN_CreateWin_Assign_32FB` 的“GetFreeWinID”是运行时分配窗口，
  不是固定 window0；所以 Android 的层可能落在 GOP0 win0，也可能其它空闲
  window，取决于调用顺序和此前占用。运行态快照只抓到 GOP0 win0 enabled、
  GOP0 win1/GOP1 win0/1/GOP2 win0 disabled。

### 3.4 HWC 的可用性

- **启动**：`init.fusion.rc.orig` 第 69-71 行
  `start vendor.hwcomposer-2-3`、`start surfaceflinger`、`start bootvideo`，
  位于 `on pre-bspko`。
- **接口**：`mstar.hardware.hwcomposer.composer@2.3.so` 是 HIDL 生成接口；
  自定义方法 `getCurTiming`、`getOsdWidth`、`getOsdHeight`、`getVendorUsage`
  在符号表中存在（`readelf` 可见），但这些只是 Bn/Bp 包装。
- **真实实现缺失**：没有 `vendor.hwcomposer-2-3` 可执行文件、service rc、
  或带 `HWC` 实现类的 `.so`。因此不能从静态二进制确定 HWC 用
  `libmi3` 还是 `libimgdisp`，也不能确定它调用 `MI_OSD_LayerCreate` 的
  config[0]=GOP0 还是其它值。
- **间接旁证**：
  - HWC 服务在 `init.fusion.rc` 里确实被 start；
  - 运行态 ftrace 有用户态 MI_OSD layer 的 `LayerSetAttr`/`_MI_OSD_WindowReSize`
    调用，说明某个用户态进程确实使用 MI_OSD；
  - `libimgdisp` 的 `hwcomposer:HWC_gop_MMGRAPHICDISP` 说明有 HWC 相关的
    GOP 直写配置，但未取得配置文件。

**因此：HWC 的“可用性”只能确认到“服务被启动、HIDL 接口存在、运行态有
MI_OSD 用户态活动”；HWC 实际实现和调用图不能静态确认。**

### 3.5 boot-time / bootlogo / layer 时序（可确认部分）

```text
mboot (bootloader)
  └─ bootlogo：env bootlogo_gopidx=2；OsdDefine [MBOOTLOGO]
     BOOTLOGO_GOPINDEX=2；MI_BOOTLOGO_BUF=0x24E00000/0x1000000。
     运行态 GOP2 win0 disabled、CSC=0x0D。mboot 的具体调用序列本报告未重新
     反汇编，bootlogo GOP2 由 env + OsdDefine + GOP2 运行态状态支持。

Android kernel built-in init
  └─ mstar_fb_init -> platform driver/device -> mstar_fb_probe -> fb0/GOP0
     smem_start=recovery_fbaddr=0x2D100000；窗口更新被 comm=="recovery" 门控。

on early-init
  └─ insmod kdrv_platform/kdrv_xc/kdrv_alg/...；utpa2k.ko；mdrv_ldm；
     iniparser；hdcp；xcker；mwgifker；heaac；misck；mik.ko；mali_kbase.

on pre-bspko
  └─ start vendor.configstore-hal；vendor.gralloc-2-0；
     vendor.hwcomposer-2-3；surfaceflinger；bootvideo；cpu-audio.

on early-boot
  └─ insmod mstar_fbdev_mi.ko；dtv_driver.ko；devnode.ko；restorecon /dev/gflip 等.
```

- **可确认**：built-in fb0 在用户态之前注册；`mstar_fbdev_mi` 在 `early-boot`
  的 `insmod`；HWC/SF/bootvideo 在 `pre-bspko` 被 `start`。
- **不可确认**：`pre-bspko` 是自定义 trigger，题给文件没有定义它的触发点和
  与标准 `early-boot` 的先后关系。因此不能据 `init.fusion.rc.orig` 断言
  HWC 一定早于或晚于 `mstar_fbdev_mi`/`dtv_driver` 的 layer 创建。
- **运行态**：最后看到的是 GOP0 win0 enabled（format5）、GOP1/GOP2 win0
  disabled；不能据此反推唯一的 boot-time layer 创建者。

---

## 4. 内存部分

### 4.1 MMIO / GOP 寄存器 bank 物理地址

RIU 基址在运行态快照为 `0x1F200000`（`android-gop-dump.txt` 头显示
`RIU 0xefb80000` 是 ioremap 地址，不是物理地址；物理基址用寄存器地址本身）。

| 对象 | 物理地址 | 说明 |
|---|---:|---|
| GOP0 global bank | `0x1F240400` | 实例 0 |
| GOP1 global bank | `0x1F240A00` | 实例 1 |
| GOP2 global bank | `0x1F241000` | 实例 2 |
| GOP0 win0 bank | `0x1F240600` | window stride 0x80；win1 `0x1F240680` |
| GOP1 win0 bank | `0x1F240C00` | win1 `0x1F240C80` |
| GOP2 win0 bank | `0x1F241200` | GOP2 只有 1 个 GWin |
| GOP_MUX | `0x1F2405F8` | 5 个 3-bit mux→GOP 字段 |
| GOP0 CSC | `0x1F240880` | `CSC` |
| GOP1 CSC | `0x1F240E80` | `CSC` |
| GOP2 CSC | `0x1F241480` | `CSC` |
| OSD enable | `0x1F260018` | 5 个 mux 的 OSD enable |
| VOP/Mode1 | `0x1F26216C` | VOP path + Mode1 |
| SC1 mainwin mux | `0x1F201754` | 运行态 `0x0C` |
| SC1 window | `0x1F205C04` | 运行态 `0x0630` |
| SC window enable | `0x1F264040` | 运行态 `0x2C01` |
| PNL channel order | `0x1F206420..0x1F20642C` | 运行态 `0x89AB/0x4567/0x0123/0x00DC` |

（后几项不属于本报告的用户态/fbdev 边界，只作运行态上下文。）

### 4.2 env / bootargs / DTB 中的地址

**env primary（`env-20261204-233433-primary.bin`）**：

| 键 | 值/长度 | 说明 |
|---|---:|---|
| `bootargs` 内 `recovery_fbaddr` | `0x2D100000` | built-in `mstar_fb` 的 `smem_start` |
| `MI_AN_RECOVERY_BUF_ADR/LEN` | `0x2D100000` / `0x2000000` | recovery 缓冲 |
| `MI_GOP_GWIN_RB_ADR/LEN` | `0x2D100000` / `0x1000000` | GOP 窗口 RB 预留 |
| `MI_BOOTLOGO_BUF_ADR/LEN` | `0x24E00000` / `0x1000000` | bootlogo 缓冲 |
| `bootlogo_gopidx` | `2` | bootloader 的 bootlogo GOP |
| `GOP_SET_MUX` | `2:0:1:3` | GOP→mux 相关 env |
| `GOPDst` | `3` | bootargs |
| `osdcEnableFlag` | `0x0` | bootargs/env |
| `total_memory` | `3145728`（3G） | 选择 3G MMAP 头 |
| `MI_DISP_AUTO_DOWNLOAD_ADR/LEN` | `0x25E0C000` / `0x32E000` | 显示自动下载 |
| `MI_DISPOUT_DEMURA_ADR/LEN` | `0x2C93C000` / `0x300000` | 显示 demura |
| `MI_DISP_FRC_R2_ADR/LEN` | `0x31D03000` / `0x500000` | FRC R2 |
| `MI_VE_FRAME_BUF_ADR/LEN` | `0x24A39000` / `0x260000` | VE 帧缓冲 |

**DTB（`dtb.img`）**：

- `chosen/bootargs` 是 Linux recovery 的
  `root=/dev/ram0 rw init=/sbin/init ...`，与 env 的 Android bootargs 不同；
  不要把 DTB 的 Linux bootargs 当成 Android normal bootargs。
- `gflip` 节点 `compatible = "mstar-gflip"`，该 `dtb.img` 中没有
  `mstar,gop-instance`/`mstar,gop-window` 属性。当前 Linux 板级 DTS
  `m7642-build/kernel/linux-full/arch/arm64/boot/dts/mstar/m7642-tcl-65s535d.dts`
  第 334-335 行则有 `mstar,gop-instance = <0>`、`mstar,gop-window = <0>`
  （该 DTS 是参考/当前 Linux 构建树，不是本报告指定的 `dtb.img` 备份）。
- `buf_tag` 中 `directfb_frame0`：`max_size=0x8000000`（128MiB）、heaptype 0、
  miu 0；`directfb_frame1`：`max_size=0x1200000`（18MiB）、heaptype 0、
  miu 0；此外 `vdec_fb=0x15400000`、`xc_main=0x5F00000` 等。
- `directfb_frame1` 是 `FB_MMAP_ID=0x16C` 在 `mik.ko` 名称表中的名字；
  其**实际物理地址是运行时从 heap 分配的**，DTB 只给 `max_size`，没有固定
  基址。因此不能把 0x16C 当成固定地址；它对应的是一个动态的
  `directfb_frame1` 区（最大 18MiB）。

**3G MMAP 头（`MMAP_MI_m7642_3G_AN_KERNEL_MODE_IOMMU_UMA.h`）**：

| 区域 | 地址/长度 | 备注 |
|---|---:|---|
| `MI_AN_HWC_GOP_BUF` | `0x28F3A000` / `0x1800000` | Android HWC GOP 预留（24MiB） |
| `MI_GOP_GWIN_RB` | `0x2D100000` / `0x1000000` | GOP 窗口 RB（与 recovery 重叠） |
| `MI_AN_RECOVERY_BUF` | `0x2D100000` / `0x2000000` | 32MiB；与上面重叠 |
| `MI_LINUX_FBDEV_BUF` | `0x2E100000` / `0x1000000` | 16MiB，Linux fbdev 预留 |
| `MI_AN_FBDEV_GOP_BUF` | `0x2F100000` / `0x1E00000` | 30MiB，Android fbdev GOP 预留 |
| `MI_GOP_REGDMA_BASE` | `0x24010000` / `0x2000` | 4K 对齐 |
| `MI_BOOTLOGO_BUF` | `0x24E00000` / `0x1000000` | env 同值 |

- 这些是**静态布局表**；Android normal 的运行时 `W_RBLK=0x30244000` 落在
  `MI_AN_FBDEV_GOP_BUF` 静态区间（0x2F100000..0x30F00000）内，但该静态区间
  只是布局预留，不能据此断定该地址的分配者/归属（见 §6 未确认项）。
- 重叠说明：`MI_AN_RECOVERY_BUF` 覆盖 `MI_GOP_GWIN_RB` 和
  `MI_LINUX_FBDEV_BUF` 的前部。built-in fb0 用 recovery 地址
  `0x2D100000`；`MI_OSD_Init`/`mi_osd_InitHW`（helper 0x180338）的 GOP init
  用 `0x16C` = `directfb_frame1`（动态 heap），静态上不是同一个固定区间。二者运行时
  是否重叠取决于 `directfb_frame1` 的实际分配，不能凭静态 MMAP 头下结论。

### 4.3 fb / logo / MI_OSD 缓冲区

| 缓冲区 | 地址/大小 | 来源与状态 |
|---|---|---|
| built-in fb0 | `smem_start=0x2D100000`；`smem_len = 1920*1080*4 = 0x7E9000` | `recovery_fbaddr` + 1920x1080 32bpp；`/dev/fb0` mmap 加 `0x20000000` |
| bootlogo | `0x24E00000` / `0x1000000`；`BOOTLOGO_GOPINDEX=2` | env + OsdDefine `[MBOOTLOGO]`；GOP2 |
| MI_OSD GOP RB / vendor FBDEV0 | `MI_SYS_GetMmapLayout(0x16C)` → 名称 `directfb_frame1`，最大 18MiB | mik 名称表 0x16C = `directfb_frame1`；实际地址动态 |
| 可见 GOP0 win0 | `W_RBLK=0x30244000`；`W_SIZE=0x7E9000`；format5 | 运行态 GOP0；不是 fb0 的 `0x2D100000` |
| GOP init 另一布局 | `MI_SYS_GetMmapLayout(0x125)` | `MI_OSD_Init` 的实现 helper 0x180338 的第二个 layout 查询（`0x180714..0x180734`）；本报告未解析其最终名称/地址，不据此下结论 |
| HWC/fbdev 预留 | `MI_AN_HWC_GOP_BUF` 24MiB、`MI_AN_FBDEV_GOP_BUF` 30MiB | 3G MMAP 头；未确认当前谁实际占用 |

**对齐：**

- `MI_AN_FBDEV_GOP_BUF` 标注 Alignment `0x10000`；`MI_LINUX_FBDEV_BUF` 标注
  `0x1000`；`MI_GOP_REGDMA_BASE` 标注 `0x4000`。
- `directfb_frame1` 由 heap 分配，DTB 只给 `max_size`；运行时地址需从内核
  heap 记录或 `MI_SYS_GetMmapLayout` 的实际返回确认。

### 4.4 运行态可见 GOP0 win0 的寄存器解码（`android-gop-dump.txt`）

| 字段 | 物理地址 | 值 | 解码 |
|---|---:|---:|---|
| `W_CTRL0` | `0x1F240600` | `0x4051` | bit0=1（enable）；bits[7:4]=5（ARGB8888）；bit14=1（blending） |
| `W_RBLK` | `0x1F240604/0x1F240608` | `0x4000/0x3024` | 组合地址 `0x30244000` |
| `W_HEND` | `0x1F240614` | `0x0780` | 1920 |
| `W_VEND` | `0x1F240620` | `0x0438` | 1080 |
| `W_PITCH` | `0x1F240624` | `0x0780` | 1920 |
| `W_ALPHA` | `0x1F240628` | `0x80FF` | alpha/premult 类 |
| `W_SIZE` | `0x1F240640/0x1F240644` | `0x9000/0x007E` | `0x7E9000 = 1920*1080*4` |
| `CSC` | `0x1F240880` | `0x0030` | GOP0 |
| `CSC` | `0x1F240E80` | `0x0030` | GOP1 |
| `CSC` | `0x1F241480` | `0x000D` | GOP2 |
| `GOP_MUX` | `0x1F2405F8` | `0x81` | field0=1(GOP1)、field1=0(GOP0)、field2=2(GOP2) |
| `OSD enable` | `0x1F260018` | `0xF800` | 5 个 mux 组全 1（bit15..11） |
| `VOP/Mode1` | `0x1F26216C` | `0x00C2` | VOP path=2；Mode1 类位（bit6/7） |
| SC1 mainwin mux | `0x1F201754` | `0x0C` | SC1 mux |
| SC1 window | `0x1F205C04` | `0x0630` | SC1 window |
| SC window enable | `0x1F264040` | `0x2C01` | SC window enable |

- GOP1 win0：`W_CTRL0=0x0060`（enable=0，format 6）；GOP2 win0：
  `W_CTRL0=0x0060`（enable=0）。因此运行态唯一 enabled 的窗口是 GOP0 win0。
- `W_CTRL0` 的 bits[7:4] 写入方式由 `mhal_graphic.c`/`mhal_gflip_reg.h` 参考
  源码确认（`clrType << 4, mask 0x00f0`），在板 Image 的 `_fb_gwin_update`
  也把 `clrType=7` 放到该字段；运行态 5 不是 built-in 路径留下的。

---

## 5. 寄存器写入表（本报告范围相关）

| 地址 | 字段/bit | 写入函数/API | 写入时机 | 运行态值 | 证据 |
|---:|---|---|---|---:|---|
| `0x1F240600` | `W_CTRL0` bit0/7:4/14 | `_MDrv_GOP_SetGwinInfo`（built-in `_fb_gwin_update`）或 utpa2k `MApi_GOP_GWIN_SetWinInfo` | built-in 仅在 `comm==recovery` 的 pan_display；MI_OSD WindowCreate/SetAttr 由用户态 | `0x4051` | Image `0xffffff80088f27a8`；utpa2k `0x366aa4`；gop dump |
| `0x1F240604/08` | `W_RBLK` | 同上 | 同上 | `0x30244000` | gop dump |
| `0x1F240614/20/24/28` | W_HEND/VEND/PITCH/ALPHA | 同上 | 同上 | `0x780/0x438/0x780/0x80FF` | gop dump |
| `0x1F240640/44` | W_SIZE | 同上 | 同上 | `0x7E9000` | gop dump |
| `0x1F240880` | CSC[15:0] | `_MDrv_GOP_GWIN_SetGwinInfo` 内部可能调 `MHal_GOP_GWIN_SetColorMatrix`；built-in `_fb_gwin_update` 不直接写 | bootloader/MI_OSD 路径；已知路径写 0x001D/0xE010 或清 bit4 | `0x30` | utpa2k `MHal_GOP_GWIN_SetColorMatrix 0x38a928`（既有分析）；gop dump |
| `0x1F2405F8` | GOP_MUX 3-bit×5 | `MApi_GOP_GWIN_SetMux` → `HAL_GOP_GWIN_SetMUX`（utpa2k） | MI_OSD_Init/LayerCreate/DisableBootLogo 等 | `0x81` | gop dump；既有机制图 |
| `0x1F260018` | OSD enable bit15..11 | `HAL_GOP_SetOSDBEnable`/`MHal_GRAPHIC_InitGopPart` 等 | GOP init / OSD 路由 | `0xF800` | android-sc-dump |
| `0x1F26216C` | VOP path[1:0]、Mode1 类位 | 未在已取得用户态库找到 `MApi_GOP_SetGOPEnable2Mode1`；libutopia 只导出 `MDrv_`/`HAL_` 同名函数 | bootloader 或未取得路径 | `0x00C2` | android-sc-dump；符号检查 |
| `0x1F264040` | SC window enable | xcker/SC 路径 | 启动/显示路由 | `0x2C01` | android-sc-dump |

**注：** 运行态 `CSC=0x30` 的来源仍未闭合；`MHal_GOP_GWIN_SetColorMatrix`
已知两条完整表路径分别写 `0x001D`/`0xE010`，其余只清 bit4，没有一条已知路径
直接写 `0x30`。因此“CSC=0x30 由 HWC 写入”没有在板用户态证据支持；更符合
bootloader 遗留或未识别的路径。Mode1 `0xC0` 同样没有在已取得用户态库中找到
写者（`libutopia` 只有 `MDrv_/HAL_` 实现，无导出的 `MApi_` 入口；HWC/imgdisp
接口也不含该符号）。

---

## 6. 已确认 / 推断 / 未确认

### 6.1 已确认（在板二进制/运行态直接支持）

1. built-in `mstar_fb` 存在：`mstar_fb_init 0xffffff80090deda0`、
   `mstar_fb_probe 0xffffff80090dea00`、`register_framebuffer`；
   `recovery_fbaddr` early_param 设 `smem_start=0x2D100000`。
2. built-in fb0 的窗口更新 `_fb_gwin_update` 使用 `clrType=7`（ABGR8888），
   `mstar_fb_pan_display`/`mstar_fb_blank` 被 `comm=="recovery"` 门控；
   normal 进程中 built-in 自身不更新/不 blank。
3. built-in fb 的 `_mstar_fb_mmap` 映射 `smem_start + 0x20000000`。
4. vendor `mstar_fbdev_mi` 存在并解析 `OsdDefine.ini [FBDEV0]`；解析
   `FB_LAYER_ID=1`、`FB_WINDOW_WIDTH/HEIGHT=1280/720`、
   `FB_WINDOW_FORMAT=8`、`FB_MMAP_ID=364`、`FB_DFB_RESERVED=1`。
5. vendor `mstar_fbdev_mi` 的 `FB_MMAP_ID` 被传入 `MI_SYS_GetMmapLayout`；
   `mik.ko` 的 ID 0x16C 对应名称 **`directfb_frame1`**（DTB buf_tag，
   max_size 0x1200000）。
6. `mik.ko MI_OSD_LayerCreate config[0]` = GOP index（`uxtb` 后传给
   `MApi_GOP_GWIN_SwitchGOP`）；`MI_OSD_WindowCreate` 调
   `MApi_GOP_GWIN_CreateWin_Assign_32FB`（动态 free-win 分配）。
7. vendor 的 `mstar_FB_LayerCreate` 在调用级上把 `x22+4` 作为第一实参传给
   `MI_OSD_LayerCreate`；`x22+4` 字段偏移与解析表项的 `FB_LAYER_ID` 一致。
   但 `x22` 来自 `[parent+0x880]`，该指针的 store 未定位；因此
   “解析表项→x22”仍见 §6.2 强推断。
8. 运行态存在用户态 MI_OSD ioctl：`MI_OSD_LayerSetAttr→_MI_OSD_WindowReSize
   →MApi_GOP_SetConfigEx`；但其用户进程名未抓到。
9. 运行态可见 GOP0 win0 是 format5、地址 `0x30244000`，不是 built-in fb0 的
   format7/`0x2D100000`；GOP1/GOP2 win0 disabled。
10. 运行态 `GOP_MUX=0x81`、`OSD enable=0xF800`、SC1 mux/window 等值如 §4.4。
11. `libutopia` 打开 `/proc/utopia`（`UtopiaOpen 0x6f7180`）；`utpa2k.ko`
    创建 `/proc/utopia`/`/proc/utopia2k/mpoolinfo`；`libmi3` 使用
    `/dev/mik!osd`；`libimgdisp` 链接 `libutopia`/`libmi3` 并读
    `/system/etc/hwcomposer13.ini`。
12. `mstar.hardware.hwcomposer.composer@2.3.so` 是 HIDL 接口层，不是 HWC
    实现；真正 HWC 服务未取得。

### 6.2 推断（证据强烈，但存在未闭合点）

1. `FB_LAYER_ID=1` → vendor FBDEV0 layer → GOP1：字段偏移、调用实参、
   `MI_OSD_LayerCreate` 的 config[0] 语义三者一致；但 `[parent+0x880]`
   到解析表项的指针赋值未定位。运行态 GOP1 win0 disabled 与该推断一致
   （vendor layer 不是可见 UI），但不构成证明。
2. vendor fbN 通常为 fb1：built-in 先注册、vendor 后注册；未抓 `/sys`。
3. normal 可见 GOP0 win0 最可能由 HWC 服务经 `libmi3`/MI_OSD 创建：
   运行态有 MI_OSD 用户态 ioctl，HWC 服务被启动；但 HWC 实现未取得，
   无法证明是 HWC 而不是 dtv/bootvideo/其它服务。
4. `libimgdisp` 的 `ImageDisp_*` 是 GOP 直写路径（`Create32FBFrom3rdSurf`/
   `SetWinInfo`），可能用于 HWC 的图像/视频层；是否参与主 UI 未确认。
5. 可见 GOP0 的 `L_W_RBLK=0x30244000` 可能来自 `directfb_frame1` 动态堆
   （0x16C 名字），也可能是另一 ION/gralloc 分配；未抓到 heap 记录，
   不能确定归属。
6. 运行态 `CSC=0x30` 来自 bootloader/未识别路径；`Mode1 0xC0` 来自
   bootloader/未取得路径；已知 HWC/用户态库没有直接写这两个值的路径。

### 6.3 未确认（缺少证据，不能下定论）

1. 实际 HWC 实现（`vendor.hwcomposer-2-3`）及其服务定义。
2. `/system/etc/hwcomposer13.ini` 的内容与 `HWC_gop_MMGRAPHICDISP` 的 GOP 值。
3. `/dev/gflip` 是否被 HWC/bootvideo 使用；`libutopia` 中 `/dev/gflip` 路径
   的实际调用者。
4. 运行态 `MI_OSD_LayerCreate`/`MI_OSD_WindowCreate` 的用户进程和调用栈。
5. 运行态 `/sys/class/graphics/fb0/fb1` 与 `/proc/fb` 的注册顺序。
6. 可见窗口的 `W_RBLK=0x30244000` 的分配者和 heap 归属。
7. `FB_LAYER_ID` 解析表项与 `[parent+0x880]` layer 对象之间的 store。
8. 内置 `mstar_fb` 注册后是否真的存在 `/dev/fb0`（probe 成功路径下的强推断，
   未抓运行态设备节点）。
9. HWC 到底用 MI_OSD layer 还是 libimgdisp/GOP 直写，还是两条都用。

---

## 7. 对既有文档的复核与更正

复核对象：`m7642/Documentation/mstar/m7642/CURRENT.md`、
`notes/DISPLAY-SCAN-STATIC-2026-12-22.md`、
`notes/DISPLAY-MECHANISM-MAP.md`。以下只列与本报告范围直接相关的点。

### 7.1 dual-fbdev 结论：支持，但需精确化

- **支持**：在板 Image 有 built-in `mstar_fb`；在板模块 `mstar_fbdev_mi` 也
  调用 `register_framebuffer`；两者使用不同的 platform driver、配置源和
  GOP/内存路径。因此“两条 fbdev 路径”本身成立。
- **需精确化**：
  - `mstar_fbdev_mi` 的 fbN 不能写成确定值（只能推断通常 fb1）；需运行态
    `/sys/class/graphics` 才能确认。
  - `[FBDEV0]` 是 vendor controller 编号，不等于 `/dev/fb0`。
  - vendor FBDEV0 的 GOP 选择来自 `FB_LAYER_ID` 作为 config[0]；虽字段/调用
    级证据强，但最后 `[parent+0x880]` store 未闭合，不能据此声称
    “vendor 已确定使用 GOP1”（可写“强推断”）。

### 7.2 “运行态可见 GOP0 win0 与 built-in fb0 相符”的说法：错误/需更正

`DISPLAY-MECHANISM-MAP.md` 曾写“built-in `mstar_fb` 初始化 GOP0 并注册系统
fb0；Android 运行态可见的 GOP0 win0（ARGB8888）与这条路径相符”。
**这不成立**：

- built-in `_fb_gwin_update` 在板二进制设 `clrType=7`（ABGR8888），运行态
  GOP0 win0 是 format5（ARGB8888）；
- built-in `mstar_fb_pan_display`/`mstar_fb_blank` 有 `comm=="recovery"`
  门控，normal Android 进程不会调用 `_fb_gwin_update`；
- 可见窗口的 `W_RBLK=0x30244000` ≠ built-in `smem_start=0x2D100000`。

正确表述：**built-in fb0 只初始化 GOP0 全局寄存器并注册 fb0；normal 可见
GOP0 win0 是另一条厂商用户态/MI_OSD 路径的最终状态。**

### 7.3 0x16C 调用的精确函数位置：既有归属基本正确，精确到 0x180338 helper

既有文档把 0x16C 的调用归到 `MI_OSD_Init`/`mi_osd_InitHW`。经在板复核：

- `MI_OSD_Init`（`0x1818b0`）调用 `0x181330`，后者调用
  `mi_osd_InitHW` wrapper（`0x1812a8`），wrapper 调用实现 helper
  `0x180338`（`0x1812cc: bl 0x180338`）。
- `0x1806b0..0x1806e4` 的 `mov w0,#0x16c` + `MI_SYS_GetMmapLayout`、
  `0x180714..0x180734` 的 `mov w0,#0x125` + `MI_SYS_GetMmapLayout`、
  `0x1807f8` 的 `MApi_GOP_InitByGOP` 都在 helper `0x180338` 的函数体内。
- `MI_OSD_LayerCreate`（`0x17f320`，size 3788，函数体到 `0x1801ec`）不包含
  这些调用。

因此既有“`MI_OSD_Init`/`mi_osd_InitHW` 构造 GOP_InitInfo”的归属**基本正确**；
精确位置是静态 helper `0x180338`（由 `mi_osd_InitHW` wrapper 调用）。**不要把
这些调用归到 `MI_OSD_LayerCreate`**。这不改变 0x16C 与 FB_MMAP_ID 相同的
结论，也不改变 `MI_OSD_LayerCreate` 的 config[0]→GOP index 语义。

#### 7.3.1 `MI_OSD_Init` 是否初始化 GOP：既有摘要与在板链路矛盾

SCAN §111 的摘要写“§110 说明 `MI_OSD_Init` 不初始化 GOP 实例”；但同一份
SCAN 的 §110/§114 又写明 `MI_OSD_Init` 会遍历 GOP 并调用
`MApi_GOP_InitByGOP`。在板链路支持后一种说法：

```text
MI_OSD_Init (0x1818b0)
  -> 0x181330
  -> mi_osd_InitHW wrapper (0x1812a8)
  -> helper 0x180338
       -> 遍历 GOP，跳过 bootlogo GOP
       -> MApi_GOP_InitByGOP (0x1807f8)
```

因此正确表述是：

- `MI_OSD_Init` **会**对非 bootlogo GOP 调 `MApi_GOP_InitByGOP`；
- `MI_OSD_LayerCreate`/`MI_OSD_WindowCreate` 本身**不会**替调用方初始化 GOP
  实例（它们假定 GOP 已由 bootloader/MI_OSD_Init 初始化）；
- 旧摘要“MI_OSD_Init 不初始化 GOP 实例”应更正为上述区分。

### 7.4 `0x16C` 的名称/归属此前未闭合：新证据指向 `directfb_frame1`

既有文档确认了 `FB_MMAP_ID=364=0x16C` 与 `MI_SYS_GetMmapLayout(0x16C)`
编号相同，但没有给 0x16C 命名，也没有确认它对应哪个 region。在板
`mik.ko` 的 `MI_SYS_GetMmapLayout` 名称映射函数（`0x1fb650`）中：

- `0x16C` 分支：`ldr x1, 0x1fb950` → `.rodata.str1.8+0xb19e0` = **`directfb_frame1`**。
- `0x126` → `directfb_frame0`、`0x129` → `jpd_write`、`0x11b` → `tsp_fiq` 等
  同属 DTB `buf_tag` 名称。

因此：

- **0x16C 是 `directfb_frame1`，不是 `MI_GOP_GWIN_RB`。**
- `FB_MMAP_ID=364` 对应 `directfb_frame1`（DTB `max_size=0x1200000`，动态
  heap），而不是 3G MMAP 头的 `MI_GOP_GWIN_RB`（0x2D100000）。
- 既有文档中“0x16C 与 FB_MMAP_ID 相同”仍成立；但如果把它当成固定
  `MI_GOP_GWIN_RB` 或静态 0x2D100000，则是错误的。

### 7.5 `FB_LAYER_ID=1 → GOP1`：从“指针链未闭合”更新为“调用级已闭合，
剩余一个 store 点”

既有 §128 认为解析表项到 `[parent+0x880]` 的指针链未闭合。本次新增：

- `_fb_miosd_init` helper（`.text+0x2348`；由 `[x21/x22+0x880]` 传入对象）
  在 `.text+0x23b8..0x23c0` 把
  `x0=x22+4` 直接传给 `mstar_FB_LayerCreate`，后者是
  `MI_OSD_LayerCreate` 的薄包装（`.text+0x37e0..0x3804`）；
- `x22` 的 +28/+32 被当前 timing 覆盖，与解析表项的
  `FB_WINDOW_WIDTH/HEIGHT` 偏移一致；
- `MI_OSD_LayerCreate` 的 config[0] 语义已确认。
所以 `FB_LAYER_ID=1` 进入 config[0] 的调用级链已闭合；剩余缺口仅是
`[parent+0x880]` 指针如何指向解析表项这一 store。结论仍应写
“强推断/部分确认”，但比旧文档更接近确认。

#### 7.5.1 函数名归属更正：`_fb_ParseOsdcINI` 不是 `[FBDEV0]` 解析函数

既有文档（SCAN §127.1/§128）把 `FB_LAYER_ID`、`FB_MMAP_ID` 等 `[FBDEV0]`
键的解析归到 `_fb_ParseOsdcINI`（模块符号 `0x1d78`）。在板二进制显示：

- `_fb_ParseOsdcINI` 符号在 `0x1d78`，size 656（`0x290`），函数体结束于
  `0x2008`。
- 处理 `FB_LAYER_ID`/`FB_MMAP_ID`/`FB_WINDOW_*` 的代码在 `.text` 的
  `0x9f8..0xd28` 附近，位于一个 `.text` helper（起于 `0x920`）中，**在
  `_fb_ParseOsdcINI` 的地址范围之外**，不可能是该函数体的一部分。
- 因此 `_fb_ParseOsdcINI` 应是另一个 INI 解析函数；`[FBDEV0]` 的解析是
  另一个未命名 helper（模块字符串中另有 `parse_hwLayerInfo`/`mstar_fb_probe`
  名称，但本次未把符号名与地址完全绑定）。

**更正：** `[FBDEV0]` 的字段偏移、`FB_LAYER_ID`/`FB_MMAP_ID` 解析结论不变
（这些代码确实存在且在板可读），但函数名不应写成 `_fb_ParseOsdcINI`；
应写成“`.text 0x920` 起的 `[FBDEV0]` 解析 helper”。

### 7.6 channel-order 结论：不被 HWC 用户态证据支持或否定，仍是 xcker 路径

- 运行态 `0x1F206420..2C = 0x89AB/0x4567/0x0123/0x00DC` 属于
  `MHal_Output_Channel_Order` 的 USER 分支；xcker 的
  `MI_DISP_IMPL_XC_EnableOverDrive`（在板 xcker `0xE568`）调用
  `MApi_PNL_MOD_OutputChannelOrder`；utpa2k 实现该 API。
- 本报告检查的 HWC 接口 lib、libimgdisp、libmi3、libutopia 均不导入
  `MApi_PNL_MOD_OutputChannelOrder`（或仅 libutopia 作为底层实现存在）；
  没有 HWC 用户态直接写 channel-order 的证据。
- 因此 **channel-order 的既有 xcker 结论不被否定，也不由 HWC 证据额外
  支持**；它属于 PNL 全局输出配置，不是 fbdev/HWC 层边界的一部分。

### 7.7 CSC0x30 / Mode1 C0：HWC 用户态证据不支持“由 HWC 写入”

- CSC0x30：在已取得库的符号/导入层面没有找到一条直接写 0x30 的已识别路径；
  已知 `MHal_GOP_GWIN_SetColorMatrix`
  路径写 0x001D/0xE010 或只清 bit4。因此既有“CSC0x30 可能来自
  bootloader”的保留意见继续成立；不能因为可见窗口是 HWC/MI_OSD 创建的
  就断定 HWC 写了 CSC0x30。
- Mode1 0xC0：在板 `libutopia` 只有 `MDrv_GOP_GetGOPEnable2Mode1`/
  `HAL_GOP_SetGOPEnable2Mode1`/`MDrv_GOP_SetGOPEnable2Mode1` 实现，没有
  导出 `MApi_GOP_SetGOPEnable2Mode1`；已取得用户态库（含 HWC 接口、
  imgdisp、mmdisp、libmi3）均不含该符号/导入。故 HWC 用户态证据不支持
  0xC0 的写者；保持“bootloader 或未取得路径”的未确认状态。

### 7.8 关于“系统 fb0 可见”的早期句子

若旧文档中出现“系统 fb0（built-in mstar_fb）→ GOP0，ARGB8888，enabled”
这类表述，应改为：

```text
built-in mstar_fb -> fb0 / GOP0，初始化全局寄存器；自身窗口更新用
ABGR8888(7) 且被 comm==recovery 门控，normal 不可达。
Android normal 可见 GOP0 win0：format5、地址 0x30244000，由 vendor
用户态/MI_OSD 路径设置，不是 built-in fb0 自身窗口。
```

---

## 8. 移植建议与下一步需要补的证据

### 8.1 移植落点

1. **主目标选 A**：对齐 Android normal 的可见 GOP0 win0：
   - GOP0；`W_CTRL0` enable=1、format5、blending=1；
   - `W_ALPHA=0x80FF`、`W_SIZE=0x7E9000`、pitch 1920；
   - 源 buffer 由用户态/HWC 动态提供，不应固定为 0x2D100000；
   - CSC 需按 A 复核：当前 Linux 驱动固定 `C_CSC=0x000D` 是 GOP2 值，
     与 A 的 `0x30` 不一致。
2. **不要在移植中把 built-in fb0 的 `_fb_gwin_update` 当作 normal 的参考
   实现**：它的格式/门控/地址都不是 A，且 `mstar_fb_blank` 在板还有额外
   `recovery` 门控（参考源码没有）。
3. **若要模拟 vendor FBDEV0**：需对齐 `[FBDEV0]` 的 `FB_LAYER_ID=1`、
   `FB_WINDOW_FORMAT=8`、1280x720、`FB_MMAP_ID=0x16C`（`directfb_frame1`）
   以及 MI_OSD layer/window/surface 语义；它与主可见 GOP0 层不同。
4. **不要直接用 GOP1 作为主显示默认实例**：运行态 GOP1 win0 disabled，
   GOP2 是 bootlogo 1G 实例；当前 Linux DT `mstar,gop-instance=<0>` 与
   A 的 GOP0 对齐，但 `C_CSC` 需要复核。
5. HWC 层仿真要在 Linux 侧补齐 MI_OSD 的 layer/window 状态（GOP index、
   free-win 分配、32FB 映射、stretch/scaler、blending）或复刻其最终寄存器
   状态；只写 window 地址与尺寸不等价于 MI_OSD 的创建动作。

### 8.2 建议补齐的静态证据（不依赖板子）

1. 取得 `vendor.hwcomposer-2-3` 可执行文件、其 service rc；
   对其做 `readelf -d/-sW` 和 strings，确认 NEEDED（是否 libmi3/libutopia/
   libimgdisp）与 `IComposer`/`createLayer`/`presentDisplay` 的实现。
2. 取得 `/system/etc/hwcomposer13.ini`，确认
   `hwcomposer:HWC_gop_MMGRAPHICDISP` 的值。
3. 取得 `mstar.hardware.imgdisp@1.0.so`、`mstar.hardware.mmdisp@1.0.so`
   （或完整 vendor 分区）以补齐 HIDL 接口和 impl 的依赖。
4. 从完整 vendor 分区确认 `libmutils.so`、`libiniparser.so`、`libteec.so`
   的实际存在/版本；检查 HWC 是否动态加载 `libimgdisp.so`。
5. 复核 `mstar_fbdev_mi` 的 `[parent+0x880]` store 点（若能在模块初始化
   路径找到），以把 `FB_LAYER_ID → GOP1` 从强推断升级为确认。
6. 收集 `bootvideo`、`dtv_driver`、`midaemon` 的二进制导入表，区分它们
   与 HWC 对 MI_OSD_LayerCreate 的调用。

### 8.3 需要在板恢复后做的动态复核（本报告未做）

- `cat /sys/class/graphics/fb0/name`、`fb1/name`、`/proc/fb`；确认 fbN 与
  fix.id。
- `cat /sys/class/graphics/fb0/smem_start` 等；确认 built-in fb0 是否注册。
- ftrace `MI_OSD_LayerCreate`/`MI_OSD_WindowCreate` 并带 `func_stack_trace`
  和 `current->comm`，开机抓一次，确认调用者进程与 config[0]。
- ftrace `MApi_GOP_GWIN_SwitchGOP`/`MApi_GOP_GWIN_CreateWin_Assign_32FB`
  记录实际 GOP index/window ID 和调用栈。
- `cat /proc/cmdline`、env 与 `MI_SYS_GetMmapLayout(0x16C)` 的实际返回，
  确认 `directfb_frame1` 的运行时地址。
- 若可能，读取 HWC 服务日志与 `/system/etc/hwcomposer13.ini` 的实际值。

---

## 9. 附：复现用命令/检查点

本报告用到的主要静态检查：

```text
# built-in fb 符号
zcat m7642-android-kernel-symbols.txt.gz | grep -E 'mstar_fb|_fb_gwin|mstar_fb_pan|mstar_fb_blank'

# built-in probe/init/blank/pan 反汇编
aarch64-buildroot-linux-gnu-objdump -b binary -m aarch64 \
  --adjust-vma=0xffffff8008080000 -D --start-address=0xffffff80090dea00 \
  --stop-address=0xffffff80090dee44 m7642-build/tmp/android-kernel.bin

# 在板 strings
strings -a m7642-build/tmp/android-kernel.bin | grep -E 'MStar FB|Mstar-fb|recovery_fbaddr'

# vendor 模块符号/字符串
readelf -sW mstar_fbdev_mi.ko | grep -E 'mstar_FB_|MI_OSD|register_framebuffer'
strings -a mstar_fbdev_mi.ko | grep -E 'FB_LAYER_ID|FB_MMAP_ID|BOOTLOGO_GOPINDEX'

# MI_OSD_LayerCreate config[0]
objdump -dr --start-address=0x17f320 --stop-address=0x17f560 mik.ko
objdump -dr --start-address=0x1806b0 --stop-address=0x180810 mik.ko

# 0x16C 名称
objdump -dr --start-address=0x1fb650 --stop-address=0x1fb8f0 mik.ko
# 0x1fb950 -> .rodata.str1.8+0xb19e0 = directfb_frame1

# 用户态边界
readelf -dW mstar.hardware.hwcomposer.composer@2.3.so
readelf -sW libmi3.so | grep -E 'MI_OSD_LayerCreate|MI_OSD_WindowCreate'
strings -a libimgdisp.so | grep -E 'hwcomposer|hwcomposer13.ini'
```

本报告未修改 `CURRENT.md`、`DISPLAY-MECHANISM-MAP.md`、
`DISPLAY-SCAN-STATIC-2026-12-22.md` 或其他代理的报告。
