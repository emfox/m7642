# 01 · eMMC 存储：驱动移植、ext4 打通、介质黑匣子

## ★ 2026-12-05 最新状态（先看这段）

**基线 `base003`**：`/` = `/dev/mmcblk0p26 on / type ext4 (rw,relatime,resgid=1065)` ✓

| 事项 | 结论 |
|---|---|
| **rw 挂载的硬前提** | 卷带 quota 特性 ⟹ 内核必须有 **`CONFIG_QUOTA` + `CONFIG_QUOTA_TREE` + `CONFIG_QFMT_V2`**，否则 rw 直接 `EINVAL`（"built with CONFIG_QUOTA…"）。`base001` 缺这三个 ⟹ 一直只能 ro ✗；`base002`/`base003` 已补 ✓ |
| journal 回放会不会楔死 | 正常不会：**Android 每次启动都以 rw 挂载同一分区**（`by-name/userdata` = `mmcblk0p26`，实测 `/proc/mounts`），journal 早就被厂方内核清干净 ✓。真正的风险只在"我们自己的内核 rw 挂上后非正常退出 → 下一次 rw 要回放"这一种情况 ⚠️ |
| 挂载阶梯 | `base003` 的真实启动路径（`/init` 里 switch_root 前那段）**直接 rw 挂、重试 30 次**；`probes/` 里那份诊断阶梯改成 rw 优先、失败退 `rw+noload`、再退 `ro+noload` ✓ |
| 观测 | eMMC 黑匣子（`mmcblk0p12` 的 blk 504+）仍在用，但**真 DTB 在偏移 0（约 10 块）** ⟹ 任何写入不得低于第 11 块 ⚠️ |


## 现在是什么状态

`mstar_mci` 已经从厂方 4.9 搬进 7.3 并能编进内核（改动约 94 行），块设备、分区、ext4、文件级
读写**都实测通过过**：分区靠新写的 `block/partitions/mstar.c`（MStar 表在 LBA1，这块盘既无 MBR
也无 GPT），文件系统靠 `CONFIG_QUOTA`/`QFMT_V2`/`QUOTA_TREE` 三个开关 + `rw` 挂载（**不是**
`ro`+`noload`）。介质黑匣子（写 eMMC `p12` 的 dtb 分区）是硬挂/断电场景下唯一还活着的观测通道。
但到 2026-12-04 收尾时，**"哪一份源码编出来的内核能稳定做第二次块 I/O"仍未闭环**：驱动代码已被
证明与能写的基线内核逐字节同源（差异 0 个字符串、93.7 % 字节相同、`tramp_at = 0x68cc00` 一致），
剩下的唯一实质差异是 `/init` 的操作顺序与 initramfs 内容。⚠️ 未确认：`rw` 在 12-04 20:1x 实测
成功（`/wtest` 写入读回 OK），而 13:0x/14:1x 记录的是"挂载后第一次块 I/O 就挂"；两者之间发生过
`150906025` 那 839 行驱动代码的恢复，**是否已彻底解决"第二次块读挂死"没有单独复验**。

---

## 1. 驱动移植状态

`mstar_mci_v5.c`（厂方 3345 行）**本身已经是 `mmc_host` 框架驱动**，只实现 5 个回调：

```c
static const struct mmc_host_ops sg_mstar_mci_ops = {
    .pre_req, .post_req, .request, .set_ios, .execute_tuning,
};
```

`probe` 里没有 `ioremap`/`request_mem_region`/`clk_get`/`platform_get_irq` —— 它假设 mboot 全做完了，
这正是它能进 7.3 的原因。

**落地位置**：`drivers/mmc/host/mstar-mci/`（`mstar_mci_v5.c`、`eMMC_platform.c`、`eMMC_hal_v5.c`、
`eMMC_hal_speed.c`、`eMMC_utl.c`、`eMMC_prg.c` + 9 个头 + `mstar_mci_shim.h`），
`Kconfig` 新增 `MMC_MSTAR_MCI`。

**改动量（P1，2026-11-18，全内核链接通过，`Image` 6.2 MB）**：

| 文件 | 行数 | 内容 |
|---|---|---|
| `eMMC_linux.h` | 52 | 5 个 vendor 头换成 shim；`mstar_pm_base` 改 `uintptr_t`；关 7 个开关 |
| `mstar_mci_v5.c` | 25 | 定义 `mstar_pm_base`；`init` 里 `ioremap`、`exit` 里 `iounmap` |
| `eMMC_platform.c` | 11 | cache 维护改 `dcache_clean_poc`/`dcache_inval_poc` |
| `eMMC.h`/`drv_eMMC.h` | 6 | include 路径拍平 |

