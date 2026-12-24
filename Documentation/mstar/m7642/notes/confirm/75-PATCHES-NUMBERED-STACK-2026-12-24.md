# 75 · 2026-12-24 patches 目录改为累积顺序编号

新的根 `patches/` 布局：

```text
01-dts           基于 v7.4（4 patches）
02-fcie          基于 01-dts（7 patches）
03-display       基于 02-fcie（4 patches：display DTS、gflip、pnl、DRM base）
04-input-ir      基于 03-display（1 patch）
05-rtc           基于 04-input-ir（1 patch）
06-watchdog      基于 05-rtc（1 patch）
07-gpu           基于 06-watchdog（1 patch）
08-display-aosp  基于 07-gpu（可选 1 patch）
```

每个目录有 `series`（只列要应用的 patch，不含 cover letter）。

变更：

- `dts/` → `01-dts/`
- `fcie/` → `02-fcie/`
- `display-series/` 基础 4 patch 重新基于 `02-fcie` 生成 → `03-display/`
- `input-ir/` → `04-input-ir/`
- `rtc-m7642/` → `05-rtc/`
- `watchdog-m7642/` → `06-watchdog/`
- `gpu-m7642/` → `07-gpu/`
- `display-aosp/` → `08-display-aosp/`
- `display-upstream-dts/` 的 display DTS patch 合并进 `03-display/`；
  `emmc-clock-dts/` 草稿已被 `02-fcie` 取代，删除。

验证：在干净的 v7.4 worktree 中按 01→08 顺序应用所有 `series` 中的 patch，
结果树为：

```text
b180617b31ec6958e2b45fccad9f0486d0d9f790
```

与累积构建分支的最终树完全一致。
