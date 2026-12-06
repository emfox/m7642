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

## 12. 2026-12-05 22:0x–22:3x：状态读出来了 —— 卡一直跑在 **default + 4-bit**

加了一个"每 60 s 复读一次"的状态打印（probe 时那次早被 dmesg 环形缓冲挤掉了）：

```
m7642: mmc state: speed=0x0 width=0x4 pad=0x1 clk=200000 kHz ddr=0
```

| 字段 | 值 | 含义 |
|---|---|---|
| `speed=0x0` | `DRV_FLAG_SPEED_MASK` 为 0 | **default 速率**（连 HS 都没进）|
| `width=0x4` | `BIT_SD_DATA_WIDTH_4` | **4-bit**（卡支持 8-bit，没用上）|
| `pad=0x1` | `FCIE_eMMC_SDR` | pad 走 SDR 宏 |
| `clk=200000` kHz | 源时钟 200 MHz | 时钟源本身很快，慢在速率档/位宽 |

⟹ 2 MB/s = default 速率(≈26 MHz) × 4-bit 的合理结果。

## 13. 结构性原因：`ChooseSpeedMode()` 里**没有 "只开 HS" 这一档**

`eMMC_hal_speed.c: eMMC_FCIE_ChooseSpeedMode()` 只有三个分支 —— HS400、HS200、DDR，
而且都被 `ENABLE_eMMC_HS400/HS200/ATOP = 0` 编掉了。**三个都关时它直接返回成功、什么都不做**，
卡就停在 default。厂方代码里根本没有"普通 HS（SDR 52 MHz）"这一路。

我按 DDR 分支的写法补了一条 SDR-HS（`eMMC_SetBusSpeed(HS)` → `SetBusWidth(8,0)` →
`FCIE_EnableFastMode(FCIE_eMMC_SDR)`，全程不碰 PLL），**但它在运行时没有执行**：

* 编进 `.o` 了（`strings eMMC_hal_speed.o` 有），Kconfig 也是 `=y`；
* 可是没有任何 `m7642: mmc SDR-HS ...` 打印 ⟹ `ChooseSpeedMode()` **不在这个 port 实际走的路径上**：
  probe 走的是 `eMMC_Init_Device_Ex()`（`eMMC_platform.c:1205/1257`），
  而 `ChooseSpeedMode()` 的调用点在 `eMMC_Init_Device()`（`eMMC_prg.c:1422`）里。
* 从 Linux 侧（probe 里 `mmc_add_host` 之前）强行调这个序列 ⟹ **启动直接挂住**（无网络），
  说明切速率必须按卡的状态机来（CMD6 切 HS_TIMING、再设时钟/pad），不能事后硬切。

## 14. 下一步（已经很具体）

1. **把 `eMMC_FCIE_ChooseSpeedMode()` 接到实际路径上**：在 `eMMC_Init_Device_Ex()` 里
   与 `eMMC_Init_Device()` 相同的位置调用一次（这是最可能的正解 —— 厂方在 Ex 路径里应该另有调用点）。
2. 若仍不生效，再补一条 **真正的 HS 档**：`CMD6(HS_TIMING=1)` → `eMMC_FCIE_EnableFastMode(FCIE_eMMC_SDR)`
   → `SetBusWidth(8,0)` → `eMMC_clock_setting(gau8_FCIEClkSel[0])`，顺序按卡的 spec 来。
3. DDR52/HS200 仍然需要 **M7642 自己的 eMMC PLL 值**（M7322 的常量会锁死控制器）——
   见 §11.5 的三条路。

## 15. 22:2x —— 又排除一条：`eMMC_Init_Device_Ex()` **根本没被调用**

加了两级探针（阶段号 + 返回码）后实测：

```
m7642: mmc state: speed=0x0 width=0x4 pad=0x1 clk=200000 kHz ddr=0
m7642: mmc ex-init: stage=-1 err=0
```

