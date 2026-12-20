# 08 · 硬件杂项：SoC、SMP、UART、看门狗、待机、ramoops、路径与源码出处

## ★ 2026-12-05 受影响的几处（base003）

* **黑匣子（§7 ramoops / eMMC 环）**：多了"用户态只发 `/dev/kmsg`、内核落盘"的通道
  （`m7642-bblog.c` 的 `bb_drain_kmsg`）。**不要再走 `kmsg_dump_desc()`** —— 它会连带调用
  pstore 的 dumper，每 5 s 重写 ramoops，真崩机时记录就没了 ✓
* **`/dev`**：initramfs 的 devtmpfs 只挂**一次**（`ensure_pseudo_fs()`）；`switch_root` 后
  新根的 `/dev` 由 `udev` 负责 —— 两个不同的 `/dev`，别混为一谈 ✓
* **`/run`**：`base002` 起内核有 `CONFIG_TMPFS`，`/run` 是 tmpfs `mode=0755` ✓


## 现在是什么状态

SoC 是 **4×Cortex-A73 + GIC-400**，机内 DT 本质是一张**中断号表**（303 个节点、162 个
`interrupts`、只有 12 个 `reg`），设备全靠 `drivers/mstar2/` 硬编码创建。多核**已经起来了**
（`psci` 节点 + `enable-method="psci"`，4 核，`SMP: Total of 4 processors activated`）——
DT 里写的 `mstar-spin-table` 是诱饵，厂方在 `tee_mode=optee` 下会把它运行时覆盖成 PSCI。
**串口是唯一真正的早期通道**：`0x1F201300`、**`reg-shift=3`（寄存器 N 在字节 N×8）**、
123 MHz、SPI 0；而且**mboot 用 ttyS2、内核用 ttyS0，接串口必须两个都开**。
看门狗在 `RIU+0x6000`（12 MHz 时基，实测厂方 10 s = `0x07270e00` tick），
**能用**（早期"WDT 不咬"的结论是寄存器找错了）。待机是 **PM51** 硬件状态机，
**回待机 = 切电 = 硬断电**。ramoops 可用但只覆盖 `postcore_initcall` 之后的日志。

---

## 1. SoC 与设备清单

### 1.1 DT 不是硬件描述

| 项 | 值 |
|---|---|
| 根 `compatible` | `"arm,foundation-aarch64", "arm,m7642"`，`model = "M7642"` |
| 节点总数 | **303** |
| `interrupts` 属性 | **162** |
| `reg` 属性 | **12** |
| `status` 属性 | 5 |

绝大多数节点只有 `compatible = "int_uart1"`、`interrupts = <0 0 0x4>` 这种内容，**本质是一张中断号表**。
真正带地址的只有：`cpus`(4×A73)、`memory@20200000`、`interrupt-controller@16001000`、`mdla`、
`keypad`、`spi@0x1003`、`ramoops@42300000`。

⟹ 设备**不是**从 DT 实例化的，是 `drivers/mstar2/` + mach 代码硬编码创建的。
**主线内核拿这棵 DT 什么都发现不了。**

### 1.2 硬件清单与主线支持度

| 设备 | 证据 | 厂商驱动 | 主线 |
|---|---|---|---|
| CPU 4×Cortex-A73 | `enable-method="mstar-spin-table"` | — | A73 ✓，但 `mstar-spin-table` **非标准**（见 §2） |
| GIC-400 | `interrupt-controller@16001000`（`0x16001000+0x16002000`） | — | ✓ `arm,gic-400` |
| 架构定时器 | `armv8-timer` | — | ✓ |
| 串口 | `serial8250`，`console=ttyS0,115200` | 8250 通用，**8 字节步距** | ✓ `8250_of` + `reg-shift=<3>`（§3） |
| eMMC (BJTD4R) | `mmc0:0001 MMC_NAME=BJTD4R` | `mstar_mci_v5.c` | ⚠ 非 sdhci/dw_mmc，**已搬进 7.3**（见 [01](01-emmc-storage.md)） |
| I2C ×3 | "Mstar I2C adapter" | `Mstar-iic` | ✗ 私有；可用 `i2c-gpio`（`CONFIG_I2C_ALGOBIT=y`）绕 |
| 以太网 | platform driver `Mstar-emac` | `mdrv_emac_v3.c` | ✗ 非 stmmac/dwmac（见 [06](06-ethernet.md)） |
| USB | **4×EHCI，无 xHCI（只有 USB 2.0）** | `Mstar-ehci-1..4` | ⚠ 逻辑标准 EHCI，寄存器 16 位拼接（见 [03](03-usb-phy.md)） |
| WiFi/BT | USB `0e8d:7663` MT7663，挂 `Mstar-ehci-3` | MTK out-of-tree | ✓ `mt76/mt7615/usb.c` 有 `USB_DEVICE(0x0e8d, 0x7663)`（≥5.12） |
| GPU | `Mali-G52 1 cores r1p0 0x7402` | mali r16p0 | ✓ panfrost `arm,mali-bifrost`（需 clock/power，私有 clkm ✗） |
| TV 调谐器 | `Mstar-Si2151` | Si2151 | ✗ 主线 `si2157` 覆盖 2141/2146/2147/2148/2157/2158/2177，**不含 2151** |
| 显示链路 | `dc`/`dip`/`mspi`/`gop`/`frc`/`tcon` | 私有 | ✗ 全私有（见 [07](07-display-gop.md)） |
| 音频 / 视频解码 | `MStar-MAD-No_00`、`voc_snd_card` | `Mstar-alsa`、`voc-*` | ✗ |
| 遥控/IR | `Mstar-ir` | `Mstar-ir` | ✗（可用 `gpio-ir` 替代，需 GPIO 与载波信息） |
| 电源/待机/DVFS | `Mstar-pm`、`Mstar-lp-standby`、`Mstar_DVFS` | — | ✗ |
| 面板 | `tcon_type_extend=ST6451D02-5` | 私有二进制 | ✗ |
| AI 加速器 | `mdla`，`compatible="mtk,mdla"`，`0x1f3e8000` 附近 | `mtk_mdla` | ✗ |
| 键盘/ADC | `keypad`，`compatible="mtk,hq-keypad"` | `mtk-keypad` | ✗（MTK 私有变体） |