`nm vmlinux` 有 `mstar_mci_probe` @ `ffffffffc080314640`、`sg_mstar_mci_ops`；6 个 `.o` 全在
`drivers/mmc/host/built-in.a`。

**五个外部依赖的处理**（这是"一个不用改"的部分）：

| 依赖 | 7.3 里怎么办 | 代价 |
|---|---|---|
| `CONFIG_MSTAR_CLKM` 私有时钟框架 | **不定义**，源码自动走 `#ifndef`，直接写 `reg_ckg_fcie` | 0 |
| `E_IRQ_NFIE` legacy 中断层 | 关 `ENABLE_eMMC_INTERRUPT_MODE`，落 `eMMC_FCIE_PollingEvents` | 0 |
| `ENABLE_EMMC_ASYNC_IO` | 关掉，回到同步 DMA 路径 | 0 |
| `eMMC_LockFCIE` | 非共享时退化为纯寄存器操作 | 小 |
| `mstar_pm_base` | 驱动自己 `ioremap(0x1f000000, 0xa00000)` | 小 |

**编译期遗留警告（均无害，未修）**：34 处 `Woverflow`（`REG_FCIE_CLRBIT` 的 `~1` 赋回 16 位寄存器
必然截断成 `0xFFFE`，语义正确）、3 处 misleading-indentation、8 处 missing-prototypes。

⚠️ **`ENABLE_eMMC_INTERRUPT_MODE=1` 编不过**：`mstar_mci_v5.c:3417: error: 'E_IRQ_NFIE' undeclared`
——厂方把它硬编码成 `E_IRQL_START + 5`（`chip_int.h:168`），移植没带这个定义。**中断分支从未
移植完整**，这才是该开关为 0 的真实原因；正确做法是走 DT 的 `platform_get_irq()`。

---

## 2. 寄存器地图（全部为绝对物理地址）

`REG_OFFSET_SHIFT_BITS = 2` ⟹ 寄存器 16 位宽、**4 字节步进**，字节地址 = `base + (idx << 2)`。

```
RIU_BASE   = mstar_pm_base + 0x200000 = 0x1F200000
FCIE0_BASE = RIU_BASE + (0x8980 << 2) = 0x1F222600
FCIE1_BASE = RIU_BASE + (0x8A00 << 2) = 0x1F222800   (CIFD 数据 FIFO)
FCIE2_BASE = RIU_BASE + (0x8A80 << 2) = 0x1F222A00   (省电模式)
```

⚠️ 是 **`0x1F222600`**，不是 `0x1F422600`（多算了一个 `0x200000`）。

关键寄存器：

| 寄存器 | idx | 地址 | 备注 |
|---|---|---|---|
| `FCIE_MIE_EVENT` | 0x00 | 0x1F222600 | 事件位，`ClearEvents` 等它回 0 |
| `FCIE_MIE_INT_EN` | 0x01 | 0x1F222604 | 轮询模式开头被写 0 |
| `FCIE_MIU_DMA_ADDR_15_0` | 0x03 | 0x1F22260C | 装 **MIU 地址 = PA − 0x20000000** |
| `FCIE_MIU_DMA_LEN_15_0` | 0x05 | 0x1F222614 | 字节数（线性路径） |
| `FCIE_SD_MODE` | 0x0B | 0x1F22262C | BIT0 `CLK_EN`、BIT2 8-bit、BIT7 `DMA_R_CLK_STOP` |
| `FCIE_SD_CTRL` | 0x0C | 0x1F222630 | 见 §2.1 |
| `FCIE_SD_STATUS` | 0x0D | 0x1F222634 | BIT8–15 = DAT0–7 |
| **`FCIE_RESERVED_FOR_SW`** | 0x10 | **0x1F222640** | mboot 写的驱动版本号 |
| `FCIE_JOB_BL_CNT` | 0x08 | 0x1F222620 | `dmalen>>9`（线性路径）；厂方 ADMA 下是 job 数 |
| `FCIE_RST` | 0x3F | 0x1F2226FC | 复位状态，两处 `while(1)` 等它 |
| `FCIE_NC_FUN_CTL` | 0x63 | 0x1F22278C | BIT0 `nc_en`，见 §3 |
| 命令 FIFO | — | 0x1F222680 起 | 9 个 16 位字 = 一条命令 |

FCIE0 块在 `0x64–0x78` 等多处有空洞 ⟹ **不能连读 100 字盲扫**（读未实现空洞会 external abort），
只能单点读。

