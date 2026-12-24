# m7642 patches

当前有效补丁集（2026-12-24 清理后的布局）：

| 目录 | 状态 | 内容 |
|---|---|---|
| `fcie/` | 当前上游最终版 | M7642 eMMC FCIE 最终 7-patch 系列（2026-12-22） |
| `display-series/` | 当前显示线交付 | 显示基础 0001-0004 + AOSP 对齐 0005；见该目录 README |
| `display-aosp/` | 当前 AOSP 对齐单补丁 | 与 `display-series/0005` 相同，便于单独叠加 |
| `input-ir/` | 当前输入线第一批 | MStar M7642 RCA IR 接收输入驱动 |
| `gpu-m7642/` | 当前硬件加速线 | MStar M7642 Mali-G52 Panfrost + runtime PM；真实 job 见 blocker 文档 |
| `rtc-m7642/` | 当前其它线 | MStar M7642 PM RTC 驱动（读/设时间、alarm/wakealarm） |
| `watchdog-m7642/` | 当前其它线 | M7642 watchdog 启用（复用 msc313e_wdt） |
| `dts/` | 最新已上游发送 | arm64 DTS v3（2026-12-22 发送） |
| `display-upstream-dts/` | 显示线上游化第一批 | 基于 v7.4 的 4 个 DTS/binding 基座 + display memory/framebuffer/fbcon 补丁，共 5 patch + cover letter |
| `emmc-clock-dts/` | 待定草稿 | eMMC PLL/CLKGEN0 DTS 草稿（2026-12-21） |

说明：

- 补丁系列都放在仓库根 `patches/` 下；`Documentation/` 只保留文档和说明。
- 每个补丁目录都包含 `TECH.md`，记录该 patch 的技术流程、设计原因和已知坑（不含调试/试错过程）。
- 2026-12-24 删除了旧的本地补丁快照（旧 `series/`、`kernel-series/`、
  `2026-12-05/`、`base003/`、`emmc-speed/`、`usb-mstar-4.9/`）、
  `Documentation/mstar/m7642/patches/` 下的旧 mstar-mci 0001-0042 和旧版
  upstream 迭代，以及 `Documentation/mstar/m7642/baseline-artifacts/`。
- 当前基线在 `../baseline/`，最新为 `base006-ns`；旧事故材料不再保留在当前树。

应用示例：

```sh
# display
cd m7642-build/kernel/display-phase1
git checkout base006-ns
while read -r p; do git apply ../../patches/display-series/"$p"; done \
  < ../../patches/display-series/series
```

FCIE 系列见 `fcie/README.md`；显示系列见 `display-series/README.md`。