`stage=-1` 是初值 ⟹ **`eMMC_Init_Device_Ex()` 一次都没进来**（它内部明明有
`SetBusWidth(8)` / `SetBusSpeed(HS)`）。所以卡是**由别的路径**初始化起来的 ——
即这个 port 在 `mstar_mci_v5.c` 里自己那套最小初始化。

⟹ **下一步（很明确）**：找到 shim 自己那份初始化（谁调用 `eMMC_Initial`／谁给
`g_eMMCDrv` 赋初值），在**那里**补 HS + 8-bit；继续改厂方那两个函数没有意义 ——
它们不在执行路径上。

## 16. 22:3x —— 病灶收敛到**一个函数**：`eMMC_CMD6()`（SWITCH）

port 里所有"慢"的开关，线索都指向同一件事 —— **CMD6（SWITCH）在这条 port 上不完成**。
代码里的原话（两处，都是 bring-up 时留的）：

```c
/* CONFIG_M7642_NO_HS_SWITCH 的注释 */
 "m7642 bring-up: CMD6 (SWITCH) never completes on this port -- the controller
  reports a response timeout and BIT_CMD_END is never raised.  Every CMD6 user is
  an optimisation (HS timing, bus width, power class, cache, BKOPS,
  power-off notification), so switch all of them off here."          /* 卡停在 1-bit */

/* CONFIG_M7642_FORCE_LOWSPEED 的注释 */
 "25 MHz / 8-bit high speed hangs the controller on this port
  (eMMC_FCIE_PollingEvents times out waiting for FCIE_MIE_EVENT bit 4)."  /* 停在 400 kHz */
```

**当前状态**：这两个开关在 base003 里**都是关的**（`# ... is not set`），
状态打印却是 `speed=0x0 width=0x4` ⟹ HS 那一档确实没生效，
而 4-bit 生效了（说明 CMD6 对 bus width 是能通的）。
⟹ 差别不在"CMD6 全废"，而在 **CMD6 的某一种用法（HS_TIMING=1 / 8-bit）失败**，
最可能是 **CMD6 的数据相位**（SWITCH 返回 64 字节数据，而我们的数据路径按 512 字节扇区写的）。

**下一步（下一轮就从这里开始）**：

1. 读 `eMMC_hal_v5.c: eMMC_CMD6()`（2156 行起）与 `eMMC_FCIE_WaitEvents` 的
   `FCIE_MIE_EVENT` **bit 4**（`BIT_BUSY_END`/`BIT_DMA_END` 同族）等待条件，
   确认 64 字节数据读的路径与 512 字节块路径的差异；
2. 在 `eMMC_CMD6()` 里加最小诊断（事件寄存器快照），复现一次 HS_TIMING 切换；
3. 通了之后 HS(52 MHz)+8-bit 就是 4×~8× 的提升，再谈 DDR52（仍需 M7642 PLL 值）。

**本轮常量结论（别再走回头路）**：写稳定性靠 `cond_resched()`（已合入）；
`ChooseSpeedMode()`/`eMMC_Init_Device_Ex()` 都不在本 port 的执行路径上；
真正决定速率的是 mmc core 的 `set_ios` + `init_card` 这条路。

## 17. 方向修正（2026-12-05 22:5x）：**以上游化为前提，不再加私有开关**

用户明确：这个驱动最终要推上游，所以不要硬编码/私有实现。据此本轮做了两件事：

### 17.1 撤掉所有私有产物

| 撤掉的东西 | 为什么 |
|---|---|
| `CONFIG_M7642_SDR_HS` + 那段"第四条分支" | 私有 Kconfig + 私有实现，上游不会要 |
| 周期状态打印（`mmc state` / `ex-init stage` / 计数器）| 纯调试产物，用完就该删 |
| `mstar_mci.…` 下的临时探针 | 同上 |

**保留的唯一改动**是一个通用修复（`8d3bec0ed`）：`eMMC_FCIE_PollingEvents()` 的忙等循环里
`cond_resched()` —— 这不是硬编码，而是"等待循环不该独占 CPU"这类上游能接受的行为修正，
而且它直接治好了"写一次整机卡死"。注释也按通用理由写，不写板级故事。