⟹ 主线**能覆盖的恰好是不重要的那部分**：CPU/GIC/定时器/串口，加两颗外挂芯片（Mali-G52、MT7663）
和 EHCI。**完全覆盖不了**的是 eMMC、I2C、以太网、显示、音频、视频解码、IR、电源，
以及所有让这台机器"是台电视"的东西（tcon/面板/DTV 解调）。

### 1.3 内存布局（三个节点 + 两个空洞）

| 节点 | 范围 | 大小 |
|---|---|---|
| `memory@20200000` | `[0x20200000, 0x41800000)` | `0x21600000` |
| `memory@54400000` | `[0x54400000, 0x9DA00000)` | `0x49600000` |
| `memory@180000000` | `[0x180000000, 0x1C0000000)` | `0x40000000` |

原厂 `/proc/iomem` 的第一行 `20200000-417fffff : System RAM` 印证第一段边界在 `0x41800000`。

两个空洞（**物理 DRAM 存在、内核不登记**）：`[0x41800000, 0x54400000)`（300 MB），
以及 `0x43FF0000`（PM51 共享区，见 §7）。
`ramoops`（§8）就落在这个空洞里，**反而省了事**（不用改 memory 节点、不用碰 reserved-memory）。

**mboot 的活动代码区 `0x20100000` 绝对不要碰**（写进去的字节重启后变成 ARM 指令）。

---

## 2. SMP：DT 写的是 spin-table，实际走 PSCI

### 2.1 DT 事实（厂值）

```dts
cpus {
	cpu@0 { compatible = "arm,cortex-a73","arm,armv8";
	        enable-method = "mstar-spin-table";
	        cpu-release-addr = <0x0 0x100510>; };
	... cpu@1/@2/@3 同
};
```

- **没有 PSCI 节点**（`grep psci` 全树 0 命中）；
- `enable-method` 是私有字符串 `mstar-spin-table`；
- release 地址 `0x100510` 落在 SRAM（内部 0x100000 区）。

### 2.2 ★ 真相：厂方在 OPTEE 下把 `cpu_ops` 覆盖成 PSCI

`arch/arm64/kernel/cpu_ops.c:128-185`（厂方 4.9）：

```c
int __init cpu_read_ops(int cpu)
{
	const char *enable_method = cpu_read_enable_method(cpu);   /* 先读 DT */
#ifdef CONFIG_MP_PLATFORM_ARM_64bit_PORTING
	if (TEEINFO_TYPTE == SECURITY_TEEINFO_OSTYPE_OPTEE) {
		input_param.a0 = 0xb200585b;              /* TEE fast call */
		isPSCI = tee_fast_call_cmd(&input_param);
		if (PSCI_RET_SUCCESS == isPSCI) {
			_ms_psci_ops_set();                   /* conduit = SMC */
			cpu_ops[cpu] = cpu_get_ops("psci");   /* ← DT 的 enable-method 被无视 */
		}
	}
#endif
	cpu_ops[cpu] = cpu_get_ops(enable_method);        /* 只有非 OPTEE 才轮到邮箱 */
}
```

`_ms_psci_ops_set()`（`drivers/firmware/psci.c:873-892`）填标准 PSCI 0.2 ID：
`CPU_SUSPEND=0x84000001`、`CPU_OFF=0x84000002`、`CPU_ON=0x84000003`；开头还
`printk("[CPU_PSCI] %s %d")`（这就是 rescue bin 里能查到该符号的原因）。

`TEEINFO_TYPTE` 来自 `early_param("tee_mode", ...)`，**本机厂值 cmdline 里有 `tee_mode=optee`**。

**ATF 一定在**：分区表有 `armfw`(64 KB) 与 `optee`(6 MB)；mboot 二进制里有
`smc - jump to arm_trusted_firmware`、`MultiOptee image detected.`、`armfw_real_va_addr`；
mboot 板级信息块 `Security=OPTEE`；mboot 最后用 `smc #0`（r0=0x8400000f）交接
⟹ **EL3 上有 BL31，mboot 是它的 BL33。**

### 2.3 邮箱协议（我们复刻过，但用错了地方）

`hal/m7322/cpu/arm64/platsmp.c:177-208`：`secondary_lo = pm_base + (release_addr << 1)`，
三个 32 位写 `{pa_pen & 0xffff, pa_pen >> 16, 0xbabe}`，然后 `sev()`。
`0x100510` **不是 SRAM 地址**，而是 **RIU 的 16 位字 0x510**（`RIU = pm_base + 0x200000`）
⟹ PA **`0x1F200A20`**。

⚠ **三处必须更正的旧结论**：

| 旧结论 | 事实 |
|---|---|
| "有 ack 握手，从核把 -1 写回" | **没有固件 ack**。`boot_cpu` 等的是 `secondary_holding_pen_release == INVALID_HWID`，这个值只由**内核自己的** `cpu_postboot` 写回；`head.S:742-754` 的 pen 循环**只读不写** ⟹ `-38` 只是"1 s 内没等到内核自己复位那个变量" |
| "热插拔前后邮箱不变 ⟹ 厂商不用邮箱" | `prepare_cpu` 只在 `smp_prepare_cpus()` 里对每个 possible CPU 调**一次**，热插拔只走 `cpu_boot` ⟹ "热插拔不变"是**必然**，不构成证据 |
| "厂商 dts 用 PSCI" | 厂值 DTB 里**没有任何 `psci` 节点**（`psci` 命中 0，`mstar-spin-table` 命中 4）。正确表述是"DT 写 spin-table，**内核运行时覆盖成 PSCI**" |

**旁证**：Android 上 `0x1F200A20` = `0x2454 0x7800 0xf4d0 0xf228`，`0x2454` 正是 4.9 树里的
`CONFIG_DVFS_DYNAMIC_POWER_ADJUST_INIT`（**DVFS 寄存器，不是 pen 地址**）；
**没有任何一个字是 `0xbabe`**。SRAM `0x100510` 附近全是 `0xdeadbeef`。

