# 19 · 2026-12-24 GOP0 第二 GWIN 的 DRM overlay（ARGB）

> **⚠ 2026-12-24 11:40 更正：** 本文的 alpha/透明度结论是在黑屏/空控制台背景下得出的，
> 只能说明 overlay 对黑色背景的亮度变化；在可见 fbcon 文字背景上复测，文字始终不透出，
> overlay 没有与 primary/window0 做窗口间半透明合成。详见
> [36-MSTAR-DRM-ALPHA-WINDOW-MIX-2026-12-24.md](36-MSTAR-DRM-ALPHA-WINDOW-MIX-2026-12-24.md)。


> 状态：**GOP0 window1 作为 DRM overlay plane 已在板上通过 KMS SETPLANE 验证。**
> primary=window0，overlay=window1；全屏 opaque overlay、关闭恢复 primary 均正常。
> 已启用 GOP new-alpha-mode（W_ALPHA bit15）：alpha=0 overlay 会透明；中间 alpha 已由 [21-MSTAR-DRM-PLANE-ALPHA-2026-12-24.md](21-MSTAR-DRM-PLANE-ALPHA-2026-12-24.md) 的 plane alpha/pixel alpha 扫描量化，DRM plane alpha 属性已实现。
> 测试期间米家 IR 曾两次失效；06:32 标准 powercycle 已回到 Android 在线，见 §5。

## 1. 硬件事实（vendor HAL + 在板验证）

- vendor `mhal_graphic.h`：GOP0 有 2 个 GWIN，GOP1 有 2 个，GOP2 只有 1 个
  （`MAX_GOP0_GWIN=2, MAX_GOP1_GWIN=2, MAX_GOP2_GWIN=1`）。
- GOP0 window1 的寄存器与 window0 同一 window bank，偏移 `+0x80`：
  - `W_CTRL0=0x1F240680`（boot 初始 `0x0060`，disabled，format6）
  - `W_RBLK_L/H=0x1F240684/0x688`
  - `W_HSTR/HEND=0x690/0x694`，`W_VSTR/VEND=0x698/0x6A0`
  - `W_PITCH=0x6A4`，`W_ALPHA=0x6A8`，`W_SIZE_L/H=0x6C0/0x6C4`
- 窗口优先级寄存器 = GOP0 global offset `0x20`，物理 `0x1F240480`：
  - 四个 2-bit rank：bits0-1=window0，bits4-5=window1，bits8-9/12-13 后续窗口；
  - boot 值 `0x0010`（window0 rank0，window1 rank1）；
  - **实测 rank 值越小越在上层**。把值写成 `0x0001` 后，window1 明确盖在 window0 上。
- `MDrv_GOP_GWIN_EnableMultiAlpha`（UTPA2K `utpa2k.ko` @0x3763c0）使用
  `HAL_GOP_Write16Reg(..., mask=0x80)`，即置 `GOP_4G_MULTI_ALPHA` 的 **bit7**。
  target Android 的 `MULTI_ALPHA` 为 `0x1790`（bit10 VDE + bit7 multi-alpha）；
  Linux 驱动实际读回也是 `0x1790`。
- 直接寄存器验证（在 Linux 测试镜像里手工写 window1/优先级，不经过 DRM）：
  - window0 关闭、window1 指向第二块 CMA buffer 时，window1 独立显示干净红色；
  - 默认 priority=0x0010 且两个 window 都打开时，屏幕是 blending/ghost 混合；
  - priority=0x0001 时 window1 完全不透明盖住 window0，证明可作为顶层。

硬件实验相机证据：

- `logs/camera/gwin1-alone-20261224-0130.jpg`（window1 单独显示）
- `logs/camera/gwin1-prio-swap-0001-20261224-0145.jpg`（优先级切换后 window1 顶层）
- 反例 blend：`logs/camera/gwin1-argb-blendoff-both-20261224-0128.jpg`

## 2. 驱动实现

内核提交：

- `9e5eda098e38` `drm: mstar: add GOP0 window1 overlay plane`
- `7364bb578456` `drm: mstar: expose ARGB8888 plane format`

实现要点：

- 活跃 GOP instance < 2（即 GOP0/GOP1）时创建 `DRM_PLANE_TYPE_OVERLAY` 平面：
  - primary=window0，overlay=window1；
  - 两个 window 共用同一个 mstar GOP 的全局初始化、scaler、commit/fire 序列；
  - window 优先级写成 `0x0001`（window0=1，window1=0，window1 在上）；
  - 置 `GOP_4G_MULTI_ALPHA` bit7（连同 init 的 bit10，读回 `0x1790`）。
- overlay `atomic_check` 目前强制全屏（crtc_x/y=0，尺寸等于 CRTC mode），
  因为 GOP 只有一个共享 scaler。
- ARGB8888：sysfb 的 `drm_sysfb_build_fourcc_list()` 会把 native alpha 格式替换成
  XRGB；但 GOP 的硬件窗口格式实际上是 format5（ARGB8888），因此驱动在 plane
  format list 中额外 append `DRM_FORMAT_ARGB8888`。未加之前 ADDFB2 ARGB 返回
  `EINVAL`；加后正常。

## 3. KMS overlay 测试结果

测试程序：`m7642-build/display-tools/kms-overlay.c`（静态 aarch64、raw DRM UAPI）。
它会设置 `DRM_CLIENT_CAP_UNIVERSAL_PLANES`，枚举 primary/overlay，
创建 ARGB8888 1920×1080 dumb buffer，用 `DRM_IOCTL_MODE_SETPLANE` 启用/关闭 overlay。