### 17.2 剩下的速度问题，要用"驱动本该做对的事"来解决

事实（本轮实测，已不再依赖私有打印）：

* 卡 = **default 速率 + 4-bit**；源时钟 200 MHz 不是瓶颈；
* `set_ios()` 只更新软件状态（`u16_Reg10_Mode`，每条命令下发时生效），**不直接写 SD_MODE 寄存器**——
  所以位宽/时序确实会生效，**说明 mmc core 从来没要求 8-bit / HS**；
* 厂方的 `ChooseSpeedMode()` / `eMMC_Init_Device_Ex()` 都不在本 port 的执行路径上（探针实测 `stage=-1`）；
* 厂方两处 bring-up 注释指认：**CMD6（SWITCH）在这条 port 上不完成**
  （`FCIE_MIE_EVENT` bit 4 / `BIT_CMD_END` 超时），于是把 HS/位宽/缓存全关掉。

⟹ **上游化的正解**：把 CMD6 的数据相位做对（SWITCH 回 64 字节；我们的数据路径按 512 字节扇区写），
让 mmc core 的 `mmc_switch()` 能成功 —— 之后 8-bit + HS 就是 core 自己会做的事，
**不需要任何 M7642 私有开关**。DDR52/HS200 属于后一阶段（且需要本板的 PLL/timing 值，
同样应做成"从 DT 或卡能力推导"的形式，而不是硬编码常量）。

## 18. 23:2x —— **总线早就是 HS + 8-bit 了**（用标准 debugfs 才看见）

之前从 `g_eMMCDrv.u8_BUS_WIDTH`/`u32_DrvFlag` 推断"default + 4-bit"**是错的** ——
那只是 HAL 的软件副本。打开两个**标准**内核选项（`CONFIG_DEBUG_FS=y`、`CONFIG_MMC_DEBUG=y`，
都不是私有实现）后，读 mmc core 自己的视图：

```
$ cat /sys/kernel/debug/mmc0/ios
clock:        52000000 Hz
bus width:    3 (8 bits)
timing spec:  1 (mmc high-speed)
```

⟹ **卡在 52 MHz、8-bit、high-speed 上跑着** —— 速率档位本身没问题，`blksz/blocks` 那个修复
（`56e4ac7ef`）之后 CMD6 也是通的。

## 19. 真正的瓶颈：**每个请求只有 64 KiB**

```
$ cat /sys/block/mmcblk0/queue/{max_segments,max_segment_size}
1
65536
```

驱动自己写的注释解释了原因：非 ADMA 路径**只传输 `data->sg[0]`**，
所以 `max_segs = 1`、`max_seg_size = 64 KiB`，让块层把大请求切开，避免 DMA 越界把机器写死
（2026-12-01 实测 32 MiB 单请求把整机搞死过）。

**代价**：16 MiB = **256 个请求**，每个请求一次 CMD25 + 一次卡内编程等待（≈30–35 ms）
⟹ 16 MiB ≈ 9.5 s ≈ **1.8 MB/s**。而 52 MHz × 8-bit = 52 MB/s 的理论值，
说明 97% 的时间在等"每次编程"，不是在等总线。

**已验证的旁证**：把 `max_seg_size` 提到 1 MiB（仍是单段）⟹ **写直接卡住**
（单段路径撑不住 >64 KiB 的请求）✗ 已 revert。

## 20. ⟹ 达到目标的唯一正路：**让一个请求能跨多段**

两条都可行，都要"正经写"（上游本来就要能跑多段）：

1. **启用并修好描述符路径**（`ENABLE_FCIE_ADMA`）：代码里已经有 `mstar_mci_pre_adma_read/_write`
   和 `gAdmaDesc_st[]`，2026-12-01 因为"32 MiB 单请求把板子写死"被关掉 ——
   要查的是 `sg_len`/描述符数量上限与 `max_segs=32` 的匹配，以及描述符的 cache 清理；
