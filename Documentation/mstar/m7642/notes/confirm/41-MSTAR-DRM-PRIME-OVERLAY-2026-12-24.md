# 41 · 2026-12-24 CMA dma-buf 经 PRIME 导入 overlay 平面扫描成功

> 状态：**在 recovery/GOP0 上，用 CMA dma-heap 分配 1920×1080 dma-buf，
> `PRIME_FD_TO_HANDLE` 导入后作为 overlay window1 全屏显示，绿色屏幕成功；
> 关闭 overlay 后 primary fbcon 恢复。** 说明 PRIME 导入的连续 dma-buf 不只
> 能当 primary，也能作为 overlay 平面的 framebuffer 使用。
> 测试镜像仍为 `02bbcd36a23870a14b28666f7ae3b3c4`（HEAD `9de7651b9205`）。

## 1. 工具

`m7642-build/display-tools/kms-cma-overlay.c`（静态 aarch64）：

- 枚举 primary 与 overlay（overlay 条件：`crtc_id=0`、`fb_id=0`）；
- 从 `/dev/dma_heap/reserved` 分配 1920×1080×4 CMA dma-buf，mmap 填绿色；
- `PRIME_FD_TO_HANDLE` → `ADDFB2` → atomic 只提交 overlay：
  - `FB_ID=imported fb`
  - `CRTC_ID=CRTC`
  - 全屏 SRC/CRTC 矩形
  - primary 保持 fbcon 不动
- hold 8s 后 atomic 关闭 overlay（`FB_ID=0`、`CRTC_ID=0`）。

## 2. 结果

板端日志：

```text
crtc=39 1920x1080 orig_fb=47
primary=35 overlay=40
heap=/dev/dma_heap/reserved
dma-heap fd=5
imported handle=1
imported fb=49
PRIME_ON imported green overlay
PRIME_OFF overlay disabled
```

相机帧：

- overlay 全屏绿：`logs/camera/cma-overlay-green-20261224-1157.jpg`
  - 中央区域平均 RGB = `0.0 / 243.9 / 0.0`
- overlay 关闭后：`logs/camera/cma-overlay-after-20261224-1157.jpg`
  - 中央区域平均 RGB = `95.4 / 88.9 / 95.2`（fbcon 恢复）

测试后已 powercycle，stock Android `sys.boot_completed=1`。

## 3. 含义

- `drm_gem_dma_prime_import_sg_table()` 的连续 sg 导入路径对 primary 和 overlay
  两个平面均有效；导入的 dma-buf 可作为 `ADDFB2` framebuffer。
- 结合 note40，当前 Linux DRM 的 PRIME 连续性路径已经用 primary 和 overlay 两
  条 plane 路径都验证过。
- 仍存在限制：
  1. 同 GOP window0/window1 的 alpha 合成不可用（GOP MIXER 空桩，note37）；
  2. 非连续 dma-buf 会被 GEM DMA 导入拒绝；
  3. AOSP/HWC 用户态栈尚未移植。
- 因而 AOSP HWC 若要使用 overlay，必须使用 **连续 CMA/dma-heap buffer**，并把
  “overlay 与 primary 的半透明合成”放在用户态（或后续 SC/多 GOP 方案）完成，
  不能依赖当前 GOP 内的 window alpha 属性。
