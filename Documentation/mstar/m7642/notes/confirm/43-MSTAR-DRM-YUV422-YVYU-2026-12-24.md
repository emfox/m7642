# 43 · 2026-12-24 GOP YUV422 (format9) 实为 YVYU，双路径验证

> 状态：**GOP window 的 format9 (16bpp YUV422) 实际像素顺序是 YVYU，
> 不是 YUYV。驱动最终暴露 `DRM_FORMAT_YVYU`；recovery/GOP0 与 normal/GOP2
> 上红色 YVYU buffer 均正确显示为红（RGB≈255/83/95）。**
> 最终镜像 md5 `83e275340656d2d7cc7894ee8365c1d5`，kernel HEAD
> `99bd973f38c5` clean；测试后 TV 已回 stock Android。

## 1. 证据与过程

- vendor `_HAL_GOP_SetWinInfo()` 对 `E_DRV_GOP_COLOR_YUV422` 设置
  `GOP_4G_CTRL_CSC` bit4；GOP window `W_CTRL0` format 字段为 9（bootlogo
  也使用 format9）。
- 第一次按 **YUYV** 填红色（Y=0x4C, U=0x55, V=0xFF）：
  - 屏幕实际为蓝白，中央 RGB 约 `139.9 / 190.2 / 254.8`；
  - 反推说明硬件把 32 位字解释为 `YVYU`（V/U 对调），U/V 交换后变成蓝色。
- 保持同样驱动、改填 **YVYU 红色**（Y=0x4C, V=0xFF, Y=0x4C, U=0x55）：
  - 屏幕正确红色，中央 RGB 约 `254.8 / 81.9 / 94.3`。
- 因此驱动最终的 plane format 是 `DRM_FORMAT_YVYU`，不是 YUYV；
  `mstar_gop_show()` 对 YVYU 写 format9 + `C_CSC=0x001D`（bit4 置位），
  W_SIZE/pitch 仍按 16bpp。

## 2. 驱动提交

```text
8819e66f348a drm: mstar: add packed YUV422 (YUYV) plane support   /* 初版，字节序推断错误 */
99bd973f38c5 drm: mstar: fix YUV422 byte order to YVYU            /* 最终正确 */
```

## 3. 双路径结果

镜像：`out/m7642-disp-gop0win.img` md5
`83e275340656d2d7cc7894ee8365c1d5`，clean HEAD `99bd973f38c5`。

- recovery/GOP0：

```text
crtc=39 1920x1080 orig_fb=47 primary=35
yvyu fb=50 handle=1 pitch=3840
YVYU_ON red primary
YVYU_OFF restored 47
```

红帧 `logs/camera/yvyu-fixed-red-20261224-1206.jpg` RGB `254.9 / 82.5 / 94.4`。

- normal/GOP2：

```text
crtc=39 1920x1080 orig_fb=42 primary=35
yvyu fb=44 handle=1 pitch=3840
YVYU_ON red primary
YVYU_OFF restored 42
```

红帧 `logs/camera/yvyu-normal-red-20261224-1208.jpg` RGB `254.9 / 83.0 / 94.7`。

测试后恢复 `tv-before-normal-736/752.bin` 两份 Env，cold powercycle，
stock Android `sys.boot_completed=1`。

## 4. 结论

- GOP YUV422 format9 的像素顺序为 **YVYU**；驱动暴露 `DRM_FORMAT_YVYU`。
- YUV422 的 CSC 路径（bit4）与 16bpp W_SIZE/pitch 在双路径均工作。
- 仍不支持 NV12/planar YUV；后续若需要视频 overlay，需要确认 GOP 是否有
  planar 支持或只在 SC/VOP 侧做格式转换。
