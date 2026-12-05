# eMMC 为什么慢：不是 DTB，是我们自己这层写路径（2026-12-05）

> 起因：用户注意到"这张卡以前没这么慢"，怀疑是开发过程中把 DTB 改坏了。
> 结论：**DTB 不是原因**（两份 DT 里都没有 eMMC 控制器节点）；卡本身也没问题；
> 慢的是**我们移植的 MMC 写路径**。

## 1. 对照实验：同一块卡，厂方内核 vs 我们

| 环境 | 操作 | 结果 |
|---|---|---|
| Android（厂方 4.9 + 厂方 DT）| 写 64 MiB 到 `/data` 并 `sync` | **1.72 s ≈ 37 MB/s** ✓ |
| 我们的 Debian（7.3 + 我们的 DT）| 读 16 MiB（`/dev/mmcblk0p8`）| **≈ 8.9 MB/s** |
| 我们的 Debian | 写 16 MiB + `conv=fsync` | **≈ 96–112 s ≈ 150 kB/s**，再测时**整个 ssh 会话直接掉** ✗ |
| 我们的 Debian | 写 16 MiB `oflag=direct` | **直接挂住** ✗ |

⟹ **读还行、写极慢且会卡死**。写 16 MB 要 100 s，是整个迭代变慢的根因（每轮烧 boot 槽都是 2 分钟起步）。

## 2. DTB 可以排除：两份都没有 eMMC 节点

* 厂方 DTB 来源：设备自己的 dtb 分区 dump —— `~/coding/m7642-build/backups/dtb.img`（1 MiB，
  正好是 `bootcmd` 里 `mmc read.p 0x23000000 dtb 0x00100000` 那份）。
  （`backups/fix/V8-T652T03-LF1V147.bin` 那个 2.9 GB 刷机包是 MStar USB 升级包
  `#----- USB Upgrade Bin`，里面分区的提取要走它的脚本+CRC 格式；有设备自己的 dump 就不必解包了。）
* `dtc -I dtb -O dts` 后：厂方 **321 个节点**，我们 **35 个**；
  两边都**没有** mmc/eMMC 控制器节点（厂方只有 `Mstar-STR/…/mmcblk` 这种 suspend 策略桩，
  以及 `mstar, sdio` 的 SDIO 桩）⟹ **MStar 的 eMMC 是硬编码的，不走 DT** ⟹ DTB 改不出这个症状 ✓

## 3. 那慢在哪：写路径（三处可疑，按可疑程度）

1. **cache 维护的移植**：我们的 `eMMC_platform.c` 把厂方的
   `Chip_Clean_Cache_Range_VA_PA(va,__pa(va),len)` 换成了
   `dcache_clean_poc(va, va+len)`。厂方那个函数是按 **PA** 刷的（包含 `__pa`），
   主线这两个是按 **VA** 刷的；如果 DMA 目标在 highmem/线性映射之外，或者描述符本身没刷到，
   **写**就会表现成"很慢/卡死"，而**读**不受影响 —— 和实测一模一样 ✓
2. **DMA 方向**：`eMMC_platform.c` 里 RX/TX 的 DMA 描述符设置只对读路径验证过。
3. **CMD25 多块写**：`notes/09-pitfalls` 提过 CMD25 是这台机器上唯一的"布防点"，
   厂方在这里有额外的等待/重试；我们的超时值可能太短，靠重试把速度拖死。

## 4. 下一步（不需要板子也能先做两条）

1. 静态对比 `Chip_Clean_Cache_Range_VA_PA` 的厂方实现（在厂方 tree 的 `arch/arm64` 里）
   与我们替换后的语义，确认是不是漏了 PA 侧的操作；
2. 把 `CONFIG_M7642_PAD_SWITCH_MIN` / `CONFIG_M7642_HAL_MIN` 两条"跳过厂方 PLL/pad 写"的开关
   查清（base003 里**都是关的**，也就是说厂方的 M7322 PLL/chiptop 值在跑 —— 这也可能只是"能跑但慢"）；
3. 上机验证：写 16 MB 计时（`conv=fsync`），目标 < 2 s（≈ 厂方的 37 MB/s 量级）。
   判据就一条：**同一操作从 100 s 掉到个位数秒**。

## 5. 根因（2026-12-05 20:2x 定位）：**是我们自己 bring-up 时留的四个开关**

`drivers/mmc/host/mstar-mci/eMMC_linux.h`，`#if defined(CONFIG_ARM64)` 那一段（原文注释写着
"speed modes are off for the first bring-up … 只要能认卡、能读分区表就够了"）：

