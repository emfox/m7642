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
