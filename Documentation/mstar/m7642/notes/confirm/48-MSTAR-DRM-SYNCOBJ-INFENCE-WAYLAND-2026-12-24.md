# 48 · 2026-12-24 base 驱动 render node / syncobj / IN_FENCE_FD 进展

> 状态：基础驱动 `display-base` 增加 `DRIVER_RENDER`、`DRIVER_SYNCOBJ`、
> `DRIVER_SYNCOBJ_TIMELINE`。`/dev/dri/renderD128` 已出现；syncobj 创建/信号/
> 导出 sync_file 成功，atomic `IN_FENCE_FD` 属性可接受并提交。render node 上
> `CREATE_DUMB` 被 DRM core 拒绝（EACCES），GBM/Weston 软件路径仍需真实环境
> 验证。AOSP 对齐 patch 继续独立叠加。

## 1. 最新 tag / 镜像

- `display-base` = `b93211bd11b5`
  - base + DRIVER_RENDER + SYNC0BJ/TIMELINE
- `display-aosp-full` = `f72aad79146a`
  - base + AOSP/MI_OSD alignment patch
- 基础镜像：

```text
out/m7642-disp-gop0win.img
md5 7ff033c1c292f1f11bf91385d4b29279
kernel HEAD b93211bd11b5 clean
```

- AOSP 补丁：
  `patches/display-aosp/0001-drm-mstar-aosp-mi_osd-compat.patch`
  （已按当前 base 重新生成，`git apply --check` 通过）。

## 2. render node

加入 `DRIVER_RENDER` 后：

```text
/dev/dri/card0
/dev/dri/renderD128
```

`kms-render-prime` 尝试在 render node 上 `DRM_IOCTL_MODE_CREATE_DUMB`：

```text
render CREATE_DUMB: Permission denied
```

DRM core 的 `CREATE_DUMB` ioctl 没有 `DRM_RENDER_ALLOW`，因此这是核心权限
限制，不是 mstar driver 的拒绝。结论：

- render minor 已暴露，GBM/EGL 可以找到 render node；
- 无 GPU 的软件路径是否用 render node 创建 dumb buffer 尚未确认，应在真实
  Debian/Weston/wlroots 上做冒烟；
- 当前真正验证过的 Debian/Wayland 基础能力仍是 KMS modeset/atomic/PRIME/
  vblank/page-flip event/out-fence/fbdev。

## 3. syncobj + IN_FENCE_FD

开启：

```text
DRIVER_SYNCOBJ | DRIVER_SYNCOBJ_TIMELINE
```

工具 `m7642-build/display-tools/kms-in-fence.c` 测试流程：

1. `DRM_IOCTL_SYNCOBJ_CREATE` 创建 syncobj；
2. `DRM_IOCTL_SYNCOBJ_SIGNAL` 信号它（二进制 syncobj 未信号时不能直接导出
   sync_file，导出会返回 EINVAL）；
3. `DRM_IOCTL_SYNCOBJ_HANDLE_TO_FD` + EXPORT_SYNC_FILE 导出 sync_file；
4. 将 fd 作为 primary plane 的 `IN_FENCE_FD` 属性提交 atomic。

板端结果：

```text
syncobj=1 sync_fd=4 (signaled)
ATOMIC_ON primary blue ... commit_ms=13
ATOMIC_OFF primary restored orig_fb=47
```

说明：

- `IN_FENCE_FD` 属性存在并被原子提交读取；带 signaled fence 的提交成功；
- 未信号 fence 的等待路径尚未验证：二进制 syncobj 无 fence 时不能导出
  sync_file，需要时间线 syncobj 或把另一个 atomic commit 的 out-fence 作为
  下一个 commit 的 in-fence；
- 该能力是 Wayland/GBM 与 AOSP HWC 共享的基础 DRM 能力，不属于 AOSP patch。

## 4. 当前状态

- 测试后 TV 已恢复 stock Android 在线。
- 基础驱动不依赖 AOSP patch；AOSP patch 可按 README 叠加。
- 下一步：真实 Debian/Wayland（Weston/wlroots）冒烟，重点确认 GBM/软件
  renderer 的 buffer 分配路径，以及未信号 syncobj fence 的实际等待。