周边（同一 `ioremap(0x1f000000, 0xa00000)` 窗口内）：

| 块 | 地址 | 用途 |
|---|---|---|
| `CLKGEN0 + 0x64` | 0x1F201790 | `reg_ckg_fcie`：门控 + 时钟源 |
| `CLKGEN2 + 0x0C` | 0x1F201430 | `reg_ckg_fcie_syn`，bit0/1 必须 = `01` |
| `PAD_CHIPTOP + 0x6E/0x6F/0x50` | 0x1F203DB8 / 0x1F203DBC / 0x1F203D40 | eMMC/NAND 引脚模式（全芯片级，**P0 禁写**） |
| `PAD_CHIPTOP + 0x43` | 0x1F203D0C | `emmc_rstz` |
| `EMMC_PLL + 0x1A` | 0x1F247E68 | `reg_emmc_test`，BIT0 = 1.8 V |
| `EMMC_PLL + 0x45` | 0x1F247F14 | 1.8 V 相关 PLL 位 |
| `EMMC_PLL` base | 0x1F247E00 | — |

### 2.1 `SD_CTRL` 位定义与读/写差异（这是"写为什么不是读加一位"的答案）

| 位 | 含义 |
|---|---|
| BIT1 | `RSP_EN` |
| BIT2 | `CMD_EN` |
| BIT3 | `DAT_EN` |
| **BIT4** | **`BIT_SD_DAT_DIR_W`（方向位）** |
| BIT5 | `ADMA_EN` |
| BIT6 | `JOB_START` |
| BIT9 | `ERR_DET_ON` |

- CMD17（读）= `CMD_EN|RSP_EN|DAT_EN|ERR_DET_ON` = **`0x020E`**
- CMD24 **命令段** = `CMD_EN|RSP_EN` = **`0x0006`**
- CMD24 **数据段** = `DAT_EN|DIR_W|ERR_DET_ON` = **`0x0218`**

⟹ **写是两段式 job**，不是"读路径加方向位"。全树 25 处 `SD_CTRL` 写入**没有一处**把
`CMD_EN|RSP_EN` 与 `DAT_EN` 组合在一起 ⟹ 早期"枚举 7 个候选位"的思路整体作废。
出处：`drv/mmc/inc/config/eMMC_reg_v5.h:285-296`、`eMMC_hal_v5.c:2507/3475/3572`、
`mstar_mci_v5.c:791/1138`。

---

## 3. P0 实测值（2026-11-18 17:22，厂内核 4.9.118+，uptime 30 s）

| 寄存器 | 地址 | 实测 | 解读 |
|---|---|---|---|
| `FCIE_RESERVED_FOR_SW` | 0x1F222640 | `0x00000003` | **版本 3 = `eMMC_DRIVER_VERSION`**，`while(1)` 门槛不触发 |
| `FCIE_SD_MODE` | 0x1F22262C | `0x00000004` | 8-bit；BIT0 = 0 ⟹ **时钟关着** |
| `FCIE_SD_STATUS` | 0x1F222634 | `0x0000ff00` | DAT0–7 全高（空闲），错误位全 0 |
| `FCIE_NC_FUN_CTL` | 0x1F22278C | `0x00000000` | `nc_en` = 0 ⟹ 驱动可接管 |
| `reg_ckg_fcie` | 0x1F201790 | `0x000000f0` | BIT6 选 PLL；BIT2–5 = `0xC` = `EMMC_PLL_2X`；BIT0 门控通 |
| `reg_ckg_fcie_syn` | 0x1F201430 | `0x00000001` | 与 `eMMC_platform.c:998-999` 写法一致 |
| `reg_emmc_test` | 0x1F247E68 | `0x00000035` | BIT0 = 1 ⟹ IO 已 1.8 V |

四条结论：① 版本门槛不存在，`while(1)` 与 `pr_warn` 都不触发；② 时钟关着但
`eMMC_PlatformInit()` 末尾无条件重设，不需要继承 mboot 状态；③ 1.8 V 已设，那段是幂等的；
④ 原厂跑 PLL 2X（DDR/HS），我们关掉 HS200/400 后用更低分频，慢但功能不受影响。

### 3.1 两个静默失败模式

**版本门槛**（`mstar_mci_probe` @2914）：

```c
if (eMMC_DRIVER_VERSION != REG_FCIE(FCIE_RESERVED_FOR_SW)) { eMMC_debug(...); while(1); }
```

已改成 `pr_warn` 继续跑，要恢复厂方行为选 `CONFIG_MMC_MSTAR_MCI_STRICT_VERSION=y`。

**`nc_en` 早退**（`mstar_mci_init()` 第一条语句）：

