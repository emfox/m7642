# RESTORE-SPEC.md —— 板子硬救：要写哪里、写什么、怎么验

> 状态：**引导器级损坏**（本人 2026-12-11 误操作所致）。
> 本文是给"任何能做扇区级写入的人/工具"的规格书：一个 4 MiB 镜像、写到一个偏移，即可恢复。

## 一、损坏机理（有源码依据，非推测）

启动链：**硅片 ROM → eMMC boot0 里的 `rom_emmc_boot.bin`（完好）→ 读 LBA1 分区表 → 装载 LBA0x1000 的 mboot**。

`rastack/web/mboot/sboot/src/MSDecompress.c`（ROM 段）：

```c
uart_putc('E');uart_putc('M');uart_putc('M');uart_putc('C');
for (u32_i = 0; u32_i <= EMMC_RESERVED_FOR_MAP_V2; u32_i++) { ... }   // 遍历 LBA1 起的表项
...
HANDLE_FAIL:
    uart_putc('_');'f','a','i','l';
    while (1);          // ← 无 USB 下载、无 SD 兜底、无重试，永久挂住
```

原厂自己的刷写流程 `sboot/boot_emmc.txt` 也印证了 mboot 的位置：

```
mmc write.boot 1 0x20400000 0 0x12800      # rom_emmc_boot.bin → eMMC boot 分区 1（未损坏）
mmc write      0x20500000 0x1000 0x200000  # mboot.bin → 用户区 LBA 0x1000(=4096) 起 2 MiB
```

⟹ 现场症状完全吻合：**屏黑、无背光、插 U 盘无任何反应**（"上电按住机身键进升级"的逻辑在 mboot 内部，
而 mboot 正是被清零的那 2 MiB）。

## 二、被损坏的范围

| LBA | 内容 | 状态 |
|---|---|---|
| 0 | `emmc_driver_desc_t`（magic 0x1630）| **零** |
| 1..26 | MStar 分区表（26 项）| **零** |
| 27..63 | 表项占位（magic 0x5840）| 零（本来就是零尺寸占位）|
| 64..4095 | 厂商裸头（2 MiB）| 零（原内容不可知，**无备份**）|
| 4096..8191 | **mboot 前 2 MiB（引导器本体）** | **零** |
| 8192 起 | p1 余下 3 MiB、p2 `MPOOL`(env)、以及全部分区内容 | **完好** |

> 好消息：mboot 从未运行，所以 `userdata`、`/boot/our.img`、p12 黑盒记录 **都还在**。

## 三、需要写的东西（一个文件，一次写入）

> **首选**：`m7642-build/recovery-bundle/head8MiB.img`（8 MiB，md5 `8aad87454e28bd100f36282429133323`）
> —— LBA0..63 分区表 + LBA64..4095 零 + **LBA4096..14335 完整 MBOOT 分区 5 MiB**（来自 2026-11-17 逐字节备份）。
> 比 4 MiB 版多还原了 p1 的后 3 MiB，一次写 8 MiB 即把 LBA0..14335 全部还原成已知良好状态。
> 详细清单见 [RESTORE-BUNDLE.md](RESTORE-BUNDLE.md)。

**次选（最小写入）：`m7642-build/rescue-table/head4MiB.img`**

| 属性 | 值 |
|---|---|
| 大小 | 4,194,304 字节（4 MiB = LBA 0..8191）|
| md5 | `da01d80ae232d5fe74979a2862c6fc5a` |
| crc32 | `5ce1d4e0` |
| 写入位置 | **eMMC 用户区，LBA 0（字节偏移 0）**，写作 4 MiB |

内容拼装（可按需分开写）：

| 段 | 来源文件 | 说明 |
|---|---|---|
| LBA 0..63（32 KiB）| `ptable64.img`（md5 `959e63e1f431170de16c673c8aac3d35`）| LBA0 = driver descriptor；LBA1..26 = 26 个真实分区；LBA27..63 = magic+0 |
| LBA 64..4095 | 全零 | 厂商裸头区（原始内容不可知）|
| LBA 4096..8191（2 MiB）| `mboot-2MiB.bin`（md5 `b719da705e5809fd42f1127f5df047ec`）| 取自 2026-11-17 的完整 p1 dump 的前 2 MiB，即原厂写进 LBA0x1000 的那份 |

自检（已跑过）：

```
LBA0   magic = 0x1630                     ✓
LBA1   magic = 0x5840, 首项 MBOOT 4096/10240 ✓
LBA4096 与 mboot-2MiB.bin 逐字节相同        ✓
LBA64..4095 全零                          ✓
```

## 四、恢复后怎么验收

1. 上电：应出现 TCL logo 与背光（mboot 开始跑）。
2. 正常启动进 Android（分区内容都在）。
3. 内核起来后 `cat /proc/partitions` 应看到 26 个分区。
4. 再用 `tools/host/boot-file.sh ts3` 回到我们的调试镜像，继续 FCIE 工作。

若第 1 步仍无显示：说明还有第二处问题（例如厂商裸头区原本有 mboot 需要的东西），
此时需要 UART（见 §五）看 ROM 段的实际输出。

## 五、可用的物理通道（按可行性）

| 通道 | 说明 | 需要 |
|---|---|---|
| ~~UART~~ | **已确认板上无 UART 接口**，本通道不可用。原文：项目文档 §08-3：`0x1F201300`、`reg-shift=3`、123 MHz、mboot 用 ttyS2。ROM 段会打印 `EMMC`，失败打印 `_fail`。MStar 硅片通常还有 UART 下载（Mboot ISP） | USB-TTL 适配器 + 主板 TX/RX/GND 焊点 |
| **外部 eMMC 编程** | 拆焊或用 eMMC 插座，直接写 §三 的 8 MiB（首选）| 编程器/转接座 |
| **TCL/方案商服务** | 他们的 ISP 工具正是做这件事，把 §三 的文件给他们 | 售后 |

## 六、教训（已写入账本）

1. **禁止对 `/dev/mmcblk0` 裸写**做任何吞吐测试；只写白名单分区。
2. 破坏发生后**第一动作是写回/保全可恢复状态**（我当时先断电"验证能否启动"，把缓存的分区几何也丢了）。
3. 评估损坏范围时**必须整段读**，不能靠 64 字节的采样下结论（我因此误判"p1 几乎空"）。
