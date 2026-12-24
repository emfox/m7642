# 74 · 2026-12-24 base007-ns RTC/IR/watchdog 上机实测

标准流程：

```sh
tools/host/ws.sh verify base007ns
```

镜像 md5 `ae818548136a7bdd34cef23acc2450ed`，kernel `7.4.0+ #14`。

## RTC：通过

- `/sys/class/rtc/rtc0` → `mstar-m7642-rtc 1f002400.rtc`
- `since_epoch = 1798126063`，`date -u` 为 2026-12-24 15:27 UTC；
- `wakealarm = +6` 后，`mstar-rtc` 中断计数 `0 -> 1`，wakealarm 自动清空。

## watchdog：通过

`/dev/watchdog` 存在：

```text
identity=MSC313e watchdog timeout=30 options=0x8180
new_timeout=5
watchdog pinged and magic-closed
```

magic close 后系统继续运行，未复位。

## IR：驱动注册通过，云遥控注入本次未观测到事件

- `/proc/bus/input/devices`：
  `MStar M7642 IR Receiver`，`Handlers=kbd event0`
- `/proc/interrupts`：`mst-intc 2 Level mstar-ir`
- `/proc/interrupts` 的 `mstar-ir` 启动后计数为 2；
- Mi Home 云遥控 API 三次发送返回 ok：
  - `RIGHT -> 电视 ok`
  - `HOME -> 电视 ok`
  - `POWER -> 电视 ok`
- 但每次发送后 `mstar-ir` IRQ 计数未增加，`/dev/input/event0` 读取为 0 bytes。

结论：IR 的 DTS、驱动 probe、input/evdev 设备、IRQ 注册均正常；本次
Mi Home 云遥控路径没有实际产生 IRQ/evdev 事件，物理发射/接收链路未闭合，
需要物理遥控器或确认 Mi Home 发射端后复测。

测试后已 powercycle 回 stock Android，`tv-quiz` 仍暂停。证据：

```text
baseline/base007-ns/onboard-2026-12-24-rtc-ir-wdt/
```
