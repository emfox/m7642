# 44 · 2026-12-24 KMS PAGE_FLIP_EVENT 在双路径可达（fake vblank）

> 状态：**用原始 KMS 验证 `DRM_IOCTL_MODE_PAGE_FLIP` +
> `DRM_MODE_PAGE_FLIP_EVENT`：recovery/GOP0 与 normal/GOP2 均能 poll 到事件，
> 读取到 `DRM_EVENT_FLIP_COMPLETE`（type=2，length=32）。**
> 驱动未为非真 vsync 做额外实现；该路径按 DRM core 文档由 atomic helper 生成
> fake vblank event。对 AOSP/HWC 的原子提交完成等待是必要能力。
> 当前镜像仍是 `83e275340656d2d7cc7894ee8365c1d5`（HEAD `99bd973f38c5`）。

## 1. 测试工具

`m7642-build/display-tools/kms-event.c`（从 kms-pageflip 派生）：

- 创建 XRGB8888 第二 GEM buffer；
- `DRM_IOCTL_MODE_PAGE_FLIP` 设置 `DRM_MODE_PAGE_FLIP_EVENT`；
- `poll(fd, POLLIN, 2000)` 等待事件；
- `read()` **必须提供不少于 event length 的 buffer**：第一次只读
  `sizeof(struct drm_event)=8` 字节，内核因事件长度 32 > count 把事件放回并返回
  0；改为 128 字节 buffer 后返回 32 字节。

## 2. 结果

recovery/GOP0：

```text
crtc=39 mode=1920x1080 orig_fb=47
PAGE_FLIP_EVENT queued new_fb=49
EVENT poll=1 revents=0x1
EVENT read=32 type=2 length=32
PAGE_FLIP_RESTORE fb=47
```

帧：`logs/camera/event2-red-on-20261224-1212.jpg`。

normal/GOP2：

```text
crtc=39 mode=1920x1080 orig_fb=42
PAGE_FLIP_EVENT queued new_fb=44
EVENT poll=1 revents=0x1
EVENT read=32 type=2 length=32
PAGE_FLIP_RESTORE fb=42
```

帧：`logs/camera/event-normal-red-20261224-1214.jpg`。

type=2 = `DRM_EVENT_FLIP_COMPLETE`，length=32。两条路径的事件均正常返回。

## 3. 结论与限制

- AOSP/HWC 风格的 page-flip completion 事件在当前 `mstar-drm` 上可用；
  HWC 可以 wait/poll 该事件来确认提交完成，无需额外 IRQ 支持。
- 这是 **fake vblank**：driver 没有调用 `drm_vblank_init()`，也没有真实
  VSYNC 中断/定时器；事件在 atomic helper 的提交路径生成，时间戳/序列不
  代表硬件 VSYNC，仅保证提交完成可达。需要真实 vsync 时序/帧率检测时应另做
  vblank 定时器或读取 GOP/TCON 帧标志。
- 测试后恢复 Env 两份副本，stock Android 在线。