通过 BCB 启动镜像 md5 `9e09223ecf964acc10dd463c92c6228c`
（`out/m7642-disp-overlay.img`；源码对应 HEAD `7364bb578456`）后：

```text
crtc=37 mode=1920x1080 orig_fb=42 alpha=0xff
plane id=35 crtc=37 fb=42 possible_crtcs=0x1   # primary
plane id=38 crtc=0  fb=0  possible_crtcs=0x1   # overlay
primary=35 overlay=38
dumb handle=1 pitch=7680 size=8294400
overlay_fb=44
SETPLANE_ON overlay=38 fb=44
```

驱动 dmesg：

```text
mstar-drm ...: GOP instance 0 (2 GWIN)
mstar-drm ...: GOP0 window1 overlay above window0
mstar-drm ...: plane1: 1920x1080 pitch 7680 dma 0x9c100000 bus 0x7c100000
mstar-drm ...: GOP0 win1 initial frame: CPU 0x9c100000 bus 0x7c100000
```

寄存器同时为：

```text
0x1F240600=0x0051  # primary window0 enabled, opaque
0x1F240680=0x4051  # overlay window1 enabled, blending
0x1F240480=0x0001  # window1 priority above window0
0x1F2404F0=0x1790  # multi-alpha + VDE
```

活动期间电视全屏红色（第二块 GEM buffer）：
`logs/camera/kms-overlay-argb-active-20261224-0614.jpg`。
程序随后发送 `SETPLANE_OFF overlay=38`；`W_CTRL0` 回到 `0x4050`（enable 清零），
相机确认 primary 的 fbcon 内容重新可见：
`logs/camera/kms-overlay-off-primary-20261224-0614.jpg`。

> 注意：未设 `UNIVERSAL_PLANES` 时 `DRM_IOCTL_MODE_GETPLANERESOURCES` 只列出
> overlay（这解释了早期只看到 id38）；设置 capability 后同时看到 primary id35 和
> overlay id38。primary 本身一直存在并由 fbdev 使用。

## 4. 像素 alpha / new-alpha-mode

- vendor `HAL_GOP_GWIN_SetNewAlphaMode` 写每个 window 的 `W_ALPHA`
  **bit15**；target Android 的 `W_ALPHA=0x80ff` 同时带该 bit。
- 驱动提交 `252665c6cae0` 把 overlay 的 `blending_on` 从写 `0x00ff`
  改为写 `0x80ff`，使 GOP 的 new-alpha-mode 打开；W_ALPHA 随后在同一个
  plane update 中 commit。
- 镜像 `5db30ad7fca0cd683feb904b877fe97e` 上板测试：
  - overlay ARGB alpha=0x00 时 primary 的 fbcon 重新可见，overlay 变透明。
    证据：`logs/kms-overlay-alpha0-newalpha.log`、
    `logs/camera/kms-overlay-alpha0-newalpha-20261224-0632.jpg`。
  - overlay ARGB alpha=0x80 时画面仍偏不透明/粉色，中间 alpha 的量化
    还没有完成。证据：`logs/kms-overlay-alpha80-newalpha.log`、
    `logs/camera/kms-overlay-alpha80-newalpha-20261224-0630.jpg`。
  - alpha=0xff 的 opaque 对照和 W_ALPHA 对全局 alpha 的语义仍需补测。
- DRM plane alpha property、全局 alpha 和 OSD/mixer 级 alpha 尚未接入。

## 5. 板卡/测试入口状态（重要）

- p26 `/data/local/root/boot/our.img` 当前是已测 alpha 镜像 md5
  `5db30ad7fca0cd683feb904b877fe97e`（`out/m7642-disp-overlay-alpha.img`）。
- 进入测试镜像的可重复方式（无需动电源）：Android 下写完 p26 后执行
  `adb reboot recovery`，bootloader recoverycmd 会启动该镜像并擦掉 BCB。
- **不要从测试镜像执行 `busybox reboot -f` 回 Android**：2026-12-24 实测它会让
  电视停在“有屏幕内容/背光约79W，但网络、SSH、UART 都无响应”，必须冷重启。
- 2026-12-24 06:1x 完成 overlay 测试后执行标准 `powercycle` 回 Android 时，
  小米云 IR 又失效（新/旧两个“电视”遥控云端 `ir-send` 均返回 code0，但电视
  仍然0W、UART无输出），电视一度停在待机。米家账号授权和云端属性读取正常；
  `mihome-ctl ir` 的本地只读错误不是授权。重置小爱音箱/遥控后 IR 可短暂工作，
  几分钟后复现；用户又重置过一次电视遥控。
- **06:25 更新：** 用户已把电视恢复为 stock Android 在线（ADB 可读、插座约79W）。
- **06:32 更新：** 刷新米家遥控后，标准 powercycle 已把电视切回 stock Android
  在线（ADB 可读）。当前 p26 为 `5db30ad7fca0cd683feb904b877fe97e`，
  kernel HEAD `252665c6cae0`，Env 原厂。
- 下一次继续时应先确认电视已物理开机/Android 可达，再跑
  `kms-overlay` alpha/几何测试；不要在 IR 不可靠时反复 powercycle。
- **07:30 更新：** 米家 IR 失效根因已找到并修复（虚拟遥控 DID 变化 + mihome-ctl 旧缓存；
  新增 `tools/host/mi-ir-send.py` 每次现取当前 DID）。电视已回到 stock Android 在线，
  可继续显示测试。详见 [20-MIHOME-IR-DID-2026-12-24.md](20-MIHOME-IR-DID-2026-12-24.md)。
