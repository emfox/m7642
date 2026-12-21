# UART

**结论：不需要写任何驱动。** 这是标准 8250，只是寄存器步距是 8 字节。
主线 `8250_of` 认 `ns16550a` 且支持 `reg-shift`/`reg-io-width`，加一个 DT 节点即可。

## 一、基址

三个独立来源互相印证：

| 来源 | 值 |
|---|---|
| `m7642arm/…/arch/arm/mach-m7642/chip_early_printk.c:84` | `/* UART 0 : base + 0x1f201300 */` |
| 同上 `#define UART_REG(addr)` | `*(volatile u32 *)(0xfd201300UL + ((addr) << 3))` |
| `arch/arm/mach-m7642/chip_arch.c:431-450` | `s.iobase = 0xFD201300; s.irq = E_IRQ_UART0; s.uartclk = 123000000;` |

物理 `0x1F201300`（`0xFD201300` 是同一地址在 32 位 IO 映射里的别名，见
`chip_early_printk.c` 的注释 `1F000000 => FD000000`）。

同一份源码还给了另外两路，暂时用不上：

```
UART 1 : base + 0x1f220c00   uartclk 108 MHz  E_IRQEXPL_UART1
UART 2 : base + 0x1f220d00   uartclk 123 MHz  E_IRQEXPH_UART2MCU
```

## 二、寄存器步距

厂商把 8250 的寄存器偏移整体翻倍，再在访问时左移两位：

```c
/* drivers/tty/serial/8250/8250.h */
#define MSTAR_UART_IER  (0x02)   /* 标准 8250 是 0x01 */
#define MSTAR_UART_LCR  (0x06)   /* 0x03 */
#define MSTAR_UART_LSR  (0x0A)   /* 0x05 */
#define MSTAR_UART_USR  (0x0E)   /* 0x07 位置，但物理上是 DW 的 USR 不是 SCR */

#define UART_REG(iobase, addr) *((volatile unsigned int *)(iobase + ((addr) << 2)))
```

`addr << 2` 作用在已经翻倍的偏移上，净值就是 **寄存器 N 位于字节偏移 N × 8**：

| 寄存器 | 字节偏移 | 8250 编号 |
|---|---|---|
| RBR / THR / DLL | 0x00 | 0 |
| IER / DLM | 0x08 | 1 |
| IIR / FCR | 0x10 | 2 |
| LCR | 0x18 | 3 |
| MCR | 0x20 | 4 |
| LSR | 0x28 | 5 |
| MSR | 0x30 | 6 |
| USR | 0x38 | 7 |

`chip_early_printk.c` 里 `UART_LSR` 定义为 5、`UART_USR` 定义为 7，访问一律 `<< 3`，
与上表完全一致 —— 这是最直接的一组证据。

所以主线只需要：

```dts
uart0: serial@1f201300 {
	compatible = "ns16550a";
	reg = <0x0 0x1f201300 0x0 0x100>;
	clock-frequency = <123000000>;
	reg-shift = <3>;	/* 2^3 = 8 */
	reg-io-width = <4>;
	interrupts = <GIC_SPI 0 IRQ_TYPE_LEVEL_HIGH>;
};
```

## 三、中断号

`arch/arm/mach-m7642/chip_int.h:217`：`E_IRQ_UART0 = E_IRQL_START + 0`，即第一路私有中断线。
活体 DT 的 `uart0` 节点也写 `<0 0x0 0x4>` —— GIC 三元组里 `0` 是 SPI，编号 0。
两处一致 ⟹ **SPI 0，Linux 中断号 32**。

## 四、活体验证（2026-11-17 16:50，比源码证据更硬）

### 1. 端口参数——`/proc/tty/driver/serial` 直接给出

```
serinfo:1.0 driver revision:
0: uart:16550 port:FFFFFF800A201300 irq:32 tx:288 rx:0 RTS|CTS|DTR
1: uart:16550 port:FFFFFF800A220C00 irq:71 tx:6 rx:42 CTS
2: uart:16550 port:FFFFFF800A220D00 irq:82 tx:0 rx:0 CTS
```

- `port:FFFFFF800A201300` → 物理 **0x1F201300**，与上表一致；
- `irq:32` → SPI 0，与 `E_IRQ_UART0` 和活体 DT 三方一致；
- `tx:288` → 控制台确实在往外写字（不是"配好了但没通"）；
- UART1/UART2 的地址 `0x1F220C00`/`0x1F220D00` 也与 `chip_early_printk.c` 的两行注释逐字对上
  ⟹ 那棵 32 位树对这颗芯片是可信的。

### 2. 寄存器步距——直接读现场值

读 `0x1F201320..0x1F20133F`（探针模块，32 位对齐读）：

