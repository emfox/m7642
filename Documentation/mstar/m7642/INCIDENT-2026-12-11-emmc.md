# INCIDENT-2026-12-11-emmc.md —— 整盘写事故：MStar 分区表与 mboot 被清零

> **这条事故是 RULES.md 文首「第一要务」的出处。**
> 事故前/后的接力点见 [RESUME-2026-12-20.md](RESUME-2026-12-20.md)；
> 恢复现场全套物证见 `~/coding/m7642-build/20261220-分区表mboot复原-存证/`。

## 一、一句话

**2026-12-11，为测写吞吐执行了一条从偏移 0 写整盘 eMMC 的 `dd`：分区表 + mboot 前 2 MiB 被清零，
电视变砖；12-20 才恢复，用了近 10 天。** 具体命令：

```sh
dd if=/dev/zero of=/dev/mmcblk0 bs=1M count=4
```

## 二、打掉的是什么

这块板**没有 GPT/MBR**，分区表是 MStar 自有格式（`LBA0` descriptor + `LBA1..63` 各一个条目）。

| 区域 | 扇区 | 内容 | 事故后 |
|---|---|---|---|
| LBA 0 | 0 | `emmc_driver_desc_t`（magic `0x1630`） | 清零 |
| LBA 1..63 | 1..63 | 26 个分区条目（magic `0x5840`）+ 占位 | 清零 |
| LBA 64..4095 | 64..4095 | 厂商裸头 | 清零 |
| LBA 4096..8191 | 4096..8191 | **MBOOT 分区前 2 MiB = mboot 本体** | 清零 |
| LBA 8192 起 | 8192+ | p1 余下 3 MiB、p2 (`MPOOL`/env)、其余所有分区 | 未触碰 |
| eMMC boot0 / boot1 | — | `rom_emmc_boot.bin` | **未触碰，完好** |

**为什么是恶性故障**：升级模式（按住机身电源键 → U 盘强升）的判定逻辑在 **mboot 内部**
（`get_boot_mode_from_keypad` / `MsBoot.c`）。mboot 没了 ⟹ U 盘救援也失效。
现场症状：黑屏、无背光、插 U 盘无反应，sboot 循环打印 `MBOOT part not found`。

## 三、当时为什么敢写（根因）

1. **写测试没有指定目标盘**：`of=` 直接给了整盘 `/dev/mmcblk0`，起始偏移 0。
   没有白名单分区、没有备份、没有先算"写坏它会丢什么"。
2. **时机太早**：FCIE 读通路刚刚"成功过一次"（`/proc/partitions` 只列出 `p1..p5`，还不稳定），
   读都还没稳定就跳去测**写吞吐**，而且测试直接落在整盘上。
   （当时分区节点只到 `p5`；不管动机如何，正确做法是先让分区节点齐全、选定白名单 scratch 分区。）
3. **老经验被当成了安全保证**：RULES §5 曾说"整盘 `/dev/block/mmcblk0` 写静默无效"。
   那只在 2026-11 那条 Android 路径上成立；在我们自己的 FCIE 内核里，**整盘写完全生效**。
4. **事故后的第二、第三个错误**（不是事故本身，但加大了恢复代价）：
   - 发现后**先断电想验证启动**，而不是趁系统还在跑把缓存里的分区几何先写回 ⟹ 缓存消失，
     只能按文档重建；
   - 第一次损失评估只读了 64 字节，得出"p1 前 2 MiB 只有 17 个非零字节、损失不大"的错误结论。
     实际那 2 MiB 有 **1,829,067 个非零字节**——就是 mboot 本体。

## 四、处置与恢复（12-11 → 12-20，摘录）

