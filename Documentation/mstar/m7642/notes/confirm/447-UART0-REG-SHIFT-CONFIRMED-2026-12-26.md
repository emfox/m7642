# 447 · 本板 UART0 reg-shift=3 实测确认

本板（disp7，mainline）实测：

- `/proc/device-tree/serial@1f201300/reg-shift` = 3；
- `/proc/device-tree/serial@1f201300/reg-io-width` = 4；
- 8-bit 读取 `0x1f201328` 与 `0x1f20132c`（LSR 及镜像）均为 `0x60`；
- `0x1f201310` (IIR) = `0xC1`；
- `0x1f201320` (MCR) = `0x01`；
- `0x1f201330` (MSR) = `0x11`；
- LCR 在 `0x1f201318` 等寄存器位置符合 8 字节 stride；
- vendor `chip_arch.c` 的 `s.uartclk = 123000000` 与 DTS 的
  `clock-frequency = <123000000>` 一致。

结论：

- `reg-shift = <3>`、`reg-io-width = <4>`、`clock-frequency = <123000000>`
  都是本板硬件事实；
- 不能为了通过 `dtbs_check` 改成 `reg-shift = <2>`；
- 当前 `dtbs_check` 的 `reg-shift: 3 is not one of [0,1,2]` 来自
  dtschema 的通用 `reg.yaml`，需要 dtschema 扩展或 MStar UART 专用
  binding/driver 方案解决，不是 DTS 数据错误。
