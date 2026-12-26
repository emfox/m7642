# 426 · Display DRM/KMS 去 sysfb、迁 drm/mstar 并实机验证

## 1. 代码状态

display branch（`m7642-build/analysis/display-drm-kms`）：

```text
a1b2b19309da dt-bindings: display: add the MStar M7642 GOP display controller
2cf88b2b06b2 arm64: dts: mstar: add M7642 GOP and timing nodes
301f92a83544 drm/mstar: add the M7642 GOP KMS driver
```

驱动改动：

- 从 `drivers/gpu/drm/sysfb/mstar_drm.c` 迁到
  `drivers/gpu/drm/mstar/mstar_drm.c`；
- 去掉 `drm_sysfb` helper 依赖：
  - 标准 GEM DMA primary plane；
  - 自定义 connector 从 `display-timings` 产生 mode；
  - 标准 CRTC/connector/mode_config funcs；
  - DRM fbdev emulation 提供 fbdev，不再依赖 simple-framebuffer；
- GOP binding/DTS 去掉 `memory-region`；
- `DRM_MSTAR` select `VIDEOMODE_HELPERS`（否则
  `of_get_drm_display_mode` 不编译）。

## 2. 镜像与实机

workspace：`work/disp2`，source 301f92a83544 clean，kernel #3。

- `mstar-drm` 从 `1f200000.display` probe；
- GOP0，2 GWIN；
- scaler 1920x1080 -> 3840x2160；
- fb0 = `mstar-drmdrmfb`，1920x1080，32bpp；
- connector = connected / enabled，mode 1920x1080；
- 无 gflip/pnl/simplefb 日志；
- 无 display error；dmesg 的 31.9s Call trace 是 eth0 初始 MAC 的
  bring-up warning（`dev_addr_check`），与 display 无关。

UART 成功日志：
`logs/serial-disp2-android-20261226-182126.raw`

镜像：
`out/m7642-disp2.img`，md5 `99660ecb4e644bbcf3e6ccf971579b75`

## 3. 安装注意事项

当前 mainline #304 Debian 是 initramfs，默认没有加载 fcie/eMMC，
`/dev/mmcblk*`/`/boot` 都不是 eMMC 视角；从它执行 `boot-file.sh` 会
`recoverycmd:` 为空、镜像没写进 p26，U-Boot 回落到 Android。

正确测试路径：在 Android 状态执行 `boot-file.sh disp2`（本次即如此，
30 秒回到 Debian）。或在 Debian 手工 insmod `mstar-fcie.ko`、等待
`/dev/mmcblk0p26` 后再安装。

当前 TV 正在运行 disp2（新 GOP DRM/KMS）；回退镜像是
`out/checkpoints/m7642-base007ns-304-6da63e53.img`。

## 4. 仍待完成

- 把 gflip/pnl 的本地 fallback 边界和 patch 清单整理出来；
- 生成最终上游 patch series、MAINTAINERS、checkpatch；
- 当前 TV 当前为 disp2，最终是否恢复 #304 由后续决定。