### 2.4 ✅ 修法（一次上机成功）

```dts
/ { psci { compatible = "arm,psci-1.0"; method = "smc"; }; };
```
+ 四个 CPU 的 `enable-method = "psci"`
+ **bootargs 里去掉 `maxcpus=1`**（它是 11-27 起就在的临时限制，**不是硬件限制**）

`psci_dt_init()` 在 `setup_arch()` 里**无条件**执行，与 `enable-method` 无关；失败只是 `-ENODEV`。
`cpu_psci_cpu_prepare()` 有判空保护 ⟹ 即使 PSCI 没起来也只是保持单核，不会 NULL 解引用。

```
psci: probing for conduit method from DT.
psci: PSCIv1.0 detected in firmware.
psci: Using standard PSCI v0.2 function IDs
CPU1/2/3: Booted secondary processor 0x0000000001..3 [0x411fd090]
SMP: Total of 4 processors activated.
```

**顺手的好处**：eMMC 探测从 **1.83 s** 提前到 **0.69 s**（多核后 `mmc_rescan` 不再和单核抢时间）。

### 2.5 过程中的两个坑

1. **`maxcpus=1` 藏在 bootargs 里**：加完 `psci` 节点后第一发仍然是
   `Total of 1 processors activated`，看着像"PSCI 认到了但起不来"——其实是自己限制的。
   **判读 PSCI 之前先 `grep maxcpus` 那张镜像的 cmdline。**
2. **归档镜像重名**：`out/smp2-readback.dmesg.txt` 是 11-27 那个老 `smp2` 的残留（里面是邮箱路径的
   `CPU1: no ack`），差点被当成"这次也没起来"。**读回之前先看 mtime，或只信黑匣子的 boot 号。**

**教训**：我们在一台机器的固件**没有启用**的协议上做了一整天实验。
选协议前先问"这台机器的固件到底用哪条"，而不是"源码里写了哪条"。

---

## 3. UART（**这是唯一的早期通道**）

**结论：不需要写任何驱动。** 标准 8250，只是寄存器步距是 8 字节；`8250_of` 认 `ns16550a`
且支持 `reg-shift`/`reg-io-width` ⟹ 加一个 DT 节点即可。

### 3.1 基址与参数（三个独立来源互证）

| 来源 | 值 |
|---|---|
| `chip_early_printk.c:84` | `/* UART 0 : base + 0x1f201300 */` |
| 同上 `UART_REG(addr)` | `*(volatile u32 *)(0xfd201300UL + ((addr) << 3))` |
| `chip_arch.c:431-450` | `s.iobase = 0xFD201300; s.irq = E_IRQ_UART0; s.uartclk = 123000000;` |

物理 **`0x1F201300`**（`0xFD201300` 是同一地址在 32 位 IO 映射里的别名：`1F000000 => FD000000`）。

另外两路：`UART1 = 0x1f220c00`（108 MHz，`E_IRQEXPL_UART1`）、
`UART2 = 0x1f220d00`（123 MHz，`E_IRQEXPH_UART2MCU`）。

### 3.2 ★ 寄存器 N 在字节偏移 N×8

厂商把 8250 偏移整体翻倍，访问时再左移两位（`addr << 2`），净值 = **N × 8**：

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

**中断号**：`E_IRQ_UART0 = E_IRQL_START + 0`（第一路私有中断线）；活体 DT `uart0` 也是 `<0 0x0 0x4>`
⟹ **SPI 0，Linux 中断号 32**。

### 3.3 活体验证（比源码证据更硬）

```
serinfo:1.0 driver revision:
0: uart:16550 port:FFFFFF800A201300 irq:32 tx:288 rx:0 RTS|CTS|DTR
1: uart:16550 port:FFFFFF800A220C00 irq:71 tx:6 rx:42 CTS
2: uart:16550 port:FFFFFF800A220D00 irq:82 tx:0 rx:0 CTS
```

`tx:288` ⟹ 控制台确实在往外写字。直接读现场寄存器（`0x1F201320..0x1F20133F`，32 位对齐读）：

```
+0x20: 0f 00 00 00  0f 00 00 00      MCR = 0x0f  (DTR|RTS|OUT1|OUT2)
+0x28: 60 00 00 00  60 00 00 00      LSR = 0x60  (THRE|TEMT)
+0x30: 10 00 00 00  10 00 00 00      MSR = 0x10  (CTS)
+0x38: 06 00 00 00  06 00 00 00      USR = 0x06  (TX FIFO 空)
```

三条自洽：LSR 的 `THRE|TEMT` 是空闲发送器的必然值；MSR 的 `CTS` 与 `/proc/tty/driver/serial`
的 `RTS|CTS|DTR` 对得上；MCR 的 `DTR|RTS` 同组。
⚠ 同一个值在 `+X` 和 `+X+4` 都出现（**地址译码忽略 bit2**），所以 32 位读不会读到拼接垃圾。

### 3.4 ★★ 哪个口才是调试口：**mboot 用 ttyS2**

```
mboot 内置 env : console=ttyS2,115200n8  baudrate=115200
厂内核 cmdline : console=ttyS0
```

⟹ **接串口调试时两个口都要开**：从上电到内核接管之间，**只有 ttyS2 有输出**；
内核起来之后才轮到 ttyS0。**只接 ttyS0 会看到"mboot 阶段一片空白"，很容易误判成"串口没通"
或"板子没启动"。**

DTS 上 `serial0`（`0x1F201300`）与 `serial2`（`0x1F220D00`）都 `status = "okay"`，
cmdline 写 `console=ttyS0,115200 earlycon console=ttyS2,115200` —— 两个都收。
⚠ 但 `earlycon` 是靠 `/chosen/stdout-path`（指向 `serial0`）自动选口的，别为了别的目的把它改掉
（见 [07](07-display-gop.md) §2.1）。

### 3.5 两个已知风险

1. **分频器写入需要等 USR 空闲**：厂方在 `8250_port.c` 里重写了写除数那段（先置 MCR 环回，
   轮询 `USR` 的 busy/rx_busy 最多 10 次，再写 LCR.DLAB 并回读确认）—— 这是对有硅缺陷的 UART 的规避。
   主线直接写 DLL/DLM 有可能偶发失败。**先按无 quirk 试**；若出现设波特率后输出错乱，
   再补 `8250_mstar` 的 `set_termios` 钩子（厂方逻辑可逐行照抄）。