```c
if ((REG_FCIE(FCIE_NC_FUN_CTL) & BIT0) == BIT0) return 0;
```

`0x1F22278C` BIT0 一旦被置位，`init` 直接返回 0、**一行 printk 都不打**，`mmcblk` 永不出现。
刷完内核发现没有 `mmcblk` 而 dmesg 干净得像没编进去，**第一个查这个位**。

**另一个真 bug（已修）**：`mstar_mci_init()` 第一句就读 `FCIE_NC_FUN_CTL`，但那时
`mstar_pm_base` 还是 0 ⟹ 等于读虚拟地址 `0xA1E30`。`ioremap` 已移到函数最前面。

---

## 4. 分区与块设备

**这块盘既没有 MBR 也没有 GPT**：

```
LBA0 尾两字节 = d4 28                  → 无 0x55aa，没有 MBR
LBA1 前 8 字节 = 40 58 00 00 ...       → 不是 "EFI PART"，没有 GPT
```

从 **LBA 1** 起是 MStar/mboot 自己的表，**512 B/项**：

| 偏移 | 含义 |
|---|---|
| `+0x00` | magic `40 58 00 00` |
| `+0x08` | u32 起始扇区 |
| `+0x0c` | u32 扇区数 |
| `+0x10` | 名字（NUL 补齐） |

与 `/proc/partitions` 逐项吻合（MBOOT 4096/10240、MPOOL 14336/6144、**recovery 120832/65536**、
boot 186368/65536 ……），也正是 mboot `mmc read.p <addr> <name>` 用的那张表。

主线只编了 MSDOS+EFI ⟹ 永远没有 `mmcblk0pN`。修法是新写只读解析器
**`block/partitions/mstar.c`**（`CONFIG_MSTAR_M7642_PARTITION`，默认 N），实测：

```
mstar: 26 partitions from the mboot table
mmcblk0: p1 p2 p3 … p26
```

**块设备注册本身是好的**（镜像 `dbg4`，在 `add_disk_fwnode()` 后打印）：

```
mmcblk0      ret=0 major=179 first_minor=0  minors=8 cap=61071360 devt=179:0  reg=1
mmcblk0boot0 ret=0 major=179 first_minor=8  minors=8 cap=8192     devt=179:8  reg=1
mmcblk0boot1 ret=0 major=179 first_minor=16 minors=8 cap=8192     devt=179:16 reg=1
```

`cap` 61,071,360 扇区 = 29.1 GiB。4.9 的 `alloc_disk`+`device_add_disk` 与 7.3 的
`blk_mq_alloc_disk`（在 `mmc_init_queue` 里）+`add_disk_fwnode()`（`block/genhd.c:588`）
**一一对应，没有缺失的移植动作**。

**但 `open` 这一层曾经全灭**：`bdev_file_open_by_dev(179:7)` 与用户态
`open("/dev/mmcblk0p7")` 都返回 `-ENXIO`，`/proc/partitions` 读 0 字节，`/sys/class/block/*/dev`
全 ENOENT —— 而同一颗内核里 `reg=1`、devt 正确。`mmc_blk_open()` 只在拿不到 `md` 时返回 ENXIO，
`md` 来自 `disk->private_data` + `kref_get_unless_zero()` ⟹ **最可能是 kref 已经归零**，
怀疑 `add_disk_final()` 里 `disk_scan_partitions()` 那次 open/close 多减了一次。
判定方法：在 `mmc_blk_open/release/kref_release` 打印 `kref_read(&md->kref)`
（device 用 `disk_to_dev(md->disk)`，这棵树里 `gendisk` 没有 `dev` 成员），dmesg 级别提到 8。
⚠️ 未确认：这一步的判定表没跑完；后续（2026-11-27 23:0x 起）写测试改走内核态
`bdev_file_open_by_dev()` 并成功后，该 ENXIO 现象的最终解释没有单独收口。

---

## 5. 写路径：四次"写不落盘/写就硬挂"全是假象

2026-11-27 23:0x 实测：内核侧 4 KiB 写 + `fsync` + 读回比对成功，**并由厂内核在介质上交叉验证**：

```
m7642: wtest: opened 179:7, writing block 63488      # recovery 槽偏移 31 MiB
m7642: wtest: kernel_write -> 4096
m7642: wtest: fsync -> 0                             # 不挂，约 1.0 s
m7642: wtest: kernel_read -> 4096
m7642: wtest: RESULT nw=4096 nr=4096 diff=1          # diff=1 ⟹ 0 字节不同
```

