# 46 · 2026-12-24 基础显示驱动 / AOSP 兼容层的分层与 Debian/Wayland 路线

> 状态：按用户要求把**基础硬件显示支持**和 **Android TV/AOSP 支持**分开：
> 基础驱动只保留标准 DRM/KMS 能力（Debian/Wayland 路线）；MI_OSD/Android
> 多 GOP 对齐放进独立 patch stack。新增 vblank 定时器 + atomic_flush 事件
> 处理，基础镜像双路径显示正常，normal 路径 `WAIT_VBLANK 10` 实测约 160ms。
> 当前构建镜像 md5 `0922518b429026eddb6281ebdd34e615`，kernel HEAD
> `7dd0b7c80898`（clean）。

## 1. 分层结果

### 1.1 基础驱动：`display-base` tag

`drivers/gpu/drm/sysfb/mstar_drm.c`（commit `7dd0b7c80898`）只包含通用硬件
显示支持：

- GOP 探测/初始化、固定模式、primary plane、直接 GEM/CMA scanout；
- GOP0 window1 overlay（不透明/局部几何，硬件无窗口间 alpha mixer）；
- 标准 atomic/page flip、zpos、partial geometry、fbdev/fbcon；
- PRIME 导入连续 CMA dma-buf（primary/overlay 均已验证）；
- RGB565、YVYU（YUV422）格式；
- 标准 vblank（60Hz hrtimer）+ page-flip completion event +
  `OUT_FENCE_PTR` sync_file；
- 不包含 AOSP/MI_OSD 的 inactive GOP、vendor-extra、5-mux OSD、Mode1、
  VOPNBL、GOP_INT Android 对齐。

基础镜像实测：

```text
out/m7642-disp-gop0win.img
md5 0922518b429026eddb6281ebdd34e615
kernel HEAD 7dd0b7c80898 clean
```

- recovery/GOP0：`logs/camera/base-recovery-20261224-1242.jpg`（fbcon 文字）
- normal/GOP2：`logs/camera/base-normal-20261224-1245.jpg`（fbcon 文字）
- 基础 normal 上 `WAIT_VBLANK 10`：`elapsed=160 ms`（约 16.7ms/帧，60Hz）
- 当前测试后 TV 已恢复 stock Android 在线。

### 1.2 AOSP/Android TV 兼容层：`display-aosp-full` tag + patch

tag `display-aosp-full`（`aabe06c1dc61`）包含 AOSP 对齐内容。补丁：

```text
patches/display-aosp/0001-drm-mstar-aosp-mi_osd-compat.patch
```

应用方式：

```sh
cd m7642-build/kernel/display-phase1
git apply ../../patches/display-aosp/0001-drm-mstar-aosp-mi_osd-compat.patch
```

已验证补丁从 `display-base` 应用后与 `display-aosp-full` 的驱动文件完全一致。
Android 兼容层包括：

- inactive GOP 初始化及 vendor HAL_GOP_Init/MDrv_GOP_Init per-GOP 额外写；
- 5 mux OSD enable；
- Mode1 GOP0 enable bits；
- SetVOPNBL；
- Android-normal GOP_INT bit0 清除。

注意：**alpha 窗口合成的限制是基础硬件固件限制（GOP MIXER 空桩）**，
不属于 AOSP 层能修复的内容；AOSP 层也不改变基础 DRM 的 alpha 语义。

## 2. vblank / Debian/Wayland 路线修复

- 之前将 `DRM_MODE_PAGE_FLIP_EVENT` 改为真实 vblank 后，事件超时；根因是
  driver 没有在 atomic 提交中消费 `crtc_state->event`。
- 修复内容：
  1. 显式 60Hz hrtimer：`mstar_vblank_timer()` 周期调用
     `drm_crtc_handle_vblank()`；`enable_vblank/disable_vblank` 启停；
  2. CRTC helper 增加 `.atomic_flush = mstar_crtc_atomic_flush`：在该回调中
     `drm_crtc_vblank_get()` + `drm_crtc_arm_vblank_event()`（失败则
     `drm_crtc_send_vblank_event()`），由 vblank timer 完成事件投递；
  3. `drm_vblank_init(drm, 1)`、`drm_crtc_vblank_on/off` 配对。
- 基础镜像 normal 上 `kms-vblank`：

```text
WAIT_VBLANK 10 elapsed=160 ms reply=0 count=...
```

- `kms-event`/`kms-atomic-event` 的 PAGE_FLIP_EVENT 也能在 timer+flush 组合下
  正常收到 type=2（`DRM_EVENT_FLIP_COMPLETE`），out-fence sync_file 也能
  signaling；这是 Debian/Wayland 合成器和 AOSP HWC 的共同基础能力。
- 仍需在真实 Debian/Wayland（Weston/wlroots）上做启动冒烟测试；目前验证的是
  标准 DRM/KMS 基础能力（该路线不再依赖 AOSP patch）。

## 3. 当前构建配置

测试镜像仍带：

```text
CONFIG_DMABUF_HEAPS=y
CONFIG_DMABUF_HEAPS_CMA=y
CONFIG_UDMABUF=y
```

用于 PRIME/CMA 调试；基础 driver 不依赖这些配置，Debian/Wayland 可关闭。

## 4. 回归命令摘要

```text
kms-vblank   # 10 个 vblank 约 160ms
kms-event    # legacy page-flip event
kms-atomic-event # atomic NONBLOCK + EVENT + OUT_FENCE
kms-cma      # CMA dma-buf PRIME primary
kms-cma-overlay # CMA dma-buf PRIME overlay
kms-rgb565   # 16bpp primary
kms-yvyu     # YVYU primary
kms-overlay  # overlay geometry / alpha（alpha 仅背景淡化）
```