2. **`USR` 不是标准 8250 的 SCR**：主线不会读写 SCR，正常路径无关；但可能需要 `no-loopback-test`
   （标准环回自检依赖 SCR）。

---

## 4. 看门狗（WDT）：**能用**，早期"不咬"是找错了寄存器

### 4.1 寄存器图（`utpa2k.ko` 的 `HAL_WDT_*`，基址 = RIU `0x1F000000` + `0x6000`）

| 偏移 | 宽度 | 含义 |
|---|---|---|
| `+0x0000` | byte | **喂狗（kick）** —— `HAL_WDT_Clear()` 写 1 |
| `+0x0008` | byte | bit0 = "上次复位是看门狗干的"（只读语义，写 1 清除） |
| `+0x0010` | u16 | 超时计数**低 16 位**（`ms * 12000`） |
| `+0x0014` | u16 | 超时计数**高 16 位** |

- `HAL_WDT_IsEnable()` = 读 `+0x10/+0x14` 拼 32 位，**非零就算启用**；
- **`HAL_WDT_Start()/Stop()` 是空桩（直接 `return 1`）** —— 所以早期"调 API 装狗"必然失败；
- 时基 **12 MHz**（12000 tick = 1 ms）。

**实测佐证**：Android 运行时 `+0x10/+0x14 = 0x0e00/0x0727` ⟹ `0x07270e00` tick = **9999.7 ms**，
正是厂方 10 s 的狗。

### 4.2 布防序列（MMU 关时也能用）

```asm
	movz	x6, #0x6000
	movk	x6, #0x1f00, lsl #16		// 0x1F006000
	mov	w7, #1
	strh	w7, [x6, #0x08]			// 清"上次是狗咬的"
	movz	w7, #((MS*12000) & 0xffff)
	strh	w7, [x6, #0x10]			// 超时低 16 位
	movz	w7, #(((MS*12000) >> 16) & 0xffff)
	strh	w7, [x6, #0x14]			// 超时高 16 位
	mov	w7, #1
	strh	w7, [x6, #0x00]			// 装载，之后不再喂
```

用户态等价（`/init` 的 `wdt_arm_ms()`，从 `/dev/mem` 写）：`w[0x6008/2]=1; w[0x6010/2]=ticks&0xffff;
w[0x6014/2]=ticks>>16; w[0x6000/2]=1`。

上限：32 位 tick / 12 MHz ≈ **357,913 ms**（`MS*12000` 必须 < 2^32）。
命令行开关 `m7642_wdt_ms=N`（另有 `m7642_wdt_wait` 自证"狗没咬"）。
实测（5 s / 4 s）：盒子在超时点自己复位，约 **20–26 s** 后回到 Android ——
**挂死一轮 ≈ 1 分钟，不再需要插座/红外介入。**

### 4.3 ⚠ WDT 复位丢 DRAM（与 AEON 复位不同）

| 复位方式 | DRAM | 需要活着的 CPU |
|---|---|---|
| **AEON 软件复位**（用户态写 `0x1F201FCC=1` → `usleep` → `0x1F20210C` 置 bit0） | ✅ 保留（2/2） | ✅ |
| **WDT 复位** | ❌ 丢（`ep4` 复位后 `0x23090000`/`0x23081000` 全零） | ❌ |

所以要**数据**用 AEON，要**自动爬回来**用 WDT。
⚠ 历史冲突：`wdt-beacon.md` 说 panic→狗咬→warm reset 后 pstore 127 KB 完好（那是**厂内核**
有 `WdtHeartBeatTas` 线程喂 5 s 狗 + panic 停掉所有 CPU 的场景），`vendor-wdt-xiu.md` 说丢。
**以"我们自己的 WDT 复位会丢"为准**（`ep4` 直接实测）。

### 4.4 XIU（总线）超时：有硬件块，但**救不了 bulk 硬挂**

厂方 `drivers/mstar2/drv/xiu/mdrv_xiu.c` 实现了一个总线超时探测器，**默认关闭**
（要 cmdline `xiu_timeout_enabled`，Android 的 cmdline 里没有）。

| 偏移（RIU + ） | 宽度 | 含义 |
|---|---|---|
| `0x200200` | u16 | 使能（写 1） |
| `0x200250/254/264/26c/274` | u16 | 五个口的阈值（厂方全写 `0xffff`） |
| `0x200204` | u16 | 状态 |
| `0x200224`/`0x200228` | u16 | 出错地址高/低 |

中断：厂方 DT `xiu_timeout_int { interrupts = <0x0 0x53 0x4> }` ⟹ **GIC SPI 83，高电平**。
厂方 ISR 打 20 行然后 `BUG()`。本仓实现 `arch/arm64/kernel/m7642-xiu.c` + DT 节点
`xiu-timeout@1f200200`，开关 `m7642_xiu`（自测 `m7642_xiu_test`）。

**实测（两发）**：挂上探测器再跑 mt76 全量加载 → **仍然 NO RETURN**；把 ISR 从 `panic()` 改成
"只记录"再跑 → **还是 NO RETURN**。

⟹ **按厂方这套配置（26 个 `0xffff` 阈值 + SPI 83），XIU 超时既没把卡住的访问变成 abort，
也没让内核活下来。** 未排除：① 卡死点不在 XIU 覆盖范围内（MIU/GIC 侧而不是 RIU 侧）；
② 中断号/阈值不对（注册时拿到的 virq 是 14，不是直的 115）。

⚠ **厂方 `ehci.h` 里的 `_USB_XIU_TIMEOUT_PATCH` 名字误导** —— 它只是把"16 位拼 32 位"的
两次读写放进 `hcd->usb_reset_lock` 自旋锁（防并发撕裂），**不是**硬件超时；
而且这个宏在 4.9 树里是 `#define ... 0`（关的）。**这条不能照着抄。**

---

## 5. 待机与电源：PM51 是硬件状态机