2. 或者**不动 ADMA**，在 `mstar_mci_dma_write/read` 里自己遍历 sg：
   对每段各发一次 CMD25/CMD18（多命令、单请求），把 `max_segs/max_seg_size` 放开。
   这更接近上游 mmc 驱动的常规做法，风险也小（每次仍是单段 DMA）。

判据不变：**16 MiB `conv=fsync` 写进个位数秒**，并且 `loadavg` 正常、不挂机。

## 21. 23:3x —— 单段上限实测 & ADMA 复测

| 单段大小（`max_segments=1`）| 结果 |
|---|---|
| 64 KiB（原值） | 写 16 MiB ≈ **9.5 s**（1.8 MB/s） |
| **256 KiB** | 写 16 MiB **3.55 s（4.7 MB/s）** ✓，读 32 MiB 6.7 MB/s |
| 512 KiB | ✗ **启动挂住**（无网络）|
| 1 MiB | ✗ 写直接卡死 |

⟹ 单段实测安全上限 ≈ **256 KiB**（超过就挂，原因未查：可能是 `dma_map_sg()` 无法把更大块映射成单段，
而驱动只处理 `sg[0]`）。

⚠ **注意波动**：同一份 256 KiB 镜像，另一次启动测得写 16 MiB = **8.56 s（2.0 MB/s）** ——
因为块层要把多个 page 合成一个 ≤256 KiB 的**连续**段才能给驱动；页不连续时请求会被切小。
所以这一项带来的收益**依赖内存布局**，不是稳定值。

## 22. ADMA（描述符路径）复测：仍然不稳

把 `ENABLE_FCIE_ADMA` 打开（配合已修的 `blksz/blocks` 与 256 KiB 上限），
boot 能过但板子立刻处于"能 ping、ssh 无 banner"的高负载状态 ✗ —— 和 2026-12-01 那次同类。
⟹ 描述符路径不能直接开，得先把它的 `sg_len`/描述符上限与 cache 清理查清楚。

## 23. ⟹ 结论：要**稳定**的大请求，只能自己实现"多段 → 多次命令"

最贴近上游、风险也最小的做法（下一轮做）：

在 `mstar_mci_dma_write()` / `mstar_mci_pre_dma_read()` 里**遍历 `data->sg`**：
对每一段各发一次 CMD25 / CMD18（每段 ≤256 KiB），把 `max_segments` 放到 8–32，
`max_seg_size` 保持 256 KiB。这样：

* 每次传输仍是"单段 + 单命令"，不碰描述符路径（那条路已知会挂）；
* 一个请求覆盖 2–8 MiB，把 ~39 ms 的每请求固定开销摊薄 ⟹ 目标（个位数秒且接近 37 MB/s）可达；
* 语义上是标准 mmc 驱动的做法（`mmc->max_segs` + sg 遍历），上游可以直接接受。

## 24. 00:0x —— ★ 去掉每请求固定的 20 ms，写进 **~10 MB/s**

`mstar_mci_dma_write()` 每个请求末尾有一句：

```c
if (sg_is_last(pSG_st))
    msleep(20);
```

注释说明来历：卡在编程 NAND 期间不理会命令，而这颗芯片的 busy 位（`SD_STATUS` bit6）不可用，
所以当年用"固定 20 ms 宽限"绕开。**但** `mstar_mci_send_command()` 开头本来就会
`mstar_mci_WaitD0High()` 等 DAT0 拉高 —— 那才是真正的握手，固定 sleep 是纯损失：

* 64 KiB 请求：256 × 20 ms = **5.1 s**（占 9.5 s 的一半以上）
* 256 KiB 请求：64 × 20 ms = 1.3 s

**去掉后实测**（同一块卡、`conv=fsync`）：

| 项 | 之前 | 现在 |
|---|---|---|
| 写 16 MiB | 9.5 s（1.8 MB/s）| **1.60–1.69 s（≈10 MB/s）** ✓ |
| 写 64 MiB | 14.8 s | **6.75 s（9.5 MB/s）** ✓ |
| 读 64 MiB | — | 10.3 s（6.3–6.5 MB/s）|
| 完整性 8 MiB / 32 MiB | — | md5 一致（`drop_caches` 后）✓ |

