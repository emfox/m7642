# 87 · ESP32 串口通道与 round 18 测试现场

## 1. 串口入口：192.168.10.66:2323

用户指出串口在 10.66 的 ESP32 上。扫描 192.168.10.66 发现 TCP 2323
开放，为 HDMI2 串口（ttyS0、115200 8N1）的原始透传。

新增主机侧辅助脚本：

```text
tools/host/serial-esp32.py [-t SECONDS] [-c COMMAND ...] [-o OUT.bin]
```

- 只读：连接 `192.168.10.66:2323`，记录原始串口输出；
- 可写：Android 启动后 `console:/ $` 提示符可用，已验证发送
  `echo SERIAL_CMD_OK` 和 `dmesg | grep ...`；
- 沙箱内没有 /dev/ttyUSB*，但该 TCP 通道可用；无需升级权限。

验证输出：

```text
console:/ $ echo SERIAL_CMD_OK
SERIAL_CMD_OK
```

## 2. 已抓到的 Android 串口日志

文件：`m7642-build/logs/serial-esp32-20261225-051202.bin`

Android 正常启动时串口打印：

```text
[    4.300636] ... [Utopia][AUDIO]: [_MApi_AUDIO_Initialize] AUDIO Driver Version : 11.12.16
[    4.409906] ... [Utopia][AUDIO][FATAL]: (HAL_AUDIO_SET_INIT_FLAG):DSP Load Code Ack timeout.
```

这确认 **Android 原厂侧在首次音频初始化时也报告 DSP Load Code Ack
timeout**（随后 7.2s/7.7s 还有两次 AUDIO Initialize）。这对音频方向很关键：
DSP2 的 “load code ack” 不是只有 mainline 才有问题，必须继续区分是
DSP2 固件加载超时、mailbox 序号，还是 Android 本身就允许该超时后走别的
音频路径。

串口里还看到：

```text
[    1.743789] ... [utpa2k] is relocated @ 0xffffff800112e000
[   10.172091] [AT][AN][DC finish boot]
[   12.353694] [MDev_EMAC_open 1412] netif_carrier_on link up
[   18.036871] ----- Boot animation finish -----
```

## 3. mainline 串口启动抓取

执行 `ws.sh verify base007ns` 同时用串口抓取：

```text
m7642-build/logs/serial-mainline-boot-051353.bin
```

开头已经能看到 U-Boot / BL3-1 阶段，例如：

```text
UART_115200
AC_ON
eMMC: HS400 5.1 200MHz
DRAM : 3072MB
Starting kernel ...
```

并抓到 mainline 运行期的 `m7642w:` 调试行。当前 `base007-ns` 的串口
没有 Android 那样的交互 shell，但可在网络不通时看到 U-Boot 和内核飞
行状态。电视随后通过 SSH 确认运行：

```text
Linux version 7.4.0+ ... #56 SMP PREEMPT Fri Dec 25 03:56:31 CST 2026
```

## 4. round 18 最新候选结果

当前 kernel HEAD `9481ff427c39`（低页表 + 低 GEM + vendor memattr +
power-on 前 key/override + Android GPU_INT_MASK 0x10581 +
dma-ranges/dma-coherent）已上机，仍为：

```text
gpu sched timeout, config=0x7b00, status=0x8 (ACTIVE)
JOB_INT_RAWSTAT=0
SHADER_PWRACTIVE=0
L2_PWRACTIVE=1
job map PA 低 4GB
```

因此 dma-ranges + coherent、Android `GPU_INT_MASK` 和 power-on 前
`GPU_PWR_KEY`/`GPU_PWR_OVERRIDE1` 都未解决 job 启动；必须继续查
shader 电源/时钟或页表地址语义。

## 5. 下一步

1. 后续每次刷机/重启都同时用 `serial-esp32.py` 抓串口，保留 U-Boot/
   earlycon 现场，不再只依赖网络；
2. 在 Android 串口 shell 里继续抓 DSP2 声音初始化前后的寄存器/ mailbox；
3. 在 mainline 串口里验证是否能看到 `panfrost`/`mali` 早期日志，并继续
   定位 `SHADER_PWRACTIVE=0`。
