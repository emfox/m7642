# 88 · 按 RULES 重做验证：dma-ranges cells 修正与串口判读

## 1. 已重新阅读并遵守 RULES.md

已读 `Documentation/mstar/m7642/RULES.md`。此前错误做法：
- 反复使用 `echo b > /proc/sysrq-trigger`，违反“禁止用 sysrq 软复位”；
- 反复长时间断电/重复 IR，违反“断电 10s → 上电 → 3s → IR POWER 一次”。

后续只走：
- `tools/host/preflight.sh` 后再上机；
- `tools/host/boot-file.sh <img>` / 文档规定的电源恢复；
- 用 ESP32 串口 `192.168.10.66:2323` 同步抓启动日志；
- 不再用 sysrq，不再反复按 IR。

本轮用 `tools/host/tvpower.sh on` 一次成功把电视恢复到 Android
（`android up at 05:29:47, uptime 23s`）。

## 2. 串口发现 dma-ranges 之前未生效

串口抓到 mainline 早期日志：

```text
[0.000000] Missing '#address-cells' in /gpu@1f340000
[0.000000] Missing '#size-cells' in /gpu@1f340000
```

说明上一轮 GPU 节点的 `dma-ranges` 根本没有被 OF 解析。修正为：

```dts
#address-cells = <2>;
#size-cells = <2>;
dma-ranges = <0x0 0x0 0x0 0x20000000 0x0 0x80000000>;
dma-coherent;
```

提交：`abbd7e32d295 fix: add GPU dma-ranges address/size cells`
镜像 md5：`918773f366601fceb8c5cfbe9146ef59`
串口复测启动日志中不再出现 `Missing '#address-cells/#size-cells'`，
说明属性已被解析。

## 3. 修正后的测试结果（kernel #58）

经标准 `ws.sh verify base007ns` 上机，SSH 确认：

```text
Linux version 7.4.0+ ... #58 SMP PREEMPT Fri Dec 25 05:15:48 CST 2026
```

运行 `gpu-test3.sh` 后仍：

```text
gpu sched timeout, config=0x7b00, status=0x8 (ACTIVE)
JOB_INT_RAWSTAT=0
SHADER_PWRACTIVE=0, L2_PWRACTIVE=1
job map PA 仍为低 4GB 地址
```

因此即使 `dma-ranges` 真正生效，`dma-ranges + dma-coherent + low page
tables` 仍不能让 job 执行；问题继续集中在 shader 电源/时钟或更深层
页表地址语义。

## 4. 串口使用记录

```text
m7642-build/logs/serial-cells-verify-052109.bin
m7642-build/logs/serial-rules-powercycle-052722.bin
m7642-build/logs/serial-tvpower-on-052838.bin
```

辅助脚本：`tools/host/serial-esp32.py`（已提交）；它可从沙箱直接访问
ESP32 的 TCP 2323；Android 的 `console:/ $` 交互提示也已验证。