```c
#define ENABLE_FCIE_ADMA                0   /* ADMA 关：2026-12-01 开它写过一次 32 MiB 直接把板子写死 */
#define ENABLE_eMMC_ATOP                0   /* DDR52 关 */
#define ENABLE_eMMC_HS200               0
#define ENABLE_eMMC_HS400               0
#define ENBBLE_eMMC_HS400_5_1           0
```

外加：

```c
#define ENABLE_eMMC_INTERRUPT_MODE      0   /* 不用中断，靠轮询 */
#define ENABLE_FCIE_HW_BUSY_CHECK       1   /* 轮询 DAT0 等 busy */
```

⟹ 跑的是 **default + legacy high speed（≈25 MHz）、无 DMA、轮询等 busy** 的 bring-up 配置。
这也解释了为什么"读 8.9 MB/s、写 150 kB/s"这么不对称：写要等擦除/编程 busy，最长的那一段
全靠 CPU 轮询，而板子上还有别的东西在抢 CPU（见 §6）。

## 6. 第二个加重因素：板子当时 **load average = 16**

2026-12-05 20:5x 实测：`/proc/loadavg` = `16.00 15.99 14.69`，`top` 都跑不出来
（ssh 能连上、命令不返回）。轮询式驱动在这种负载下延迟被放大几十倍
⟹ 慢的读数有一部分是**当时那台机器自己没空**，不全是总线速率。

谁在烧 CPU：`mt76` 的固件下载/`mcu` 重试循环（dmesg 里成片的 `mcu cmd 0xee` 超时）。

## 7. 已经做的改动（未验证，等一次干净的上机）

`ENABLE_eMMC_ATOP` 0 → 1（只翻这一个开关），走 recovery 路上机验证。
判据：**16 MiB `conv=fsync` 写从 ~100 s 掉到个位数秒**。

如果 DDR52 有效，下一步再按同样方式单独试 **HS200**（更快），ADMA 最后再说
（它当年的失败是 32 MiB 单请求，跟 max_segs=1 的 overrun 有关，不是 DDR52 的前提）。

## 8. DDR52 单独打开：**启动直接挂住**（2026-12-05 21:0x，实测）

只把 `ENABLE_eMMC_ATOP` 0 → 1（ADMA 仍关），走 recovery 路上机：
**屏幕是"半 logo + 半雪花"，没有 ssh、没有 adb** ⟹ 内核在 eMMC 初始化阶段就挂了；
mboot 握手超时后收电。改动已 revert（`aba1d6900`），树重新等于 base003。

这跟 `eMMC_linux.h` 里那句原注一致：
> ATOP / HS200 / HS400 each pull in their own eMMC_PLL + DLL tuning,
> and none of that has been validated on this board yet.

而真正在跑 M7322 那套 PLL/pad 值是**不能直接搬到 M7642** 的
（同文件另一处的注释："running them here locks the controller up"）。

## 9. ⟹ 正确的修法：**把 mboot 留在寄存器里的 eMMC 时钟/调优值读出来用**

这条最有希望，理由很硬：**mboot 自己在用高速模式读这块 eMMC**
（`mmc read.p 0x25000000 boot 0x2000000` 读 32 MB 是一瞬间的事），
它必然已经把 eMMC PLL / pad / RX-DLL 调到工作值。

所以在 Debian 起来后（**用户态读是安全的**，已经做过几十次）：

1. 读 eMMC PLL 块（`reg_emmcpll_0x09/0x1a/0x1c/0x20/0x63/0x68` 那一组，M7642 的实际基址要定）
   和 chiptop 的 pad 配置，**记录 mboot 留下的值**；
2. 把这组值当成 DDR52/HS 路径里的"厂商已验证配置"，替换掉 M7322 的常量；
3. 判据不变：16 MiB `conv=fsync` 写从 ~100 s 掉到个位数秒。

## 10. 另一个必须一起解决的加重项：板子自己 load 16

`mt76` 的固件下载/`mcu` 重试循环在这台机器上会持续烧 CPU（实测 `loadavg 16.00`，
`top` 都跑不出来）。而我们的 MMC 驱动是**轮询**等 busy（`ENABLE_eMMC_INTERRUPT_MODE 0`），
这种负载会把每次 busy 等待拉长几十倍 ⟹ **测速前必须先让板子空下来**
（最简单：做 eMMC 实验的那一版镜像不加载 mt76）。