```
+0x20: 0f 00 00 00  0f 00 00 00      MCR = 0x0f  (DTR|RTS|OUT1|OUT2)
+0x28: 60 00 00 00  60 00 00 00      LSR = 0x60  (THRE|TEMT)
+0x30: 10 00 00 00  10 00 00 00      MSR = 0x10  (CTS)
+0x38: 06 00 00 00  06 00 00 00      USR = 0x06  (TX FIFO 空)
```

三条独立自洽：LSR 的 `THRE|TEMT` 是空闲发送器的必然值；MSR 的 `CTS` 与上面
`/proc/tty/driver/serial` 报告的 `RTS|CTS|DTR` 对得上；MCR 的 `DTR|RTS` 也是同一组。

⟹ **寄存器 N 位于字节偏移 N×8，32 位可读**，即 `reg-shift = <3>` + `reg-io-width = <4>` 成立。
注意同一个值在 `+X` 和 `+X+4` 都出现（地址译码忽略 bit2），所以 32 位读不会读到拼接垃圾。

## 五、哪个口才是"调试口"：mboot 用 ttyS2

从 `mboot.bin` 内置 env 里读到的：

```
console=ttyS2,115200n8
baudrate=115200
```

而厂商 Android 内核的 cmdline 是 `console=ttyS0`。设备上三个口实际并存：

```
0: uart:16550 port:FFFFFF800A201300 irq:32    <- Android 内核打日志
1: uart:16550 port:FFFFFF800A220C00 irq:71
2: uart:16550 port:FFFFFF800A220D00 irq:82    <- mboot 打日志
```

⟹ **接串口调试时两个口都要开**：从上电到内核接管之间，只有 ttyS2 有输出；
内核起来之后才轮到 ttyS0。只接 ttyS0 会看到"mboot 阶段一片空白"，很容易误判成
"串口没通"或"板子没启动"。

在 DTS 上就是 `serial0`（`0x1F201300`）与 `serial2`（`0x1F220D00`）都 `status = "okay"`，
cmdline 写 `console=ttyS0,115200 earlycon console=ttyS2,115200` —— 两个都收，
哪个有输出都不会漏。

## 六、两个已知风险

1. **分频器写入需要等 USR 空闲。** 厂商在 `8250_port.c` 里重写了写除数的那一段：
   先置 MCR 环回，然后轮询 `USR` 的 busy/rx_busy 位最多 10 次，再写 LCR.DLAB 并回读确认。
   这是对有硅缺陷的 UART 的规避。主线直接写 DLL/DLM 有可能偶发失败。
   **先按无 quirk 试**，如果出现设置波特率后输出错乱，再补一个 `8250_mstar` 的
   `set_termios` 钩子 —— 那份厂商代码逻辑可以逐行照抄。
2. **`USR` 不是标准 8250 的 SCR。** 主线不会读写 SCR，所以正常路径无关；
   但 `no-loopback-test` 可能需要加上，因为标准环回自检依赖 SCR。

## 七、DTS 校验记录

`arch/arm64/boot/dts/mstar/` 下的两个 DTS 已用内核自带 `scripts/dtc` 编译通过：

```
cpp -nostdinc -I include -I arch/arm64/boot/dts -undef -D__DTS__ \
	-x assembler-with-cpp -o m.dts m7642-tcl-65s535d.dts
scripts/dtc/dtc -I dts -O dtb -o m.dtb m.dts      # 无 warning
```

---

## 八、物理入口：HDMI2（2026-12-20 实测可用）

**入口**：HDMI2 端口的 **2/14/17 针**（17 脚按 HDMI 标准是 DDC/CEC 地）接到 FT2232 调试板。
串口走**通道 B**，主机上是 **`/dev/ttyUSB1`**；**115200 8N1**。通道 A（`/dev/ttyUSB0`）无输出。

