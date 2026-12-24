# 21 · 2026-12-24 mstar-drm 标准 plane alpha / blend mode 属性

> **补充（2026-12-24 11:45）：** `utpa2k` 的 GOP MIXER 在本 build 是空桩
> （`HAL_GOP_MIXER_EnableOldBlendMode` 返回 9），所以同 GOP 两个 GWIN 无法做
> window0/window1 真 alpha 合成；见
> [37-MSTAR-DRM-GOP-MIXER-STUB-2026-12-24.md](37-MSTAR-DRM-GOP-MIXER-STUB-2026-12-24.md)。


> **⚠ 2026-12-24 11:40 更正：** 本文的 alpha/透明度结论是在黑屏/空控制台背景下得出的，
> 只能说明 overlay 对黑色背景的亮度变化；在可见 fbcon 文字背景上复测，文字始终不透出，
> overlay 没有与 primary/window0 做窗口间半透明合成。详见
> [36-MSTAR-DRM-ALPHA-WINDOW-MIX-2026-12-24.md](36-MSTAR-DRM-ALPHA-WINDOW-MIX-2026-12-24.md)。


> 状态：**GOP overlay 的 DRM `alpha` 与 `pixel blend mode` 属性已接入并在板验证。**
> GOP 全局 alpha（`W_ALPHA` 低字节）与逐像素 ARGB alpha（bit15 new-alpha-mode）
> 都能连续影响输出；0 透明、0xffff 不透明，中间值可见混合。
> 当前测试镜像 md5 `0a33545c862170d623b07d31dc028af9`，kernel HEAD `2cc0069e1601`；
> 测试后已通过修复后的 powercycle 回到 stock Android 在线。

## 1. 驱动改动

内核提交：

- `6debbc904409` `drm: mstar: wire the DRM plane alpha property to W_ALPHA`
- `2cc0069e1601` `drm: mstar: expose coverage blend mode for alpha planes`

实现：

- overlay plane 调用 `drm_plane_create_alpha_property()`，暴露标准 DRM `alpha`
  属性（0..0xffff，0 全透明、0xffff 不透明；默认 0xffff）。
- `mstar_gop_plane_update()` 接收 `drm_plane_state.alpha`：
  - 16-bit DRM alpha 取高 8 位写入 `W_ALPHA` 低字节；
  - 格式带 alpha 时同时置 `W_ALPHA` bit15（GOP new-alpha-mode），保留逐像素 alpha；
  - overlay 在 `alpha != 0xffff` 时即使格式无 alpha 也开 blending（`W_CTRL0` bit14），
    `alpha == 0xffff` 且格式无 alpha 时写 `W_ALPHA=0x00ff` 关 blending；
  - primary 固定按不透明处理（`DRM_BLEND_ALPHA_OPAQUE`）。
- 两个 plane 都调用 `drm_plane_create_blend_mode_property(..., BIT(DRM_MODE_BLEND_COVERAGE))`。
  这修掉了启动时 DRM 的
  `pixel format with alpha exposed but blend mode not setup. Please fix.` warning。
- 驱动在 alpha 变化时打印实际写值：
  `plane1 alpha 0x8000 -> W_ALPHA 0x8080 (blend 1, pixel 1)`。

## 2. 板级验证

测试工具 `m7642-build/display-tools/kms-overlay.c` 增加可选第四参数
`plane-alpha-0..65535`：枚举 overlay 的 property 找到 `alpha`，用
`DRM_IOCTL_MODE_OBJ_SETPROPERTY` 设置；实测属性存在，set 后驱动收到对应值。

镜像：`out/m7642-disp-gop0win.img` md5
`0a33545c862170d623b07d31dc028af9`（clean kernel `2cc0069e1601`，workspace
`disp-gop0win`）。BCB/recoverycmd 启动后 GOP0、`/dev/dri/card0`、overlay plane
（id 39，primary 35）均正常，启动 dmesg 中 blend-mode warning 计数为 0。

### 2.1 GOP 全局 alpha（plane alpha）扫描

固定像素 alpha=0xff，依次设置 DRM plane alpha；每轮保持 10 s，用
`m7642-build/camera/get_frame.sh` 抓帧。中央屏幕区域 (400,250)-(1500,800)
的平均 RGB：

| plane alpha | 平均 R/G/B | 画面 |
|---|---|---|
| 0x0000 | 124.6 / 119.8 / 141.1 | 显示 primary fbcon（overlay 透明） |
| 0x4000 | 139.6 / 115.8 / 138.2 | 轻微红 |
| 0x8000 | 195.1 / 91.6 / 138.1 | 明显粉红混合 |
| 0xc000 | 241.8 / 56.6 / 139.0 | 接近红 |
| 0xffff | 250.2 / 30.6 / 136.3 | 全红（不透明） |

帧：`logs/camera/plane-alpha-0x0000-20261224-0736.jpg` 等 5 帧；
`logs/kms-overlay-pa-0x*.log`；dmesg 记录
`alpha 0x0/0x4000/0x8000/0xc000/0xffff -> W_ALPHA 0x8000/0x8040/0x8080/0x80c0/0x80ff`
（全部 `blend 1, pixel 1`）。

### 2.2 逐像素 alpha（new-alpha-mode）扫描

固定 plane alpha=0xffff、ARGB buffer 的像素 alpha 依次为 0x00/0x40/0x80/0xc0/0xff。
中央区域平均 RGB：

| pixel alpha | 平均 R/G/B |
|---|---|
| 0x00 | 124.5 / 119.8 / 140.8 |
| 0x40 | 140.1 / 116.4 / 138.0 |
| 0x80 | 192.0 / 88.1 / 134.8 |
| 0xc0 | 241.1 / 56.2 / 137.1 |
| 0xff | 250.0 / 30.8 / 135.4 |

帧：`logs/camera/pixel-alpha-0x*-20261224-0737.jpg`；
`logs/kms-overlay-pix-0x*.log`。此前 note19 里“alpha=0x80 仍偏不透明”的原因主要是
旧帧环境/相机曝光和只看单张画面；现在同机位扫描证明 0x40/0x80/0xc0 都参与连续混合。
相机有房间反光与自动曝光，上表用于证明单调性和可区分性，不作精确线性标定。

### 2.3 最终镜像复测

最终镜像启动后再次上传 `kms-overlay` 跑 `plane alpha=0x8000`：
`plane alpha prop=41` 存在，dmesg：
`plane1 alpha 0xffff -> W_ALPHA 0x80ff`，
`plane1 alpha 0x8000 -> W_ALPHA 0x8080`，SETPLANE_OFF 正常。

测试后已用 `tools/host/powercycle`（新 IR helper 每次取当前 DID）冷启回 stock
Android：`sys.boot_completed=1`，p26 仍为新镜像 md5 `0a33545c...`，Env 未改。

## 3. 下一步

1. overlay 几何/裁剪：当前 `atomic_check` 仍强制全屏（GOP 共享 scaler）；下一步要
   打开窗口位置/尺寸寄存器序列并验证部分窗口。
2. 多平面/多 GOP 与 HWC/MI_OSD 路径仍未接入；primary 目前只用固定模式。
3. 标准 DRM plane alpha 已闭合，后续可在 AOSP/HWC 层使用。
