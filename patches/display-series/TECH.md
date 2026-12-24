# 基础显示线技术说明（MStar M7642 GOP / DRM-KMS）

本文件只记录显示移植的技术事实、设计原因和坑，不保留调试、失败尝试的过程记录。
补丁与应用方式见 `README.md`。

## 1. 硬件拓扑

- SoC：MStar M7642（MediaTek MT9652 同源），面板 3840x2160。
- 显示控制器是 GOP：
  - 共 3 个 GOP 实例（GOP0/GOP1/GOP2）；
  - GOP0/GOP1 有 2 个 window（window0 primary、window1 overlay）；
  - GOP2 只有 1 个 window。
- bootloader 只让一个 GOP 对外可见：
  - recovery：GOP0
  - normal：GOP2
- GOP 输出经 OSD mux 选择，mux 映射来自 bootloader 的 `G_GOP_MUX` 寄存器；
  recovery 与 normal 的映射不同，不能硬编码。

## 2. 内存与扫描地址

- GOP window 的地址字段写的是 **MIU bus address**，不是 ARM CPU physical address：
  ```text
  bus = CPU physical - MIU0_BUS_BASE
  ```
  本机 `MIU0_BUS_BASE = 0x20000000`；例：CPU `0x2d100000` 写到寄存器是
  `0x0d100000`，framebuffer CPU `0x24e00000` 对应 bus `0x04e00000`。
- DTS 预留三个区域：
  - `bootlogo`：`0x24e00000`，16 MiB，bootloader framebuffer；
  - `gop_rb`：`0x2d100000`，16 MiB，GOP ring buffer；
  - `gop_fb`：`0x30244000`，`0x7e9000`。
- 基础 DRM 驱动使用 **GEM DMA / CMA** 连续内存，不依赖 bootloader framebuffer
  作为长期扫描源；`simple-framebuffer` 只提供固定模式和早期 fbcon 交接。
- CMA 由 kernel cmdline `cma=32M` 提供；PRIME 要求连续 dma-buf。

## 3. 初始化与 modeset 流程

1. probe 找到 bootloader 可见 GOP（检测 DISP_EN/window0 使能，而不是硬编码实例）。
2. 初始化 GOP 全局寄存器、目的 OP0、window 配置和 scaler。
3. `DISP_EN`（`G_CTRL0` bit15）**必须保持置位**；清掉会黑屏。
4. 保留 bootloader 的 GOP_MUX；不能强制改写为 Android normal 的 `0x81`，
   否则 normal 路径可能黑屏。
5. 根据 `G_GOP_MUX` 映射打开对应 OSD mux 位；mux 位 15-mux 与 GOP 实例匹配。
6. CRTC enable 设置固定模式 1920x1080；GOP 扫描 1920x1080，由面板/硬件 2x
   到 3840x2160。
7. primary plane：
   - 写入 GEM DMA framebuffer 的 MIU bus 地址；
   - pitch、window 坐标、尺寸、格式、CSC；
   - 1:1 像素对应，不做任意缩放。
8. overlay plane：
   - GOP0/1 的 window1；
   - 支持 1:1 位置、zpos、ARGB 像素 alpha；
   - 不改变主平面路由。

## 4. 格式与 CSC

- XRGB8888 / native 32bpp。
- ARGB8888（overlay/alpha 用）。
- RGB565：GOP 16bpp 路径。
- YVYU（YUV422 packed）：GOP format 9 + `C_CSC=0x001d`。
  - 注意是 **YVYU**，不是 YUYV；字节序错了颜色/亮度都会错。
- primary 与 overlay 各自的格式由 plane format 选择，不要用 GOP 全局格式假设。

## 5. alpha、zpos、几何的限制

- GOP window 的 `W_ALPHA` 只能让 overlay 在背景/OSD 上做 alpha 淡化；
  同 GOP 两个 window 之间的真正 alpha compositing 需要 GOP MIXER。
- 该硬件/固件版本的 `HAL_GOP_MIXER_EnableOldBlendMode` 和 GOP mixer 函数是
  **空桩返回 9**，因此同 GOP window0/window1 alpha 合成不可实现。