```
# 切回 Android / 厂内核读同一扇区
# dd if=/dev/block/by-name/recovery bs=512 skip=63488 count=1 | hexdump -C
00000000  40 41 42 43 44 45 46 47  48 49 4a 4b 4c 4d 4e 4f  |@ABCDEFGHIJKLMNO|
```

正是写入的 `0x40 + (i & 0x3f)` 模式。

四个假象（每个值一晚上）：

| # | 假象 | 真相 |
|---|---|---|
| 1 | "写不落盘" | 从来没有 `mmcblk0pN`：无 MBR/GPT，MStar 表在 LBA1 ⟹ 写解析器 |
| 2 | "写就把总线搞死" | 探针 `late_initcall` 0.88 s 跑，卡 2.02 s 才探测完 ⟹ open 必然 ENXIO；改成最多等 15 s |
| 3 | "用户态打不开设备" | initramfs 没有 udev、`/dev` 是空的 ⟹ 改到内核里用 `bdev_file_open_by_dev()` |
| 4 | "镜像又静默挂住" | 在 `O=` 目录里直接 `make` 会把配置打回默认（丢 `ARCH_MSTAR`、`VA_BITS` 39→52）⟹ `mk-config.sh` + 纪律 `make -C <src> O=<out>` |

**工具**：`m7642_emmc_wtest`（`arch/arm64/kernel/m7642-emmc-wtest.c`，cmdline
`m7642_emmc_wtest=NNN` 指定块号）、`tools/host/mk-config.sh`。

**已知代价**：`fsync` 约 **1.0 s / 4 KiB**（`FLUSH_CACHE` 忙等）。未验：多块/跨页/非对齐写。

**裸机 FCIE 路线**（`probes/fcie/`，为拿"跨复位记录"而做）的状态：CMD17 读成立
（`rc=0`、`R1=0x900`、`SD_STATUS=0xff00`，读到的 512 B 与内核 `dd` 逐字节相同，镜像 `9f071ae8…`）；
CMD24/25 写按 §2.1 的两段式重写后**离线编译链接通过**（`fcie_write.o` 1856 B、零 `.rodata`、
`nm -u` 无未定义、镜像 `cd1391ad…`），**未上机**。

---

## 6. ext4：三处被推翻的结论与四个假障碍

### 6.1 被推翻的三条（原文写在 `emmc.md` 末节，已作废）

| 原结论 | 为什么错 |
|---|---|
| "stage 1 只挂 tmpfs 就挂了 ⟹ 不是 ext4，是 `mount()` 这条路" | `probes/initramfs-init.c` 里 `p[16]` 是**差一错误**（`"m7642_fs_probe="` 15 字符，数字在下标 **15**）⟹ `n` 恒为默认 9，五发实际都跑满 9 档。归档镜像的 bootargs 抠出来全是 `=1` |
| "那批镜像的内核有 tmpfs/ext4" | `m7642_735_emmc.config:1939` `# CONFIG_TMPFS is not set`、`:1887` `# CONFIG_EXT4_FS is not set`。`CONFIG_SHMEM=y` 会让 `mount tmpfs` 返回 **EINVAL**（不是 ENODEV）；`bbl2` 实测 `mount tmpfs → -1 errno=22`、`mount system → -1 errno=19`，**都是立即返回** |
| （推论）"1024 B `sb_bread` 是嫌疑" | 静态分析否掉：`JOB_BL_CNT = dmalen>>9` 在 1024 B 时算成 2，与 `BLK_SIZE=512`、`MIU_DMA_LEN=1024` 自洽；`eMMC_FCIE_WaitEvents` **有** 10 s/1 s 超时（`eMMC_hal_v5.c:99-134`）；读路径没有 `if (dmalen…)`、没有对齐检查、没有 PIO 回退 |

**第三个致命前提**：`/init` 在 **0.72 s** 执行，eMMC **1.83 s** 才探测完 ⟹ 那批实验的 `mount()`
全是**对着不存在的设备**失败，不可能挂。`emmc1` 之所以"没事"是因为 `m7642_emmc_wtest` 在
`late_initcall` 里 `msleep` 等设备，顺手把 `/init` 拖到 3 s。

### 6.2 真正的分野：三个编译开关

`eMMC_hal_v5.c` 与厂方逐字节一致，分野在 `eMMC_linux.h`：

| 开关 | 厂方 4.9 生产 | 我们 | 后果 |
|---|---|---|---|
| `ENABLE_FCIE_ADMA` | **1** | **0** | 读/写走 `#else`（线性 MIU DMA），**厂方从未编译过这段** |
| `ENABLE_eMMC_INTERRUPT_MODE` | **1** | **0** | 中断+工作队列 → 纯轮询自旋 |
| `ENABLE_EMMC_ASYNC_IO` | **1** | **0** | 同上 |

