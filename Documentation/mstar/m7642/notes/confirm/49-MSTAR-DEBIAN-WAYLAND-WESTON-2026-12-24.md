# 49 · 2026-12-24 Debian/Wayland (Weston 14.0.2) 在基础驱动上跑起来

> 状态：**在基础 `display-base` 镜像（7ff033c1...，HEAD b93211bd）上，用
> Debian trixie arm64 + Weston 14.0.2 + seatd/libseat + Mesa GBM/Pixman 组成
> 的 rootfs，通过 chroot 启动 Weston DRM 后端成功：它识别
> `/dev/dri/card0`、atomic modesetting、GBM modifiers，使用 Pixman renderer，
> 640x... 输出 1920x1080@60，desktop-shell 正常启动。相机帧显示 Weston 桌面
> 背景。**
> 这是 Debian/Wayland 路线的首个真实用户态冒烟成功；AOSP 对齐层未参与。

## 1. 运行环境（不写 eMMC，只使用 Android /data 的临时目录）

- Debian rootfs 基础：`m7642-build/debian-arm64/rootfs-trixie.tar`
- 在 host 用 arm64 apt 镜像下载并解包：
  - `weston 14.0.2-1`
  - `seatd 0.9.1` / `libseat1`
  - `libgbm1` / `libdrm2` / `libinput` / `libpixman` / `libwayland`
  - 及其 241 个 arm64 依赖包
- 合并 rootfs 打包为 `rootfs-west.tar.gz`（258 MB）
- 通过 ADB 放到 Android `/data/local/tmp/rootfs-west.tar.gz`
- 基础测试镜像启动后：
  - `insmod /lib/modules/7.4.0+/mstar-fcie.ko`
  - 挂载 `/dev/mmcblk0p26`（Android /data）到 `/mnt/data`
  - 解包到 `/mnt/data/debian-west`（约 702MB）
  - bind `/dev`、`/proc`、`/sys` 后 `chroot`
- 没有写任何 eMMC 分区；测试后 cold powercycle 恢复 stock Android 在线。

## 2. Weston 启动命令

```sh
R=/mnt/data/debian-west
# /tmp/weston.ini
# [core]
# require-input=false
# idle-time=0

XDG_RUNTIME_DIR=/run/user/0 LIBSEAT_BACKEND=builtin WESTON_LOG_LEVEL=debug \
s=$(chroot $R /bin/sh -c \
  'export XDG_RUNTIME_DIR=/run/user/0 LIBSEAT_BACKEND=builtin WESTON_LOG_LEVEL=debug; \
   exec /usr/bin/weston --backend=drm-backend.so --use-pixman --config=/tmp/weston.ini')
```

## 3. Weston 日志（关键部分）

```text
weston 14.0.2
initializing drm backend
Trying libseat launcher...
Seat opened with backend 'builtin'
using /dev/dri/card0
DRM: supports atomic modesetting
DRM: supports GBM modifiers
DRM: does not support Atomic async page flip
DRM: supports picture aspect ratio
Using Pixman renderer
warning: no input devices found, but none required as per configuration
DRM: head 'Unknown-1' found, connector 46 is connected
Output 'Unknown-1' (crtc 39) video modes:
       1920x1080@60.0, preferred, current, 124.4 MHz
Output 'Unknown-1' uses shadow framebuffer
Compositor capabilities: ... presentation clock: CLOCK_MONOTONIC
launching '/usr/libexec/weston-keyboard'
launching '/usr/libexec/weston-desktop-shell'
```

说明：

- Weston 正确走 `/dev/dri/card0`，不是 fbdev；
- 识别 atomic modesetting、GBM modifiers、Pixman renderer；
- 输出 1920x1080@60，desktop-shell 启动；
- 由于没有输入设备，用 `require-input=false` 跑起来；真实桌面需要后续接 evdev
  输入；
- `renderD128` 的 `CREATE_DUMB` 被核心拒绝没有阻止 Weston，Weston 走了它自己的
  shadow framebuffer/GBM 建立路径，说明真实 Debian/Wayland 路径可行。

## 4. 视觉证据

- `logs/weston-run2.log`：完整 Weston 日志
- `logs/camera/debian-weston2-20261224-1310.jpg`：
  Weston desktop-shell 背景（非 fbcon 文字）出现在电视上
- 会话结束后 powercycle 回 stock Android，`sys.boot_completed=1`

## 5. 当前状态与后续

- 基础驱动（display-base）已通过：
  - KMS modeset/atomic/pageflip
  - PRIME CMA dma-buf
  - vblank 60Hz 定时器
  - render node/syncobj
  - **真实 Weston 14 + Pixman + DRM backend 冒烟**
- AOSP/MI_OSD 对齐仍独立 patch：
  `patches/display-aosp/0001-drm-mstar-aosp-mi_osd-compat.patch`
- 继续项：
  1. 给 Weston 接 evdev 输入并验证鼠标/键盘；
  2. 在 Debian 下验证真实应用/窗口工具（weston-terminal 等）；
  3. 如需要性能，再评估 GPU/软件渲染与 shadow framebuffer 开销；
  4. AOSP/HWC 路线继续按独立 patch/tag 维护。