- 不要强制 primary blending：normal 路径会黑屏；primary blending 必须保持关闭。
- overlay 的 `W_ALPHA` 可以验证透明/半透明效果，但不会透出 primary 文字。
- zpos 用于 window 优先级；只对可用窗口组合有效。

## 6. vblank、page flip、sync

- 当前驱动不使用硬件 VSYNC 事件，而用 **software 60Hz hrtimer**
  周期调用 `drm_crtc_handle_vblank()`；它不是硬件 VSYNC。
- `enable_vblank/disable_vblank` 启停 hrtimer，间隔来自 mode `framedur_ns`。
- 关键坑：只初始化 vblank 不够。atomic commit 的 flip event 必须由 driver
  消费：
  - CRTC `.atomic_flush` 中取 `new_state->event`；
  - `drm_crtc_vblank_get()` + `drm_crtc_arm_vblank_event()`；
  - 失败则 `drm_crtc_send_vblank_event()`。
- 若不做 atomic_flush 的 event 处理，会出现 commit wait timeout / flip_done timeout。
- `kms-vblank` 实测 10 个 vblank 约 160 ms；`PAGE_FLIP_EVENT`、
  `OUT_FENCE_PTR`、syncobj 已可用。
- `DRIVER_RENDER` 暴露 `/dev/dri/renderD128`；但 DRM core 当前不允许在 render
  node 上 `CREATE_DUMB`（EACCES）。Weston/Flex Launcher 走 `/dev/dri/card0`
  的 shadow framebuffer/GBM 路径可以正常显示。
- `IN_FENCE_FD` 属性已接受 signaled sync_file；未信号 fence 的等待路径尚未单独验证。

## 7. fbdev / fbcon / 模式

- 使用 DRM fbdev emulation（没有独立 fbdev 设备），dmabuf 扫描源；
- `simple-framebuffer` 给早期 console 固定模式，DRM 接管后主平面直接扫描 CMA；
- 固定模式：1920x1080@60，无 EDID 模式枚举；
- console 需要 `console=tty0`（DTS bootargs）才能显示 fbcon；
- recovery/GOP0 与 normal/GOP2 都需分别视觉确认，不能互相推断。

## 8. PRIME 与 dma-buf

- primary/overlay 都支持 PRIME import 连续 dma-buf（`drm_gem_dma_prime_import_sg_table`）。
- CMA heap `/dev/dma_heap/reserved` 可用；UDMABUF 走 SWIOTLB 的非连续 memfd
  在本环境不可用（`swiotlb buffer is full` / import 失败），不是显示控制器路径。
- dma-buf/importer 的地址转换仍遵循上面的 MIU bus 规则。

## 9. 各 patch 的作用

- **0001 DTS**：增加 `console=tty0`、`cma=32M`、simple-framebuffer 和三个
  reserved-memory 区域；保证早期 console 与 GOP 扫描内存不被内核占用。
- **0002 mstar-gflip**：补齐 GOP 初始化、MIU bus 地址转换、boot 可见 GOP
  自动检测、GOP0/GOP2 时钟与窗口寄存器访问；为旧 fbdev 路径和诊断提供基础。
- **0003 mstar-pnl**：面板/时序初始化与状态寄存器处理；确保 GOP 配置前
  panel/timing 已使能。
- **0004 DRM/KMS 基础驱动**：模式、primary/overlay、格式、PRIME、vblank、
  page flip、syncobj、render node、fbdev 接入。
- **0005（可选）AOSP 对齐补丁**：见 `../display-aosp/TECH.md`；Debian/Wayland
  不使用它。

## 10. 已验证证据

- 基础镜像：`m7642-build/out/m7642-disp-base.img`，md5 `51d180d7ddbdb9dbdfa617a08ef38cbe`
- recovery 与 normal fbcon：`notes/confirm/34..45` 及 `49` 的相机帧
- vblank：基础 normal 路径 `WAIT_VBLANK 10` 约 160 ms
- Debian/Wayland：Weston 14.0.2（DRM + Pixman）启动成功
- Flex Launcher 2.2：Weston 上显示 Kodi/Plex/RetroArch/System 菜单
  （`logs/camera/debian-flex2-20261224-1325.jpg`）