厂方空闲时的寄存器指纹：`03=9680`、`05=0010`、`08=0001` ⟹ `MIU_DMA_ADDR=0x9680`、
`MIU_DMA_LEN=0x10`（**一个 16 B 描述符**）、`JOB_BL_CNT=1`（**一个 job**）。我们写的是
`JOB_BL_CNT=块数`、`DMA_LEN=字节数` ⟹ **同一颗控制器，我们跑的是另一套状态机**。

> ⚠️ 后由基线二进制取证**部分推翻**：能写的基线内核里 `ENABLE_FCIE_ADMA` 也是 **0**
> （`sglist has more than`/`pre_adma_read`/`gAdmaDesc` 两边都不存在），三个开关基线全是 0/0/0。
> ⟹ 开关不是"唯一实质差异"，见 §8。

### 6.3 四个假障碍（每个都有确切错误码）

| 现象 | 真因 | 修法 |
|---|---|---|
| 五发 `NO RETURN`，"连 tmpfs 都挂" | `p[16]` 差一错误 + 配置无 tmpfs/ext4 + `/init` 比 eMMC 早 1.1 s | 修下标、`--with-fs`、`wait_dev` + 首次介质写 `sleep(3)` |
| `mount ext4` → **ENODEV** | 配置里没有 `CONFIG_EXT4_FS` | `--with-fs` |
| `mount rw` → **EINVAL**（带 `noload`） | ext4 对"`needs_recovery` + noload + rw"的固定拒绝 | 不用 `noload`，或先让卷变 clean |
| `mount rw` → **EINVAL**（无 noload） | **`The kernel was not built with CONFIG_QUOTA and CONFIG_QFMT_V2`** —— 卷带 quota 特性 | `CONFIG_QUOTA`/`QFMT_V2`/`QUOTA_TREE` |
| `mount ro`（要回放）"挂住" | 不是死锁：回放每 4 KiB 一次 `MMCDBG` printk（8 ms/次 ≈ 500 KB/s），把 printk 环占满 | `m7642_mmcdbg` 开关默认关 + 超时 30 s → **300 s**；实测回放 **9.4 s** 完成 |

### 6.4 打通的那一发（`bbf11`，`--with-fs` 含三个 QUOTA 符号）

```
mount userdata(rw) rc=0 → "recovery complete" → mounted ... r/w with ordered data mode. Quota mode: journalled.
readdir → local/ misc/ app-asec/ system_de/ mediadrm/ ota/ app-ephemeral/ cache/
create+write 4096 → fsync 0 → read back diff=0 → unlink 0 → umount 0 → 再挂一次 rc=0
```

⟹ 块设备 → buffer_head → ext4 → 目录项 → 文件读写 → fsync → 卸载/重挂，全链路通。

### 6.5 `ro`+`noload` vs `rw`（这是被反复误判的一条）

- `ro` + `noload` 是**能用**的，基线 `/init` 就这么挂的（`2>/dev/null`），稳定。
- `rw` **也能用**：2026-12-04 20:1x，工作区 `rwquota`，只加三行 + 改回 `rw`：

```
CONFIG_QUOTA=y CONFIG_QFMT_V2=y CONFIG_QUOTA_TREE=y
mt = mount("/dev/mmcblk0p26", "/data", "ext4", 0, NULL);
────────────────────────────────────────────
/dev/mmcblk0p26 on / type ext4 (rw,relatime,resgid=1065)      ← ★ rw ★
EXT4-fs (mmcblk0p26): recovery complete
EXT4-fs (mmcblk0p26): mounted filesystem c34bd1be-... r/w with ordered data mode. Quota mode: journalled.
echo hello > /wtest && cat /wtest   → hello   ✓
```

⟹ **"必须 ro+noload"是错的**，真因是内核缺那三个符号；`base001` 里是 `# CONFIG_QUOTA is not set`。
⟹ 这解锁了**在线推模块**：不必每次重刷镜像，`scp` 一个 `.ko` 进 `/lib/modules/` 再 `insmod`
（`/lib/modules` 基线里不存在，要 `mkdir -p`）。

**journal 回放的真实耗时**：`userdata` 每次上机都要重放（Android 是硬重启，不 unmount `/data`，
卷一直是脏的）。关掉 `MMCDBG` 后实测 **9.4 s**。另外 `mount(p26)` 之前要**先等约 15 s**：
有 `sleep(15)` 的版本 15.5 s 返回，没有的会在 `mount()` 里卡几分钟（把 `run_step(...,300,...)`
的 300 s 超时吃光 ⟹ "等 140 秒看有没有起来"永远是 timeout）。

