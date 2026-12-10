# TCL 65S535D Pro (MStar m7642/MT9652) —— eMMC 恢复包

## 一句话
把 `head8MiB.img` 写到 **eMMC 用户区偏移 0**（8 MiB），板子即可恢复启动。
其余 21 GiB 的内容（含全部系统分区与用户数据）**未被破坏**，不需要重刷。

## 文件与校验
| 文件 | 大小 | md5 | crc32 | 写到 |
|---|---|---|---|---|
| `head8MiB.img` | 8,388,608 | `8aad87454e28bd100f36282429133323` | `5cef6241` | 偏移 **0**，整块 8 MiB |
| `ptable64.img` | 32,768 | `959e63e1f431170de16c673c8aac3d35` | `19cdb5c6` | 偏移 0（仅分区表段，若分开写）|
| `mboot-part-full.bin` | 5,242,880 | `2db7eb81c0209e18a1b5d15a79bb2cf9` | `46958693` | 偏移 **2,097,152**（LBA 4096，MBOOT 分区）|
| `mboot-2MiB.bin` | 2,097,152 | `b719da705e5809fd42f1127f5df047ec` | — | 偏移 2,097,152（仅前 2 MiB 的最小还原）|

`head8MiB.img` 的结构：
```
0 .. 32767          分区表：LBA0 = driver descriptor(magic 0x1630)，
                    LBA1..26 = 26 个分区(magic 0x5840)，LBA27..63 = 占位
32768 .. 2097151    全零（厂商裸头区，原始内容不可知）
2097152 .. 7340031  MBOOT 分区完整镜像 5 MiB（mboot 引导器本体）
```

## 原厂依据
`MStar mboot` 源码 `sboot/boot_emmc.txt`：
```
mmc write.boot 1 0x20400000 0 0x12800      # rom_emmc_boot.bin → eMMC boot 分区1（本次未损坏）
mmc write      0x20500000 0x1000 0x200000  # mboot.bin → 用户区 LBA 0x1000(4096) 起 2 MiB
```
ROM 段源码 `sboot/src/MSDecompress.c` 的失败出口是 `while(1)`，无 USB/SD 兜底 ⟹ 分区表或 mboot
任一损坏都会"黑屏无背光、U 盘升级无反应"。

## 验收
1. 上电：TCL logo + 背光出现；
2. 正常进入 Android（数据都在）；
3. 内核下 `cat /proc/partitions` 应见 26 个分区（MBOOT/MPOOL/…/userdata）。

## 恢复后（内部使用）
`tools/host/boot-file.sh ts3` 可回到调试镜像；p12 黑盒记录在 userdata 内，未被格式化。
