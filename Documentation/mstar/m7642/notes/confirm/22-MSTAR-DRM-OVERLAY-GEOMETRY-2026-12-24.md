# 22 · 2026-12-24 mstar-drm overlay 1:1 几何/定位（部分窗口）与 W_SIZE 单位修正

> 状态：**GOP0 window1（DRM overlay）已支持 1:1 部分窗口定位。** 位置/尺寸寄存器
> `W_HSTR/W_HEND/W_VSTR/W_VEND` 与 `W_SIZE` 均在板读回验证；全屏 primary/overlay
> 显示仍正常。当前测试镜像 md5 `db53777b1b949910a1cccafd122bae38`，
> kernel HEAD `93d23067f6a8`；测试后已回到 stock Android 在线。

## 1. 驱动改动（提交 `93d23067f6a8`）

`drivers/gpu/drm/sysfb/mstar_drm.c`：

- overlay 的 `atomic_check` 不再强制全屏：`drm_atomic_helper_check_plane_state()`
  的 `can_position=true`，允许任意 1:1 窗口。
- 仍然不做缩放（GOP 只有一个全局 scaler）：要求
  - `src`/`dst` 像素尺寸完全一致（`src_w == crtc_w<<16` 等）；
  - 源/目的坐标为整数像素；
  - 窗口完全在 1920x1080 逻辑 CRTC 内；
  - GOP0 两像素引擎要求 H start/H end 为偶数（`crtc_x|crtc_w` 偶）；
  - `W_RBLK` 地址按 32 字节对齐（源偏移为 32B 倍数）。
- `mstar_gop_plane_update()` 改为接收整个 `drm_plane_state`：
  - 源裁剪 `src_x/src_y` 折进 `W_RBLK` 地址（`src_y*pitch + src_x*cpp`）；
  - 目标矩形写到 `W_HSTR=x, W_HEND=x+w, W_VSTR=y, W_VEND=y+h`；
  - primary plane 仍按全屏状态处理。
- **修正 `W_SIZE` 单位**：厂商语义是
  `pitch(pixels) * height * bytes_per_pixel`（字节数）。旧驱动用 `bpp` 位宽算，
  写出的值大 8 倍；现在按 `bpp/8` 计算。实测全屏 `W_SIZE=0x7E9000`，
  与 Android/厂商值一致。
- 同时修正 16bpp 格式判断：`fmt = (bpp == 16) ? 1 : 5`（旧代码写 `bpp == 2`）。

## 2. 测试工具

`m7642-build/display-tools/kms-overlay.c` 增加第 5..8 个可选参数：

```text
kms-overlay [hold] [pixel-alpha|bands] [disable-hold] [plane-alpha]
            [dst-x dst-y dst-w dst-h]
```

例如：

```sh
/tmp/kms-overlay 10 0xff 3 0xffff 200 100 640 360
```

仍是全尺寸 ARGB dumb buffer，窗口只取源左上角 1:1 区域；工具通过
`SETPLANE` 的 `crtc_x/y/w/h` 和 `src_x/y/w/h` 设置位置与尺寸。

## 3. 在板验证

镜像 `out/m7642-disp-gop0win.img` md5
`db53777b1b949910a1cccafd122bae38`（clean `93d23067f6a8`，workspace
`disp-gop0win`）通过 BCB/recoverycmd 启动，GOP0、`/dev/dri/card0`、overlay id 39
正常。先读 win0 `W_SIZE`：

```text
0x1F240640 (W_SIZE_L) = 0x9000
0x1F240644 (W_SIZE_H) = 0x007E       -> 0x7E9000 (1920*1080*4)
```

运行 `dst=640x360+200+100` 时读回 window1：

```text
0x1F240680 W_CTRL0 = 0x4051
0x1F240684/688 W_RBLK = 0x7C100000 (MIU bus addr)
0x1F240690 W_HSTR  = 0x00C8   (200)
0x1F240694 W_HEND  = 0x0348   (840 = 200+640)
0x1F240698 W_VSTR  = 0x0064   (100)
0x1F2406A0 W_VEND  = 0x01CC   (460 = 100+360)
0x1F2406A4 W_PITCH = 0x0780   (1920)
0x1F2406A8 W_ALPHA = 0x80FF
0x1F2406C0/6C4 W_SIZE = 0x3000/0x002A -> 0x002A3000
                                         (= 7680 bytes * 360 lines)
```

