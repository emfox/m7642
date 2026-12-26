# 425 · Display GOP 驱动迁移进度

## 1. 已改

`drivers/gpu/drm/sysfb/mstar_drm.c`：

- of_match 从 `simple-framebuffer` 改为 `mstar,m7642-gop`；
- `mstar_parse_fb()` 改为从 GOP 节点：
  - `memory-region` 取初始 framebuffer；
  - `display-timings` 取 mode（`of_get_drm_display_mode`）；
  - 固定 ARGB8888，stride = width * 4；
- 删除 simple-framebuffer 依赖和 simplefb format 解析。

DTS：

- 删除 `chosen/framebuffer@24e00000`（避免 simpledrm 与 GOP driver 同时绑定）；
- 保留 `display@1f200000` 的 `memory-region` 和 `display-timings`。

commit：

```text
636b12fe67ab drm/mstar: bind the GOP KMS driver to the GOP node
5280bd82ed45 arm64: dts: mstar: add M7642 GOP and timing nodes
3fcdc1259495 dt-bindings: display: add the MStar M7642 GOP display controller
```

## 2. 验证

```text
mstar_drm.o: PASS
mstar/m7642-ffalcon-65s535d-pro.dtb: PASS
dt-validate display/GOP/timing: 无报错
```

仍有当前 bring-up 的 GPU/USB/EMAC/UART 既有 schema warning。

## 3. 尚未完成

- 驱动仍在 `drivers/gpu/drm/sysfb`，且仍使用 `drm_sysfb` helper；
- 尚未迁到 `drivers/gpu/drm/mstar`；
- 尚未实机安装验证；
- `mstar-pnl` 本地 timing patch、`mstar-gflip` fbdev fallback 仍保留；
- 当前 TV 仍是 mainline #304，未改动。
