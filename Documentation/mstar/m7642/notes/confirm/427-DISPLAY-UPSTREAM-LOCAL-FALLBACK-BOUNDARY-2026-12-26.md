# 427 · Display 上游栈与本地 fallback 边界

## 1. 上游 display 栈（display branch）

目标提交：

- `dt-bindings: display: add the MStar M7642 GOP display controller`
- `arm64: dts: mstar: add M7642 GOP and timing nodes`
- `drm/mstar: add the M7642 GOP KMS driver`
- `MAINTAINERS: add the MStar M7642 GOP display driver`

驱动：

- 匹配 `mstar,m7642-gop`；
- 从 `reg` 映射 RIU；
- 从 `display-timings` 取固定 mode；
- GEM DMA primary plane、overlay plane、标准 CRTC/connector；
- DRM fbdev emulation，不再使用 `simple-framebuffer`。

## 2. 本地 fallback / 请求兼容 patch（不上游）

| 内容 | 处理 |
|---|---|
| `mstar-gflip` fbdev | 保留在 `patches/03-display/0002`，本地 fallback；新 DRM 栈不再需要；实测未加载 |
| `mstar-pnl` timing replay | 保留在 `patches/03-display/0003`，本地；`CONFIG_FB_MSTAR_PNL` 在 disp2 测试中未开 |
| Android/MI_OSD 对齐 | 保留在 `patches/08-display-aosp` |
| display memory/simplefb | 新 DRM 栈不再使用 simplefb；v4 DTS 中的 display memory/simplefb 需移到本地或删除，换成 GOP+timing |
| bootlogo/gop reserved-memory | 作为 bootloader/本地保留；不由上游驱动消费 |

## 3. 实测覆盖

disp2（新 DRM 栈，无 gflip/pnl/simplefb）：

- GOP0，2 GWIN；
- scaler 1920x1080 -> 3840x2160；
- fb0 `mstar-drmdrmfb`，1920x1080，32bpp；
- connector connected/enabled；
- dmesg 无 gflip/pnl/simplefb/display error。

说明当前显示功能覆盖不依赖 gflip/pnl；它们是只在需要 vendor fallback 时保留的本地 patch。

## 4. 待同步

v4 DTS 仍是旧方案（simple-framebuffer + display memory），与新 GOP driver
不匹配；下一步生成 v5 DTS，把 GOP/timing 节点合入、移除 simple-framebuffer，
并同步 MAINTAINERS 的 display binding/driver 路径。