### 5.1 ★ 排查任何"重启循环"之前先读这段

这台电视**重启/上电后一律停在待机**，必须按机身电源键或红外开机键才真正启动。所以口述的
"重启""几秒后又自动重启"，真实序列是：

```
出 logo → 自己重启（= 进待机） → 按红外开机键 → 出 logo → 约 3 秒 → 又回待机
```

- 「3 秒后重启」= **3 秒后回待机**，不是复位循环，也**没有** 5 秒/205 秒的固定节拍可套；
- 每按一次开机键 = **一次**启动机会 = 一次观测；
- 凡是拿"周期恒定/抖动"去区分看门狗与 panic 的推理，都先要排除中间那次待机 + 人工按键。

（曾三次把"回待机"当"重启"来算时间，导致看门狗、自动重刷、panic 三条线全推错。）

### 5.2 关机是"把电源交给 MCU"

```
PM51_ADDR=0x43FF0000  PM51_LEN=0x10000
RTPM_INFO=1,0x43FF0000            # 运行期 PM 共享区
pm_path=/vendor/tvconfig/config/PM.bin
```

`PM51` 是 MStar 的待机 MCU（**8051 核**），跑在自己 SRAM 里、**常电供电**；
`PM.bin` = **65536 字节**，就是它的固件；`0x43FF0000` 落在两个 RAM 窗口之间的空洞里。

```c
mstar_pm_power_off_prepare():  MDrv_PM_TurnoffBacklight();      /* 先灭背光 */
                               MDrv_PM_SetPMCfg(PM_STANDBY_MODE);
                               MDrv_PM_CopyBin2Sram();          /* 把 PM.bin 拷进 MCU SRAM */
mstar_pm_power_off():          MDrv_PM_SetSRAMOffsetForMCU_DC(); /* 交权，切 DC */
```

⟹ 内核最后只做"拷固件 + 交权"，**真正切电源的是 PM51** ⟹ "无论系统多卡都是秒关"。

### 5.3 ★ 红外电源键是 PM51 解码的（一条曾被写错的结论）

此前写过"IR 解码在内核里（`input0 = Tcl Smart TV IR Receiver`），所以内核一挂遥控器就无效"。
**对普通按键成立，但电源键不成立**：

```
ir_dynamic_config_main.c:405   parse_PM51WK_all_keymaps() -> "PowerKey code:0x%x"
mdrv_pm.c:450                  MDrv_PM_Write_Key(PM_KEY_DEFAULT, &PM_WakeCfg_t, ...)
mdrv_pm.c:497                  u8 MDrv_PM_GetPowerOnKey(void)   /* 问 MCU 这次是哪个键开机 */
```

⟹ **内核把"哪些红外码算开机键"写进 PM51**（`PM_WakeCfg_t`），之后 SoC 断电，
PM51 用这份键表自己解码 ⟹ **电源键在待机时永远有效**。

但**红外救不了砖**：它只能把电断掉再送上，**不改变下次启动加载什么**
（`boot-recovery` 还在 misc 里 ⟹ 上电还是同一个起不来的内核）。

**普通按键**（GIC 中断 **130**、`input0`、不走 rc-core）只有在"内核活着 + 驱动 probe 过 +
input 子系统在工作"时才有意义。

### 5.4 用户空间接口

```
/sys/class/pm/pm/  PM_Info(644) WakeCfg(666) WoBTCfg(666, 本机 0x0d) WoEWBSCfg(644)
                   SARCfg(666) PowerDownCfg(644, 本机 0x03 00) LEDCfg(644) IrKeyCfg(644, 空)
/proc/mstar_lp_standby   666   只读返回 "Mstar standby mode procfs!"（写它应可主动进待机）
/proc/apm                444   1.13 1.2 0x02 0xff ...
```

`WakeCfg` 实测 96 字节（首 16 B `ff f5 46 d5 00 00 00 07 00 0f 00 d5 ...`，
偏移 48 起有 `2c e0 32 54 eb a8` = MAC）。`PM_WakeCfg_t` 的定义不在 GPL 包里，**字段含义不猜**。

`/sys/power/state` = `freeze mem`（支持 suspend-to-RAM）⟹ 遥控器电源键大概率是进 suspend，
**不是真断电**，所以它连"冷启动"都给不了。

### 5.5 远程电源：智能插座与红外

| 做法 | 算不算"物理在场" | 有用吗 |
|---|---|---|
| 人在电视前按遥控器 | 算（但你已经在了） | 有用 |
| 远程发红外（小爱音箱） | 不算 | **崩溃时无效**（解码在内核里） |
| **智能插座（远程断市电）** | **算** | **唯一能救"内核死掉"的手段** |

红外通道实测（米家云红外，遥控 `电视`/`miir.tv.ir01`/matchid 10982/58 键，发射器
`xiaomi.wifispeaker.oh2p`；工具 `mihome-ctl ir-send --remote 电视 --key POWER`，
封装 `tools/host/tvpower.sh {status|on|off}`）：按下 → 进待机 ≤10 s；待机中按下 → adb 可用 **24 s**。

⚠ **Android 运行态按电源 = 待机 = PM51 切电 = 硬断电**。脚本默认拒绝，必须显式 `--force`。
⚠ **只按 POWER**：`MsBoot.c:407-424` 里 IR 键可以直接选 `EN_BOOT_MODE_RECOVRY_WIPE_DATA`
（→ `recovery_wipe_partition data`）和 `EN_BOOT_MODE_USB_UPGRADE`（→ `custar`）
⟹ **启动瞬间乱按遥控器可能擦掉 `/data` 或触发刷机。**
⚠ 救砖（按住机身键 + 插电 ≤15 s）**IR 做不了**，仍要人。

---

## 6. 待机 = 切电 = DRAM 全丢（实测）

往 ramoops 数据区（`0x419c0000`，在内存空洞里、内核不分配也不清零）写记录 `M7642SURV1`，
**写入后先读回确认**，然后让设备进待机、再红外开机 ⟹ 读回该区 = **`ff`**。