## 11. 2026-12-05 21:0x–21:5x：真实数字与四个实验

### 11.1 先把"150 kB/s"这个假象拆掉

板子空闲（`loadavg 0.5`）时，同一份 legacy 配置：

| 操作 | 结果 |
|---|---|
| 写 16 MiB `conv=fsync` | **8.4 s ≈ 2.0 MB/s** |
| 读 16 MiB `iflag=direct` | **2.6 s ≈ 6.4 MB/s** |

⟹ 之前那个 150 kB/s 是 **`loadavg 16`（mt76 重试）+ 并发 I/O** 的合成结果，
**不是稳态**。真实基线是 写 2 MB/s / 读 6.4 MB/s。

### 11.2 真正治住"写一次就整机卡死"的修复（已合入）

`eMMC_hal_v5.c` 的轮询等待 `eMMC_FCIE_PollingEvents()` 是纯忙等；
这台机器 `maxcpus=1`，所以一次 eMMC 写会把**唯一那颗 CPU** 占住，
ssh 在整个写期间都没有响应（实测连续两次断线）。

修法：循环里每 64 次 `cond_resched()`（原子上下文里它是 no-op，probe 期调用也安全）。
**效果**：连续两次 16 MiB `conv=fsync` 各 8.8 s 都成功、会话全程存活 ✓

### 11.3 四个"提速"实验，全部失败或无效（都试过了，别再重复）

| 实验 | 结果 |
|---|---|
| `ENABLE_eMMC_ATOP=1`（DDR52，M7322 编码）| ✗ 启动挂在 eMMC init（"半 logo + 雪花"、无网络）|
| `MACRO_VENDOR=y` + DDR52（厂方 FCIE 编码 0x1100）| ✗ 仍挂 |
| `PAD_SWITCH_MIN=y` + `MACRO_VENDOR` + DDR52（不碰 PLL）| ✗ 仍挂 |
| `KEEP_BOOT_CLOCK=y`（沿用 mboot 时钟，只保 300 kHz）| ✗ 能启动，但写卡死、`loadavg 6.8`（时钟快过时序）|

外加一条静态结论：`eMMC_BURST_LEN_AUTOCFG = 0`，所以写路径本来就是**一整条 CMD25**，
"突发长度太小"这个猜想不成立（加下限的改动已 revert）。

### 11.4 DDR52 为什么过不去（精确原因）

`eMMC_hal_speed.c:592`：DDR 模式下走
```c
eMMC_clock_setting(gau8_eMMCPLLSel_52[0]);   /* eMMC_PLL_FLAG 路径 */
```
而 `eMMC_clock_setting()` 里带 `eMMC_PLL_FLAG` 的分支会调 `eMMC_pll_setting()`
—— **重新编程 eMMC PLL**，用的还是 M7322 的频率/分频常量。M7642 上这组值把控制器锁死。
legacy 模式走的是另一条（FCIE 时钟源 12/20/24/32/36/40/43.2/48 MHz），**完全不碰 PLL**，所以能跑。

### 11.5 要做到高速，还缺的只有一件事：**M7642 的 eMMC PLL 值**

三条路（按成本排）：

1. **从 mboot 的反汇编里把那组值抠出来**：mboot 自己读卡很快，必然配过 PLL；
   反汇编里 `0x1f247e00`（EMMC_PLL 基址）出现在轮询代码里，说明它确实动过这个块。
   需要找的是它**写**入的常量序列（不是轮询用的读）。
2. **让 Android 侧读出寄存器**：厂方内核跑在 HS 上，PLL 值就在寄存器里；
   但 Android 的 `/factory/su` 无 `CAP_DAC_OVERRIDE`、又不许 insmod ⟹ 需要别的通道
   （例如把 `mstar-intc` 移植过来后就能用中断模式，顺带解决"轮询"这条根本性设计问题）。
3. 移植 **`mstar,mst-intc`**（厂方私有中断控制器，树里有 binding），
   打开 `ENABLE_eMMC_INTERRUPT_MODE`（代码/IRQ 处理都已就位，只差 `E_IRQ_NFIE` 的 GIC 号）
   ⟹ 顺带解决轮询，但要写一个 irqchip 驱动。

### 11.6 当前可用的最好配置（就是 base003 + 一处 cond_resched）

* 写 ~2 MB/s、读 ~6.4 MB/s、**写不再卡死整机**
* 关键指标对比：boot 槽 16 MB 镜像的烧写从 **96 s** 降到 **≈ 8 s**
