# 2026-12-05 的三个主题补丁

每个主题一份，互不混杂 ✓。前三份是 `linux-git` 里的**正式提交**的 `format-patch` 导出，
第四份是 macb 的**工作区 WIP**（按 HANDOFF §10.1 的约定，macb 不提交，只导出）。

| 文件 | 主题 | 来源 |
|---|---|---|
| `0001-mmc-mstar-mci-panic-mirror.patch` | **eMMC**：panic 文本镜像进 eMMC 黑匣子（DRAM 报告页会被 Android 清零）| `linux-git` `903b13f89` |
| `0002-arm64-m7642-bblog-early-buffer.patch` | 黑匣子本身：probe 阶段的面包屑先存 RAM、到 `open` 时补写；beacon 里转储 eth0 计数 | `linux-git` `004f803c9` |
| `0003-mt76-mt7615-non-uni-mcu-ops.patch` | **WiFi**：MT7663 用非 UNI `mcu_ops`（`sta_update_ops`）；去掉 `mt7615_start` 顶部会卡死的 `MT_CONN_ON_MISC` 读 | `linux-git` `78eccc501`；存档见 `Documentation/mstar/m7642/wifi-24g/` |
| 见 `baseline/macb-wip/` | **macb**：XIU32 单双字写、`dma-ranges`、厂方 replay、RX 几何与诊断 | 工作区 WIP（`macb-m7642.patch` 1288 行 + `macb-m7642-dts.patch` 86 行）|

**应用顺序**（在 `linux-git` 里）：前三个可以直接 `git am`，macb 那两个用 `git apply`。
