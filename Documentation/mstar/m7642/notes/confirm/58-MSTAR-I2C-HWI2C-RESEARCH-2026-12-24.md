# 58 · 2026-12-24 MStar M7642 I2C 调研与暂缓

> 结论：硬件 I2C 控制器可初始化（pad、CFG、时钟计数寄存器状态正常），
> 但当前 mainline 上没有可确认的 I2C/DDC 从设备：DDCR 0x50 EDID 地址返回
> NACK（无 HDMI source 时的 DDC 供电状态），因此不提交无法验证的内核 I2C
> 驱动；I2C/DDC 线暂缓，等接 HDMI source 或确认 bus2 设备后再做。

## 1. 硬件/Android 信息

Android `/proc/device-tree` 中三条总线：

| Android 总线 | `iic-mode` | `hw-port` | `pad-mux` | GPIO/说明 |
|---|---|---|---|---|
| `i2c@0` | 1（HWI2C） | 3 | 0x19 | DDCR，HDMI DDC |
| `i2c@1` | 0（SWI2C） | 0 | 0 | `sda-gpio=0x8f`、`scl-gpio=0x8e` |
| `i2c@2` | 1（HWI2C） | 2 | 0x13 | 硬件 port2 |

总线名均为 `Mstar I2C adapter`，`i2c-dev` 下无已绑定 client 设备。

## 2. HWI2C 寄存器/试验

- 厂方寄存器是 word 地址；`HWI2C_PORT3_REG_BASE=0x111b00`，
  `RIU8[(addr<<1)-(addr&1)]` 得到物理基址 `0x1f223600`。
- DDCR pad 选择寄存器：word `0x101eae` → 物理 `0x1f203d5c`，写 mask 3/val 2。
- 时钟计数：setclk(100k) 写 `CKH=55`、`CKL=57`、`STP=8`、`SDA=5`、
  `STT=8`、`LTH=5`；CFG 需要 bit2/3/5/6（0x6c），并复位 bit0。
- 原型 `m7642-build/display-tools/hwi2c-test.c` / `hwi2c-scan.c`：
  - port3 DDCR pad/CFG 写入后，START 成功到达 WAIT 状态；
  - 发送地址 `0xA0`（0x50 写）后 `WDATA_GET` ACK 位为 1（NACK）；
  - port2 初始化后同样没有可确认的 ACK 从设备；
  - 结论是当前无设备/无 DDC 供电可验证，不是已经证明控制器不可用。

## 3. 为什么暂缓

- 没有一个 ACK 的 I2C 从设备，无法验证读写时序、ACK/NACK 和实际器件；
- 没有 HDMI source 时 0x50 上的 EDID EEPROM 可能没有 DDC 供电；
- bus1 是 GPIO bit-bang，mainline M7642 GPIO/pinctrl 也没有完整驱动；
- 若提交一个只“能初始化”但读不到任何设备的 I2C 驱动，证据不足，
  不如保留原型和寄存器结论，等有 HDMI source/已知 bus2 器件再继续。

## 4. 后续

- 接 HDMI source 后重试 DDCR 0x50 EDID 读取；
- 或确认 bus2 上的具体芯片/地址，再实现 `i2c-mstar-m7642` HWI2C driver；
- 当前其它线已有：输入 IR (`input-ir`)、RTC (`rtc-m7642`)、
  Watchdog (`watchdog-m7642`)，显示线已独立完成。
