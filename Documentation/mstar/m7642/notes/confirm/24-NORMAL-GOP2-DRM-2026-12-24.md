# 24 · 2026-12-24 normal（bootcmd/GOP2）路径的 mstar-drm 验证

> 状态：**正常 bootcmd/GOP2 路径已由当前 mstar-drm 驱动验证。**
> 启动日志自动选择 `GOP2 (1 GWIN)`，`/dev/dri/card0`、`/dev/fb0=mstar-drmdrmfb`、
> fbcon 文字可见；GOP2 单窗口 primary 的 KMS PAGE_FLIP 也通过。
> 测试后 Env 已恢复，板子回到 stock Android 在线。

## 1. 方法

沿用 note15 的一次性 bootcmd 方式，但从当前测试镜像直接恢复 Env（不需要 Android
tvroot/U-Boot 串口）：

1. 先备份当前 MPOOL 两份 Env（`mmcblk0p2` 的 4096B*16, seek 736/752，
   md5 `05a8330440a59f4a4992b5098de08100`）。
2. 用 `envtool.py set` 在备份块上把 `bootcmd` 改成 note15 的一次性命令：
   `setenv bootcmd '<原厂 bootcmd>'; saveenv; mmc erase.p misc; ... ext4load ... our.img; ... bootm`。
3. 在 no-storage 测试镜像里 `insmod /lib/modules/7.4.0+/mstar-fcie.ko` 后，直接
   `dd` 写 `/dev/mmcblk0p2` 的 736/752 两份 Env。
4. powercycle 冷启：bootloader 走正常 bootcmd 初始化 GOP2，再 load `p26` 的
   test image。

Env 文件：`logs/normalpath-env/tv-before-normal-736/752.bin`（备份）、
`current-normal-candidate.bin`（一次性 bootcmd，md5
`2ae8857e8e628ae60948471fd6b01aee`）。

## 2. 启动日志

```text
mstar-drm chosen:framebuffer@24e00000: mstar-drm: GOP instance 2 (1 GWIN)
[drm] Initialized mstar-drm 1.0.0 for chosen:framebuffer@24e00000 on minor 0
mstar-drm ... DRM CRTC enable: GOP2
mstar-drm ... InitGopPart: gop2 CTRL0 bit15, VDE, pixel-base, clock enabled
mstar-drm ... osd: gop2 serves mux0, raised bit15 (0x1f260018 |= 0x8000)
mstar-drm ... scaler 1920x1080 -> 3840x2160 (ratios 0x800/0x800)
mstar-drm ... plane0: dst 1920x1080+0+0 src 1920x1080+0+0 pitch 7680 dma 0x9b900000 bus 0x7b900000
mstar-drm ... GOP2 win0 initial frame: CPU 0x9b900000 bus 0x7b900000
mstar-drm ... plane0 alpha 0xffff -> W_ALPHA 0xff (blend 0, pixel 0)
mstar-drm ... [drm] fb0: mstar-drmdrmfb frame buffer device
```

与 note17 当时 normal 路径误落到 GOP0 不同，本轮确认当前驱动在正常
bootcmd 路径稳定选到 bootloader 可见的 GOP2（1 GWIN，无 overlay plane）。
相机帧 `logs/camera/normalpath-mstardrm-gop2-20261224-0842.jpg` 可见 fbcon 文字。

## 3. GOP2 KMS page flip

上传 `kms-pageflip` 运行 `kms-pageflip 6 3`，输出：

```text
crtc=38 mode=1920x1080 orig_fb=41
new_fb=44
PAGE_FLIP_OK new_fb=44
PAGE_FLIP_RESTORE fb=41
```

dmesg 显示 plane0 从 CMA 0x9b900000 翻到 0x9c100000，再回 0x9b900000；
日志 `logs/kms-pageflip-gop2-20261224.log`。primary plane 在 GOP2（1 GWIN）
路径下正常工作。

## 4. 恢复

测试后从测试镜像 SSH 把 `tv-before-normal-736/752.bin` 写回
`/dev/mmcblk0p2` 的 736/752，读回 md5 均为 `05a8330440a59f4a4992b5098de08100`，
powercycle 冷启后 stock Android 正常：`sys.boot_completed=1`。

结论：note17 的开放项（正常 p8/bootcmd GOP2 路径下 mstar-drm 验证）已闭合；
GOP2 只有 1 个 GWIN，因此 normal 路径只有 primary plane，overlay/alpha/几何测试
仅在 GOP0（recovery）路径适用。
