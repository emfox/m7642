# 25 · 2026-12-24 mstar-drm zpos/窗口优先级 与 fb blank

> 状态：**主/overlay 平面暴露标准 DRM `zpos`，并按 zpos 写 GOP window priority
> 寄存器；fb blank 的 CRTC disable/enable 路径也已在板验证。**
> 测试镜像 md5 `68b0fd60883ba59c23f483c2206a06c4`，kernel HEAD `ea89230e4bcc`；
> 测试后已回到 stock Android 在线。

## 1. zpos 实现（内核提交 `ea89230e4bcc`）

`drivers/gpu/drm/sysfb/mstar_drm.c`：

- primary plane：`drm_plane_create_zpos_property(primary, 0, 0, 1)`（默认 0）
- overlay plane：`drm_plane_create_zpos_property(overlay, 1, 0, 1)`（默认 1）
- `mstar_drm_crtc_atomic_begin()` 在平面更新前比较两平面的 `zpos`：
  - overlay zpos > primary zpos（或 zpos 相等时 overlay 是较新平面）→
    `G_WIN_PRIO=0x0001`（window0 rank1, window1 rank0，overlay 在上）
  - 否则 → `G_WIN_PRIO=0x0010`（window0 rank0, window1 rank1，primary 在上）
- 单 GWIN 的 GOP（GOP2）没有 overlay，函数直接返回，不影响 normal 路径。
- `mstar_gop_pipe_init()` 不再固定写 priority，交由 atomic commit 决定当前 zpos。

## 2. 板级验证

工具 `m7642-build/display-tools/kms-overlay.c` 增加 `swap` 末尾参数；正常模式每次
把 primary zpos=0、overlay zpos=1，`swap` 则 primary=1、overlay=0。

测试镜像 `out/m7642-disp-gop0win.img` md5
`68b0fd60883ba59c23f483c2206a06c4`（clean kernel `ea89230e4bcc`），recovery/GOP0：

```text
normal: plane zpos prop=38 current=0   (primary)
        plane zpos prop=44 current=1   (overlay)
        G_WIN_PRIO = 0x0001
swap:   plane zpos prop=38 current=1
        plane zpos prop=44 current=0
        G_WIN_PRIO = 0x0010
```

相机中央区域平均 RGB：

| 模式 | R/G/B | 结果 |
|---|---|---|
| normal（overlay 在上） | 254.8 / 81.1 / 93.6 | 全屏红色可见 |
| swap（primary 在上） | 99.0 / 91.9 / 98.8 | 红色 overlay 被不透明 primary 覆盖，fbcon 可见 |

帧：`logs/camera/zpos-normal-20261224-0850.jpg`、
`logs/camera/zpos-swap-20261224-0850.jpg`；日志
`logs/kms-overlay-zpos-normal.log`、`logs/kms-overlay-zpos-swap.log`。

> 顺带修正测试工具的一个用户态 bug：`DRM_IOCTL_MODE_OBJ_GETPROPERTIES` 的
> property values 是 u64，工具之前按 u32 分配会在属性变多后把堆写坏（表现为
> glibc `malloc` assertion）。与内核/驱动无关；改为 `uint64_t` 后正常。

## 3. fb blank / CRTC disable-enable

在上一版镜像（`db53777b...`，同一 CRTC 路径）上验证：

```text
echo 1 > /sys/class/graphics/fb0/blank
  -> W_CTRL0 win0 = 0x0050 (EN=0)、win1 = 0x0060 (disabled)
echo 0 > /sys/class/graphics/fb0/blank
  -> W_CTRL0 win0 = 0x0051 (EN=1)，dmesg 再次出现 "DRM CRTC enable: GOP0"
```

即 `mstar_drm_crtc_atomic_disable/enable` 能被标准 fbdev blank 路径调用；
画面从 blank 状态恢复。帧：`logs/camera/fb-blank1-20261224-0845.jpg`、
`logs/camera/fb-blank0-20261224-0845.jpg`。

## 4. 当前状态与下一步

- 测试后 `tools/host/powercycle` 回 stock Android：`sys.boot_completed=1`；
  p26 仍为 zpos 镜像 `68b0fd60...`，MPOOL Env 为原厂/恢复后的状态。
- 显示主线剩余：多 GOP/HWC/MI_OSD 多层路径与 AOSP 显示栈；Linux DRM 侧的
  primary/overlay、alpha、zpos、几何/裁剪、page flip、blank 均已验证。