---

## 7. 介质黑匣子（instrument）

### 7.1 为什么要有它

硬挂不 panic ⟹ panic→交接的 trampoline 不跑 ⟹ DRAM 页读不回来；而 `/init` 又不一定活到 dump。
2026-11-27 晚那五发 `NO RETURN` **一份证据都没有**。所以：**每一步先把记录写到介质，再做那一步**；
挂死后断电重启（env 自愈回 Android），用 `tools/host/bb-read.sh` 读回，最后一条"没有后续结果"
的记录就是死点。

### 7.2 四条通道

| 通道 | 位置 | 覆盖 | 谁写 |
|---|---|---|---|
| 介质黑匣子 | eMMC `p12`（dtb，`mmcblk0p12`，1 MiB） | **硬挂、断电**（每条 `fsync`，bypass 页缓存） | `/init` 的 `bb_log()`、内核 `m7642-bblog.c` |
| DRAM 信标 | `0x23081000`/`0x23082000`/`0x23090000` | panic 交接后（**Android 会清零**） | `m7642-logdump.c` 每秒 |
| panic 日志 | `0x230a0000` | panic 时整段 dmesg | `CONFIG_M7642_PANIC_LOG` |
| 兜底复位 | 硬件看门狗 `0x1f006000` | `sw_reset()` 不生效时 | `wdt_arm_ms()` |

外加 `/init` 的 **`run_step()` 超时包装**：可能不返回的调用都在子进程里跑，父进程等 20–90 s，
超时就 dump + `sw_reset()` + 看门狗。**这是一发挂死不再白烧的关键。**
⚠️ 局限：/init 自己的报错走 `/dev/kmsg`，**黑匣子只记 `m7642_bb_log()`** ⟹ /init 的报错在黑匣子里
看不到（`confirmed-facts` 08:3x）。

### 7.3 介质布局（dtb = `p12`，1 MiB，真 DTB 只有 ~23 KiB）

| 块 | 大小 | 用途 |
|---|---|---|
| 0..47 | 24 KiB | 真 DTB（**不动**） |
| 112..119 | 4 KiB | I/O 阶梯的写目标 |
| 128..135 | 4 KiB | `m7642_emmc_wtest` scratch |
| **504** | 512 B | 用户环头：`magic "6BB4" ver boot next` |
| 505 | 512 B | 内核环头（同格式，独立计数） |
| 512..519 | 4 KiB | `m7642_emmc_rdladder` "最后一步"标记 |
| **520..1031** | 256 KiB | 用户环：512 条 × 512 B |
| 1032..1543 | 256 KiB | 内核环：512 条 × 512 B |

记录格式（512 B，小端）：

```
+0x00 u32 magic 0x3436374d "M764"   +0x04 u32 ver = 1
+0x08 u32 tag 1=step 2=result 3=text +0x0c u32 boot
+0x10 u32 seq                        +0x14 u32 ms
+0x18 u32 len                        +0x1c 保留
+0x20 char text[480]
```

读法：

```sh
tools/host/bb-read.sh            # 拉 p12 的 blk 496..1560 + 解码两个环
tools/host/bb-read.sh --clear    # 清头（换 boot 号、清游标）
tools/host/bb-read.sh --raw FILE # 解一个已拉下来的镜像
```

解码器会打印"某条 step 之后没有 result"，那一条就是死点。

### 7.4 什么能跨复位存活（实测 2/2）

| 物理页 | 复位后 |
|---|---|
| `0x23081000`（报告页）/ `0x23082000`（日志页） | 被我们自己覆盖，**不可作跨复位载体** |
| **`0x23090000`** | **SURVIVED 2/2** ★ 首选 |
| `0x28000000`、`0x41700000`、`0x54400000`、`0x180000000` | SURVIVED 2/2（备选） |
| `0x24000000`、`0x3f000000`、`0x60000000`、`0x9d000000`、`0x1b0000000` | 被覆盖/全零 |

- **AEON 软件复位**（用户态写 `0x1F201FCC=1` → `usleep` → `0x1F20210C` 清 bit0 再置 bit0）
  **保 DRAM**，2/2 成功，约 0.4 s 内内核停摆、约 20 s 回到 Android。
- **WDT 复位丢 DRAM**（复位后 `0x23090000`/`0x23081000` **全零**）。
- 边界：`0x23090000` 落在日志页 `0x23082000..0x23091fff` 的尾部（偏移 `0xE000`），
  信标写超 64 KiB 就会覆盖它；长期用要把 `M7642_LOG_MAX` 降到 `0xE000` 以下。

