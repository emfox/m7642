# 18 · 2026-12-24 直接 GEM/CMA 扫描与 KMS 翻页

> 状态：**MStar DRM 主平面已经是直接 GEM-DMA/CMA 扫描。** 不再由 sysfb
> shadow plane 用 CPU 拷贝固件 framebuffer；`/dev/fb0` 的 DMA 内存由 GOP 直接扫描。
> 已用原始 KMS ioctl 验证第二块 GEM buffer 的 page flip 与翻回。
> 主平面只有一路；多 GOP/多层/HWC 与 Android UI 仍未实现。

## 1. 内核提交

提交 `a344bbd49227`（`drm: mstar: scan out contiguous GEM DMA primary
buffers`）：

- `mstar_drm.c`
  - 去掉 sysfb shadow plane 的 `DRM_SYSFB_PLANE_HELPER_FUNCS`/`_FUNCS`；
    改用自己的 primary plane：
    - `prepare_fb = drm_gem_plane_helper_prepare_fb`
    - `atomic_check` 用 `drm_atomic_helper_check_plane_state`（禁止缩放）；
    - `atomic_update` 取 `drm_fb_dma_get_gem_obj(fb,0)->dma_addr`，写入
      GOP `W_RBLK`（转换：MIU bus = CPU/DMA phys − `0x20000000`）；
    - `atomic_disable`/CRTC disable 关闭 GOP window。
  - DRM driver ops 改为 `DRM_GEM_DMA_DRIVER_OPS` +
    `DRM_FBDEV_DMA_DRIVER_OPS`，`DEFINE_DRM_GEM_DMA_FOPS`。
  - 使用 `drm_atomic_helper_commit_tail_rpm`：CRTC enable 先于 plane
    update，保证先初始化/使能 GOP 全局，再安装主平面地址。
  - GOP 全局初始化与平面窗口/地址初始化拆开：CRTC enable 只做时钟/路由/
    scaler/OSD；plane update 负责 W_RBLK、格式、窗口使能/commit。
  - 保留 simple-framebuffer 节点作为固定 mode/format/分辨率来源；固件
    framebuffer 内存仍映射给 sysfb 的 panic 路径，但**不再是扫描源**。
- `drivers/gpu/drm/sysfb/Kconfig`：
  `DRM_MSTAR` 改为 `select DRM_GEM_DMA_HELPER`。
- 板级 DTS bootargs 增加 `cma=32M`。
- 工作区额外启用 `CONFIG_CMA=y`、`CONFIG_DMA_CMA=y`。

## 2. 硬件结果

测试镜像：`out/m7642-disp-gop0win.img`（当时内核树在提交 `a344bbd49227`
前构建，源码一致，dirty 元数据），md5
`e1a48bac063bc38b381dd85da097856b`。副本：
`out/m7642-disp-mstardrm-gem.img`。

启动日志（recovery 与 normal file-boot 一致）：

```text
cma: Reserved 32 MiB at 0x000000009b800000
mstar-drm ... GOP instance 0
mstar-drm ... DRM CRTC enable: GOP0
mstar-drm ... InitGopPart: gop0 CTRL0 bit15, VDE, pixel-base, clock enabled
mstar-drm ... osd: gop0 serves mux1, raised bit14
mstar-drm ... scaler 1920x1080 -> 3840x2160
mstar-drm ... plane: 1920x1080 pitch 7680 dma 0x9b900000 bus 0x7b900000
mstar-drm ... GOP0 initial frame: CPU 0x9b900000 bus 0x7b900000
mstar-drm ... [drm] fb0: mstar-drmdrmfb frame buffer device
```

`/dev/dri/card0`、`/dev/fb0=mstar-drmdrmfb`、模式 `1920x1080`；fbcon 可见：

- recovery: `logs/camera/mstardrm-gem-recovery-20261224-0055.jpg`
- normal: `logs/camera/mstardrm-gem-normal-20261224-0105.jpg`

这证明 fbcon 的写入直接落在 CMA GEM buffer `0x9b900000` 中，GOP 用
`W_RBLK=0x7b900000` 扫描；旧 shadow blit 已不再使用。

## 3. KMS page flip 验证

测试程序源码：`m7642-build/display-tools/kms-pageflip.c`（静态 aarch64，
raw DRM UAPI，无 libdrm）；执行前解绑 fbcon，避免 console 光标/输出把
fbdev 的 buffer 再翻回来。

程序创建第二块 1920×1080×32bpp dumb GEM buffer（CMA），整屏填红；用
`DRM_IOCTL_MODE_GETRESOURCES/GETCRTC` 找到当前 CRTC/fb，然后
`DRM_IOCTL_MODE_PAGE_FLIP` 翻到新 fb，停留后翻回原 fb。实测日志：

```text
crtc=37 mode=1920x1080 orig_fb=40 hold=25
dumb handle=1 pitch=7680 size=8294400
new_fb=42
PAGE_FLIP_OK new_fb=42
PAGE_FLIP_RESTORE fb=40
```

同时内核日志出现：

```text
mstar-drm ... plane: 1920x1080 pitch 7680 dma 0x9c100000 bus 0x7c100000
mstar-drm ... GOP0 initial frame: CPU 0x9c100000 bus 0x7c100000
```

此时电视显示全屏红色（第二块 buffer）：
`logs/camera/kms-pageflip-red-normal-20261224-0108.jpg`；随后 `orig_fb=40`
恢复成功。`/proc/meminfo` 在翻页测试前显示 32768 kB CMA 总量；第一块
fbdev buffer 占 8.3MB，翻页时第二块 8.3MB 也成功，说明 CMA 容量足够。

## 4. 当前边界

1. 只有一个 primary plane，无 overlay plane、无多 GOP 同步；GOP0/GOP2 仍按
   启动探测选一个。
2. 固定 simple-framebuffer mode；CRTC 没有完整的硬件 mode set、vblank IRQ、
   自有时序/面板控制；page flip 的事件完成依赖 DRM atomic helper 的
   vblank 处理。
3. 本次 normal file-boot 仍在 early probe 看到了 GOP0（与之前若干次
   GOP2 运行态不同）；真实 p8 正常路径/`bootlogo_gopidx=2` 的 GOP2 复测仍未完成。
4. 无 HWC/MI_OSD、gralloc/Android HAL 接入；Android UI/AOSP 目标未完成。
5. 直接 GEM 扫描成功后下一步可按可行性推进：
   - raw KMS 多 buffer/page flip 已打通；补 vblank/原子非阻塞与 format
     校验、测试不同分辨率和 16bpp；
   - 增加第二个 GBA/overlay plane 并映射到另一个 GOP（先做一个叠加层），
     再做多 GOP/OSD 混合；
   - 最后进入 HWC/MI_OSD、gralloc/HAL 与标准 Android UI。
6. 测试结束后 board 已用 U-Boot 手动启动 stock Android；两个 MPOOL Env
   块从原厂 `primary.bin` 重新写回，均验证 md5
   `6ea165f94c46f1849206f24dcad2e63e`。当前 board 为 stock Android。