载体本身不可能被内核碰，仍然丢失 ⟹ 只能是**切电**。
⟹ **挂在"带电"状态时（屏幕停 logo）只能拔电，拔电后 DRAM 同样丢。**
所以"跨复位/跨断电保留记录"这条路在 DDR 上**不存在**（除了 AEON 温复位，见 [05](05-recovery.md)）。

---

## 7. ramoops / pstore

### 7.1 为什么这块内存能用

- 原厂 DTB 里有 `ramoops@42300000  reg = <0 0x42300000 0 0x100000>`（1 MB），
  运行中的 Android 从 `/proc/device-tree/ramoops@42300000` 读到同一个 `reg`，
  以及 `console`/`ftrace`/`pmsg`/`record` **各 256 KB**；
- 实测：`echo c > /proc/sysrq-trigger` → 约 25 s 自行回系统 →
  `/sys/fs/pstore/console-ramoops` **48991 字节**（从 `[0.000000]` 到 `end Kernel panic`，576 行）、
  `dmesg-ramoops-0` **129168 字节**。

⟹ 两条事实：看门狗走的是 **warm reset，DDR 内容保留**；ramoops 写入有效。

**我们的内核忽略 mboot 交的 DTB**（`arch/arm64/kernel/m7642-dtb.S` 用 `.incbin` 把板级 DTB
编进 Image）⟹ **mboot"不擦这块内存"靠的是它自己读的原厂 DTB，与我们无关**，白拿这个便利。
⚠ 待确认：mboot 是按 DTB 的 reserved 属性还是按硬编码地址做保留判断 —— 目前只有相关性证据。

### 7.2 ⚠ 两处地址不一致（未在文档里统一解释）

| 来源 | 地址 |
|---|---|
| 厂方 DTB | `0x42300000`，1 MB，四个 256 KB zone |
| **我们内核实际使用**（`/proc/iomem` 实测） | **`0x41900000-0x419bffff : persistent_ram ×4`** ⟹ `0x41900000`/`0x41940000`/`0x41980000`/`0x419c0000` |

`0x419c0000` 就是 `/dev/pmsg0`（见 §6 那条实测：写它、进待机、丢）。
**两者都在 `[0x41800000, 0x54400000)` 这个 300 MB 空洞里**，功能上等价，但**具体偏移是哪一份**在
文档里没有收口。⚠ 未确认：我们 DTS 里 ramoops 的 `reg` 到底写的是哪一个。

### 7.3 记录格式（实测，不是读代码推的）

```
+0x00  u32 sig   = 0x43474244 "DBGC"
+0x04  u32 start = 写指针（下次写的位置）
+0x08  u32 size  = 有效字节数
+0x0c  data[]
```

- 数据永远从 `+0x0c` 起；`save_old()` 从 `data[start]` 开始读、到末尾回绕到 `data[0]`，总长 `size`；
- 空环 + 手写记录用 `start=0, size=N, data[N]`；
- 复位后再读：`sig` 仍是 `DBGC`，但 `start=size=0` ⟹ `PRZ_FLAG_ZAP_OLD` 生效
  （先 `save_old` 拷进 kmalloc，再清环）。

导出实测（`/dev/pmsg0` 写入后 panic 复位）：

```
/sys/fs/pstore/console-ramoops   57554 B   从 [0.000000] SAR5=ON 开始 ⟹ panic 前 DDR 跨过了复位
/sys/fs/pstore/dmesg-ramoops-0  127434 B
/sys/fs/pstore/pmsg-ramoops-0       35 B   内容 = 之前几轮 /dev/pmsg0 写入的拼接
```

⚠ **从 EL2/`code1` 直接写 `0x419c0000` 会挂**（`handoff.S` 192 B、`handoff1` 100 B 两次都挂，
且该 zone 数据区始终是 `ff` ⟹ 从没被写成过）。能写它的是**内核/用户态**
（`/dev/pmsg0`，`request_mem_region + ioremap_wc`）⟹ **早期探针用不了 pstore。**

### 7.4 覆盖范围与盲区

只要内核跑到 **`postcore_initcall`**（第 2 级），**从 `stext` 开始的所有 printk 都会被回灌进 DRAM**，
之后每次 printk 实时落盘。**真正的盲区是"连 `postcore_initcall` 都没跑到就死了"** ——
`start_kernel` 前半段和 `setup_arch` 内部的崩溃，只能靠串口或更早的自定义机制。

### 7.5 唯一验证过、不依赖复位/屏幕/人的读数通道

```
code1 探针写 0x23080000–0x230F0000 八页（每页 64 B，同一份记录写 8 个落点）
  → 返回 0xFA0000（厂内核入口）→ Android 正常起来（同一次启动内）→ probeRW 直读那八页
```

实测（boot 槽，8 个落点内容完全一致）：`+0x00 = "M764"`、`x0..x5` = mboot 交接时的寄存器、
`CurrentEL`/`SCTLR` 等。

**边界**：只在**同一次启动内**有效 ——
`0x23090000` 落在 mboot 每次 `mmc read.p dtb 0x100000` 覆盖的 `0x23000000–0x230FFFFF` 内；
普通 DDR（如 `0x23100000`）会被内核分配时清零；复位/待机后 DRAM 不保。
⟹ 用它做检查点的前提是**检查点会返回**：务必设计成"到达 → 写记录 → 交接 → Android 起来"。

---

## 8. 路径与工作区

### 8.1 仓库

| 路径 | 是什么 |
|---|---|
| `~/coding/m7642/` | **主仓库**（git，`master`，`git@github.com:emfox/m7642.git`）：文档/补丁/探针源码/脚本/刷机包工具 |
| `~/coding/m7642-attic/` | **仓库外留存区**：原始分区导出、构建产物、一次性实验、作废读数日志（不进 git，清单 `ATTIC.md`） |
| `~/coding/m7642-build/` | **构建与备份根**（原 `~/kbuild/`，2026-11-22 迁移） |
| `~/coding/m7642/tools/tv/adb/platform-tools/adb` | 专用 adb（**不要用系统的**） |