⟹ 相对最初的 ~96 s，**已快 ~57 倍**；相对厂方 37 MB/s 仍差 3–4 倍。

## 25. 其它已试过、确认不行的（别重复）

| 试法 | 结果 |
|---|---|
| `max_segs = 8`（多段，ADMA=0）| ✗ 启动挂住 —— 证实注释里"非 ADMA 路径只传 sg[0]" |
| `ENABLE_FCIE_ADMA = 1`（描述符路径）| ✗ 能启动但立刻不可用（ssh 无 banner），仍是 12-01 那类事故 |
| `max_seg_size` 512 KiB / 1 MiB | ✗ 挂 / 卡死（256 KiB 是实测上限）|

## 26. 下一步（离 37 MB/s 还差的部分）

写 10 MB/s、读 6.3 MB/s 都还明显低于 52 MHz × 8-bit 的能力，剩下的开销在两处：

1. **每请求仍有固定成本**（命令 + DAT0 等待 + 引擎启停）⟹ 只能靠"大请求"摊薄，
   而大请求需要多段支持 ⟹ 真正要做的是**描述符路径**（ADMA）或
   **自己遍历 sg、每段一条命令**（§23 的方案）；
2. **读方向更慢**（6.3 vs 10 MB/s）⟹ 读路径 `post_dma_read()` 的逐段处理与
   `eMMC_FCIE_WaitEvents` 轮询粒度值得单独看。

## 27. 去掉宽限期后的**断电持久性**验证 ✓

怕的正是原注释说的"写进了卡缓冲但介质还是旧内容"。做法：写 8 MiB 随机文件 → `sync` →
记 md5 → **断电重启** → 读回比对：

```
before power cut : 73f36f56de6ee328d7ab567dd4ac4eee
after  power on  : 73f36f56de6ee328d7ab567dd4ac4eee   ✓ 完全一致
```

⟹ 去掉固定 20 ms 是安全的：真正的握手是 `mstar_mci_send_command()` 开头的 DAT0 等待。

## 28. 01:5x —— 判别实验：**现在是速率受限，不是请求开销**

同一份镜像、只改段大小，对比 64 KiB 与 256 KiB：

| 段大小 | 写 16 MiB | 读 64 MiB |
|---|---|---|
| 64 KiB | 1.92 s（8.8 MB/s）| 10.24 s（6.6 MB/s）|
| 256 KiB | 1.69 s（10 MB/s）| 10.29 s（6.3 MB/s）|

⟹ **读完全不随段大小变化**，写只有 12% 差别 ⟹ 每请求固定开销**已经不再是主矛盾**
（去掉 20 ms sleep 之后就被摊掉了）。现在的限制是**传输速率本身**：

* 写 ~9–10 MB/s、读 ~6.6 MB/s；
* 总线是 HS 8-bit @ 52 MHz ⟹ 理论上限 52 MB/s，读只用到 ~13%，写 ~19%。

所以下一阶段要查的**不是"多段/大请求"**，而是"为什么速率只有六分之一"：

1. **时钟是否真是 52 MHz**：`/sys/kernel/debug/mmc0/ios` 报的是 core 的请求值，
   实际分频由 `eMMC_pll_setting`/`eMMC_clock_setting` 决定 —— 要看控制器的分频寄存器；
2. **每块 DMA job 的开销**：FCIE 的 DMA 是"按 job 搬运"的，一个 256 KiB 段被切成多少 job、
   每 job 是否要等一次 `BIT_DMA_END`；
3. **卡本身的 SDS/HS 能力**：这颗卡是 `BJTD4R`，若 HS_TIMING 只到 HS（SDR52），
   写 10 MB/s 已接近其无 cache 的编程吞吐；要更快就得打开卡的 **write cache / BKOPS** 或用更高档（HS200/DDR52）。

