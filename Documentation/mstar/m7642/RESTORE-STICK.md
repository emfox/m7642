# 恢复盘用法（分区表被擦后的唯一入口）

## 盘上放什么
FAT32 U 盘**根目录**，两个文件（内容相同，mboot 用 prefix+postfix 找包，只放一个会被忽略）：
- `V8-T652T03-LF1V147.bin`
- `MstarUpgrade.bin`

## 操作
1. 拔电源，等 10 秒；
2. **按住机身电源键**（不是遥控器）不放；
3. 插电，继续按住 **10–15 秒**，屏幕出现进度条后松手；
4. 升级结束自动重启。

## 这个包做什么
只做一件事：把 **LBA 0..63** 写回（MStar 分区表 + LBA0 的 driver descriptor）。
脚本：
```
mmc rescan
filepartload 0x55000000 $(UpgradeImage) 0x4000 0x8000
mmc write 0x55000000 0 0x8000
setenv MstarUpgrade_complete 1
```
- LBA0 = `emmc_driver_desc_t`（magic 0x1630, blk_size 512, blk_count 61071360, version 0x2000, drvr_cnt 63）
- LBA1..26 = 26 个真实分区（magic 0x5840, +0x08 start, +0x0c size, +0x10 name[32]）
- LBA27..63 = magic + 零（mboot 的 `test_part_emmc` 要求 63 项都有 magic）

自检：`test_part_emmc` 逻辑 PASS；26 项与 `PARTITIONS-BACKUP.txt` 逐项一致；footer CRC/magic 复核通过。

## 注意
- 项目实测：升级流程会**由 mboot 自己格式化 /data**，所以 userdata 里的 `/boot/our.img` 与 p12 黑盒记录会丢（镜像可重建）。
- 数据区从 LBA8192 起未被破坏，理论上升级后分区内容仍在。
