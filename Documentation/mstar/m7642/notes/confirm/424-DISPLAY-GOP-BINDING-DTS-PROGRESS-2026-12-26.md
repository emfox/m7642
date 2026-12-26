# 424 · Display GOP binding / DTS 进度

## 1. 已完成

在 `m7642-build/analysis/display-drm-kms`（基于 mainline 690d917ef0db）
新增：

- `Documentation/devicetree/bindings/display/mstar,m7642-gop.yaml`
- board DTS 的 `panel`（simple-panel，1920x1080）和
  `display@1f200000`（`mstar,m7642-gop`）节点。

commit：

```text
4380594e450a arm64: dts: mstar: add M7642 GOP and panel nodes
14f7209528e4 dt-bindings: display: add the MStar M7642 GOP display controller
```

## 2. 验证

- DTB 编译：PASS
- `dt-doc-validate` GOP binding：PASS
- `dt-validate`：display 节点无报错；仅剩当前 bring-up 的 GPU/USB/EMAC
  既有 schema warning，以及 UART reg-shift=3 已知 warning。

## 3. 当前状态

- 现有 `mstar_drm` 仍匹配 `simple-framebuffer`，尚未迁移到
  `mstar,m7642-gop`；
- `simple-framebuffer` 仍保留为 bootloader fallback；
- 下一步：迁移 GOP KMS 驱动到 `drivers/gpu/drm/mstar`，接入 panel mode、
  memory-region 和 DRM fbdev，同时保留 pnl timing 本地 patch。