即所有几何/尺寸寄存器与 DRM 请求一致；`W_SIZE` 已从旧的 8 倍值纠正为字节数。

视觉抓帧（本地 go2rtc 恢复后）：

- 全屏 overlay：`logs/camera/geom-full-20261224-0828.jpg`（整屏均匀红色）
- 部分窗口 640x360+200+100：`logs/camera/geom-640x360-200-100-20261224-0826.jpg`
  （左上方 1/3 画面大小红色窗口，位置与寄存器一致）
- 部分窗口 400x200+1000+600：`logs/camera/geom-400x200-1000-600-20261224-0829.jpg`
  （右下区域小窗口）
- 基线 fbcon：`logs/camera/geom-baseline-20261224-0827.jpg`

说明：暗背景上的小窗口在相机自动曝光下红色会过曝偏白/黄，并且屏幕有窗光反射；
这是相机曝光/反射，不是硬件换色。寄存器读回与全屏同 buffer 的均匀红色可确认。

工具/日志：`logs/kms-overlay-geom-640x360.log`、`logs/kms-overlay-geom-br.log`、
`logs/kms-overlay-geom-full.log`。

### 3.1 源裁剪/crop 验证（2026-12-24 08:31-08:35）

`kms-overlay` 增加 `quad` 图案（源 buffer 四象限：左上红、右上绿、左下蓝、右下黄，
低亮度 0x80）及可选 `src-x src-y` 参数；`quad` 全屏帧
`logs/camera/quad-full-20261224-0834.jpg` 确认四象限颜色映射正确。

部分窗口固定 `dst=320x180+200+100`，改变源起点：

| 源起点 | 帧 | 窗口区域平均 RGB（相机，含反光） |
|---|---|---|
| (0,0) | `logs/camera/quad-dim-tl-20261224-0835.jpg` | 118 / 52 / 77（偏红） |
| (960,0) | `logs/camera/quad-dim-tr-20261224-0835.jpg` | 72 / 88 / 76（偏绿） |
| (0,540) | `logs/camera/quad-dim-bl-20261224-0835.jpg` | 78 / 64 / 113（偏蓝） |
| (960,540) | `logs/camera/quad-dim-br-20261224-0835.jpg` | 101 / 74 / 70（偏黄） |

（为降低相机过曝，这轮 `plane-alpha=0x4000`；颜色受屏幕反光和自动曝光影响，
但四个源起点已能区分出对应象限。）

源起点 (960,540) 时 window1 寄存器读回：

```text
W_RBLK_L/H = 0x5700 / 0x7C4F  -> 0x7C4F5700
  = 0x7C100000 + 540*7680 + 960*4  (MIU bus 地址)
W_HSTR/HEND = 0x00C8 / 0x0208      (200 / 520)
W_VSTR/VEND = 0x0064 / 0x0118      (100 / 280)
W_SIZE_L/H = 0x1800 / 0x0015       -> 0x00151800 (= 7680*180)
```

说明 `src_x/src_y` 已经折进 `W_RBLK` 地址，目的矩形/尺寸仍由 H/V 和 W_SIZE 控制。
日志：`logs/kms-overlay-src-*.log`、`logs/kms-overlay-src-dim-*.log`、
`logs/kms-overlay-src-br-reg.log`。

测试后 08:34 已用 `tools/host/powercycle` 回到 stock Android，`sys.boot_completed=1`。

## 4. 当前状态与下一步

- 2026-12-24 08:28 已用 `tools/host/powercycle` 回到 stock Android，
  `sys.boot_completed=1`；p26 仍为该测试镜像，MPOOL Env 原厂。
- 机器从家里搬到单位后本地 LAN IP 由 `192.168.10.100` 变为 `172.21.23.222`，
  go2rtc 服务需要重新启动（本机 `192.168.10.100` 不再存在）；摄像头抓帧改走
  `GO2RTC_BASE=http://127.0.0.1:1984`。go2rtc 已在本次恢复。
- 下一步显示主线：
  1. 源裁剪 `src_x/src_y` 与 32B 对齐限制的板级验证（可用带图案的 buffer）；
  2. 去掉 1:1 限制：GOP 每窗口无独立 scaler 的限制下，确认是否能通过全局
     stretch window 或窗口寄存器做缩放；
  3. 多 GOP / HWC / MI_OSD 与 AOSP 显示栈仍是后续大块。