**入库**：文档（结论 + 方法论）、可复用源码（`.c/.h/.S/.dts/.dtsi`）、脚本（`.sh/.py`）、补丁、
`Makefile`/`README`，以及少量必需参照数据。
**不入库**：分区原始导出（`*-part-full-*.bin`、`*.img`）、构建与运行产物
（`.bin/.elf/.ko/.o/.out/.tar/.dump`）、一次性实验代码、作废读数日志。
⟹ 文档里对 `artifacts/probe-out/…`、`probes/ladder/blue.bin` 之类的引用，
**要按原相对路径去 `~/coding/m7642-attic/` 找**。

### 8.2 `~/coding/m7642-build/` 布局

| 子目录 | 内容 |
|---|---|
| `kernel/linux-git/` | **git 化的 7.3 树**（分支 `m7642-7.3.5`，基线 `753f54c3`；9 个提交就是全部改动） |
| `kernel/linux-main/` | 旧的 7.3 构建树（唯一被真机验证过的构建，`Image` md5 `18f7ed3c…`）—— 等 7.3.5 实测通过再退役 |
| `kernel/mstar-4.9/` | 厂内核 **4.9.118 源码**（`drivers/mstar2/` 在里面）—— 移植的参照实现，**探针模块靠它编** |
| `toolchain/gcc13/` | `aarch64-buildroot-linux-gnu-*`（`objdump`/`gcc`/`ld`） |
| `out/` | 上机镜像（只留在办的） |
| `build/` | 构建中间产物（⚠ `build/*.ko` 会累积，见 [09](09-pitfalls.md)） |
| `backups/` | **救砖与回滚**：`fix/V8-T652T03-LF1V147.bin`、`fix/rescue-fast.bin`、`partitions/` |
| `diag/` | env 快照、dmesg、厂内核 config、`live.dtb`、`mboot-guide.pdf` |
| `ref/` | `m7642-dt/`（TWRP 设备树）、`emmcboot/`、`hal-dumps/`、`mboot-src/`、`vendor-wifi/` |
| `scripts/` | 主机侧小工具：`tvrun.sh`、`precheck.sh`、`scan5555.sh`、`wait-dmesg.sh`、`build-probe.sh` |

### 8.3 DTS 的唯一真相源，以及已经清掉的副本

| 位置 | 状态 | 说明 |
|---|---|---|
| `~/coding/m7642-build/kernel/linux-git/arch/arm64/boot/dts/mstar/` | **唯一真相源** | `tools/host/ws.sh` 的 `SRC` 就是这棵树；有完整 git 历史（`e73038d73`/`a9eaa6aec` 等）；2026-12-06 起 `framebuffer@2d100000` + `recovery_fbaddr=0x2D100000` |
| `~/coding/m7642-build/kernel/linux-main/arch/arm64/boot/dts/mstar/` | 旧树，**落后** | 104 行（权威那份 300+ 行）；不再用于构建 |
| `~/coding/m7642/arch/arm64/boot/dts/mstar/` | **已于 2026-12-06 删除** | 原来是 2026-11-17 的 87 行快照，与内核树漂移 256 行，容易误读；仓库现在不再存放 DTS 副本 |
| `~/coding/m7642/patches/0003-arm64-mstar-platform-and-dts.patch` | 上游化草稿，**最旧** | bootargs 只有 `console=tty0 earlycon ignore_loglevel maxcpus=1`；reserved-memory 仍带 `no-map` |

**构建只用 `linux-git` 那份。** 其余副本与 patch 草稿的差异是有历史的
（去掉 `no-map` 是因为 bring-up beacon 要经线性映射写），**不要拿它们当构建源**。

### 8.4 设备与远程操作

- 网络 adb：**`192.168.10.60:5555`**（历史值；换网络后先确认可达）。
  找设备：`~/coding/m7642-build/scripts/scan5555.sh` 扫当前 `/22`，或 `adb mdns services`。
- `ro.build.fingerprint` = `tcl/tcl_m7642/…:PPR2.180905.006.A1/…:user/dev-keys`
- 红外：见 §5.5。
- 镜像偏移不再手工维护：检查点写成 `<符号>+<delta>`，由 `tools/host/ckpt.py` 按 System.map 解析。

---

## 9. 厂方源码出处（GPL 与同平台资料）

### 9.1 TCL 官方 GPL：**17 个仓库，全不合用**

`github.com/TCLOpenSource` 公开了 17 个 arm64 TV SoC 内核仓库：

| 仓库 | 机型/芯片 | Kernel |
|---|---|---|
| `mt9653` | C11G/C78G/C12G/X11G/Q10G… | **5.4.190** |
| `mt9653ftv` | 55QM64L 等 | 5.15.167 |
| `mt9655` | Q9L/T7L/Q10L… | 5.15.148 |
| `mt9618` | 65QM851G 等 | 5.15.180 |
| `mt9221`/`mt9221U` | S65A/S615/S5205… | 4.19.116 / 5.15.144 |
| `tc8000` | P12G 系列 | 5.15.78 |
| `T982` | 商显 | 5.15.78 |
| `rt2881`/`rt2875p`/`rt2851a`/`rt2851mr`/`rtk2841` | 各低端 | 4.4 ~ 5.15 |
| `a311d2` | 商显 V60Pro | 5.4.125 |

**没有 mt9652 / mt5888。** 但这台机器的板级串是 `Board=MT167B_10AT_MT5888_M7642_CUS19`，
与 `mt9653`（MStar 代号 **M7332**）同属 MTK TV 平台（MStar 血统）⟹ **可借鉴方法，不可借鉴代码**。

**从 `mt9653` 的 `mt5870_defconfig` 学到的四条**：

```
CONFIG_ARCH_MSTAR=y  CONFIG_MSTAR_M7332=y  CONFIG_ARM64_VA_BITS=39
CONFIG_ARM64_PA_BITS=48  CONFIG_ARM64_4K_PAGES=y  CONFIG_NR_CPUS=4
CONFIG_ARM_PSCI_FW=y        ← TCL 用 PSCI！不是 DTB 里的 mstar-spin-table
CONFIG_SERIAL_8250_MTK_TV=y
CONFIG_ARM64_ERRATUM_843419=y / 1024718=y
```