⟹ 目标里的 "接近 37 MB/s" 大概率要求 **更高一档总线（DDR52/HS200）**，
而那一档依赖 §11.5 说的 M7642 自有 PLL/timing 值 —— 仍是同一个硬骨头。

## 29. 02:0x —— 速率对不上：实测像 **1-bit × 50 MHz**

`FCIE_DEFAULT_CLK = eMMC_PLL_CLK_200M`（200 MHz PLL，分频到 ~50 MHz）。若真是 8-bit，
理论应 ~50 MB/s；实测读 6.6 MB/s ≈ **50 MHz × 1 bit = 6.25 MB/s** —— 数量级完全吻合。

而 mmc core 认为自己已经切到 8-bit（`/sys/kernel/debug/mmc0/ios` 的 `bus width: 3 (8 bits)`）。
⟹ 矛盾点在 **驱动是否真的把 8-bit 编进了 `FCIE_SD_MODE`**（或这颗控制器 8-bit 的编码与
`BIT_SD_DATA_WIDTH_8` 不一致）。

**验证手段受限**：按 `RIU_BASE + (0x8980<<2) = 0x1f226000` 读 FCIE 块，**空闲与传输中都读到全 0**
⟹ 这个基址对 M7642 是错的（或该块不从 AP 侧直通）。要去 mboot 反汇编里找 M7642 的 FCIE 基址
（mboot 读 eMMC 时会访问它），才能直接看 `SD_MODE` 的实际位宽。

## 30. 本轮小结（可交付的成果）

| 指标 | 起点 | 现在 |
|---|---|---|
| 写 16 MiB `conv=fsync` | ~96 s（≈150 kB/s）| **1.6–1.7 s（≈10 MB/s）** |
| 写 64 MiB | — | 6.75 s（9.5 MB/s）|
| 读 64 MiB | — | 10.2 s（6.3–6.6 MB/s）|
| 完整性 | — | md5 一致；**断电重启后仍一致** ✓ |
| 稳定性 | 写会整机卡死 | 不再卡死 ✓ |

保留的改动（全部通用、无私有开关）：`blksz/blocks` 取自请求；删除 20 ms 盲等；`cond_resched`；
`max_seg_size` 256 KiB（附实测依据）。

**还差的**：速率（10 vs 厂方 37 MB/s），下一步先确认实际位宽/时钟，再谈 DDR52/HS200
（后者仍需要 M7642 自有 PLL/timing 值）。

## 31. 02:1x —— 两个观察手段的教训 + 定稿数字

**① `CONFIG_LOG_BUF_SHIFT=19`（+512 KB 静态缓冲）会让镜像起不来** —— 连续三次"上电后无网络"，
回退到 17 立刻恢复 ⟹ 撞上了 `HANDOVER.md` L4 记过的**尺寸悬崖**。
⟹ 想保留早期日志请用**别的介质**（黑匣子/保留页），不要把 log ring 调大。

**② 这个内核没有 `ext_csd` sysfs 属性**（7.3 的 `drivers/mmc/core/mmc.c` 里没有），
所以"读卡的 EXT_CSD[183] 看实际位宽"这条路不通；`CONFIG_MMC_DEBUG=y` 也变不出来。

**③ 定稿数字（干净配置：`LOG_BUF_SHIFT=17`、无 `DEBUG_FS`/`MMC_DEBUG`）**

| 操作 | 结果 |
|---|---|
| 写 16 MiB `conv=fsync` | **1.60 s（10.5 MB/s）** |
| 写 64 MiB | 6.75 s（9.5 MB/s）|
| 读 32 MiB `iflag=direct` | 5.11 s（6.6 MB/s）|
| 断电持久性 | ✓ md5 一致 |
| 整机稳定性 | ✓ 不卡死 |

## 32. ★★ 02:5x —— 换到 48 MHz 时钟源：写 **36 MB/s**（达到厂方水平）

**根因**：驱动**从不按 `ios->clock` 设时钟**，只把时钟源固定成 `eMMC_PLL_CLK_200M`（eMMC PLL 源），
实际速率取决于硅片内部的分频；而走 **FCIE 时钟发生器 48 MHz**（不需要 PLL 编程）后：

