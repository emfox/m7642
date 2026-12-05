# eMMC 高速化补丁包（4 条，基于 `d6e45d3a8`）

把 M7642 的 eMMC 从"能认卡、能读分区表"的 bring-up 配置，做到**与厂方内核同级的吞吐**：

| 项 | 起点 | 现在 |
|---|---|---|
| 写 16 MiB `conv=fsync` | ~96 s（≈150 kB/s） | **0.459 s（36.5 MB/s）** |
| 厂方 Android 同卡同向 | 37 MB/s | 基本持平 ✓ |
| 读 64 MiB | — | 12.7–12.8 MB/s |
| 完整性 / 断电持久性 | — | md5 一致（含断电重启）✓ |

并且 **总线上真的跑在 52 MHz / 8-bit / mmc high-speed**
（`/sys/kernel/debug/mmc0/ios` 可证）。

## 怎么用

```sh
cd <linux 树>
git checkout -b emmc-speed d6e45d3a8     # 本仓 linux-git 上的基点
git am /path/to/patches/emmc-speed/*.patch
```

四条都只动 `drivers/mmc/host/mstar-mci/`，**没有新增任何 `CONFIG_M7642_*` 开关**，
也没有写死的板级常量 —— 目标是把这套驱动整理成可以往上推的形态。

| # | 补丁 | 作用 |
|---|---|---|
| 0001 | `yield between polls instead of hogging the CPU` | 轮询等待里 `cond_resched()`。这台机器 `maxcpus=1`，忙等会让"一次 eMMC 写"冻结整机（实测 ssh 断线） |
| 0002 | `take block size and block count from the request` | 原来按 `len >> 9` 算块数、块大小固定 512。CMD6 的 SWITCH 只回 **64 字节**一个块 ⟹ 块数算成 **0** ⟹ 命令永不完成（这正是厂方当年把所有 CMD6 相关优化关掉的原因） |
| 0003 | `drop the blind 20 ms grace period after a write` | 每个写请求末尾的 `msleep(20)` 是纯损失：下一条命令前的 DAT0 等待才是真正的握手。64 KiB 请求时它占掉一半以上的时间 |
| 0004 | `program the bus clock from ios->clock` | **吞吐的关键**：驱动从不理会 `ios->clock`，固定用 200 MHz eMMC PLL 源。改成把请求速率映射到 FCIE 时钟发生器（300 kHz…48 MHz，不碰 PLL）⟹ 写 10.5 → 36 MB/s |

## 验证方法（可复现）

```sh
# 1) 总线状态（标准 debugfs，不需要任何私有代码）
mount -t debugfs none /sys/kernel/debug
cat /sys/kernel/debug/mmc0/ios      # expect: 52 MHz, bus width 8, mmc high-speed

# 2) 吞吐
time dd if=/dev/zero of=/var/tmp/a.bin bs=1M count=16 conv=fsync
time dd if=/dev/mmcblk0p26 of=/dev/null bs=1M count=64 iflag=direct

# 3) 完整性（页缓存丢弃后仍一致）
dd if=/dev/urandom of=/var/tmp/q.bin bs=1M count=32; sync
md5sum /var/tmp/q.bin; echo 3 > /proc/sys/vm/drop_caches; md5sum /var/tmp/q.bin

# 4) 断电持久性：写文件 → 真断电 → 读回 md5 一致
```

⚠ **必须冷启动**：热重启后控制器会保留上一次的时钟设置（曾观察到 300 kHz 残留导致 276 kB/s），
速率实验请真断电。

## 已知限制（下一步，不属于这四条）

* 读（12.8 MB/s）仍低于写（36 MB/s），DMA/轮询路径还有空间；
* 没有进入 **DDR52 / HS200**：需要 M7642 自己的 eMMC PLL/timing 值
  （见 `Documentation/mstar/m7642/notes/emmc-speed.md` §11.5 的三条路线）；
* 多段请求（`max_segs > 1`）与描述符（ADMA）路径仍不可用，试过会挂（§25）。

## 完整记录

`Documentation/mstar/m7642/notes/emmc-speed.md`（§11–§33）：每一步的实测数字、
失败尝试（DDR52 三种组合、沿用 mboot 时钟、ADMA、多段、段大小上限）、以及两个坑
（`LOG_BUF_SHIFT=19` 会让镜像起不来；这版内核没有 `ext_csd` sysfs 属性）。
