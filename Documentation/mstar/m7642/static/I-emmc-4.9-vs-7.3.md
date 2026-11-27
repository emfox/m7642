# eMMC：厂方 4.9 的代码 vs 7.3 该写成什么样（2026-11-27 22:5x）

> 目的：把"4.9 里怎么注册块设备"逐条搬到 7.3。结论先说：**这一步不需要补写，移植是逐字对应的**。
> 真正的问题在别处，见 §三。

## 一、4.9（厂方，有真实实现）：`drivers/mmc/card/block.c`

```c
2717:	md->disk = alloc_disk(perdev_minors);
2734:	md->disk->first_minor = devidx * perdev_minors;

2930: static int mmc_add_disk(struct mmc_blk_data *md)
2935:	device_add_disk(md->parent, md->disk);
```
即老的经典三步：`alloc_disk()` → 填 `first_minor` → `device_add_disk(parent, disk)`。

## 二、7.3（我们这棵树）：`drivers/mmc/core/block.c`

```c
2533:	md->disk = mmc_init_queue(&md->queue, card, features);   /* 内部 blk_mq_alloc_disk */
2546:	md->disk->major	= MMC_BLOCK_MAJOR;        /* 179 */
2547:	md->disk->minors = perdev_minors;
2548:	md->disk->first_minor = devidx * perdev_minors;
2550:	md->disk->private_data = md;              /* 注释明说：must be set before add_disk */
2583:	ret = add_disk_fwnode(md->parent, md->disk, mmc_disk_attr_groups, disk_fwnode);
```
`add_disk_fwnode()` 是**这棵树里真实的上游函数**（`block/genhd.c:588`，`EXPORT_SYMBOL_GPL`），
内部 = `__add_disk()`（`device_add` + 分配 devt + `blk_register_region`）+ `add_disk_final()`
（`bdev_add` + `disk_scan_partitions`）。

⟹ **对应关系一一对上**：`alloc_disk`→`blk_mq_alloc_disk`（在 `mmc_init_queue` 里）、
`device_add_disk`→`add_disk_fwnode`。**没有缺失的移植动作，也没有写错的地方。**

## 三、实测证实（镜像 `dbg4`，盒子 `RETURNED +20 s` / `RAN`）

在 `add_disk_fwnode()` 之后立刻打印：

```
mmcblk0      ret=0 major=179 first_minor=0  minors=8 cap=61071360 devt=179:0  reg=1 class=0xffffffc0803aff00
mmcblk0boot0 ret=0 major=179 first_minor=8  minors=8 cap=8192     devt=179:8  reg=1
mmcblk0boot1 ret=0 major=179 first_minor=16 minors=8 cap=8192     devt=179:16 reg=1
```

`reg=1` = `device_is_registered()` 为真；`class` 有效；devt 正是 `179:0`；容量 61,071,360 扇区 = 29.1 GiB。

⟹ **块设备的创建/注册这一段是好的**。所以：

* 不是 `add_disk` 用错；
* 不是 `first_minor`/`minors` 配错；
* 不是没进块类；
* 不是容量/分区解析（MStar 解析器已经能出 26 个分区）。

## 四、那问题在哪：`open` 这一层

同一颗内核里：

| 调用 | 结果 |
|---|---|
| `bdev_file_open_by_dev(MKDEV(179,7))`（内核态） | **-ENXIO** |
| `open("/dev/mmcblk0p7")`（用户态） | **-ENXIO** |
| `/proc/version` 读 | 96 B ✓（procfs 正常）|
| `/proc/partitions` 读 | **0 字节** ⟹ `disk_seqf_start()` 没拿到设备 ⟹ 块类迭代为空 |
| `/proc/devices` | 无 "Block devices:" 段（但这个读被我 320 B 截断过，需重读全文）|
| Memory | 2.6 GB 可用 |

`mmc_blk_open()` 的语义是**只有拿不到 `md` 才返回 -ENXIO**：
```c
int ret = -ENXIO;
mutex_lock(&block_mutex);
if (md) { ret = 0; ... }
```
而 `mmc_blk_get()` 是 `disk->private_data` + `kref_get_unless_zero()`。
`disk->private_data` 在 `add_disk` 之前就设好了（上面 2550 行），所以唯一可能是 **kref 已经归零**。
`mmc_blk_kref_release()` 会把 `private_data` 置 NULL 并 `put_disk()`——但 `put_disk` 之后
`reg=1` 不可能还成立，所以更可能是 **kref 计数在 `add_disk_final()` 的
`disk_scan_partitions()` 那次 open/close 里被多减了一次**。

## 五、下一步（一发可验）

在 `mmc_blk_open()` / `mmc_blk_release()` / `mmc_blk_kref_release()` 三处打印
`kref_read(&md->kref)`（**用 `disk_to_dev(md->disk)` 拿 device，这棵树里 `gendisk` 没有 `dev` 成员**），
并把 `dmesg` 级别提到 8 以免被截断。判定表：

* open 前 kref 从 1 → 2、close 后 2 → 1 ⟹ 计数正常，问题在 `bdev_lookup_minor`（`bdev_map`），
  那就去查 `__add_disk()` 里 `blk_register_region()` 的返回值；
* close 后直接到 0 ⟹ `mmc_blk_release()` 多减一次（它读 `private_data` 时没有先 get），
  在 7.3 上游这就是 bug 面；改成 `mmc_blk_put(mmc_blk_get(disk))` 即对齐上游语义。