| 时间 | 事件 |
|---|---|
| 12-11 | 事故。按 `notes/confirmed-facts.md` 的 26 项几何重建分区表（`ptable.img` / `ptable64.img`）；U 盘救援无效（mboot 已毁）；随后确认 mboot 本体被清零 |
| 12-11 ~ 12-19 | 各种尝试：UART/USB、FT232H 重放、ISP 工具逆向、loader 采购、XIU/DBBus 等 |
| 12-20 14:21 | ¥105 烧录器（`0403:6010` "Mstar USB Debug Tool"）+ **官方 ISP Utility V5.1.2（XP VM）** 走 eISP By SRAM，写重建版 `ptable64.img` → Success |
| 12-20 14:36 | 写 `mboot-part-full.bin`（5 MiB → LBA 0x1000）→ Success。随后 eISP 窗口关闭（`loader not acknowledged`） |
| 12-20 15:xx | 尝试用 FT232H 重放写原版风格 `ptable_orig_full.img`；**19:37 读回电视上的表仍是错的**，这次写入未生效 |
| 12-20 19:2x | U 盘包写回 Android；用我们的 `oracle2`（`base005-ns` + MCI）起 ssh，发现**电视上的分区表 mtime 还是错的**（MBOOT 3 MiB/MPOOL 2 MiB，原版是 5 MiB/3 MiB） |
| 12-20 19:38 | 在 ssh shell 里把 `ptable_orig_full.img` `dd` 回 `/dev/mmcblk0` LBA0–63（`bs=512 count=64 conv=fsync`），回读 md5 一致 |
| 12-20 19:50 | 重启：**屏幕正常显示、原厂 Android 正常启动**。恢复完成 |

**关键可复用事实**（详见 `RECOVERY-WEB.md` 与存证 README）：

- **mboot 的 eISP loader（By SRAM）只在 mboot 起不来时可用**；一旦 mboot 能跑，sboot 找到 MBOOT，
  8051 不再处于 ISP 状态（`loader not acknowledged`，0x10A6 ≠ 0x32）。这是"一次性窗口"。
- **分区表不是出厂固化的**：MStar 整机升级脚本自己 `mmc rmgpt` + `mmc create` 建表。
  只要 mboot 能跑，就可以用升级脚本重建分区表——但最终仍要写回原版表，显示才正常。
- 写回后**必须回读 md5**；**原版 ptable 的 md5 是 `b132d82209bd6da813e68e3c9377b009`**。
- 恢复后 `env` 里仍是文档值 `recoverycmd`，`UARTOnOff` 被改成 `on`（12-20 19:39 写的两份槽）。

## 五、现在必须遵守的写盘纪律

> 与 RULES 文首「第一要务」同文；这里给的是 checklist。

**写之前逐条念：**

1. **`of=` 是分区还是整盘？** 不是 `/dev/block/by-name/<分区>` / `/dev/mmcblk0pN` 就**停下**。
2. **起始偏移 + 长度**是否落在目标分区内？换算成字节核对一遍；`of=/dev/mmcblk0` + `seek=0` 一律不执行。
3. **备份了吗？md5 记了吗？** 写坏会丢什么？能不能原样恢复？
4. **回读怎么验？** 写完必须回读比对（至少 md5），不能只看 `dd` 的退出码。
5. **这是测试还是正式动作？** 测试只许在**白名单 scratch 分区**（默认 `cache`/p17）上做；
   只看到部分分区节点（如 `p1..p5`）时，**不许退而求其次写整盘**。
6. **整盘裸偏移只有两处文档化例外**：env（`MPOOL`，`seek=736/752` @4 KiB，
   即 `+0x2E0000/+0x2F0000`）与恢复流程里的 LBA0..63 分区表。两者都要先备份、先记 md5。

**真写坏了：第一动作不是断电。** 先趁系统还在跑把分区表/几何/缓存内容落盘（能写回就先写回），
再谈验证；一断电缓存就没了（这次因此从"可以写回"变成"只能重建"）。

## 六、只读物证（救生舱）

| 物件 | 路径 | md5 |
|---|---|---|
| 原版分区表 32 KiB（LBA0..63） | `m7642-build/20261220-分区表mboot复原-存证/data/ptable_orig_full.img` | `b132d82209bd6da813e68e3c9377b009` |
| mboot 整分区 5 MiB | `.../data/mboot-part-full.bin` | `2db7eb81c0209e18a1b5d15a79bb2cf9` |
| mboot 前 2 MiB | `m7642-build/rescue-table/mboot-2MiB.bin` | — |
| env 备份（事故前） | `m7642-build/logs/boot-file/primary.bin` | `84933171c3a275002d5ae01b65662ef8` |
| 事故时电视上的错表（存档） | `.../logs/tv_ptable_current.img` | `914cf495aa96cc9ba6dfbff7be72f4a2` |

**这些都只读**。恢复/取证时先拷一份再用，别在上面做实验。
