# 45 · 2026-12-24 atomic NONBLOCK + page flip event + CRTC OUT_FENCE 双路径验证

> 状态：**AOSP/HWC 风格的 `DRM_IOCTL_MODE_ATOMIC` 非阻塞提交在 recovery/GOP0
> 与 normal/GOP2 均成功：`DRM_MODE_ATOMIC_NONBLOCK|DRM_MODE_PAGE_FLIP_EVENT`
> 返回后 poll 到 `DRM_EVENT_FLIP_COMPLETE`（type=2，length=32），同时 CRTC
> `OUT_FENCE_PTR` 返回的 sync_file fd 也被 poll 到已 signaling。**
> 驱动未改；镜像仍 `83e275340656d2d7cc7894ee8365c1d5`（HEAD `99bd973f38c5`）。

## 1. 工具

新增 `m7642-build/display-tools/kms-atomic-event.c`（基于 kms-atomic2 派生）：

- 创建 XRGB8888 蓝色 primary dumb buffer；
- 找到 CRTC 的 `OUT_FENCE_PTR` 属性，把用户态 `int *` 地址写入；
- atomic 提交 flags：
  ```c
  DRM_MODE_ATOMIC_NONBLOCK | DRM_MODE_PAGE_FLIP_EVENT
  ```
  user_data=0x1234；
- commit 返回后 poll DRM fd，读取 128 字节 buffer（事件实际 32 字节）；
- poll 返回的 out_fence sync_file fd；
- hold 后恢复原 primary fbcon fb。

工具已处理 **normal GOP2 无 overlay** 的情况：primary-only 模式只用 crtc+primary
两个 object，不引用 overlay。

## 2. 结果

recovery/GOP0：

```text
crtc=39 mode=1920x1080 orig_fb=47
primary=35 overlay=40
ATOMIC_EVENT_ON primary blue + overlay red ... out_fence=4
ATOMIC EVENT poll=1 revents=0x1
ATOMIC EVENT read=32 type=2 length=32
OUT_FENCE poll=1 revents=0x1 fd=4
ATOMIC_OFF primary restored orig_fb=47
```

帧：`logs/camera/atomic-event-blue-20261224-1217.jpg`（蓝色 primary）。

normal/GOP2：

```text
crtc=39 mode=1920x1080 orig_fb=42
primary=35 overlay=0
ATOMIC_EVENT_ON primary blue + overlay red ... out_fence=4
ATOMIC EVENT poll=1 revents=0x1
ATOMIC EVENT read=32 type=2 length=32
OUT_FENCE poll=1 revents=0x1 fd=4
ATOMIC_OFF primary restored orig_fb=42
```

帧：`logs/camera/atomic-event-normal-blue-20261224-1219.jpg`。

## 3. 结论

- 当前 `mstar-drm` 支持：
  - atomic 非阻塞提交；
  - page flip completion 事件；
  - CRTC OUT_FENCE_PTR 的 sync_file out-fence，且提交完成时 signaling。
- 这对 AOSP/HWC 的 atomic commit 完成等待（outFence/sync_file）是必要能力；
  之前 round44 已用 legacy PAGE_FLIP 验证事件，本轮补上 atomic + out-fence。
- 事件仍基于 fake vblank（无硬件 VSYNC IRQ/timer）；out-fence 表示提交完成，
  不代表显示扫描到目标帧的真实 vsync。AOSP HWC 若只依赖 out-fence 完成信号可
  工作；若依赖真实帧时间需要在后续接 GOP/TCON 帧标志。
- 测试后恢复 Env 两份副本，stock Android 在线。
