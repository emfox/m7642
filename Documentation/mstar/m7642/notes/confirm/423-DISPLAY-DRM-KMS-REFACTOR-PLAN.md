# 423 · Display DRM/KMS 上游化重构设计

## 1. 现状

### `drivers/gpu/drm/sysfb/mstar_drm.c`（1168 行）

- 已经是 GOP DRM/KMS 基础：primary/overlay plane、CRTC、encoder、connector、
  atomic commit、GEM DMA、DRM fbdev emulation、hrtimer vblank；
- GOP 实例探测/初始化/plane/alpha/scaler/OSD mux 已实现；
- 但 platform driver 匹配的是 `simple-framebuffer`；
- mode、stride、format、framebuffer 物理地址全部从 `simple-framebuffer`
  节点解析；
- 没有 GOP/display controller 自己的 DT 节点；
- 没有 panel/timing 模式来源，依赖 bootloader/simplefb 和本地
  `mstar-pnl` 的 timing replay。

### `drivers/video/fbdev/mstar-gflip.c`（866 行）

- fbdev 平台驱动，匹配 `mstar,m7642-gflip`，但没有 binding；
- 通过 `simple-framebuffer` 找到 framebuffer，编程 GOP window；
- 功能上已被 `mstar_drm` 的 plane/GOP 代码覆盖，应作为本地 fallback，
  不再作为上游 display 主路径。

### `drivers/video/fbdev/mstar-pnl.c`（200 行）

- 没有 DT probe，`module_init` 硬编码 RIU 0x1f200000；
- replay vendor 的 `Hal_SC_ip_Init_for_internal_timing`、
  `MDrv_XC_3D_LoadReg` 和每 16ms 一次的 `Hal_SC_sw_db`；
- 这是 panel/timing 的本地初始化，不是标准 panel 驱动；
- 上游化价值低，先保留为本地 patch；DRM driver 必须能覆盖显示，
  不能依赖它作为唯一 timing 来源。

## 2. 上游化目标

### 2.1 上游 DRM/KMS

- 将 GOP KMS driver 移到 `drivers/gpu/drm/mstar/`；
- 新增 `mstar,m7642-gop` binding 和 DTS display controller 节点；
- 驱动从 GOP 节点获取 reg、panel、memory-region（或 panel modes），
  不再匹配 `simple-framebuffer`；
- 保留现有 primary/overlay plane、alpha/blending、scaler、GOP 实例探测、
  atomic KMS 和 DRM fbdev emulation；
- 通过 DRM fbdev emulation 提供 console/fbdev 功能，替代 gflip fbdev；
- panel/timing：
  - 若能把 timing/panel 描述成标准 panel binding，则上游 panel driver；
  - 若 timing replay 仍是 vendor 私有初始化序列，则 `mstar-pnl` 作为本地
    patch 保留，并在 DRM driver 的 probe 前/后调用；
- DTS 保留 `simple-framebuffer` 作为 bootloader fallback 时，DRM driver
  必须通过 aperture 移除/接管，不能让 simpledrm 和 GOP driver 同时绑定。

### 2.2 本地 patch（不上游）

- `mstar-pnl` 的 vendor timing/table replay；
- `mstar-gflip` fbdev fallback（如果仍需要）；
- Android/MI_OSD 对齐层；
- 任何 vendor 私有的 panel init 表。

## 3. 建议 patch 拆分

1. `dt-bindings: display: add the MStar M7642 GOP display controller`
2. `dt-bindings: display: add the MStar M7642 panel/timing`（如果 panel
   能标准化；否则不做 binding，timing 留本地）
3. `drm/mstar: add the M7642 GOP KMS driver`
   - 从 `sysfb/mstar_drm.c` 迁移；
   - `mstar,m7642-gop` platform match；
   - panel/mode、memory-region、fbdev emulation；
4. `arm64: dts: mstar: add the M7642 display controller and panel`
5. 本地 patch：
   - `mstar-pnl` timing replay；
   - `mstar-gflip` fbdev fallback；
   - 现有 AOSP MI_OSD 对齐。

## 4. 功能覆盖矩阵

| 功能 | 当前 | 目标 |
|---|---|---|
| GOP scanout | mstar_drm / gflip | DRM/KMS |
| primary/overlay plane | mstar_drm | DRM/KMS |
| alpha/blending/scaler | mstar_drm | DRM/KMS |
| fbdev console | simplefb + DRM fbdev / gflip | DRM fbdev |
| panel/timing init | mstar-pnl local | 本地 patch，或上游 panel |
| GOP OSD mux | mstar_drm | DRM/KMS |
| Android MI_OSD | 08-display-aosp | 本地 patch |

## 5. 待确认

- M7642 panel 的原生 mode（1920x1080 还是 3840x2160）以及 GOP scaler
  在标准 DRM mode 下应如何描述；
- GOP/display controller 的 clocks/resets/power domains 是否需要由 DT
  提供，当前驱动没有；
- 是否保留 `simple-framebuffer` 作为 fallback，还是由 DRM aperture 接管；
- `mstar-pnl` timing replay 是否必须留在本地 patch，或能拆成标准 panel
  driver。

## 6. 当前状态

- 已在 `m7642-build/analysis/display-drm-kms` 建 display 重构 worktree，
  基线为当前 mainline 690d917ef0db；
- 本设计不改变现有 TV 显示；下一步先做 GOP binding 和 driver 迁移。
