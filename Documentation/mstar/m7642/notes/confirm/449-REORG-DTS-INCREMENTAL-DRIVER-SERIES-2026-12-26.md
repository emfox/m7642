# 449 · 重组为 v4 + 增量 DTS v1 + driver series

按选择：

- base v4 已发送，保持不动；
- 新增 `12-dts-incremental-v1/`：DTS-only 增量，基于 v4，含 eMMC/FCIE、
  IR、RTC、GPU、display 节点；不含任何 binding/Kconfig；
- 新增 `13-drivers/`：每个 subsystem 一组，binding+driver，不含 DTS：
  - `emmc-fcie`：6 patches；
  - `input-ir`：2 patches；
  - `rtc`：2 patches；
  - `gpu`：4 patches；
  - `display`：4 patches。
- 06 watchdog Kconfig 已在 v4 中，不重复；
- local gflip/pnl/AOSP 不纳入 upstream；
- display MAINTAINERS driver 路径不纳入（范围是 M7642/FFALCON，不是所有
  MStar drivers）。

从 IR/RTC/GPU driver patch 中拆掉的 DTS hunk 已进入增量 DTS v1。
DTS 增量必须应用在对应 driver/binding series 之后。