### 7.5 已知缺陷与修法（都已验证）

| 缺陷 | 现象 | 修法 |
|---|---|---|
| 仪器自己会挂住 | `bbl3`/`bbl4` 介质空、NO RETURN：第一次介质写落在 **mmc 探测窗口 1.83–2.6 s** 之内，与 `mmc_rescan` 抢 `disk->open_mutex`/host 锁 | 第一次介质写推迟到 **3 s** 之后（`fs_probe()` 开头 `sleep(3)`；内核 bblog 用 `schedule_delayed_work(..., 3*HZ)`）✅ `bbl4`/`bbf5` 因此正常 |
| DRAM 页会被 Android 清零 | "读到全零"不能证明我们的内核没跑过 | 在 Android 起来之前读，或改用介质 |
| 四行 `while(1)` 无出口 | 挂死不 panic、hung_task 也不报 | 加计数上限后 printk + `panic()`；补丁 `probes/pending/m7642-fcie-stuck-bound.patch` |

**四行无界自旋**（`eMMC_hal_v5.c`）：

| # | 位置 | 等什么 | 超时 |
|---|---|---|---|
| 1 | `:715` `eMMC_FCIE_ClearEvents` | `MIE_EVENT` 回 0 | 无 |
| 2 | `:731` `eMMC_FCIE_ClearEvents_Reg0` | 同上（且**不** W1C `SD_STATUS`） | 无 |
| 3 | `:546` `eMMC_FCIE_Reset` 断言段 | `FCIE_RST` 状态位 | 无（计数器只打印，没有 `break`） |
| 4 | `:559` `eMMC_FCIE_Reset` 释放段 | 同上 | 无 |

所有**有界**超时的最终出口都是 `panic()`（`eMMC_hal_v5.c:286-300` → `eMMC_linux.h:557-558`）
⟹ **"没 panic"是一条硬约束：机器不是死在"超时放弃"，而是死在这四行里。**
给 reset 两处加上 `break` 后实测：不再挂死，第一次块 I/O 失败会走到 panic → 复位回 Android。

**仪器会放大概率**：黑匣子每步 512 B 单块写（形状已验证），但 I/O 次数从 2 次变成 ~40 次，
驱动本身有 bug 时它也会放大撞上 bug 的概率。

---

## 8. 当前未解项（2026-12-04 收尾）

| 项 | 状态 |
|---|---|
| eMMC 驱动代码 = 能写的基线那份 | ✅ 已确认：`tramp_at = 0x68cc00` 与基线一致；`150906025` 恢复 839 行（`abf37d5ed` 曾"take the mainline driver wholesale"删掉它们） |
| 三个开关 | 基线也是 0/0/0，字符串取证穷举：基线独有驱动字符串 **0 个**，我们多出 3 个 `m7642: FCIE …` 调试打印 |
| 驱动代码区相似度 | 平移 **+0x280**，93.7 % 字节相同 / 91.1 % 指令形状相同 |
| 配置 md5 / 工具链 | `d6cf0c0b` / GCC 13.3.0 + Buildroot 2021.11-12449，两边相同 |
| 第一次块读 | ✅ 成功（`rc=4` 是探测脚本查 `buf[0]` 的假阴性，ext4 魔数在 `1024+0x38`） |
| 第二次块读 / mount | ❌ 曾挂死；20:1x 的 `rw` 一发又成功 ⟹ ⚠️ 未确认是否已稳定 |
| 唯一实质差异 | **`/init`**：基线是 943032 B 完整版，替代品是 ~788 KB 简版 ⟹ 谁在什么时候、什么顺序碰 eMMC |

**方向**：① 把 mci 的中断路径真正移植过来（用 DT 的 IRQ 取代 `E_IRQ_NFIE`，再把
`ENABLE_eMMC_INTERRUPT_MODE` 置 1）——这是唯一能让读/写不再自旋的路；② 或给四行 `while(1)`
加出口（治标，但立刻能看到失败）；③ 对齐基线的 `/init` 操作顺序。

**相关但不在本文**：分区表格式与 `read.p` 语义见 [04-boot-mboot.md](04-boot-mboot.md)；
观察通道与复位路径见 [05-recovery.md](05-recovery.md)；`M7642_WDIAG_OR()` 曾每次 eMMC 写都往
交接页 `0x23081000` 写三个字（已删，有分支没删干净），见 [09-pitfalls.md](09-pitfalls.md)。
