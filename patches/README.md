# m7642 patches

编号顺序即累积顺序；第一个目录基于 Linux v7.4，后续每个目录都基于前一个目录
应用后的结果。

| 目录 | 基线 | 内容 |
|---|---|---|
| `01-dts/` | Linux 7.4 | arm64 DTS v3：vendor prefix、MStar/FFALCON binding、M7642 SoC、FFALCON 65S535D Pro |
| `02-fcie/` | 01-dts | M7642 eMMC PLL/CLKGEN0、MST_IRQ、FCIE host binding/driver + DTS（7 patches） |
| `03-display/` | 02-fcie | 旧 display-memory/fbdev/GOP 基线；现仅 mstar-gflip/mstar-pnl 留本地，新显示栈见 11-display-dts-v1 / 10-display-drm-kms |
| `04-input-ir/` | 03-display | MStar M7642 RCA IR remote receiver（1 patch） |
| `05-rtc/` | 04-input-ir | MStar M7642 PM RTC（1 patch） |
| `06-watchdog/` | 05-rtc | 复用 MSC313e watchdog，增加 `ARCH_MSTAR` Kconfig 依赖（1 patch） |
| `07-gpu/` | 06-watchdog | M7642 Mali-G52 Panfrost clock/power + DTS + panfrost match（1 patch） |
| `08-display-aosp/` | 07-gpu | 可选 Android TV/MI_OSD 对齐层（1 patch） |
| `09-dts-v4/` | 01-dts v3 | **v4 final**：v3 4 patches + watchdog Kconfig；两个 Conor Acked board/vendor binding；不含 display/eMMC/FCIE/IR/RTC/GPU |
| `11-display-dts-v1/` | old v4 base | display draft；当前基于已被取代的 v4 base，需在 clock 前置系列后重做 |
| `10-display-drm-kms/` | 当前累积 MStar base | **driver-only**：CLKGEN0 GOP gate driver + drm/mstar GOP KMS driver；gate 为 root/unparented，source 不伪造；gflip/pnl/AOSP 保留本地 |
| `12-dts-incremental-v1/` | 09-dts-v4 | DTS-only 增量：eMMC/FCIE、IR、RTC、GPU、display 节点；不含 binding/driver |
| `13-drivers/` | v4 + bindings | 按 subsystem 分组，每组 binding+driver，不含 DTS：emmc-fcie、input-ir、rtc、gpu、display |
| `09-dts-v4-superseded/`、`09-dts-v5-superseded/` | — | 内部历史快照，不再发送 |

每个目录都有 `series` 文件（仅列实际要应用的 patch，不含 cover letter）。

应用顺序：

```sh
cd m7642-build/kernel/linux-full   # 检出 v7.4
for d in 01-dts 02-fcie 03-display 04-input-ir 05-rtc 06-watchdog 07-gpu 08-display-aosp; do
  while read -r p; do
    git apply "../../patches/$d/$p"
  done < "../../patches/$d/series"
done
```

- `01-07` 为完整累积链；`08-display-aosp` 是可选层，只改
  `drivers/gpu/drm/sysfb/mstar_drm.c`；
- `display-upstream-dts` 的 display-memory patch 已并入 `03-display`；
- `emmc-clock-dts` 草稿已被 `02-fcie` 取代，不再保留；
- 每个目录的 `README.md`/`TECH.md` 记录对应技术细节。