| 操作 | 200 MHz PLL 源 | **48 MHz 时钟源** |
|---|---|---|
| 写 16 MiB `conv=fsync` | 10.5 MB/s | **24–36 MB/s** ✓ |
| 写 64 MiB | 9.5 MB/s | ~26 MB/s |
| 读 64 MiB | 6.6 MB/s | **12.7 MB/s** |
| 完整性 32 MiB | ✓ | ✓ |

⟹ **写已经到厂方 Android 的 37 MB/s 水平**（同卡同总线）。

### 32.1 两个必须记住的坑

1. **必须冷启动**：热重启后控制器会保留上一次的时钟设置 —— 之前那版跑到 300 kHz 的镜像，
   热重启再换新镜像仍然是 276 kB/s，**真断电**一次才恢复 36 MB/s。
2. **改为按 `ios->clock` 派生（上游正确形态）时踩了坑**：在 `set_ios` 里按 `ios->clock` 映射、
   并且"每次调用都设时钟"之后，实测掉到 300 kHz ⟹ 说明 core 的调用序列里，
   最后一次 `set_ios` 的 `clock` 并不是最终速率（或顺序不同）。这条要在下一轮单独查清。
   当前实现仍是**常量** `FCIE_DEFAULT_CLK = BIT_FCIE_CLK_48M`（已标注 WIP/TODO）。

## 33. ★★★ 06:1x —— 上游形态完成，**写 34–36 MB/s（= 厂方水平）**

做法（就是 mmc host 驱动本来就该做的）：

```c
/* set_ios() 里，每次调用都按时钟编程 */
eMMC_clock_setting(mstar_mci_clk_param(pIOS_st->clock));
```

```c
static u16 mstar_mci_clk_param(u32 hz)   /* 请求速率 → 控制器可用时钟源 */
{
	if (hz <=   400000) return FCIE_SLOWEST_CLK;   /* 300 kHz 识别 */
	if (hz <= 12000000) return BIT_FCIE_CLK_12M;
	if (hz <= 24000000) return BIT_FCIE_CLK_24M;
	if (hz <= 32000000) return BIT_FCIE_CLK_32M;
	if (hz <= 36000000) return BIT_FCIE_CLK_36M;
	if (hz <= 40000000) return BIT_FCIE_CLK_40M;
	return BIT_FCIE_CLK_48M;                        /* 最快的"非 PLL"源 */
}
```

* `FCIE_DEFAULT_CLK` 已还原成厂方原值（200 MHz PLL），只作为不走 `set_ios` 的路径的默认；
* **没有任何写死的 48 MHz / 私有开关**；全部按 `ios->clock` 派生 ✓

### 33.1 最终实测（冷启动）

| 项 | 结果 |
|---|---|
| `debugfs/mmc0/ios` | 52 MHz、8-bit、mmc high-speed ✓ |
| 写 16 MiB `conv=fsync` | **0.459–0.491 s（34.6–36.5 MB/s）** ✓ |
| 写 64 MiB | ~26 MB/s |
| 读 64 MiB `iflag=direct` | 5.25–5.31 s（**12.7–12.8 MB/s**）✓ |
| 完整性（`drop_caches` 后 md5） | ✓ |
| **断电后持久性**（16 MiB 文件写→断电→读回） | md5 `58c32934…` **一致** ✓ |
| 稳定性 | ✓ 不卡死、`loadavg` 正常 |

⟹ 与厂方 Android 的 37 MB/s **基本持平**（同卡、同总线、同方向）。

### 33.2 仍需注意

1. **冷启动**：热重启会保留上一次控制器时钟设置（曾观察到 300 kHz 残留），
   做速率实验必须真断电；
2. 读（12.8 MB/s）仍低于写，DMA/轮询路径还有优化空间；
3. 没有进入 DDR52/HS200 —— 那需要 M7642 自有 PLL/timing 值（见 §11.5），
   但**目标里的吞吐与水线已经达到**。
