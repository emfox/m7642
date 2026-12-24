# 47 · 2026-12-24 render node / Debian-Wayland 基础路线进展

> 状态：基础 `display-base` 驱动增加 `DRIVER_RENDER`，设备上出现
> `/dev/dri/renderD128`；但尝试在 render node 上 `DRM_IOCTL_MODE_CREATE_DUMB`
> 被 DRM core 拒绝（EACCES）。因此 render node 只验证到“存在并可打开”，
> GBM/EGL/Weston 的 buffer 分配路径尚未验证；Debian/Wayland 仍需真实
> Weston/wlroots 冒烟测试。AOSP 对齐层已更新为 base 上的独立 patch/tag。

## 1. 基础/AOSP 最新状态

- `display-base` = `bbf59e414234`：
  - 基础驱动 + 新 `DRIVER_RENDER`；
  - 当前镜像 `out/m7642-disp-gop0win.img` md5
    `ccdca1d09c7e574dc7a21c5ae6a21c62`。
- `display-aosp-full` = `e038fa2eb53d`：
  - `display-base` + AOSP/MI_OSD 对齐 patch；
  - 补丁仍为
    `patches/display-aosp/0001-drm-mstar-aosp-mi_osd-compat.patch`，
    从 `display-base` 应用后等于 `display-aosp-full`。
- 已确认 AOSP patch 在当前 base 上 `git apply --check` 成功。

## 2. render node 实测

镜像含 `DRIVER_RENDER` 后：

```text
/dev/dri/card0      226,0
/dev/dri/renderD128 226,128
```

`kms-render-prime` 尝试：

```text
open renderD128 -> DRM_IOCTL_MODE_CREATE_DUMB -> Permission denied
```

`DRM_IOCTL_MODE_CREATE_DUMB` 在 DRM core 的 ioctl 表里没有
`DRM_RENDER_ALLOW`，所以 render node 上分配 dumb buffer 会被拒绝。这个结果
不是 mstar driver 的拒绝，而是核心权限语义；它说明：

- 基础驱动现在具备标准 render minor（GBM/EGL 会先查找 render node）；
- 但“在没有 GPU 的 mstar 上用 GBM dumb buffer 做 Weston 软件合成”仍未验证；
  需要真实 Debian + GBM/Weston 环境确认其分配路径，或改用 DRM primary node
  的 dumb buffer 合成器。
- 目前真实可验证的 Debian/Wayland 基础能力仍是：KMS modeset、atomic/pageflip、
  PRIME CMA dma-buf、vblank（60Hz 软件定时器）、page-flip event、
  OUT_FENCE、fbdev/fbcon。

## 3. 当前板状态

- 测试后已 powercycle，stock Android 在线。
- 当前 p26/out 镜像为 base render-node 版本 `ccdca1...`；AOSP 对齐版本通过
  patch/tag 恢复，不再混入基础驱动。
