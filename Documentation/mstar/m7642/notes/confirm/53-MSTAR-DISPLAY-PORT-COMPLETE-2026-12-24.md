# 53 · 2026-12-24 显示移植收尾与交付清单

> 状态：显示线达到本阶段交付目标并封存为 patch series；音频/输入为独立移植线，
> AOSP/HWC 用户态按用户要求暂停。

## 交付物

### 1. 基础显示线（Debian/Wayland）

- Kernel tag：`display-base = b93211bd11b5`
- 镜像：
  - `out/m7642-disp-base.img`
  - `out/m7642-disp-gop0win.img`
  - md5 `51d180d7ddbdb9dbdfa617a08ef38cbe`
- 已实现并实测：
  - DRM/KMS、atomic、固定 1080p 模式、fbdev/fbcon
  - GEM-DMA/CMA primary、GOP window1 overlay、1:1 几何、zpos
  - RGB565、YVYU、ARGB8888、PRIME/CMA dma-buf
  - 软件 60Hz vblank、WAIT_VBLANK、page-flip event、OUT_FENCE
  - syncobj/timeline、IN_FENCE_FD 属性、render node
  - recovery/GOP0 与 normal/GOP2 显示均视觉确认
  - Debian/Wayland：Weston 14.0.2 DRM/Pixman 启动成功
  - Flex Launcher 2.2 全屏 TV 菜单（Kodi/Plex/RetroArch/System）显示成功
    证据：`logs/camera/debian-flex2-20261224-1325.jpg`

### 2. AOSP/Android TV 对齐层

- Kernel tag：`display-aosp-full = f72aad79146a`
- 镜像：`out/m7642-disp-aosp.img`，md5 `8a2b10198c3e894e7d47aa20d0dfdda4`
- 已构建并安装到 TV，recovery/GOP0 fbcon 正常
  证据：`logs/camera/aospstack-recovery-20261224-1332.jpg`
- 对齐项：inactive GOP、vendor-extra、5-mux OSD、Mode1、VOPNBL、GOP_INT。
- 实际 AOSP/HWC 用户态按用户指示暂停，不在本次显示内核移植交付内。

### 3. 干净 patch series

```text
patches/display-series/
  0001-arm64-dts-m7642-display-memory-and-fbcon.patch
  0002-video-fbdev-mstar-gflip-display-support.patch
  0003-video-fbdev-mstar-pnl-display-support.patch
  0004-drm-mstar-gop-kms-base.patch
  0005-drm-mstar-aosp-mi_osd-alignment.patch
  series
  README.md
```

验证：在干净 `base006-ns` 上应用 0001-0004 与 `display-base` 一致；
再加 0005 与 `display-aosp-full` 一致。

## 已知边界

- 同 GOP 窗口间 alpha 合成受 GOP MIXER 空桩限制，基础驱动只支持 alpha 对背景淡化；
  证据见 notes 36/37；不是软件可绕过问题。
- 输入（电视遥控/红外）是独立移植线，未进入显示基础镜像。
- 音频（ASoC/HDMI audio）是独立移植线，未进入显示基础镜像。
- 真实 AOSP HWC/HWC2 用户态适配未做，当前只有内核级 AOSP 对齐 patch。

## 收尾状态

- `out/m7642-disp-gop0win.img` 与 p26 为 base 镜像 `51d180d7...`
- TV 为 stock Android 在线，`sys.boot_completed=1`
- 输入/音频调研在 patch series 封存后另行继续。