**旁证（不同机型，不是本机证据）**：长虹 ZLS58GIH（MStar）把串口 RX/TX 放在 HDMI2 的 2、14 脚
（[iFix 81803](http://www.ifix.net.cn/forum.php?mod=viewthread&action=printable&tid=81803)）；
`rastack/web/mboot/sboot/Config.in` 也有 `HDMI_USE_AS_DEBUG_PORT`（"Use HDMI as debug port,
it will switch UART to HDMI"）。说明这种接法在 MStar 平台常见，但本机结论以本节实测为准。

**驱动**：这块板在 USB 上枚举为 `0403:6010`，两个接口都是 vendor-specific class
（字符串 `Mstar USB Debug Tool`），所以 `ftdi_sio` 默认没加载。**`sudo modprobe ftdi_sio`**
之后两个接口都自动绑上，`/dev/ttyUSB0`、`/dev/ttyUSB1` 出现。

**实测**（2026-12-20 22:54，冷启动；原始日志
`~/coding/m7642-build/logs/serial-20261220-225424/ch1.bin`，11,447 B）：

```
UART_115200 / AC_ON / 02-2L-SM-19-20201208B / BIST0-OK / MIU0_DQS-OK
optee teeloader ... 
NOTICE:  BL3-1: v1.1(debug):5815aa61      (Built 03:29:45, Jul 29 2022)   ← ATF
U-Boot 2011.06-00000-gc44ec26-dirty (Sep 17 2022 - 16:03:44)              ← mboot
eMMC: HS400 5.1 200MHz / eMMC 29.12 GB / DRAM : 3072MB
Starting kernel ...
... 厂方 Android 内核日志 → console:/ $ 
```

- 输入方向也通：发一个 `\r` 得到 `\r\r\nconsole:/ $ `（**只发过这 1 个字节**）。
- 这段日志包含 **ATF → U-Boot(mboot) → 内核** 全段，是之前唯一缺的"早期通道"；
  对 FCIE/显示/启动链的早期挂死、以及下一次救砖，都是第一手证据。

**边界**：mboot 本身被写坏时串口救不了砖（12-11 事故就是这种：mboot 没了，
mboot 阶段的 UART 输出也就无从谈起），最终手段仍是烧录器/ISP。串口是观测通道，不是救砖通道。

**我们自己的内核（2026-12-20 23:10 实测）**：工作区 `ser1` = `base005-ns` +
`CONFIG_SERIAL_OF_PLATFORM=y`；内核分支 `serial-console-20261220`（在 `fcie-wip-20261211`
之上）：`uart0` `status="okay"`、bootargs 前加 `console=ttyS0,115200n8 earlycon`。
镜像 `out/m7642-ser1.img`，md5 `8d20c4af…`。

- `uname -a` = `Linux (none) 7.4.0-rc6+ #2 SMP PREEMPT Sun Dec 20 23:10:59 CST 2026 aarch64 GNU/Linux`；
- dmesg 有 `earlycon: ns16550a0 MMIO32:0x000000001f201300` 和
  `printk: console [ttyS0] enabled`；主机在 `/dev/ttyUSB1` 上持续收到内核自己的 `m7642w:` 日志；
- ⟹ **HDMI2 串口对自定义内核可用**，而且 UART0 在 mboot 之后就是通的（pad 复用不需要我们补）。
- 启动路径：env `recoverycmd` 必须是文件启动值（见 RESUME §七；这次它被厂包重置成原厂值过）。
  **2026-12-21 复核更正**：12-20 实际成功启动 ser1 的路径是经 HDMI2 UART 进 stock recovery，
  写 env 并写 `misc` 的 BCB `boot-recovery` 后 powercycle/reboot（`exp/env_restore_and_boot.sh`、
  `exp/bcb_and_boot.sh`）；仅在 Android 上 `adb reboot recovery` 没有复现 SSH，旧“不需要 BCB”的注记
  不成立。详见 CURRENT.md 与 FCIE-LEDGER.md。
- 屏幕无画面是这个 `base005-ns` 镜像的预期（不驱动显示）。本次没有保存**冷启动第一屏**
  的串口原文；存证是 `m7642-build/logs/ser1-dmesg.txt` 与 `serial-ser1-live.out`。

### 用我们自己的内核：已验证配置与剩余项（2026-12-20）

1. DTS：`uart0` 的 `status = "okay"` —— **ser1 已做并验证**。`uart2` 节点目前还没在本树里加
   （本次不需要；`0x1F220D00`，123 MHz，活体读数 irq 82，`reg-shift = <3>`、`reg-io-width = <4>`）。
2. `CONFIG_SERIAL_OF_PLATFORM=y` —— **ser1 已打开**（base005 里是 not set；7.4 里名字是它，
   不是旧的 `SERIAL_8250_OF`）。
3. bootargs 加 `console=ttyS0,115200n8 earlycon` —— **ser1 已验证**；mboot 阶段仍是 ttyS2（§五），
   两者都从 HDMI2 这个口出来。`earlycon` 靠 `chosen/stdout-path`（板级 DTS 指向 `serial0`）。
4. 主机侧工具：`tools/host/serial-capture.sh`（先 `modprobe ftdi_sio`）。
5. **已在 `base005-ns` 上验证**：见上一段的 ser1 实测；下一步可以拿它做 FCIE 的早期观测。
6. **pad 复用**：UART0 在我们的内核下直接出字，mboot 的 UART2 也在同一个口上出字节——不必由我们
   再做 pad mux（谁切的仍未知，但不阻塞使用）。


### 注意（别把观测通道变成新的坑）

- 电平按 **3.3V TTL**；地接 17 脚；**不要接 18 脚 +5V**；不要用 RS-232 电平；只接 HDMI2。
- **12-20 用的 ISP 烧录器也是 `0403:6010` "Mstar USB Debug Tool"**。如果手里是同一块板，
  `ftdi_sio` 占着时 ISP Utility（D2XX）会打不开它：要烧录前 `sudo modprobe -r ftdi_sio`
  （或 unbind），烧完再加载。**别在烧录器占用时去读串口**。
- `console:/ $` 是一个 **shell 提示符**（不是纯 dmesg）：不要往里面打不确定的命令。
  只读日志 / 发一个 CR 最安全。