1. **`CONFIG_ARM_PSCI_FW=y`** —— 与我们后来实测的结论一致（§2）。
2. **整份 config 里没有 `CONFIG_RELOCATABLE`** ⟹ TCL 的 TV 内核是**非重定位**的。
3. ★ **`arch/arm64/Makefile:119` 是 `TEXT_OFFSET := 0x00080000`** —— TCL 的 5.4 内核**硬编码
   `TEXT_OFFSET = 0x80000`**，与原厂 4.9 boot image 头的 `text_offset = 0x80000` 完全对应。
   而我们的主线 7.3 是 5.8+，`TEXT_OFFSET` 已被上游**彻底移除**、固定为 0，
   链接在 `PHYS_OFFSET + 0` ⟹ **这是两类完全不同的内核布局。**
4. UART 地址与我们的记录吻合。

**另外两条来源**：4.19 来自 `github.com/Thedemon007/realme_Smart_TV_4K-kernel-source`
（GPL，fork realme，`master`）；同型号参考 `shenzong168/android_device_tcl_tcl_m7642`
（TWRP 仓库同源，`prebuilt/kernel` 同型号，md5 `c7eca76f50b905462788607ad011f01d`，
19,749,376 B）。

### 9.2 MBoot 官方用户手册（2011 年版 PDF，36 页）

`diag/mboot-guide.pdf`。有用的三样：启动链（§4.3 Auto boot sequence）、
**三个可注入点（§5.2）**、环境变量表（§4.5）。另有 mboot 命令表 **131 条**（本次新解析）。

### 9.3 社区对标：linux-chenxing（MStar/SigmaStar 血统）

社区自发主线化，**没有厂方支持、NDA 不可签**；覆盖 MSC313E（Breadbee）等，**不是** M7642。
方法论**分轮**：Round1 架构 + UART console → Round2 DTS 基础（SRAM/PMU/reset）→
Round3 INTC → Round4 GPIO → Round5 时钟。
⟹ **方法可借，代码不可借**（型号相邻 ≠ 可复用）。他们 Round1 是 UART console，**我们做不到**
（**2026-12-20 更正**：HDMI2 的 2/14/17 针已实测可出 UART，见 [uart.md](uart.md) §八；
上面这句只描述当时没有物理入口，结论已不成立），
所以我们的 Round1 必须换成"屏幕纯色 + 哨兵字"。

---

## 10. 那份付费 MT7663 源码包的整体研究

### 10.1 包里有什么

```
MT7663_AARCH/
├── wlan_driver_f06ba7a_original/   WiFi 驱动 —— **被裁剪过**
│   ├── chips/    10 文件  412K   ✅
│   ├── common/   12 文件  1.5M   ✅
│   ├── include/  95 文件  1.8M   ✅
│   └── (mgmt/ nic/ os/ hif/ …… **全缺**)
├── bt_driver/    26 文件  744K   ✅ **完整**（含 MStar u-boot 集成）
├── FW/WIFI_RAM_CODE_MT7663.bin (448K, 加密) + mt7663_patch_e2_hdr.bin (278K)
├── wifi_mt7663.cfg                ✅ 厂方真实配置（60+ 项，见 [02](02-wifi-mt76.md) §4）
├── MT766x_Wi-Fi_Driver_Guide_v2.8-无水印.pdf
└── README.md / PROJECT_INFO.md / run_analysis.sh
```

⚠ 卖家自己的 `PROJECT_INFO.md` 列的目录树**包含 `mgmt/`、`nic/`、`os/linux/`**，
实际只发了 `chips/`、`common/`、`include/` —— **文档与实际不符**。

### 10.2 分层（从 Makefile 的 103 个对象反推）

| 层 | 对象数 | 代表文件 | 职责 | 我们有？ |
|---|---|---|---|---|
| `os/linux`（KAL） | 19 | `gl_cfg80211` `gl_kal` `gl_init` | 与内核对接：netdev/cfg80211/ioctl/内存/锁 | ❌ |
| `nic`（核心状态机） | 34 | `ais_fsm` `aaa_fsm` `assoc` `auth` `bss` `cnm*` `scn` | 连接/扫描/认证/关联/站点管理 | ❌ |
| `mgmt`（协议） | 8 | `rsn` `privacy` `rate` `wmm` `wnm` `tdls` `mib` `stats` | 安全/速率/QoS/11k/v | ❌ |
| `chips`（HAL） | 9 | `mt7663` `mt7668` `connac` `hal_pdma` `fw_dl` | 寄存器/DMA/固件下载 | ✅ |
| `common`（通用） | 7 | `wlan_lib` `wlan_oid` `cmd_buf` `debug` `dump` | 命令组包/OID/调试 | ✅ |
| 其它 | 26 | `pcie` `axi` `platform` `hem_mbox` `prealloc` | 总线/平台胶水 | ❌ |

**只有 16/103 个对象**（chips 9 + common 7），其余 87 个缺失。

### 10.3 三条通路（对应我们踩过的坑）

1. **命令**：`os/linux(ioctl)` → `nic` → `wlan_lib` 组 `WIFI_CMD`（Port1/Queue0）→ hif → 固件；
2. **数据 TX**：`os/linux(ndis)` → `nic(nicTx)` → 每 AC 一个 TX port → hif → 固件；
3. **数据 RX**：固件 → hif → **`nicRxProcessDataPacket`（`nic_rx.c`，缺）** → `os/linux(kalProcessRxPacket)` → 内核。

### 10.4 结论

1. 包的设计是"完整驱动 + 固件 + 配置 + 文档"，但裁剪后只剩 **HAL + 通用层**；
2. 这恰好是**能读懂协议、但无法编译**的最小集合 —— 对逆向有用，对运行没用；
3. **缺的 87 个对象里正好包含 `nic_rx.c`（数据帧上送）**，而实测结论就是"关联后固件零交付"；
4. **BT 驱动是完整的**（7587 行 / 308 个函数，含 `btmtk_usb_bulk_in_complete` 这类 RX 回调），
   可作为"MTK USB 设备如何收数据"的参考实现，但它是 BT 不是 WiFi；
5. 包原本就是为 **MStar 平台**适配的（`bt_driver/uboot/` 下有 `MStar/` 目录，与 `MTK/` 并列）。
