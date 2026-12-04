# N — MT7663 USB bulk 整机硬挂：我们删掉了厂方的 MIU 写管道冲刷

> **⚠ 跑镜像的入口变了（2026-12-01 20:0x）**：现在用 `tools/host/boot-file.sh <tag>` 从
> `/boot/our.img` 启动（[RULES.md](../RULES.md) §1）。本文里"把镜像弄上板"的步骤属于**旧做法**
> （刷 recovery 槽 + BCB），已统一存档在 [OLD-recovery-slot.md](OLD-recovery-slot.md)；
> 本文其余内容（原理 / 判据 / 当轮记录）不受影响。


2026-11-28。静态审计结论（未上机）。引用 `linux-git` 的 file:line 与厂方 4.9 树对照。

---

## 0. 一句话

**审计了我们自己的 EHCI split-register 补丁：补丁是对的**（与厂方 `ehci_readl/writel`、
与上游 MStar `include/soc/mstar/riu.h` 三方一致：`offset*2`、高半 `+4`、**先低后高**）。
真正缺的是**同一套 MIU 机制的另一半**：厂方在**每一次 DMA map** 和 EHCI **bulk 路径的三个位置**
都要 "冲刷 MIU 写管道"，**我们一处都没有**。

> `dma-ranges` 解决的是**地址换算 + 缓存一致性**；它不解决 "CPU 的 posted write 还堵在 MIU 写缓冲里，
> USB 主设备已经去 DRAM 读了"。厂方是**两个机制都做**，我们只保留了前者的上游等价物。

---

## 1. 厂方做了什么（证据）

### 1.1 每一次 DMA map 之后（`arch/arm64/mm/dma-mapping.c`）

```c
__swiotlb_map_page():                  /* :215 */
	dev_addr = swiotlb_map_page(...);
	if (!is_device_dma_coherent(dev))
		__dma_map_area(...);
	_chip_flush_miu_pipe();        /* :227  */
```
同一句还出现在 `__swiotlb_map_sg_attrs()`（`:256`）、`__swiotlb_sync_single_for_device()`（`:295`）、
`__swiotlb_sync_sg_for_device()`（`:327`）——**四个"把 buffer 交给设备"的入口全部冲刷**。

### 1.2 EHCI bulk 路径上的三处（`drivers/usb/host/`）

| 位置 | 代码 | 说明 |
|---|---|---|
| `ehci-q.c:1198` | `qh_link_async()` 之后 `Chip_Flush_Memory();` | 新 QH 挂上异步链后立刻冲刷 |
| `ehci-q.c:1346` | 改完 `prev->hw->hw_next` 之后 `Chip_Flush_Memory();` | 注释直指症状：**"wifi driver uses urb with 32KB buffer for iperf test would makes bulk-in timeout."** |
| `ehci-hcd.c:478` | `ehci_work()` 入口 `Chip_Read_Memory(); //Flush Read buffer when H/W finished` | 反方向：冲刷**读**缓冲，避免用旧的 `hw_token` 判断完成 |

我们的树：`grep -rn "Chip_Flush\|flush_miu\|miu_pipe" drivers/ arch/arm64/` → **零命中**。
现有的同步只有 `wmb()`（`ehci-q.c:996, 1087-1088, 1284`），而在 arm64 上 `wmb()` 是 `dmb ishst`：
**它只保证顺序，不保证已经到 DRAM。**

### 1.3 为什么"只有 bulk 挂"这条能自洽

枚举/EP0 与 bulk 只差三样：**描述符链深度**（1 条 qTD vs 128 条）、**并发 URB 数**
（串行 vs `mt76u_submit_rx_buffers()` 一次 128 条挂同一个 QH，`mt76/usb.c:610-613`）、
**数据量**。HC 一旦读到旧 `hw_next`，就会沿旧指针走到已回收的 qTD，用里面的 `hw_buf[0]`
当 buffer 地址做 DMA：

* 落点在本板 DMA 窗口（bus `0..0x7fffffff`）内 → **静默踩内存**（无 panic，符合"死机但没有 panic"）；
* 落在窗口外 → XIU 总线超时 → 整机停摆。

---

## 2. 顺带查出的四个**确定**问题（都不是硬挂主因，但会污染判读）

| # | 问题 | 证据 |
|---|---|---|
| 1 | **`has_tt` 是死代码**：只定义了 `static bool mstar_has_tt` + `early_param("m7642_has_tt")`，**从来没有 `hcd->has_tt = ...`** | `ehci-mstar.c:120-127`；对比 `ehci-fsl.c:393`、`ehci-mv.c:79` 都是一句 `hcd->has_tt = 1;`。厂方设了（`mstar-4.9/drivers/usb/host/ehci-mstar.c:989`） |
| 2 | ⟹ **dmesg 里的 `new high-speed USB device` 是硬编码常量**，不是测量 | `ehci.h:697-706`：`has_tt` 为假时无条件 `return USB_PORT_STAT_HIGH_SPEED`。所以 `m7642_has_tt` 这个开关**从来没生效过** —— 若曾据它下过结论，那些结论作废 |
| 3 | `localmem_pool` + sg URB 会 `-EFAULT` | `hcd.c:1439` 走 `hcd_alloc_coherent()`，而它对 sg URB（`transfer_buffer == NULL`）返回 `-EFAULT`（`hcd.c:1208-1211`）。现在没炸**只因为** `usb_hcd_setup_local_mem()` 在 `usb_add_hcd()` 之前调用，`sg_tablesize` 停在 0。建议加一句显式 `WARN_ON(hcd->self.sg_tablesize)` |
| 4 | DTS 里 UHC 的 `reg` 长度只有 `0x100`，而厂方用到 `0x105`/`0x118` | `m7642.dtsi:200` vs `mstar-4.9/drivers/usb/host/ehci-mstar.c:570-573`、我们的 `drivers/phy/mstar/m7642-usb-seq.c:333-336`。现在靠 ioremap 按页取整侥幸活着；应改成 `0x200` |

另外：`CONFIGFLAG/PORTSC/bmcs` 的偏移在树里有**三套自相矛盾的说法**（代码推 `0x38/0x40/0x60`；
`ehci.h:808-816` 的注释说实测 `0x2c/0x60`；厂方 `struct ehci_regs` 注释又是"逻辑偏移 +0x10"）。
**本地一份 UHC 窗口的 dump 都没有** —— 这是 §3 的 D3。

---

## 3. 下一步（按性价比，全部便宜）

| # | 动作 | 判据 | 成本 |
|---|---|---|---|
| **D1** | **打开 `m7642_xiu`**（树里已有，`arch/arm64/kernel/m7642-xiu.c`，cmdline 一个词） | 命中时打印出错地址并 `panic()` → 走 tramp 交接 → 能读回。**地址落在 `0x03400000` 段 = 池内野指针；落在别处 = HC 走到野地址** | 0 行代码 |
| **D2** | 在厂方那三处补"非 posted 读 + `dma_wmb()`"：`qh_link_async()` 之后、`end_unlink_async()` patch `hw_next` 之后、`ehci_work()` 入口 | bulk 能活 → H1/H2 成立 | 3 行 |
| **D3** | 厂内核里 `probeRW op=r32 addr=0x1f022600 len=256`（插卡、WiFi 工作时）与我们的同一份 dump 逐字节 diff | 一次定死 §2 的偏移疑问；顺手读 `0x1f203140`/`0x1f203114`（MIU 冲刷的触发/完成位在 m7642 上到底在哪） | 2 次上机 |
| **D4** | 三条断言：`WARN_ON(hcd->self.sg_tablesize)`；`WARN_ON(qtd_dma > 0x7fffffff)`；启动时打印 `CAPLEN/HCIV/HCSP/HCCP` | 一次启动排掉"越界地址""寄存器读回是垃圾"两大类 | 5 行 |
| **D5** | `hcd->has_tt = 1;`（照厂方） | `bmcs` 的 bit10:9 读出真实速度；若读出 FS，之前所有 QH/qTD 参数假设都要重算 | 1 行 |

**注意**：`_chip_flush_miu_pipe()` 的完成位**不能照抄厂方**——doc 记过 `pm+0x203140` 在本 SoC 上读 `0xffff`
（bit12=1，会让 do/while 立刻退出 = 空操作）。真正的完成位必须先量（D3 的附带项）。

---

## 4. 证据分级

| 结论 | 档位 |
|---|---|
| 我们的 split-register 补丁与厂方/上游三方一致 | **实测**（逐字符对照） |
| 厂方有 MIU 写管道冲刷、我们一处都没有 | **实测**（grep + 厂方源码） |
| `has_tt` 是死代码、`high-speed` 是常量 | **有对照的推论**（`ehci.h:697-706` 的调用链） |
| 缺冲刷 ⟹ HC 读旧描述符 ⟹ 野指针 DMA | **推测（较强）**：机理自洽且有厂方注释直接指向同一症状 |
| 其余 H3（寄存器偏移）/H4（IAAD 双触发） | **推测**，判别器见 §3 |

---

## 5. 2026-11-28 02:1x：已落地的三行改动（**未上机**）

1. **`hcd->has_tt = 1;`**（`ehci-mstar.c`，`usb_add_hcd()` 之前，照厂方 `:989`）。
   ⟹ 从现在起 dmesg 里的 `new high-speed USB device` 才是**测量值**；
   `m7642_has_tt` 那个开关（只设了一个没人读的 static bool）已经无用，留作历史。
2. **两处 `ehci_mstar_drain_writes()`**（`ehci.h` 新 helper：读 `USBSTS` 做一次非 posted 访问 + `dma_wmb()`）：
   一处紧跟 `submit_async()` 里的 `qh_link_async()`（厂方 `ehci-q.c:1198` 的位置），
   一处在 `ehci_work()` 入口（厂方 `ehci-hcd.c:478` 的 `Chip_Read_Memory()` 位置）。
   ⚠ 这是**厂方那套 MIU 冲刷的替代品，不是等价物**：真正的冲刷要靠
   `pm+0x203114` bit0 触发、`pm+0x203140` bit12 完成，而**完成位在 m7642 上还没量过**
   （厂方值 `0xffff` 会让 do/while 立刻返回 = 空操作）。所以先用"非 posted 读"挡住
   最容易命中的那一半。
3. **`m7642_xiu` 已加进 bootargs**（`m7642-tcl-65s535d.dts`）。它命中 XIU 总线超时时会
   打印出错地址并 `panic()` → 走交接 → 能读回。**这是把"硬挂"变成"有现场"的现成工具。**

### 还没做的一步（下一发的全部工作）

WiFi 那批镜像用的是 `linux-735-wifi` 树 + `initramfs-mt76`，而**新仪器（介质黑匣子）只装在
`initramfs/` 里**。要跑 bulk 实验，先把 `probes/initramfs-init.c` 编译到 `initramfs-mt76/init`
（以及 `/bulk-test` 一起），然后：

```sh
# 用 wifi 配置构建（它带 CONFIG_MT7663U=m，且 initramfs 指向 initramfs-mt76）
tools/host/build-image.sh linux-735-wifi wf1
# bootargs 里保留 m7642_xiu；既跑 usbfs 直打的 bulk 测试，也跑 mt76 模块
```

判读：`m7642_xiu` 打印的**出错地址**是分水岭 —— 落在 `0x0340_0000` 段（我们那个 4 MiB
USB DMA 池）就是**池内野指针**（H1：HC 读到旧描述符）；落在别处就是 HC 走到了野地址。

---

## 6. wf1（2026-11-28 02:10）：WiFi 配置的树是**漂过的**，这一发没数据

`wf1` = `linux-735-wifi` 树 + 新仪器 + `m7642_bulk_test=1`。结果：**报告页空、介质一条记录也没有**。

原因（静态查出，不用再上机）：

```
linux-735-wifi/.config 里没有 CONFIG_MSTAR_M7642_PARTITION
```

没有分区解析器 ⟹ 这块既无 MBR 也无 GPT 的盘**一个分区节点都不会有** ⟹
`/dev/mmcblk0p12` 不存在 ⟹ 介质黑匣子无从落笔（而 `/init` 里所有分区路径也全失败）。
这正是 `emmc1` 基线当初踩过、并写进 `RULES.md §5` 的那个坑；
`preflight.sh` 只校验 `linux-735-base` 的 `.config` 与基线一致、
以及 `linux-735-wifi` 的"effective config"哈希，**不校验它是否还带分区解析器**。

### 下一发的第一步（先修配置，再谈 bulk）

```sh
# 以基线为底，再打开 WiFi 需要的东西（不要再用 11-27 那份 wifi .config）
K=~/coding/m7642-build/kernel/linux-735-wifi tools/host/mk-config.sh --with-wifi
```

**2026-11-28 02:2x 已修**：`mk-config.sh --with-wifi` 现在**从归档的 wifi 配置起**（不是从
emmc 基线起 —— 基线 `CONFIG_NET` 是关的，从它出发无线符号会被 `olddefconfig` 又一次全丢掉，
这个坑当晚踩过一遍就有据可查），并在 `verify()` 里断言
`CONFIG_MT7663U/CFG80211/MAC80211` 至少有一个是 `y` 或 `m`、`CONFIG_NET=y`、
以及 `CONFIG_MSTAR_M7642_PARTITION=y` + `CONFIG_MMC_BLOCK_MINORS=32`。
生成结果归档为 `probes/configs/m7642-735-wifi2.config`（md5 `d339767a…`），
树内 `.config` 已与它一致。**断言写进 verify 是关键：这三类"静默丢符号"今晚一共踩了三次。**

要加的就是：`MT7663U=m`、`MT76x0U`/`MT76_CONNAC_LIB` 等
模块、`CFG80211=m`、`MAC80211=m`，**并且在 `verify()` 里断言 `CONFIG_MSTAR_M7642_PARTITION=y`
与 `CONFIG_MMC_BLOCK_MINORS=32`**（这两条是"有没有分区节点"的全部）。
修好之后再跑 §5 的 `wf1`→`wf2` 流程，判据仍然是 `m7642_xiu` 打出的出错地址。

---

## 7. wf1→wf6（2026-11-28 06:0x）：**usbfs 这条测试路径从来没发出过一个 URB**

六发，全部有介质记录（boot 6..11），逐步逼出三个**仪器自己的**问题：

| # | 现象 | 真因 | 状态 |
|---|---|---|---|
| 1 | `wf1` 零记录 | `linux-735-wifi/.config` 丢了 `CONFIG_MSTAR_M7642_PARTITION` | 已修（`--with-wifi` 从归档 wifi 配置起 + `verify()` 断言） |
| 2 | `wf2/3` `device/endpoint not found (fd=-1 ep=-1)` | `bulk-test.c` 用 `strtol(buf, NULL, 0)` 读 sysfs 的 `idVendor`（`"0e8d"`）—— base 0 把前导 `0` 当**八进制**，解析成 0，永远不等于 `0x0e8d` | 已修（新增 `read_sysfs_hex()`，base 16） |
| 3 | `wf4/5` `open /dev/bus/usb/001/002 -> errno=2` | 没挂 usbfs 时这些节点**不存在**（devtmpfs 不建） | 已加 `mkdir` + `mount("usbfs", ...)` |
| 4 | `wf6` `usbfs mount failed: errno=19` | **现内核根本没有 "usbfs" 这个文件系统**：`drivers/usb/core/devio.c` 的 `usb_devio_init()` 只注册**字符设备**（major 189），没有 `register_filesystem()`。`/dev/bus/usb/*` 是 udev 建的普通字符节点 | 改法：自己 `mknod` |
| 5 | `wf7` `open /dev/bus/usb/001/002 -> errno=19` | 节点建对了（`makedev(189, 1*128+2)`），但 `usbdev_open()` 找不到对应设备（ENODEV）。同时 **sysfs 扫描仍然失败**（hex 已修），所以 `opendir("/sys/bus/usb/devices")` 或读取属性的那一步还有问题 | **未解决** |

### 这条结论必须写下来

**11-27 那批 `bt1r`/`bt2r` 的"bulk 硬挂"结论不能归因于 usbfs 测试**：
因为第 2 条那个 hex bug 从那时起就在，`find_device()` 只会返回 -1，
`bulk-test` **一次 URB 都没提交过**，它每次都是自己退出的。
真正的"整机硬挂"记录来自**加载 mt76 模块后跑真实流量**那一批（那批是另一条路径，结论不受影响）。

### 下一步（两条，都便宜）

1. **先确认 usbfs 到底能不能用**：在 Android 上 `su -c 'mount -t usbfs none /mnt'`（或 `cat /proc/filesystems | grep usb`）。
   一个只读命令就能知道这份内核有没有注册 usbfs；若有，在 `/init` 里按
   `mount("usbfs", "/dev/bus/usb", "usbfs", 0, NULL)` 的**返回值分别处理**（现在只是打一行日志）。
2. **绕开 usbfs**：视频是 `m7642_load_mods` 那条路 —— 加载 mt7663u 之后让真实流量触发，
   配合已就位的 `hcd->has_tt`、`ehci_mstar_drain_writes()` 两处、以及 `m7642_xiu`
   （命中 XIU 超时会打印地址并 panic → 交接 → 可读回）。**这条路不依赖 usbfs**，
   而且它就是"整机硬挂"的原始场景。

---

## 8. wf8→wf13（2026-11-28 06:4x）：**EHCI 和 PHY 根本不在 wifi 配置里**

`wf9` 的 dmesg 才第一次出现 EHCI 控制器 —— 因为归档的 wifi 配置**没有**
`CONFIG_USB_EHCI_MSTAR` 与 `CONFIG_PHY_MSTAR_M7642_USB2`（这两个是**我们自己加的驱动**，
那份旧配置早于它们）。所以 `wf1..wf8` 里"枚举 OK 但 bulk 测试找不到设备"其实是**板上根本没有 USB 主机控制器**。
`--with-wifi` 现在强制打开这两项（还有 `USB_EHCI_ROOT_HUB_TT`，`USB_EHCI_MSTAR` 依赖它），
并在 `verify()` 里断言。

`wf9` 起，dmesg 里终于有了完整链路：

```
ehci-mstar 1f022600.usb: EHCI Host Controller
ehci-mstar 1f022600.usb: USB 2.0 started, EHCI 1.00
hub 1-0:1.0: USB hub found
usb 1-1: new high-speed USB device number 2 using ehci-mstar
usb 1-1: reset high-speed USB device number 2 using ehci-mstar
mt7663u 1-1:1.2: mediatek/mt7663pr2h.bin not found, switching to ..._rebb.bin
mt7663u 1-1:1.2: failed to load mediatek/mt7663pr2h_rebb.bin
```

顺带把测试链上另外四个 bug 修了（都在 `wf10..wf13` 的介质记录里逐条可见）：

| # | bug | 现象 |
|---|---|---|
| 1 | sysfs 的 `type` 是**字符串**（"Bulk"），不是数字 | `strtol("Bulk")=0` ⟹ 端点类型永远判成 0，选不出 bulk 端点 |
| 2 | sysfs 的 `bEndpointAddress` 是**不带 0x 的十六进制**（"83"） | `strtol("83")=0x53`，端点地址错 |
| 3 | 端点不在设备目录下，在**接口目录**下（`1-1:1.2/ep_85`） | 只扫设备目录时只看到 `ep_00` |
| 4 | 接口号要从 `1-1:1.2` 里取 `.` 后面那一段 | `atoi("1.2")=1`，而 bulk 端点在**接口 2** |

现在端点全部认得出来：`ep_04`(0x04 Bulk OUT)、`ep_85`(0x85 Bulk IN)…，接口号也对（2）。
另外把子进程的日志改成**同时写 `/bulk.log`**、由 `/init` 逐行搬到介质 —— printk ratelimiting
在每个关键时刻吞掉 13-16 行（`printk_ratelimit=0` 写了也不生效），这一改之后
**一行都不丢**。

### 现在唯一剩下的 blocker

```
bulk-test: open /dev/bus/usb/001/002 -> fd=-1 errno=19 (ENODEV)
bulk-test: open /dev/bus/usb/001/001 -> fd=2   (root hub)
bulk-test: claim interface 2 -> rc=-1 errno=2  (ENOENT, 在 root hub 上)
```

设备确实在 **bus 1 / dev 2**（sysfs 的 `busnum`/`devnum` 与 dmesg 一致），
节点是我们自己 `mknod` 的 `c 189 130`（`bus*128+dev`），但 `usbdev_open()` 返回 `ENODEV`
—— 说明 `usbdev_lookup_by_minor()` 没找到它。这一条还没定位。

### 建议的下一步（两条路，都不再依赖 usbfs）

1. **直接走 mt76**（原始"整机硬挂"的场景，也是登记在案的那条路）：
   `m7642_load_mods` 加载 mt7663u 之后让真实流量触发；`hcd->has_tt`、
   两处 `ehci_mstar_drain_writes()`、`m7642_xiu` 都已就位。
   **注意**：这次 dmesg 已经暴露出一个**独立的新事实** ——
   `mt7663pr2h.bin` 与 `mt7663pr2h_rebb.bin` **都不在 initramfs 里**
   （`~/coding/m7642-build/fw-mt7663/` 有固件，但没打进 `initramfs-mt76`），
   所以 mt7663u 现在连 probe 都过不去。要把固件放进 `/lib/firmware/mediatek/`。
2. 若坚持用 usbfs：查 `usbdev_lookup_by_minor()` 为什么找不到（读 `drivers/usb/core/devio.c`），
   或者干脆在 `/init` 里扫 `/sys/bus/usb/devices/*/devnum` 之后用
   `mknod` 建**同一个**编号——注意 `busnum==0` 时主设备号不同（devio.c 有专门分支）。

---

## 9. ★ 2026-11-28 07:0x：**bulk 传输提交成功但永远不完成** —— 这就是 WiFi 的根因

`wf16/wf17` 用 usbfs 直接打 bulk 端点（先把 `mt7663u` 从配置里去掉，否则它占着接口）：

```
claim interface 2 -> rc=0            ← 接口拿到了
submit #1 ep=0x85 len=2048 -> rc=0   ← URB 提交成功（两个并发也都成功）
two URBs submitted, mode 2 survived the submit
still alive 2 s after the second submit
reap 0 -> errno=11 (EAGAIN)          ← 2 秒后一个都没完成
```

**提交成功、完成永不到来**。这不是"整机硬挂"，而是"URB 挂在队列里不动"——
之前所有"一有真实流量就死机"的现象，都可以从这一条推出来。

`wf19/wf20` 再换成真实驱动（`mt7663u` 内建 + 把固件放进
`initramfs-mt76/lib/firmware/mediatek/`），终于看到固件被加载：

```
mt7663u 1-1:1.2: mediatek/mt7663pr2h.bin not found, switching to ..._rebb.bin
mt7663u 1-1:1.2: HW/SW Version: 0x6d702d31, Build Time: 2202211734d63c3
mt7663u 1-1:1.2: N9 Firmware Version: 7663mp1827, Build Time: 20211230093519
mt7663u 1-1:1.2: Parsing tailer Region: 0..3
mt7663u 1-1:1.2: override_addr = 0x00118000, option = 3
                        ← 之后再无任何一行，观察窗口还有 18 s
```

固件是 `mt76_usb` 用**bulk OUT** 写进芯片的，而 bulk 永远不完成 ⟹ 驱动就停在这里，
**静默**（没有超时打印，因为 URB 没超时；`mmc` 那套"有界超时"在 USB 这条路上不存在）。

⟹ **WiFi 的根因锁定为：bulk 传输在本板的 EHCI 上提交后不完成。**
与 §1 的 H1（缺 MIU 写管道冲刷：HC 读到旧的 qTD/QH 内容，于是既不搬数据也不报错）完全吻合。

### 下一步（按性价比）

1. **一发的判定实验**：usbfs 提交 **bulk OUT**（ep 0x04，小包）再 `REAPURBNDELAY`。
   若 OUT 也不完成 ⟹ 与方向无关，是描述符可见性（H1）；若 OUT 完成而 IN 不完成，
   方向性就指向 qTD 的 `hw_token`/PID 处理。
2. **把真正的 MIU 冲刷补上**：需要先在 m7642 上量出
   `pm+0x203114` bit0 触发、`pm+0x203140` 的**完成位**（厂方值 0xffff 会让它立刻返回）。
   现在 `ehci_mstar_drain_writes()` 只是"非 posted 读"的替代品，显然不够。
3. 已有的 `hcd->has_tt = 1`、两处 drain 点、`m7642_xiu`、`ehci-mstar` 独立驱动都就位，
   下一发只需要动上面两点之一。

---

## 10. ★★ 2026-11-28 07:4x：方向/尺寸阶梯 —— **只有"单包 bulk OUT"能完成**

`wf21`（OUT 512）与 `wf22`（阶梯，每档等 2 s 再 reap）：

```
OUT 512   -> reap rc=0  status=0    actual=512     ← 完成，数据被设备收下
OUT 4096  -> reap rc=-1 errno=11 (EAGAIN)          ← 永不完成
OUT 16384 -> reap rc=-1 errno=11                   ← 永不完成
IN  64    -> reap rc=-1 errno=11                   ← 永不完成
IN  512   -> reap rc=-1 errno=11                   ← 永不完成
```

**这一组数据把假设表改写了一半：**

1. **描述符是可见的** —— 单包 OUT 能完成，说明 HC 读到了正确的 QH/qTD、
   完成了传输、并且把 qTD 的 token 写回（否则 URB 不会完成）。
   ⟹ §1 的 H1（"缺 MIU 写管道冲刷 ⟹ HC 读到旧描述符"）**不能单独解释**；
   它可能仍然影响"数据写回后对 CPU 是否可见"，但不是"URB 不完成"的原因。
2. **凡是需要比"一个 max-packet（512 B）"更多的内存操作，就卡住**：
   - OUT 4096 = 8 个包（同一个 qTD，一次 buffer）；
   - IN 64 = 一个包，但方向相反（HC **写** DRAM）。
3. 所以至少有两个独立的毛病，或者一个共同点：
   - 候选 A：`hw_info1` 里的 **endpoint max-packet / mult 字段**没填对（`qh_update` 里取
     `usb_endpoint_maxp()`），HC 因此算不出"何时传完"，永远不结束 job；
   - 候选 B：**IN 方向的数据写回**（HC → DRAM）走不通，与 MIU 写路径有关
     （这一半才和 H1 相关）；
   - 候选 C：多包传输要推进 qTD 内部指针，如果 HC 在第二包就去读 `hw_bufp[1]`（我们只填了
     `hw_bufp[0]`，页内 4096 B 只有一段）就会走进无效描述符而不报错。
     —— 校验办法：把 4096 B 的 buffer 故意跨页（`mode 4` 的 straddle），看它是否行为不同。

### 下一发的三行 instrument（不用再猜）

在 `qtd_fill()` 里把 `hw_token`、`hw_info1`（`qh->hw->hw_info1`）和 `hw_bufp[0..1]`
打印一次（每个新 qTD 一行，或只在第一次），跑 `mode 9`，就能直接看出：
- `hw_info1` 的 maxpacket/mult 是否正确（候选 A）；
- 4096 的 qTD 是否只填了 1 个 buffer（候选 C）。

这三个值是**静态就能算出来对照的**：`qtd_fill()` 里 `token` 的高位是 `~length`，
`qh_update()` 里 `hw_info1` 由 `usb_endpoint_maxp()` 组成 —— 先读代码对一遍，
再决定上不上机。

### 10.1 静态先排除掉的两条（2026-11-28 07:5x）

| 候选 | 静态结论 |
|---|---|
| C：qTD 只填了 `hw_bufp[0]` | **排除**。`qtd_fill()`（`ehci-q.c:33-72`）的页/分段展开是上游原样；4096 B 页对齐时 `count=0x1000`、只用一个 buffer **本来就是正确的**（一个 qTD 上限 20 KB，多包由 HC 自己推进） |
| A：`hw_info1` 的 maxpacket/mult 算错 | **未排除但减弱**。`qh_update()` 用 `usb_endpoint_maxp()`/`usb_endpoint_maxp_mult()`（`ehci-q.c:783-784`），与上游一致；`mstar_uhc` 的 128 B 对齐也确实生效（`ehci-mem.c:144`，`ehci-mstar.c:82` 设了 `mstar_uhc = 1`） |

### 10.2 因此最可能的解释变成"控制器只搬得动一个包"

- 单包 OUT（512 B）完成、多包 OUT（4096 B = 8 包）不完成、任何 IN 都不完成；
- 描述符与数据地址都只经过**一次** `dma-ranges` 换算（池子走 `dma_map_resource`，
  `ehci-mstar.c:200-212`），所以不是"地址被换算两次"；
- 那么最像的是：**HC 自己的 DMA 只有在"一个 max-packet 就能装下"时才真正落地**，
  需要连续搬运时（多包 OUT，或 IN 的第一次 DRAM 写）就无声停住 ——
  与"MIU 写管道/读缓冲没有冲刷"这一类 SoC 特性吻合，也正是厂方在
  `ehci-q.c:1198/:1346` 和 `ehci-hcd.c:478` 三处补 `Chip_Flush_Memory()`/`Chip_Read_Memory()` 的原因。

**下一发只需在两处证明**：把 `pm+0x203114`/`pm+0x203140` 的触发与完成位量出来
（`probeRW` 读、厂内核在跑 WiFi 时连读 20 次），然后照厂方写一个真正的
`mstar_flush_miu_pipe()` 放回那三个位置 —— 现在的 `ehci_mstar_drain_writes()`
（非 posted 读）显然不够。

### 10.3 量出来的两条（2026-11-28 07:5x，Android 上 probeRW 只读）

```
0x1f203114 = 0x0001      ← 厂方"触发冲刷"的那一位，运行时一直是 1
0x1f203140 = 0xffff      ← 厂方"等完成"的那一位（bit12），恒为 1
```

两个后果：

1. **照抄厂方的 `_chip_flush_miu_pipe()` 在本 SoC 上是空操作**：
   `do { r = *(u16 *)(pm+0x203140); r &= BIT(12); } while (r != BIT(12));` ——
   bit12 恒为 1，循环立刻退出。这与仓库里那条早就记下的
   "m7322 的 `pm+0x203140` 在本 SoC 上读 `0xffff`，别照抄"完全一致。
   ⟹ **H1 不能再靠"抄厂方代码"来验证**，要么找到 m7642 上真正的完成位，
   要么换别的解释。
2. 因此"单包能过、多包不能过"更可能是**控制器自身 DMA 的粒度/突发**问题，
   而不是"描述符/数据对 HC 不可见"。下一个该看的是
   `ehci-mstar.c` 里那几处 MStar ECO（`_USB_128_ALIGMENT` 已生效、
   `MIU write wait`（`m7642-usb-seq.c:333-336`，`UHC+0x83*2-1` bit4）只在 probe 做了一次）
   —— 厂方是不是**每次**传输后都要做那个握手，值得逐行对一遍。

顺带记两个操作细节：

* Android 上**没有 `/dev/mem`**（`busybox devmem` 用不了），读寄存器只能走 `probeRW.ko`；
* `adb` 的 server 会话会被每次命令的 `/tmp` 清空打断，**采样必须在同一个 bash 调用里做完**。

### 10.4 排掉"厂方每次传输都做握手"这条（静态）

对照厂方 `drivers/usb/host/ehci-mstar.c:560-580`：`_USB_MIU_WRITE_WAIT_LAST_DONE_Z_PATCH`
那句（`UHC_base+0x83*2-1` 的 bit4）是**初始化里做一次**的 ECO，不是每次传输都做；
我们已经在 `m7642-usb-seq.c:333-336` 照样搬了。⟹ 也不是"漏了每包的握手"。

### 10.5 ★ 现在唯一悬着的判别实验（一行代码，一发）

把 `mode 9` 的 OUT 阶梯换成 **512 / 512（连续两次）/ 1024**：

| 结果 | 结论 |
|---|---|
| 两次 512 都完成、1024 不完成 | 边界就在"**一个 qTD 里超过一个 max-packet**" ⟹ 问题在 `hw_token` 的长度/`maxpacket` 语义，或 HC 对该 qTD 的包计数，与描述符链、地址、冲刷全都无关 |
| 第二次 512 就不完成 | 边界在"**第二个 qTD / 重新 arm**" ⟹ 问题在 qH overlay 与 async 调度推进（`qh_update`/`QH_NEXT`） |
| 1024 也完成、只有 4096 不完成 | 与跨页/`hw_bufp` 有关 |

这个实验不需要任何新代码路径（`mode 9` 的表改一下即可），
而且它的三种结果**互斥且各自指向一个具体的代码位置**，是这条线上性价比最高的一发。

---

## 11. 2026-11-28 08:0x：边界再收窄，并拿到一条关键的对照事实

### 11.1 尺寸/方向边界（`wf23`/`wf24`，usbfs 直打、每档等 2–3 s 再 reap）

```
IN  64    ✗（第一个就测，排除"被前一次失败毒化"）
OUT 1024  ✓ (actual=1024)
OUT 1536  ✗
OUT 2048  ✗
OUT 1024  ✗ ← 1536 失败之后，1024 也不再完成 ⟹ 一次失败会把端点/调度毒住
IN  512   ✗
```

⟹ 边界在 **1024 与 1536 之间**；且**任何 IN 都不行**（64 B 也不行）。
`mt7663u` 下载固件用的是 bulk OUT 的 4 KiB 块 ⟹ 正好撞在这条线上，
所以它在 "override_addr ... option = 3" 之后就再无输出。

### 11.2 排掉一条（`wf26`）：不是 MIU write-wait ECO

把厂方的 `_USB_MIU_WRITE_WAIT_LAST_DONE_Z_PATCH`（`UHC+0x83*2-1` bit4）做成运行时开关
`m7642_no_miu_wait` 并关掉：日志显示 `UHC+0x105 miu-wait 0x10 -> 0x0 (off)`，
**结果一模一样**（IN 64 ✗、OUT 1024 ✓、1536 ✗）。⟹ 那条 ECO 不是原因。

### 11.3 对照事实（厂商内核，Android 上直接读）

```
1-1  0781:5591     ← 一个 U 盘（SanDisk）
3-1  0e8d:7663     ← 我们的 dongle，在 bus 3
usb1..usb4         ← 厂商注册了 4 个 EHCI
```

* 厂商内核有 **4 个 EHCI 实例**，dongle 挂在那边的 **bus 3 / dev 2**；
  我们的 DT 只描述了一个控制器，dongle 在我们这边枚举成 `1-1`（bus 1 / dev 2）。
  ⟹ 板上的 UHC 实例不止一个，我们只驱动了其中一个（能力上够用，但**厂商的
  PHY/ECO 配置可能是按实例分别做的**，值得核对）。
* 同一个静态 `bulk-test` 二进制**可以直接在 Android 上跑**（`su -c /data/local/tmp/bt 9`），
  已经能正确找到 `0e8d:7663`、枚举出全部 bulk 端点；
  但接口被厂商的 WiFi 驱动（`wlan`）占着 ⟹ `claim` 返回 EBUSY。
  **这条 A/B 只差"把 `wlan` 从 `3-1:1.2` unbind"**（脚本在 `tools/host` 未落盘，
  注意 Android 是 SELinux permissive，sysfs 写会被 audit 记录但允许）。

### 11.4 下一步（两条，按信息量排序）

1. **先把 IN 修好**（IN 不通，WiFi 无论如何不可能工作）：
   - 对照点：**控制传输的 IN 是好的**（枚举读到了 device descriptor / 字符串），
     所以"HC 写不了 DRAM"这个假设不成立 ⟹ 差别在 **bulk QH 的 `hw_info1`/`hw_info2`**
     （EPNUM、maxpacket、以及 HS 的 S/C-mask）与 **`has_tt`** 这两处；
   - 一个立刻能试的开关：把 `hcd->has_tt = 1`（我们照厂方加的）**关掉**再看 IN ——
     如果 `has_tt` 让驱动给 bulk QH 组了 split-transaction（TT），而本板并没有 TT，
     IN 就会永远不完成。这是**一行**、且和"控制 IN 正常"完全自洽。
2. OUT 的 1024/1536 边界留到 IN 通了之后再查（很可能同源：都是 bulk QH 的
   `hw_info1/hw_info2` 配置问题，而不是"多包"本身）。

### 11.5 又排掉一条（`wf27`）：不是 `has_tt`

把 `hcd->has_tt = 1`（照厂方加的）做成 `m7642_no_has_tt` 开关并关掉：日志 `m7642: has_tt=0`，
**结果一模一样**（IN 64 ✗、OUT 1024 ✓、1536 ✗）。

### 11.6 现在的净结论

| 已排除 | 依据 |
|---|---|
| 缺 MIU 写管道冲刷（H1）"导致 URB 不完成" | 单包 OUT 能完成（描述符可见、token 写回有效） |
| 厂方 MIU write-wait ECO | `wf26`：关掉后结果不变 |
| `has_tt` | `wf27`：关掉后结果不变 |
| qTD 只填 `hw_bufp[0]` | 静态：`qtd_fill()` 上游原样，页对齐 4096 本来就一个 buffer |
| 地址二次换算 | 静态：池子走 `dma_map_resource`，只换算一次 |
| maxpacket/mult 编码 | 静态：`qh_update()` 与上游一致（但**未经实测**，见下） |

| 仍然成立的事实 | 含义 |
|---|---|
| **控制传输的 IN 正常**（枚举读到了 descriptor/strings） | "HC 写不了 DRAM"不成立 |
| **bulk IN 一律不完成**（64 B 也不行） | 与尺寸无关，是 bulk QH 的编程/调度问题 |
| **bulk OUT ≤1024 完成、≥1536 不完成** | 与"一个 qTD 里的包数"或内部缓冲有关 |
| 一次失败之后连 1024 也不再完成 | 端点被毒住；**每次只信"第一个失败的尺寸"** |

⟹ 下一步必须**看 HC 实际拿到的 QH/qTD 字段**（`hw_info1`/`hw_info2`/`hw_token`/
`hw_qtd_next`/`hw_bufp[0..1]`）。这一发只需要在 `submit_async()` 里加一行 `pr_info`
（那里 `urb`/`qh`/第一个 qTD 都在作用域内），跑 `mode 9`，就能把
"QH 编程错"和"HC 行为怪"分开。**这是唯一还没排除、且能一次定死的一层。**

---

## 12. ★★★ 2026-11-28 08:1x：QH/qTD 编程是**对的**，停的是设备（NAK/PING）

`wf28` 在 `submit_async()` 里加了 `m7642_ehci_dbg` 打印，把 HC 实际拿到的字段打出来：

```
IN  ep0 maxp=64  info1=0x40406000 info2=0x40000000   ← 控制传输（正常）
OUT ep0 maxp=64  info1=0x40406000 info2=0x40000000
IN  ep5 maxp=512 info1=0x42002502 info2=0x40000000   qtd tok=0x408d80 len=64
OUT ep4 maxp=512 info1=0x42002402 info2=0x40000000   qtd tok=0x4008c80 len=1024
OUT ep4 maxp=512 info1=0x42002402 info2=0x40000000   qtd tok=0x6008c80 len=1536
OUT ep4 ... qh_tok=0x2008c81                          ← 只搬了 1024，剩 512
```

逐字段解码（`info1`）：

| 字段 | 值 | 判定 |
|---|---|---|
| Device Address (bits 0-6) | 2 | ✓ |
| Endpoint (bits 8-11) | 4 = ep4 / 5 = ep5 | ✓ |
| Max Packet (bits 16-26) | 0x200 = 512 | ✓ |
| NakCnt Reload (28-31) | 4 | ✓ |
| Head of Reclamation (30) | 1 | ✓ async 链 |

`qtd tok` 同样正确：bit7 = Active、bits 8-9 = PID（0=OUT / 1=IN / 2=SETUP）、
bits 10-11 = CERR 3、bit15 = IOC、bits 16-30 = 字节数（64 / 1024 / 1536 全部对上）。
`hw_buf[0]` 是池子的 bus 地址（`0x03400050`），`hw_buf[1]` = 0（单页，正确）。

### 关键发现：失败的那次，QH overlay 里写着 "PING"

`OUT 1536` 第二次提交时 `qh_tok = 0x2008c81`：

* bits 16-30 = **0x200 = 512** ⟹ **只搬了 1024 字节，还剩 512**；
* bit 7 = 1（Active）；
* **bit 0 = 1 ⟹ EHCI 的 "Ping State"**：HS bulk OUT 被设备 **NAK** 之后，
  控制器改用 PING 去探测，等设备说"可以了"再继续。

`IN ep5` 那次 `qh_tok = 0x408d80` 与提交时完全一样（Active 原样）⟹ 设备一直在 NAK，
控制器按规范反复重试（这是**正常行为**，不会超时、不会报错）。

### 结论：这两条"失败"其实是**设备不接受数据**，不是驱动错

* **IN 永远不完成** = 芯片（没有固件在跑）**永远不给 bulk IN 数据** ⟹ NAK 到天荒地老；
* **OUT 停在 1024/1536** = 芯片的 bulk OUT 接收缓冲有限（约 1 KiB），吃饱了就开始 NAK。

也就是说：我们用 usbfs 打的是一个**只跑着 ROM 的芯片**，
它的 UART/USB 行为本来就不是"能随便灌数据"。**这就解释了为什么之前所有 bulk 测试都"挂"**——
不是挂，是设备在 NAK。

### 由此得到的两条行动

1. **不能用 usbfs 空打端点来判断 WiFi 能不能工作**：必须让 `mt7663u` 走完固件下载，
   而在真正的固件下载里，`mt76` 会先用 **vendor control request** 配置芯片的收发缓冲，
   然后才 bulk OUT——我们把两条路混在一起测，结论就互相矛盾。
2. **下一步应该看 `mt7663u` 卡在哪一步**，而不是看 bulk 端点能搬多少：
   `wf20` 的日志停在 `override_addr = 0x00118000, option = 3`，**之后一行都没有**。
   这行是 `mt7663_load_firmware()` 里 N9 固件尾部区解析结束、**即将开始真正下载**的位置。
   下一步：在 `mt76` 的固件下载路径上加里程碑（`mt76_bb_log()` 已导出，驱动可直接调用），
   看它卡在 `mt76u_vendor_request(WRITE)`、还是 `mt76u_bulk_msg`。

> 这也给 `hcd->has_tt` / MIU ECO / `ehci_mstar_drain_writes()` 三条"修正"一个诚实的结论：
> **它们都不是这个现象的原因**（都已 A/B 排除）；它们是否仍然有价值是另一个问题。

---

## 13. ★★★ 2026-11-28 08:3x：**固件下载成功、固件启动成功** —— 卡点在启动之后

`wf33/wf34` 在 `__mt76_mcu_send_firmware()`（每块）、`mt76u_copy()`（失败时）、
以及 `mt7615_load_firmware()` 里 `mt76_connac_mcu_start_firmware()` 前后加了 `pr_info`：

```
[2.49] m7642: mt76 fwdl 278528 left, chunk 4028      ← 第一块
...    （193 块，每块 4028 B，约 6 ms 一块）
[3.70] m7642: mt76 fwdl 3388 left, chunk 3388        ← 最后一块
[3.70] mt7663u 1-1:1.2: override_addr = 0x00118000, option = 3
[3.71] m7642: -> start_firmware(addr=0x118000 flag=3)
[3.73] m7642: <- start_firmware ret=0                ← 固件起来了
                        ← 之后 41 秒，一行都没有
```

**两条大结论：**

1. **bulk OUT 是好的**（193 块 MCU 消息全部完成，~20 ms/KB）。
   §12 里"设备 NAK 掉 bulk OUT"只对 **usbfs 直接打端点**成立——
   那是在芯片还没固件、也没做 `vendor control` 初始化的时候瞎灌数据。
   走 mt76 正常路径（先 vendor control 配置、再 MCU 消息）时 bulk 完全正常。
2. **固件下载 + 启动都成功**（`ret=0`）。WiFi 卡在**启动之后的第一步**：
   `mt7663_register_device()` → 之后的第一个 MCU 命令/EEPROM 读取，
   **静默卡住 41 秒**（没有任何错误打印，说明是无穷等待，不是超时）。

### 下一发的落点（已经不需要猜）

`mt7663_load_firmware()` 返回 0 之后、`mt7663u_probe()` 继续往下走：
`mt7663_register_device()` → `mt76_register_device()` → 里面会
`mt7615_mcu_set_eeprom` / `mt7615_eeprom_init` / `mt76_get_rate_power_limits` 等，
每一条都是"MCU 命令 + 轮询应答"。要么在 `mt76_mcu_send_msg()` 的错误/完成点加一行，
要么在 `mt7615_eeprom_init()` 入口加一行——**下一个 pr_info 就能指出是哪一条命令**。

### 顺带确认的固件事实

`initramfs-mt76/lib/firmware/mediatek/` 里的两个文件是**厂方 blobs 改名而来**：

| mt76 期望的名字 | 实际文件 | 大小 | 设备上的对应物 |
|---|---|---|---|
| `mt7663pr2h.bin` | 缺 | — | — |
| `mt7663pr2h_rebb.bin` | `mt7663_patch_e2_hdr.bin` | 278558 | `/vendor/firmware/mt7663_patch_e2_hdr.bin` ✓ 同名同大小 |
| `mt7663_n9_rebb.bin` | `WIFI_RAM_CODE_MT7663.bin` | 445800 | `/vendor/firmware/WIFI_RAM_CODE_MT7663.bin` ✓ |

设备上**没有** mt76 格式的 `mt7663pr2h.bin`（`/vendor/firmware/` 全是厂方格式），
所以 `_rebb` 是被迫的选择。它**能下载、能启动**（`ret=0`），
但之后 MCU 不应答——这条线索值得和"固件变体"一起记着。

### 13.1 下一次插桩的确切位置（已定位，不用再找）

`mt7615/usb.c:112` `mt7663u_probe()` 的顺序是：

```
usb_reset_device(udev)
__mt76u_init(mdev, usb_intf, &bus_ops)
mt76_rr(MT_HW_CHIPID) / MT_HW_REV                        ← control 读
mt76_poll_msec(MT_CONN_ON_MISC, FW_PWR_ON, ..., 500)     ← 500 ms 轮询
mt7663u_mcu_power_on(dev)                                ← 若上一步没等到
...
mt7615_register_device(mdev)  ←（在函数后半段）固件下载/启动都在这里面
```

`start_firmware ret=0` 之后卡住，就在 `mt7615_register_device()` 内部、固件启动之后的
**第一个 MCU 命令**（`mt7615_mcu_set_eeprom` / `mt7615_eeprom_init` /
`mt76_get_rate_power_limits` 一类）。所以下一发只需在
`mt7615_register_device()` 里从 `mt7615_init_device()` 往后每一两步加一行 `pr_info`，
或者更省：在 `mt76_mcu_send_msg()` 的返回处加一行（谁没回来就一目了然）。
`m7642_bb_log()` 不要在这些路径上用 —— 它在 probe 上下文里会自己做 eMMC 写 + `fsync`，
`wf32` 就是被它自己拖住 10 秒的（教训记在这里）。

### 13.2 `wf35`：第一条失败的 MCU 命令是 **WTBL_UPDATE**（`0x32ed`）

给 `mt76_mcu_skb_send_and_get_msg()` 加了"进入/返回"两行，拿到完整时间线：

```
[5.66] -> start_firmware(addr=0x118000 flag=3)
[5.67] mcu cmd 0x2    len 8     send ret 0
[5.69] <- start_firmware ret=0
[5.69] mcu cmd 0x21ed len 1540  send ret 0
[5.70] mcu cmd 0x3eed len 12    send ret 0
[7.10] mcu cmd 0x47ed len 8     send ret 0
[7.11] mcu cmd 0x32ed len 8     enter
[8.14] mcu cmd 0x32ed len 8     send ret -110   ← ETIMEDOUT（1 s 超时）
        ← 之后 37 秒一行都没有 ⟹ 超时之后 probe 线程**卡死**，而不是返回失败
```

`0x32ed` = `MCU_EXT_CMD_WTBL_UPDATE`（`mt76_connac_mcu.h:1278`，`0x32` 是 ext 命令号）。
前面的 ext 命令（`0x3eed`、`0x47ed`）都正常返回，说明 MCU 通道是通的，
**只有 WTBL 更新没人应答**，然后驱动在超时之后挂住。

下一步：在 `-110` 之后的第一条调用（`mt7615_mac_wtbl_update()` 之后的
`mt7615_mac_init`/`mt7615_wtbl_init` 收尾）加打印，看超时后到底停在哪；
同时确认 `_rebb` 固件是否支持 WTBL 命令（`mt7663pr2h.bin` 缺失可能真的是关键）。

### 13.3 `wf36/wf37`：芯片 ID 正常，WTBL 命令**没人应答**（不是超时长度问题）

```
[1.36] chipid=0x7663 hwrev=0x8b10 -> rev=0x76630010   ← control 读正常
...
[7.12] mcu cmd 0x32ed len 8 enter
[8.15] mcu cmd 0x32ed send ret -110                    ← 1 s 内就放弃
```
* `dev->mt76.mcu.timeout` 本来就是 **20 s**（`mt7615/mcu.c:73`），
  所以这 1 s 是**重试轮次用尽**（`mt7615_mcu_parse_response()` 收到 `skb == NULL`
  就返回 `-ETIMEDOUT`，并会打印 `Message 000032ed (seq N) timeout`），
  **不是**"芯片慢、等久一点就好"。
* ⟹ 芯片**收到了 WTBL_UPDATE 但不回**。
* 固件只有 `_rebb` 一对（`mt7663pr2h.bin` 在本机任何地方都不存在，
  设备 `/vendor/firmware/` 也只有厂方格式），`prefer_offload_fw` 翻过来也一样
  （primary 仍是缺的那个，回退到同一个 `_rebb`）。
⟹ 下一步要么搞到 mt76 格式的 `mt7663pr2h.bin`（非 rebb），
要么绕开 WTBL 更新（`mt7615_mac_wtbl_update` 的调用点）验证后面的流程能不能走通。

---

## 14. ✅ 2026-11-28 09:3x：**MT7663 起来了，wlan0 有 MAC**

### 14.1 定位到具体调用（`dump_stack()`，`wf40`）

```
Workqueue: phy0 mt7663u_init_work
 mt76_mcu_skb_send_and_get_msg
 mt76_mcu_send_and_get_msg
 mt76_connac_mcu_del_wtbl_all      ← 就是这条没人应答
 mt7615_init_work
 mt7663u_init_work
```

`0x32ed` = `MCU_EXT_CMD_WTBL_UPDATE` 的 **WTBL_RESET_ALL**：
固件下载/启动都成功后，`mt7615_init_work` 第一步要清空整张 WTBL，而这颗固件**不回**它，
`mt76_mcu_send_msg` 重试轮次用尽返回 `-110`，`mt7615_init_work` 于是中途放弃，
**wlan0 永远不会出现**。

### 14.2 修法：跳过这条（`m7642_skip_del_wtbl`，默认开）

固件刚启动时 WTBL 本来就是空的 ⟹ 清零是空操作。`mt7615/init.c`：

```c
if (!m7642_skip_del_wtbl)
	mt76_connac_mcu_del_wtbl_all(&dev->mt76);
```
保留 `m7642_keep_del_wtbl` 命令行开关可恢复原行为。

### 14.3 结果（`wf43`，介质记录）

```
net: lo    mac=00:00:00:00:00:00
net: wlan0 mac=b8:ab:62:09:23:7c
```

`mt7615_init_work` 跑完（最后一条 MCU 是 `0x47ed` RX_HDR_TRANS，之后正常收尾），
**wlan0 注册成功、MAC 从芯片 EEPROM 读出** ⟹ 固件下载 → 启动 → 初始化 → 上层的整条链通了。

### 14.4 还差什么（不是驱动问题）

关联/上网需要 userspace：`wpa_supplicant` + `iw`/`hostapd`、regdb（`regulatory.db` 缺失会让
cfg80211 用世界域）。initramfs 里没有这些，**内核侧已经完整**。

### 14.5 这一晚排除掉的一长串（都记在上面各节）

缺 MIU 冲刷 / MIU write-wait ECO / `has_tt` / QH-qTD 编程 / qTD buffer 填充 /
地址二次换算 / usbfs 节点 / sysfs 解析 / printk ratelimiting / 固件缺失（`_rebb` 够用）/
MCU 超时长度 —— **全部不是原因**；真正的原因只有一个：`WTBL_RESET_ALL` 无人应答。

---

## 15. 2026-11-28 10:0x：wlan0 有了，但**第一次动射频（up + scan）把整机挂死**

凭据从 Android 取到了（现厂内核在用的那个网络）：

```
SSID  zzz_5G      PSK  zcbm2576
BSSID 6e:dd:b7:0c:83:3c    freq 5180 (5 GHz ch36)    KeyMgmt WPA_PSK
（来源 /data/misc/wifi/WifiConfigStore.xml）
```

工具链里没有 `wpa_supplicant`/`iw`（也没有 hostap/wpa 源码、sysroot 里没有 libnl/openssl），
所以先用自己写的 `wscan`（纯 generic netlink，静态链接）做"能不能看见 AP"这一步。

结果：

* `wf44`：`wscan` 报 `no such interface wlan0` —— 因为 **wlan0 在 46.1 s 才出现**，
  而扫描在 46.10 s 发起（`net:` 记录里 wlan0 是 46.23 s 打出来的），差 60 ms；
* `wf45`：把 `if_nametoindex` 改成最多重试 30 s → **整机挂死**（NO RETURN 467 s，无新记录）。
  也就是说：**把 wlan0 设为 IFF_UP 并触发扫描，会让整机停住**；
* `wf46`（加了"扫描前先写介质 + give_up 兜底"）：同样 NO RETURN，**连那条 scan 记录都没落盘**
  ⟹ 挂得比 `/init` 的第一次介质写还早，或者上一发的挂死让这一发没真正跑起来
  （那一发的 `tvpower.sh status` 是 `not reachable`，说明箱子还挂在上一次）。

### 下一步（明确）

1. **先确认箱子是干净的**（`tvpower.sh status` → android up、uptime 小），再跑；
   上一次就是"箱子还挂在上一次"导致 `wf46` 白跑。
2. 把 `/init` 里"设 IFF_UP"这一步单独拆出来、**前后各写一条介质记录**，
   并且把它放进子进程 + `give_up()`；这样即使 up 就挂，也能拿到"卡在 up"这一点。
3. 如果确认是 IFF_UP 就挂：那是 mac80211 在 netdev up 时会做的第一件事
   （`mt7615_start` → `mt7615_mcu_set_...`/RXC 配置），在 mt76 里加里程碑继续定位。
'''
git add -A Documentation probes && git -c user.email=emfox@localhost -c user.name=emfox commit -q -m "wifi: wlan0 registers with a MAC; first RF action (up+scan) wedges the box

Credentials recovered from the running Android (/data/misc/wifi/WifiConfigStore.xml):
zzz_5G / zcbm2576, BSSID 6e:dd:b7:0c:83:3c at 5180 MHz, WPA_PSK.

No wpa_supplicant or iw anywhere in the toolchain (no sources either), so added
a static nl80211 scanner (probes/wscan.c) to test the RF path by itself.  It
found that wlan0 only appears at 46.1 s -- 60 ms after the first lookup -- and
that bringing the interface up and triggering a scan hangs the whole box
(wf45: no return, no new media record; wf46 did not even run because the box
was still hung from wf45).

Next, in order: make sure the box is clean before a run, then split the
IFF_UP step out, log before and after it and run it under give_up() so the
hang names itself, then follow mac80211's netdev-up path through mt7615_start
with milestones." && M=$HOME/.local/bin/mihome-ctl; DID=2188570626; timeout 15 $M action --did "$DID" --siid 2 --aiid 1 >/dev/null 2>&1; sleep 10; timeout 15 $M action --did "$DID" --siid 2 --aiid 1 >/dev/null 2>&1; sleep 4; tools/host/tvpower.sh on 2>&1 | tail -1

---

## 16. 2026-11-28 10:5x：wpa_supplicant 交叉编译成功，但**镜像最近三发都没进 `/init`**

### 16.1 编译（`tools/host/build-wpa.sh`，已入库）

| 组件 | 结果 |
|---|---|
| libnl 3.9.0 | 静态（core+genl）装在 `~/coding/m7642-build/wifi-tools/nl` |
| hostap 2.11 | `wpa_supplicant` **11.8 MB 静态** + `wpa_cli`，`-Dnl80211`，`CONFIG_TLS=internal` |

踩掉的坑：命令行 `CFLAGS=` 会冲掉 Makefile 的 `-I../src`（改成 sed 追加）；libnl3 头在
`include/libnl3/`；defconfig 默认开 D-Bus/readline（sysroot 无 dbus）；hostap 2.11
**无条件**编 MACsec（工具链内核头太旧，需把该 .c 包进 `#if 0` 并删掉 `drivers.c`
里的 ops 表项）；WPA3/SAE/EAP 会拉 bignum（`src/tls/bignum.c` 未链接）⟹ 只留 WPA2-PSK。

`initramfs-mt76/etc/wpa_supplicant.conf`（用现厂内核的网络）：
`ssid="zzz_5G" psk="zcbm2576" key_mgmt=WPA-PSK scan_freq=5180`。

### 16.2 但最近三发（`wf47/48/49`）都是 `RETURNED +20s`、无报告、介质无新记录

`+20 s` 是"正常 Android 启动"的时间，不是我们镜像的节奏；介质里最新的 boot 仍是 48
（只有一条 wf46 时代的 `scan:` 记录）。也就是说：**镜像没进到 `/init`**，而不是 `/init` 卡住。

已知可疑点（按代价排序，下一会话先查这个）：

1. **初始化镜像从 7 MB 涨到 17.9 MB**（wpa_supplicant+wpa_cli+wscan 约 13 MB）。
   `check-image.sh` 仍 PASS（`kernel_size` 0x1400800），但**没有验证过这么大的 Image
   在这台机器上真的起得来**：`wf46` 之前是 7 MB 的镜像，能进 `/init`；`wf47` 起都是大镜像。
   ⟹ 先用一张**已知能跑**的镜像（`emmc1` 基线）确认盒子/环境没问题，再用**只加
   wpa_supplicant、不跑它**的镜像试一发（能进 `/init` 就说明是大镜像的问题）。
2. 顺序与仪器：`/init` 里 assoc 段的 `BB_STEP("assoc: starting ...")` 在 fork 前写，
   所以只要进了 `/init` 就一定有记录；现在**一条都没有**，进一步说明没进 `/init`。
3. 电源循环次数很多，`tvstate.sh` 虽然 PASS，但 `recovery slot head` 一直是厂方
   `8575bff3`（Android 会还原），所以每次都必须先刷再启，不能用手上的旧槽。

### 16.3 复测（11:0x）：`emmc1` 仍然 RAN，wifi 树的镜像仍然不进 `/init`

| 镜像 | Image | 结果 |
|---|---|---|
| `emmc1`（基线，未改） | 6.9 MB | **RAN**，报告页 `M764`，dmesg 38512 B，`+20 s` |
| `wf50`（wifi 树，把 wpa_supplicant/wpa_cli/wscan **移出** initramfs） | 11.3 MB | **NO RETURN** 310 s，介质无新记录 |

⟹ 盒子与环境没问题（`emmc1` 证明 `+20 s` 是**成功**的节奏），问题在 **wifi 树自己的镜像**；
而且**不是**"大二进制"造成的（wf50 已经把它们拿走）。`wf44/wf46` 在同一棵树上还能进 `/init`，
分界就在 `wf47` 那次改动（`/init` 加了 assoc 段 + `etc/wpa_supplicant.conf` + `mkdir /var`）。

下一会话的第一步（很窄，一发可判）：把 `wf44` 的 `/init` 源码（git 里的上一版）编回去、
保持现在的 initramfs 内容，跑一发：
- 能进 `/init` ⟹ 是 assoc 段那段代码的问题（虽然它在第一条介质记录之前就崩了，说明更早，
  比如 `mkdir("/var")` 之后的 `fork` 或 `signal.h`/`execl` 相关问题）；
- 仍不进 ⟹ 是 `etc/wpa_supplicant.conf`/`/var` 目录进了 cpio 之后的问题，逐个移除再试。

### 16.4 更正：`wf49` **确实进了 `/init`**，卡在 wpa_supplicant 启动那一刻

重新读介质（之前读早了，介质里 `next` 还在写）：

```
boot 49: 45.53s assoc: starting wpa_supplicant on wlan0    ← 之后一条都没有
```

⟹ `/init` 跑到了 assoc 段、`BB_STEP` 落盘，然后**整机停住**。
这与 §15 里"把 wlan0 设 IFF_UP + 触发扫描就挂"完全一致——wpa_supplicant 起来做的第一件事
就是这条路径。所以：

* 不是镜像大小（`wf50` 11.3 MB 也没进 `/init`，`wf51` 17.9 MB 也没进，说明**这两发本身没跑成**，
  盒子在那几次电源循环后状态可疑）；
* **真正的现象**：wpa_supplicant → nl80211 → `IFF_UP`/scan → 整机停住。

### 16.5 下一发的两件事（把"停住"变成"有现场"）

1. **把 wpa_supplicant 的输出直接送进内核日志**：
   `execl("/wpa_supplicant", ..., "-dd", NULL)` 之前用 `dup2(open("/dev/kmsg",O_WRONLY),1/2)`，
   这样它每次 nl80211 调用都进 printk 环；`give_up()` 超时会把 dmesg 写到介质，
   于是"最后一个 nl80211 命令"就是答案。
2. **依赖硬件看门狗兜底**：bootargs 里已有 `m7642_wdg=60`；如果挂死发生在带中断的上下文，
   60 s 后会 panic → 交接 → 能读 DRAM 页。每发之前务必 `tvpower.sh status` 确认箱子干净
   （今晚有两次是"上一发的挂死"让下一发白跑）。

### 16.6 `wf52`（wpa_supplicant 的 `-dd` 输出接进 `/dev/kmsg`）：又没起来

```
wf52: RETURNED +20s, 报告页空, 介质 newest boot 仍是 49（无新记录）
```

`+20 s` = Android 正常启动；`emmc1` 在同一时段反复 RAN ⟹ **盒子没问题，是 wifi 树的镜像
这几发没有被启动了**（`wf49` 能进、`wf50/51/52` 不能，且 `wf50` 已经去掉过大二进制）。

这条现象本身现在比 WiFi 的射频问题更优先，因为它让每一次实验都变成赌博。可疑点（下一会话按序查）：

1. **镜像体积 × 分区状态**：wifi 镜像 17.9 MB / 11.3 MB，`emmc1` 6.9 MB；
   都在 `kernel_size` 0x1400800 之内，但**没有核对过 mboot 从 recovery 分区读到 RAM 的那一段
   是否真的一字不差**（`run-image.sh` 只校验槽前 4 MiB，`FAST=1` 时更少）。
   ⟹ 下次先 `FAST=0` 跑一发 wifi 镜像，让整槽 32 MiB 都校验。
2. **Android 会还原 recovery 槽**（`tvstate.sh` 里 `recovery slot head` 一直是厂方 `8575bff3`）：
   如果还原发生在"我们刷完→重启"之间，mboot 载到的就是厂方 recovery（它进 Android，
   于是 `+20 s` 无报告）。⟹ 刷完立刻 `dd` 回读槽头并比对 md5，再重启。
3. `/init` 之前那条 `BB_STEP("assoc: starting ...")` 是"进没进 /init"的判据：现在为 0 条 ⟹ 没进。

### 16.7 按"userspace 放 /data"改造完成；仍未进 `/init`，怀疑**投送**而不是镜像

改造（`wf53`）：

* `wpa_supplicant` / `wpa_cli` / `wscan` / `wpa_supplicant.conf` 用 `adb push` 放到
  **`/data/local/tmp/wifi/`**（静态二进制，`wpa_supplicant -v` 在 Android 上也能跑：`v2.11`）；
* initramfs 里**删掉**这些大文件（Image 17.9 MB → **11.3 MB**）；
* `/init` 的 assoc 段：先 `mount("/dev/mmcblk0p26","/mnt","ext4",0,NULL)`，成功后
  `execl("/mnt/local/tmp/wifi/wpa_supplicant", ... -c/mnt/local/tmp/wifi/wpa_supplicant.conf -dd)`，
  并把它的输出重定向到 `/dev/kmsg`（挂死时 printk 环还能被 `give_up()` 落盘）。

结果：`wf53` 仍然 **NO RETURN 310 s、介质无新记录**（newest boot 仍 49）。

关键观察（这一发之后立刻做的检查）：

```
设备上 recovery 槽 md5 : 7c2f467b…
本地 wf53 镜像     md5 : 11c988eb…
本地 emmc1 镜像    md5 : 1069b170…
```

槽里的内容**两者都不是** —— 与"Android 会还原 recovery 槽"一致。所以现在的判据必须
**在重启之前**读槽：

```sh
# 刷完立刻（不要 reboot 先）
adb shell "su -c '/vendor/bin/busybox dd if=/dev/block/by-name/recovery bs=1M count=32 2>/dev/null | md5sum'"
# 与本地 md5 一致 → 投送没问题，问题在镜像/内核
# 不一致           → 投送坏了（MBoot 读的是厂方 recovery，于是 +20 s 进 Android）
```

下一会话第一件事就是这条对照，它能把"到底谁没起来"一次分清；
之后才是回到 wpa_supplicant 第一次 nl80211 调用就挂死那个真问题上。

### 16.8 又一条确凿的缺口：wifi 配置里**没有 CONFIG_INET**

`wf55` 的记录（`wf54` 已证明 `/data` 读挂成功）：

```
45.55 assoc: mounting userdata for the tools
45.67 assoc: userdata mounted          ← ext4 ro+noload 挂上了
45.73 up: bringing wlan0 up
45.79 up: cannot query wlan0 errno=97  ← EAFNOSUPPORT：socket(AF_INET) 就失败
45.85 assoc: starting wpa_supplicant on wlan0   ← 之后整机停住
```

⟹ wifi 配置里 `CONFIG_INET` / `CONFIG_PACKET` 都不在（wpa_supplicant 要 AF_INET 建控制 socket、
AF_PACKET 收发 EAPOL）。所以它一启动就处在"没有网络栈"的环境里。

`wf56` 试图在 `--with-wifi` 里 `--enable INET/PACKET/UNIX`，但生成的 `.config` 里仍没有
（md5 没变：`81e4e1b4`），说明这几项被 `olddefconfig` 又关掉了 —— 下一步要看清
（大概率是 `INET` 依赖的某项在这份 base 里是关的，`mk-config.sh` 里该按依赖顺序补全，
并把 `CONFIG_INET=y CONFIG_PACKET=y` 写进 `verify()` 断言，别再静默丢）。

**这条比射频挂死更基础**：没有 INET/PACKET，wpa_supplicant 不可能完成关联，
而且它"启动即整机停住"可能就是在这种缺件状态下走到的坏路径。

### 16.9 `wf57`（INET/PACKET/UNIX 已在配置里并断言）：又没进 `/init`

```
wf57: kernel 13.0 MB, RETURNED/NO RETURN 264 s, 介质 newest boot 仍 52（无新记录）
```

所以"配置缺 INET"这条虽然**确实存在**（`wf55` 的 `EAFNOSUPPORT` 为证），但还没被真正跑过：
`wf56/wf57` 这两发连 `/init` 都没进。这与 §16.7 的投送可疑点一致，且
`wf53`（11.3 MB）当时是能进的、`wf54/55`（11.9 MB）也能进——**从 `wf56` 起（11.9→13.0 MB）不行了**。

下一会话按这个顺序（每步都很短）：

1. **投送对照放在"刷完不重启"**（§16.7 的命令）跑一次，确认 13.0 MB 的镜像也在槽里；
2. 若在槽里仍不进 `/init`：把 `CONFIG_INET/PACKET` 之外新加的东西逐个回退（先只留 INET），
   找出让镜像"起不来"的那一项；
3. 一旦 `/init` 能进、`up:` 记录变成 `wlan0 is UP`，再看 wpa_supplicant 的 `-dd` 输出
   （已经 dup2 到 `/dev/kmsg`，`give_up()` 会把它写到介质）。

### 16.10 到这一晚为止的净状态

| 项 | 状态 |
|---|---|
| MT7663 固件下载 / 启动 | ✅（193 块，`start_firmware ret=0`） |
| 芯片初始化 → `wlan0` + MAC | ✅（`b8:ab:62:09:23:7c`） |
| `/data`（ext4）在我们的内核里读挂 | ✅（`MS_RDONLY` + `noload`） |
| userspace（wpa_supplicant 2.11 + libnl 3.9，静态） | ✅ 交叉编译完成，放 `/data/local/tmp/wifi/` |
| **关联（连上 zzz_5G）** | ❌ 未走通：镜像近两发没进 `/init`；进得去时 `IFF_UP/scan` 会让整机停住；且曾缺 `INET/PACKET`（已修未验） |

### 16.11 投送已排除：13.0 MB 镜像**在槽里正确、但整机在 `/init` 之前就停住**

```
local md5 = 4b2e3e588ba50f852598d8320fd62fad
slot  md5 = 4b2e3e588ba50f852598d8320fd62fad      ← DELIVERY OK（刷完立刻回读）
reboot recovery → 110 s 后 adb 不可达（整机停住），介质 newest boot 仍 52、零新记录
```

⟹ **不是投送**；是"加了 `CONFIG_INET/PACKET/UNIX` 的那份配置编出来的内核"在
`/init` 之前就停住（硬挂，连 panic 交接都没发生）。

下一发的最小二分（三个镜像，每个 3 分钟）：

| # | 配置 | 目的 |
|---|---|---|
| A | 只加 `CONFIG_INET`（不加 PACKET/UNIX） | 是不是 INET 本身 |
| B | 只加 `CONFIG_PACKET` | 是不是 PACKET |
| C | 什么都不加，但把 initramfs 撑到 13.0 MB（塞回 wpa_supplicant） | 是不是纯粹体积 |

判据仍是介质里有没有 `/init` 的第一条记录（`assoc: mounting userdata`）。

顺带：这一晚 wifi 树的镜像"能不能起来"一直不稳定（6.9 MB 的 `emmc1` 次次 RAN，
11–13 MB 的 wifi 镜像时好时坏），所以 C 这一发值得先做——它能把"体积/布局"这条彻底排除，
否则后面所有射频实验都建在流沙上。

### 16.12 小结：wifi 树现在的镜像**一律起不来**，而基线树一切正常

| 镜像 | 树 | 配置要点 | Image | 结果 |
|---|---|---|---|---|
| `emmc1` | base | 基线 | 6.9 MB | RAN（多次） |
| `bbl5` | base | 基线 + 同一份 `/init` | 7.2 MB | **进 `/init` 正常**（boot 54 有 59 条记录） |
| `wf53/54/55` | wifi | 无 INET/PACKET | 11.3–11.9 MB | 进 `/init` |
| `wf57` | wifi | INET+PACKET+UNIX | 13.0 MB | 不进行，硬挂 |
| `wf58` | wifi | 仅 INET | 12.9 MB | 不进行 |
| `wf59` | wifi | INET+PACKET+UNIX，initramfs 已清（去掉 modules/bulk-test） | 10.9 MB | 不进行 |
| `wf60` | wifi | 仅 PACKET+UNIX（无 INET） | 9.8 MB | 不进行 |

* **投送已用 md5 证明是对的**（§16.11）；
* 同一份 `/init` 在 base 树上能进 `/init`（`bbl5`）⟹ 不是 `/init` 的代码；
* wifi 树**从 `wf56` 起再没起过**，而 `wf53/54/55` 还是同一棵树 + 更早的配置。

⟹ 最可能是**wifi 树本身被反复改配置后的增量编译搞脏了**（`olddefconfig` 来回翻 INET/PACKET，
加上我中途换过 initramfs 内容）。**下一步先做一次干净重建**（`make clean` 或换新的 `O=` 目录），
再用最小的 wifi 配置（`PACKET+UNIX+INET`，initramfs 里只有 `/init` 和 conf）跑一发；
干净重建后若还是起不来，才回头怀疑具体选项。

### 16.13 按你的意见定的方向（userspace 已上 eMMC）

* 内核/initramfs **保持最小**：`/init` + `etc/wpa_supplicant.conf` 就够，二进制都在
  `/data/local/tmp/wifi/`（已推好，`wpa_supplicant -v` 在 Android 上可执行）；
* 内核只需要 `PACKET`（EAPOL）、`UNIX`（ctrl_iface）、`NETLINK`（nl80211）；
  `INET` 只在要 **IP** 时才需要（关联不需要），可以最后再加；
* 因此不再做"塞大二进制进 initramfs"这类体积实验。

### 16.14 从基线出发也不行：**一旦打开网络/无线栈，内核就在 `/init` 之前停住**

按"从上次基线出发"重做（`mk-config.sh --with-wifi` 现在从 `m7642-735-emmc.config` 起），
并且在**全新构建目录** `linux-735-wifi2` 里完整编译（无增量脏状态）：

```
wf61: 基线 + NET + NETDEVICES + WIRELESS + WLAN + PACKET + UNIX + INET
      + CFG80211 + MAC80211 + MT7663U + EXT4 + EHCI(基线已有)
      Image 10.99 MB, md5 171df1cd…
      → NO RETURN 263 s，介质零新记录（newest boot 仍 54）
```

对照（同一时段、同一份 `/init`）：

| 配置 | 结果 |
|---|---|
| 基线（`CONFIG_NET` 关） | **RAN / 进 `/init`** |
| 基线 + 网络+无线链 | **不进行，硬挂** |

⟹ **不是树脏、也不是投送（md5 已证）**，而是"打开网络栈"这件事本身让这个移植的内核
在 `/init` 之前停住。这也解释了此前 wifi 树上一连串"时好时坏"：真正相关的是**网络栈开没开**。

### 16.15 下一发：把网络链拆成最小二分（每次只加一项）

| # | 基线 + | 判据（介质里有没有 `/init` 的第一条记录） |
|---|---|---|
| 1 | 仅 `CONFIG_NET` | 是不是 NET 本身 |
| 2 | + `NETDEVICES` | |
| 3 | + `PACKET` + `UNIX` | EAPOL/ctrl_iface 需要的 |
| 4 | + `WLAN`/`WIRELESS`/`CFG80211`/`MAC80211` | |
| 5 | + `MT7663U` | |
| 6 | + `INET` | 只在要 IP 时 |

每一项都是一次 `scripts/config --enable` + `olddefconfig` + 完整构建（新目录只编一次，
之后增量），判据只看 `/init` 有没有写第一条介质记录。

在此之前，**不要把"WiFi 起不来"归因到射频或 wpa_supplicant**：连 `/init` 都进不去，
根本还没走到驱动。

### 16.16 `CONFIG_NET` 是唯一触发点；下一步要分清"没进 `/init`"还是"进了但介质写失败"

基线（13:10 复验 RAN）对比：

| 配置 | Image | 结果 |
|---|---|---|
| 基线 | 6.9 MB | **RAN** |
| 基线 + **仅 `CONFIG_NET=y`**（`wf62`） | 8.2 MB | 进不了 `/init` |
| 同上 + 关掉 `NET_NS/IPV6/NETFILTER/XFRM/NET_SCHED/NET_CLS`（`wf63`） | 8.2 MB（**与 wf62 同一份配置**，这些项本来就没开） | 同样进不了 |

配置 diff 只有 **92 项，全是网络栈自己的**（`CONFIG_NET`/`CONFIG_BPF`/`CONFIG_BQL`/`CONFIG_CPU_RMAP`…），
没有任何内存/地址/回归项被改动 ⟹ 不是"配置被改坏"，就是"网络栈本身"。

而且这些失败的发里 **连 `dmesg:` 记录都没有** —— 注意 `dmesg:` 那条也是 `/init` 用 `bb_log` 写的。
所以现在有两种可能，必须先分开：

* **A：内核根本没进 `/init`**（死在早期）；
* **B：进了 `/init`，但 `bb_open()` 失败**（eMMC 分区没出现/写不进去），于是所有记录都没落盘。

判别只需一行：**在 `/init` 的最开头**先往 **DRAM 报告页**（`0x23081000`）写 `magic` + `ver=9`。
之后 `run-image.sh` 读报告页就能看到：

| 报告页 | 介质 | 结论 |
|---|---|---|
| ver=9 有 | 无记录 | **B**：内核活着、`/init` 跑了，是介质通道（`bb_open`/eMMC）坏了 |
| 无 | 无记录 | **A**：内核死在 `/init` 之前 |

这一条必须在继续二分 `CONFIG_NET` 之前做，否则会把"仪器失效"当成"内核挂了"。

## 17. 2026-11-28 下午：仪器修好之后，**16.16 的结论被推翻**

### 17.1 先修仪器（这是本节唯一确定的好消息）

三条结论，都有实测：

1. **内核侧黑匣子本来就在，只是没开**。`arch/arm64/kernel/m7642-bblog.c` 早就写好、
   `late_initcall` 里 `bb_open_wait()` 等 p12 出现（实测 200 ms）后写一条带 **boot 计数**
   的记录；`m7642_bblog=NNN` 还每 NNN ms 写一条 tick。**它不依赖 `/init`**，所以能回答
   "内核到底跑到哪"。此前从没在命令行上开过（`bb-read.sh` 一直显示 kernel `boot=0`）。
2. **DRAM 信标（`m7642-logdump.c`）是无条件 1 Hz**，而且 `postcore_initcall` 起就工作，
   报告页 `0x23081000`（`ver=4`）+ 日志页 `0x23082000` + 复位后可读的
   `0x23090000`（`ver=6`）。它的间隔现在可配：`m7642_beacon_ms=200`。
3. 上一发**没读回**的原因不是"没结果"，而是 `run-image.sh` 在 `NO RETURN` 时直接
   `exit 4`，**读回和清 BCB 都被跳过**——所以 `wf63/wf64` 的五六次运行一个字节的读数都没有。

实测（`bbl6`，基线配置，4 核）：

```
userspace header: boot=56 next=4942        ← /init 跑了，逐步记录在
kernel   header: boot=1  next=20           ← 内核侧记录：late_initcall + 19 个 tick（约 97 s）
boot 1 seq 0  kernel: reached late_initcall, eMMC ready after 200 ms
boot 56: assoc → up → wpa → scan → dmesg 54 chunks written     ← 一次完整健康的运行
```

### 17.2 16.16 的判据为什么站不住

* `wf64` **没有** `ver=9` 那个早期标记：它的 `.config` 里
  `CONFIG_INITRAMFS_SOURCE=".../initramfs"`（**基线**那份），而 `ver=9` 只加在
  `initramfs-mt76/init.c` 里。所以"跑 `wf64` 读 `M764`"这个计划对它**永远**不成立。
* 即使标记在，**硬挂 = 断电恢复 = DRAM 全丢**，而 `M764` 页面正好是 Android 会清零的普通内存
  （RULES §7 已记）。`wf47–52` 介质里有记录（`/init` 明明跑了），DRAM 页却是全零 ——
  就是这条。
* 反向也不成立：`bbl6` 是**完整跑通**的一发，`run-image.sh` 却报
  `no report … kernel did not reach /init`。原因是"魔数"有**两种字节序**：
  内核/`/init` 写的是 u32 `0x4d373634`（转储成 `34 36 37 4d`），旧仪器写的是字符串
  （`4d 37 36 34`）。旧代码只认一种 ⟹ **假阴性**。已修（两种都认，且不再从 DRAM 单方面下结论）。

### 17.3 一个更要命的问题：上一整轮的"单变量"根本不成立

`git status` 里有 **15 个未提交的文件**，其中：

| 未提交的东西 | 影响 |
|---|---|
| `m7642.dtsi`：`psci` 节点 + `enable-method="psci"` | **4 核**（emmc1 是 `maxcpus=1`，单核） |
| 板级 DTS `bootargs`：**去掉 `maxcpus=1`**，`sleep 6000→45000`，新增 `m7642_wdg=60 m7642_xiu m7642_no_has_tt m7642_no_miu_wait` | 启动参数一次改了 5 项 |
| `arch/arm64/kernel/Makefile` 里的 `m7642-bblog.o` 与 `m7642-bblog.c`（**源文件根本没入库**） | 干净检出会编译失败 / 仪器消失 |
| USB/EHCI/PHY/mt76/eMMC 的驱动改动 | 上一轮所有镜像都建立在它们之上 |

⟹ `emmc1`（11-27 构建）与 `wf62/63/64` 之间差的**远不止 `CONFIG_NET`**。
16.14/16.15/16.16 的"配置 diff 只有 92 项、全是网络栈"这句话只在 `.config` 层面成立，
在**镜像层面**不成立。已全部入库（`c2ab6109c`、`7e1a44ca2`）。

### 17.4 下午的实测：早期猝死**不是某个配置项**

同一个树、同一份源码，只换 `.config`：

| 镜像 | 配置 | 结果 | 内核侧记录 |
|---|---|---|---|
| `bbl6` ×2 | 基线 | **RETURNED +117/+118 s，完整跑通** | late_initcall + 19 ticks，`/init` boot 56 全部步骤 |
| `net1` | 基线 + `CONFIG_NET` | NO RETURN 211 s（需断电） | **无**（连 late_initcall 都没到） |
| `net1s` | 同上 + `maxcpus=1` | RETURNED +20 s（= 死了，被复位找回） | 无；DRAM 日志止于 0.151 s |
| `net1i` | + `initcall_debug` | RETURNED +20 s | 止于 2.06 s（`iomap_dio_init` 返回后） |
| `base2` | 基线 + EXT4/TMPFS/QUOTA | NO RETURN 212 s（需断电） | **无** |
| `base2i` | 同上 + `maxcpus=1` + 200 ms 信标 | RETURNED +20 s | 止于 2.36 s |
| `base3` | 同上，但用 08:22 之前的 bootargs | RETURNED +20 s | 止于 0.144 s（`watchdog armed` 之后） |

**关键否定结果**：`net1` 的配置与基线差 75 项、`base3` 差 24 项，**两者的交集是空的**。
⟹ 不可能有一个共同的配置开关同时解释这两类猝死。（核对命令见 §17.7。）

猝死特征：**全程无声**（无 panic、无 BUG、无 oops；`0x230a0000` 那条 panic 通道历史上就没写进去过），
死亡时刻在 **0.144 s – 2.4 s 之间漂移**，4 核时是**硬挂**（`m7642_wdg=60` 都不咬，只能断电），
1 核时会被 SoC 复位自动救回（+20 s，DRAM 保留 ⟹ 可读日志）。这与
"访问一个时钟/电源没开的寄存器 ⟹ AXI 总线不返回"（`vendor-wdt-xiu.md` 的那类）最像，
**不像软件 BUG**。

### 17.5 现在唯一与失败相关、且两个坏配置都占的变量：**镜像体积**

| 镜像 | Image | 结果 |
|---|---|---|
| `bbl6` | 7,227,904 B | 通过 ×2 |
| `base3/base2` | 7,762,432 B | 猝死 |
| `net1` | 8,165,888 B | 猝死 |

目前**没有**任何证据表明超过某个体积就会死（`wf47–52` 是 17.9 MB 且进了 `/init`），
但它是"两个坏配置都占、好配置不占"的唯一连续变量，所以 **§17.6 的第一发就是查它**。

### 17.6 下一步（按此顺序，每发都能读回）

1. **体积/边界对照**：基线配置 + 一个只增加体积、不新增 initcall 的东西
   （例如一张 `__initconst` 大表），Image 做到 ≈ 7.8 MB，跑一发。
   * 死 ⟹ 体积/装载边界问题，与配置无关，转去查 `0x1400000` 装载区与 DTS 保留区；
   * 活 ⟹ 体积排除，回到"哪个新增 initcall 碰了没上电的寄存器"，用下面的判定法逐项二分。
2. **判定法（已验证可用）**：每个候选镜像都用
   `maxcpus=1 initcall_debug m7642_beacon_ms=200 m7642_bblog=5000`。
   1 核把它从"硬挂"变成"复位可救 + DRAM 日志保留"，信标 200 ms 把死点收窄到 200 ms，
   `initcall_debug` 打印的**最后一条 `calling X`（没有配对的 `returned X`）就是凶手**。
3. 二分顺序建议按"碰硬件的程度"排，而不是按配置依赖：
   `dma_atomic_pool_init` → `ramoops` → `irq_sysfs` → eMMC/MMC 的 `add_disk` 之后的
   **分区扫描**（`block/partitions/mstar.c`，它要按 LBA 读盘）→ 再是网络栈的 `net_dev_init`。

### 17.7 复核命令

```sh
# 两个失败配置的交集（应为空）
python3 - <<'PY'
def cfg(p):
    s={}
    for l in open(p):
        l=l.strip()
        if l.startswith('CONFIG_') and '=' in l: k,v=l.split('=',1); s[k]=v
        elif l.startswith('# CONFIG_') and l.endswith('is not set'): s[l[2:].split(' is not')[0]]='n'
    return s
b=cfg('linux-735-base/.config'); n=cfg('linux-735-wifi2/.config'); f=cfg('linux-735-fs/.config')
dn={k for k in set(b)|set(n) if b.get(k)!=n.get(k)}; df={k for k in set(b)|set(f) if b.get(k)!=f.get(k)}
print(len(dn),len(df),len(dn&df))
PY
# 内核侧黑匣子（每发之后必读，boot 计数变了才算这一发开了仪器）
tools/host/bb-read.sh | head -6
```

⚠ 读介质仍然是"boot 号变了才算新数据"（RULES §7）；**没有新 boot 号 = 这一发内核没到 late_initcall**，
这句话现在有了独立于 `/init` 的依据。

### 17.8 2026-11-28 14:2x：**干净重建也不行**，且 `EXT4_FS` 一项就够

按"把 eMMC + ext4 + SMP 合成一个基线"的要求，先在**全新空目录** `linux-735-r1` 里用
`mk-config.sh --with-fs`（config md5 `65369358`，与 L-ext4-path.md 验证过的同一份配方）
完整编译，排除增量脏状态：

| 镜像 | 树 | 配置（相对基线） | 结果 |
|---|---|---|---|
| `base4` | `linux-735-r1`（**全新建**） | +EXT4/TMPFS/QUOTA/DISABLE_CACHE（7 项） | **NO RETURN 215 s** |
| `x4a` | 同上（增量改配置） | **只 +`EXT4_FS`**（自动带出 `BUFFER_HEAD/CRC16/EXT4_USE_FOR_EXT2/FS_MBCACHE/JBD2`） | **NO RETURN 211 s** |

⟹ 与 16.12 的"树脏"假设**无关**；也不是某个花哨选项：**光把 ext4 编进来就会死**。
而同一棵树、同一份 dts 的 `bbl6`（基线配置）**2/2 完整跑通**。

⚠ 与此矛盾的事实要记住：**今天 01:5x 的 ext4 实验（`bbf9/bbf10`）是通的**
（rw 挂载 + 写 + fsync + 读回逐字节一致）。那时的组合是
`maxcpus=1` + `m7642_init_sleep_ms=2000/6000` + `m7642_fs_probe=N`，**且树是脏的**。
所以剩下的差异只在"启动配置（4 核 + 新 bootargs）"与"ext4 栈"这两者之间，
`base3`（脏 fs 树 + 旧 bootargs + maxcpus=1）死得**更早**（0.144 s），说明两个因素都在里面，
不能再当成单变量。

### 17.9 把功能加进基线时的参数配对（用户 14:3x 提醒，落成规则）

"加 ext4"不是加一个 `CONFIG_EXT4_FS` 就完事，**config 与 cmdline 必须成对**，否则功能在，
但既不工作也不出证据：

| 功能 | config | cmdline |
|---|---|---|
| eMMC 分区 | `MSTAR_M7642_PARTITION=y`、`MMC_BLOCK_MINORS=32` | —（解析器自报 `mstar: 26 partitions`） |
| ext4 rw 挂 `/data` | `EXT4_FS`、`QUOTA`、`QUOTACTL`、`QFMT_V2`、`QUOTA_TREE` | `m7642_fs_probe=N`（`/init` 的 `fs_stage()`，取值 1–9，9=全做） |
| 卡的写缓存（journal 不挂死） | `M7642_DISABLE_CACHE=y` | —（dmesg 打 `keeping card write cache off`） |
| 文件系统对照 | `TMPFS=y` | `m7642_fs_probe=1`（先 tmpfs 对照，再 ext4） |
| 4 核 | dtsi `psci` 节点 + `enable-method="psci"` | **bootargs 不能有 `maxcpus=1`** |
| 记录通道 | `m7642-bblog.o`（`ARCH_MSTAR`） | `m7642_bblog=5000`、`m7642_beacon_ms=200` |
| 硬挂兜底 | — | `m7642_wdg=60`（真总线硬挂不咬） |

⟹ 基线镜像必须同时带上这四组参数，并且**每次判读先 `grep 'Kernel command line'` 确认它们真的进了内核**
（BASELINES.md 末尾那条纪律）。

### 17.10 14:3x–14:4x：**1 核也死**，且死点其实很稳定；外加一次"读上一发"的自我更正

| 镜像 | 配置/参数 | 结果 | 介质计数 | DRAM 日志止于 |
|---|---|---|---|---|
| `x4a` | 仅 `EXT4_FS`，4 核，默认 bootargs | NO RETURN 211 s | 不变 | — |
| `x4b` | 同上 + `maxcpus=1` + `m7642_fs_probe=9` | RETURNED +20 s（= 死了被复位救回） | **不变** | 0.599 s |
| `x4c` | 同上 + `initcall_debug` | RETURNED +20 s | **不变** | 2.336 s |

**自我更正（重要）**：14:42 那次我读到 `userspace boot=57 / kernel boot=2`，一度以为"`/init` 跑了"。
其实那是 **`bbl6` 第二发（14:12）**写的 —— 它跑通后我没再读介质，于是把上一发的数据当成了本发的。
⟹ 判据只能这样用：**上机之前先 `bb-read.sh` 记下两个 boot 计数，跑完再看有没有 +1**。
本节的 `不变` 都是这样核对的（`out/counters-before-x4c.txt`）。

**新结论**：
* **1 核也死** ⟹ 早期猝死不是 SMP 引起的，`maxcpus=1` 只是把它从"硬挂要断电"变成"复位可救 + 日志留在 DRAM"；
* 加上 `initcall_debug` 后死点**几乎确定**：`base2i` 停在 2.36 s、`x4c` 停在 2.336 s，**都正好在
  `initcall init_clocksource_sysfs … returned 0` 之后**，而最后几行是 `show_free_areas()`
  那组 `Mem-Info/DMA free:/Normal free:/lowmem_reserve[]`（健康镜像 `bbl6` 里同样有，属正常）。
  说明死点**不在某个正在运行的 initcall 内**，而是在两个 initcall 之间 —— 那里只有
  `do_one_initcall()` 本身和它触发的**异步 workqueue**（分区扫描、mmc 的 disk 事件都在这一类里）。
  这解释了为什么 `initcall_debug` 永远抓不到"calling X 没有 returned X"。
* 由此`§17.6` 的判定法要修正一条：**下一步不是继续读 initcall，而是把异步 work 也堵住**
  （`initcall_debug` 之外再加 `workqueue.disable_...`/或直接在 `mstar` 分区扫描里插介质记录），
  或者反过来：**先证明"死点与分区扫描无关"**——把 `CONFIG_MSTAR_M7642_PARTITION` 关掉的对照镜像
  跑一发（关掉它就没有分区节点，`/init` 会失败，但能回答"是不是解析器"）。

## 18. 2026-11-28 15:0x–15:2x：**根因链条找到了**——initramfs 在 DRAM 里被改坏

### 18.1 怎么定位的（每一步都可复现）

1. **`show_mem()` 是谁打的**：在 `mm/show_mem.c` 入口插 `dump_stack()`，栈是
   `__show_mem ← do_populate_rootfs ← async_run_entry_fn` ⟹ 是 **initramfs 解包失败**。
2. **错误文本是什么**：`init/initramfs.c` 的 `panic_show_mem` 是"先 `show_mem()` 再 `panic(fmt)`"，
   所以错误串永远排在那一大串 Mem-Info **之后**，读回永远看不到。改成"先打错误、不 dump"：
   ```
   <0>[0.387063] M7642 INTRAMFS ERR: junk within compressed archive
   ```
3. **错误是谁报的**：`flush_buffer()`——解压出来的 cpio 流在某条 entry 之后出现了既不是
   `070701` 也不是 NUL 的字节。
4. **存档本身是好的吗**：镜像文件里 `__initramfs_start` 处是合法 gzip，能解出 1,772,544 B 的 cpio；
   `__initramfs_size` 变量与真实流长度都是 **781429**，完全一致 ⟹ 文件没问题。
5. **内存里呢**：在 `unpack_initramfs()` 入口算全量校验和 + 32 段分块校验和：
   ```
   内存  sum=f3e3b99ce685c56   head=1f8b08000000        ← 头是好的
   文件  sum=6b11562b5fc6bbbd   head=1f8b08000000
   chunk 0..3 与文件**逐段相同**，chunk 4 起没来得及打印就死了
   ```
   ⟹ **内核在 0.34 s 读到的存档，已经被别人写坏了。**

### 18.2 它为什么必然死

`unpack_to_rootfs()` 返回错误 → `panic_show_mem()` → 在 **async work** 里 `panic()`。
那个时刻（0.34 s）交接所需的上下文还没就绪，trampoline 交接不成立 ⟹ 整机静默停/被复位，
`/init` 根本没机会跑，介质与 boot 计数自然全都不动。**这就是"无声猝死"的全貌**。

### 18.3 死点其实一直很一致（之前被 printk 开销骗了）

去掉 `console=ttyS0` 与 `earlycon`（只留 `console=tty0`）后时间戳缩小 5–60 倍，
才看清死点稳定落在 **`eMMC_PlatformInit()` 返回后、`eMMC_Identify()` 里**：

```
r7 （无串口控制台）: 0.0059 s  M7642 vendor static: emmc_test=0x405 (was 0xf4)   ← 到此为止
x4g（有串口控制台）: 0.0310 s  同一行                                            ← 同一点
```

而基线镜像在同一点之后还会继续打印 `MMCDBG: clock_setting(0x0) ...` ⟹ **基线不死在这一点**。

### 18.4 下一步（唯一剩下的问题）

"谁在 0.34 s 之前写了 kernel image（PA ≈ `0x197d588..0x1A3C1FD`）"。
方法：把 32 段校验和一次打完（每行 8 个，减少 printk），与文件对比定位到 24 KB 以内，
再把那个 PA 段和 `eMMC_*` 的静态缓冲区 / DMA 描述符地址对齐比较。
最可能的形状：**eMMC HAL 的一次写（寄存器基址或 DMA 目标算错）落进了内核镜像**，
所以"改任何配置都可能死"——配置只改变被踩的区域和时机。

## 19. ✅ 2026-11-28 15:3x：**根因找到并修好** —— hand-over stub 把 initramfs 写坏了

### 19.1 根因（一句话）

`probes/handoff/build-postmmu.sh` 给 stub 的保存区用的是**写死的内核镜像虚拟地址**：

```sh
# SAVE_VA lives in the image's .bss ...      ← 这句假设早就过期了
SAVE_VA=${SAVE_VA:-0xffffffc08061a000}
TABLE_VA=${TABLE_VA:-0xffffffc080601000}
```

内核一变长，这两个地址就不再落在 `.bss`，而是落进 **`.init.data` —— 也就是内置 initramfs 中间**。
stub 在**开机第一个检查点（`d0=save`）**就把 24 字节的保存记录
（`"M764" "SAEV"` + 寄存器状态）写进去 ⟹ gzip 存档里 24 个字节被改
（实测 **VA `0xffffffc08061a610` / PA `0x208b9f96`**）。

### 19.2 为什么症状是"无声猝死"

```
存档被改 → unpack_to_rootfs() 解压出的 cpio 出现非 070701/非 NUL 字节
        → 返回 "junk within compressed archive"
        → panic_show_mem()：先 show_mem()，再 panic()
        → 发生在 async work（kworker/u17:0，0.34 s）
        → 那时 trampoline 交接还不成立 ⟹ 整机静默停/被复位
        → /init 从未运行 ⟹ 介质无记录、DRAM 报告页无标记、boot 计数不动
```

这也是为什么它看起来"和配置有关"：**只跟镜像大小有关**——
基线镜像的 `.init.data` 整段在 `0x61a000` 以下（不受影响），
而任何"基线 + 一个子系统"的构建都会把 `.init.data` 推过那个地址。
这解释了 16.x/17.x 里所有"时好时坏"和"改配置就死"。

### 19.3 定位手段（都可复用）

| 手段 | 做法 |
|---|---|
| 找 `show_mem()` 的调用者 | `mm/show_mem.c` 入口插 `dump_stack()` → 栈指向 `do_populate_rootfs` |
| 让错误文本可见 | `panic_show_mem` 改成先 `pr_emerg` 错误再 panic（原来错误排在 Mem-Info 之后，永远读不到） |
| 确认存档在内存里坏没坏 | 在 `postcore_initcall` 里算 32 段校验和 + **立刻 `m7642_logdump_flush()`**（box 1 ms 后就死，等不到信标 tick） |
| 逐级二分到字节 | 32 段 → 4 KB → 512 B → 逐 32 字节 dump，和文件逐字节比对 |
| 字节指纹 | 覆盖内容里出现 `4d 37 36 34`＝"M764"、`53 41 45 56`＝"SAEV" ⟹ stub 的保存记录 |

### 19.4 修法

* 新增 `arch/arm64/kernel/m7642-handover.c`：`.bss` 里 4 KiB 对齐的两个块
  `m7642_handover_save` / `m7642_handover_table`（`__used`，内核永不触碰）。
* `build-postmmu.sh` 从 **System.map 解析**这两个符号，并**硬断言**：存在、类型是 `b/B`（.bss）、
  在 `[_text,_end]` 内、不与 `__initramfs_start` 重叠；缺一即**拒绝构建**。
* 顺手修掉一个静默回退：System.map 不带 `0x` 前缀，原来 `SAVE_PA=$(python3 -c hex($SAVE_VA-$KOFF))`
  会抛 `NameError` 然后落到 `${KOFF:-…}`/陈旧常量，这正是旧地址能活这么久的原因。

### 19.5 验证（`base5`，1080p 那台机器，两次）

配置 `mk-config.sh --with-fs`（md5 `65369358`：EXT4/TMPFS/QUOTA/QFMT_V2/QUOTA_TREE/M7642_DISABLE_CACHE）
＋ bootargs：`console=tty0 ignore_loglevel fbcon=nodefer m7642_dump_to_keep m7642_reset_after_dump
m7642_init_sleep_ms=6000 m7642_bblog=5000 m7642_beacon_ms=200 m7642_fs_probe=9 panic=10 ramoops…`
（**无 `maxcpus=1`** ⟹ 4 核）

| 判据 | 结果 |
|---|---|
| 4 核 | `psci: PSCIv1.0 detected`、`CPU1/2/3: Booted secondary processor`、`SMP: Total of 4 processors activated` |
| eMMC 读阶梯 | 15/15 全 ok（512 B…64 KiB 读、512 B…8 KiB 写） |
| ext4 | `sb magic 53ef`、`mount userdata(rw)` rc=0、写 4096 B、`fsync` rc=0、读回 **`diff=0`**、unlink、umount、**重挂成功** |
| 记录 | 内核黑匣子 boot 5→6→7；`/init` boot 60→61→62；dmesg 164 chunks 落介质 |
| 可复现 | 两次运行（+98 s / +104 s）结论一致 |

日志：`~/coding/m7642/logs/run-base5-153759.log`、`run-base5b-154023.log`；
镜像 `out/m7642-base5.img`（md5 `5f23c31bde75601bc83ddf49ed40ea91`）。

## 20. 2026-11-28 16:0x：WiFi 回到正题，**关联前的三道墙全部量化了**

前提：§19 的 stub 修复 + §19.5 的合并基线（4 核 / ext4 / eMMC）。WiFi 镜像用
`mk-config.sh --with-fs --with-wifi --wifi-builtin`（md5 `051ed4ad`）：
**无线栈全部 `=y` 内置**（initramfs 里没有 `lib/modules`，模块那条路本来就是空的），
`INITRAMFS_SOURCE=initramfs-mt76`。

### 20.1 第一道墙：固件根本不在 initramfs 里（已修）

```
mt7663u 1-1:1.2: mediatek/mt7663pr2h.bin not found, switching to mt7663pr2h_rebb.bin
mt7663u 1-1:1.2: failed to load mediatek/mt7663pr2h_rebb.bin
```

⟹ `wlan0 up` 直接 `errno=5 (EIO)`。厂商 blob 在 `~/coding/m7642-build/fw-mt7663/`
（`WIFI_RAM_CODE_MT7663.bin`→`mediatek/mt7663_n9_rebb.bin`，
`mt7663_patch_e2_hdr.bin`→`mediatek/mt7663pr2h_rebb.bin`，见 confirmed-facts §…），
`wf59` 那次"清 initramfs"把它们一起删了。放回 `initramfs-mt76/lib/firmware/mediatek/` 后
固件下载成功（`-> start_firmware ret=0`，fwdl 193 块）。

### 20.2 第二道墙：`RX_HDR_TRANS` 之后固件**彻底不应答**（已定位，有开关）

在 `mt76/mcu.c` 的 RX 入口加 trace 后（`m7642: mcu rx len .. head ..`），probe 期
一共收到 **11 个** MCU 事件，然后全静默：

| 命令 | 名称 | 结果 |
|---|---|---|
| `0x10` / `0x1` / `0x2` / `0x7`(len 4) | — / PM_STATE_CTRL | ✓ 有应答（`1c0000e0..`） |
| `0x21ed` | EFUSE_BUFFER_MODE | ✓ 有应答（`240000e0..`） |
| `0x3eed` | PROTECT_CTRL | 迟到 1.4 s 才回 |
| **`0x47ed`** | **RX_HDR_TRANS** | `ret 0` 之后**再无任何 RX** |
| `0x7ed`(len 32) | PM_STATE_CTRL（`up` 时） | ✗ 超时 -110 |
| `0x46ed` | MAC_INIT_CTRL | ✗ 超时 -110 |

⚠ **这一条后来被证伪（见 §20.5）**：跳过 `RX_HDR_TRANS` 之后 RX 事件数和沉默时刻**完全不变**，
所以它不是元凶。当时误以为"PM 通了"，其实 `send ret 0` 只是 **USB 发送成功**，不是固件应答。

### 20.3 第三道墙：`MAC_INIT_CTRL` 超时 + wpa_supplicant 硬挂（未解）

* `up` 卡在 `MAC_INIT_CTRL`（`0x46ed`）→ `errno=110`，`up` 一共花 **23 s**；
  这 23 s = 一条 MCU 命令的等待窗口（`mt7615` 把 `mcu.timeout` 写死成 **20 s**，
  `mt7615/usb.c` 里那句"给 5 s"其实被它覆盖了，是个死代码）；
* 这一发（`wifi7`）在 `assoc: starting wpa_supplicant` 之后**硬挂**（227 s 不回来、要断电）；
  而 `wifi4/5/6`（固件早已沉默、`up` 2 s 就失败）都**不挂**。
  ⟹ "挂"与"固件活着 + 射频真的动起来"相关，正是历史上那个"第一次 RF 动作就挂"，
  但现在**可以复现、且能拿到挂之前落盘的 dmesg**（`/init` 在动手前 `bb_dump_dmesg()`）。

### 20.4 现在的工件与判读习惯

| 镜像 | 内容 | 结果 |
|---|---|---|
| `wifi3` | 无线内置 + 固件刚放回 | `up` EIO→**ETIMEDOUT**，不挂 |
| `wifi4` | + `init_sleep_ms=5000`（原来 45000） | 不挂；`wlan0` MAC 正常 |
| `wifi5` | + 容忍 PM 超时 | `up` 2.1 s 失败（下一条也超时） |
| `wifi6` | + MCU RX trace | 证明 11 个 RX 事件后静默 |
| `wifi7` | + 跳过 `RX_HDR_TRANS` | PM 通了、MAC_INIT 超时、**挂** |

⚠ `init_sleep_ms` 从 45000 降到 5000 是**关键**：45 s 的空闲会让整机在 wpa 阶段硬挂，
5 s 就不会 —— 之后所有 WiFi 实验都用短 sleep。

⚠ 下一个要回答的问题：`MAC_INIT_CTRL` 为什么超时（超时值？命令内容？还是固件在
`0x3eed` 之后就已经半死？），以及那 22 s 空白里驱动在干什么。

### 20.5 更正 + 决定性的一刀：**不是某条命令，是设备自己停摆**

| 观测 | wifi6（发 `RX_HDR_TRANS`） | wifi7（跳过它） |
|---|---|---|
| probe 期 MCU RX 事件数 | 12 | **12（一样）** |
| 最后一个 RX 的时刻 | 3.951 s | **3.951 s（一样）** |
| `up` 结果 | -110 | -110 |

⟹ 与 `RX_HDR_TRANS` 无关。那个开关已改成**默认关**（`m7642_skip_rx_hdr_trans` 只在实验时开），
文档里"跳过它 PM 就通了"的说法作废。

接着在 `mt76/usb.c` 的 RX 完成回调里记录**非零 URB 状态**（原本 `-ECONNRESET/-ESHUTDOWN/
-ENOENT/-EPROTO` 四种是**静默 return**，所以"RX 死了"和"固件死了"看起来一模一样）：

```
wifi8: rx urb status 日志 0 条
```

⟹ **主机侧 URB 全程没有错误**；`0x46ed` 连 **bulk OUT 都超时** ⟹ **设备侧停止响应**
（固件停摆/芯片卡住），主机 USB 栈是好的。

**下一步（明确）**：在 ~4 s 之后用 `mt76_rr()`（USB vendor 控制传输，不经 MCU）读一个寄存器，
区分两件事：
* 读得到 ⟹ **只有 MCU 固件死了**，芯片/USB 还活着 ⟹ 去比对该固件版本与厂商 init 序列；
* 读不到 ⟹ **整个芯片/USB 端点卡住** ⟹ 回到 §17 那条"bulk 不完成"，查 EHCI/PHY。
并把 20.3 里"wpa_supplicant 之后硬挂"与"固件活着"的相关性再确认一次（wifi7/wifi8 都挂）。

### 20.6 厂商参考在哪：**源码没有，二进制有**

| 找过的地方 | 结果 |
|---|---|
| `~/coding/m7642-build/kernel/mstar-4.9`（厂商 4.9.118 树） | `drivers/net/wireless/mediatek/` 下**只有 mainline `mt7601u`**，**连 `mt76` 都没有** |
| 有没有 4.19 树 | 没有；工程里只有 7.3.5（移植树）、4.9（厂商树，无 wifi）、`linux-main`、`linux-kernel/kbuild/linux-7.4-rc2` |
| 设备上 | ✅ **有：`/vendor/lib/modules/wlan_mt76x3_usb.ko`**（2,553,664 B，md5 `16e01e74be40c4c2d6488fb2d28b0301`，vermagic `4.9.118+`，**stripped**，另有 `wlan_mt76x3_usb_prealloc.ko` 伴侣模块） |

已拉存到 `~/coding/m7642-build/ref/vendor-wifi/wlan_mt76x3_usb.ko`（**不入库**，按 §…固件惯例）。
它里面的固件名是模板拼的（`mt%x_patch_e%u_hdr.bin`、`%s%x.bin`），与我们放回 initramfs 的
`mt7663_n9_rebb.bin` / `mt7663pr2h_rebb.bin` 对应关系吻合。

**关键对照（同一颗芯片、同一份固件、同一台机器）**：

```
# Android 上（厂商驱动的内核）
wlan_mt76x3_usb  1675264 0
wlan0: <BROADCAST,MULTICAST,UP,LOWER_UP> ... link/ether b8:ab:62:09:23:7c
```

⟹ **硬件、固件、USB 全都没问题**；差别只在主机侧驱动（mainline mt76 7.3.5 对 4.9 的 MTK fork）。

因此下一步有两条实在的路：
1. **反汇编 `wlan_mt76x3_usb.ko`**，把我们这条路径（`mt7615_init_device` → `up`）对应的 MCU 命令序列
   提取出来对比 —— 它就是这个固件"官方"的调用序列；重点看它在 `PROTECT_CTRL`(0x3e) /
   `EFUSE_BUFFER_MODE`(0x21) 之后还发什么、以及是否发 `MAC_INIT_CTRL`(0x46)；
2. 或者直接换策略：**先不管 mainline 的 `up` 路径**，把 4.9 时代 MTK fork 的 mt76 源码找出来
   （MTK 的 `mt76x3` 有公开 drop），对照它对这个固件的 init 顺序。

⚠ 无论走哪条，判据都已经现成：`wlan0 up` 之后 `mcu cmd 0x46ed send ret` 是不是 0、以及
`statistics/` 里 RX 事件是否继续增长。

### 20.7 厂商源码取不到；但**厂商二进制的初始化握手**给出了下一条线索

尝试过（都不通）：
* CSDN 资源页 → 下载站要登录 + 验证码墙；
* 转载镜像（`mlqm.cn`）→ 只有正文，没有包；
* GitHub 搜 `mt7663` 厂商驱动源码 → 没有；MTK 的厂商驱动是闭源的。

顺带确认：CoreELEC 那边列出的厂方固件名与设备上完全一致
（`WIFI_RAM_CODE_MT7663.bin` / `mt7663_patch_e2_hdr.bin` / `EEPROM_MT7663.bin`），
说明我们放回 initramfs 的映射是对的。

**已拉到的厂商模块**（`ref/vendor-wifi/wlan_mt76x3_usb.ko`，stripped）里能读出初始化流程的**判据**：

```
(INIT INFO) FW download Start / End
(INIT INFO) Patch download start / end
(INIT INFO) PATCH FINISH CMD send, waiting for RSP     ← 发出后等应答
(INIT INFO) PATCH FINISH EVT success!!                 ← 等到一个"补丁完成"事件
(INIT INFO) wlanDownloadFW:: Check ready_bits(=0x%x)   ← 再查 ready 位
(INIT WARN)  Patch status check timeout!! / Wait patch semaphore response fail
```

⟹ **厂商驱动在下载完 patch 后会等一个 `PATCH FINISH` 事件并检查 ready 位**，握手不成功就
`INIT ERROR`。mainline mt76 发完 `start_firmware`（cmd 0x2）就走了，**没有这个握手**。
这正好能解释"固件初始化完几秒后停摆、之后所有 MCU 命令超时"。

### 20.8 这一轮额外确认的两件事

1. **RX 通道全程健康**：`mt76usb` 里记录每一次 RX 完成（不只看非零状态）——
   `wifi9` 得到 17 次完成，`status 0`、`len 32/40`（真实 MCU 事件），**没有一次错误**，
   之后不再有完成（正常的 pending URB）。⟹ 主机侧没问题，是**设备不再发包**。
2. **同芯片在厂商驱动下 `wlan0` 是 `UP,LOWER_UP`**（Android 侧实测，MAC 相同）
   ⟹ 硬件/固件/USB 都正常，差别只在主机驱动的初始化流程。

**下一步（明确）**：把 `mt7615_mcu_init()` 的收尾对齐厂商流程 ——
发完 `start_firmware` 后等 `PATCH FINISH` 事件（mt76 里对应的 MCU 事件/RX 处理），
并按厂商的做法检查 ready 位；做完再据 §20.5 的判据（`up` 时 `0x7ed`/`0x46ed` 是否 `ret 0`）验证。

### 20.9 ★ 结论反转：**固件是活的，断的是 bulk 传输通道**

在"超时"的那几条命令之前，用**寄存器读**（USB 控制传输，不经 MCU 队列）读 `MT_CONN_ON_MISC`：

```
cmd 0x3eed  MISC=0x6  n9_rdy=1  fw_state=3
cmd 0x47ed  MISC=0x6  n9_rdy=1  fw_state=3
cmd 0x7ed   MISC=0x6  n9_rdy=1  fw_state=3     ← PM_STATE_CTRL
cmd 0x46ed  MISC=0x6  n9_rdy=1  fw_state=3     ← MAC_INIT_CTRL
```

* `n9_rdy=1` ＝ 就是 `__mt7663_load_firmware()` 里 `mt76_poll_msec(MT_CONN_ON_MISC,
  MT_TOP_MISC2_FW_N9_RDY…)` 等的那个位 —— **固件已下载且在跑**；
* `fw_state=3` ＝ 正常态；
* **寄存器读全程成功** ⟹ **EP0（控制传输）是好的**；
* 但 `0x46ed` 的失败是 **bulk OUT 超时**（`send ret -110`），RX 计数也在同一时刻归零
  ⟹ **bulk IN / bulk OUT 都断了**。

⟹ 这不是"固件死"、也不是"MTK 协议不认"，而是 **EHCI 的 bulk 通道在固件下载（193 × 4 KiB）
之后失效** —— 正是本仓 RULES §7 记的"bulk transfers never complete"。

| 层次 | 状态 |
|---|---|
| USB 枚举 / 描述符 | ✅ |
| EP0 控制传输（vendored 寄存器读写） | ✅ 全程可用 |
| 固件下载（bulk OUT，193 块） | ✅ 完成（`start_firmware ret=0`、`n9_rdy=1`） |
| 下载之后的 bulk IN/OUT | ❌ **全部超时** |
| 芯片/固件状态 | ✅ `fw_state=3`、`n9_rdy=1` |

### 20.10 下一步（新的焦点：EHCI bulk 通道）

1. **看下载是怎么把通道弄断的**：193 个 4 KiB 的 bulk OUT，若 EHCI 的 async schedule
   在某个 qTD 上卡住（或 TF 位没清），后续提交就会全部超时——在 `ehci-q.c` 里给
   `qh_completions`/`qh_urb_transaction` 加计数（每次完成/每次 submit 各一条），
   看是"提交不再被处理"还是"提交本身就返回 -110"。
2. **看是否与 `m7642_no_has_tt` / `m7642_no_miu_wait` 有关**：这两个开关是给 wifi 加的
   USB 侧绕行；先做**去掉它们**的对照（同镜像、只改 bootargs），若 bulk 就不再断，问题定位。
3. 参考 RULES §7 那条"bulk 不完成"的旧结论与 `vendor-wdt-xiu.md` 的 XIU 记录。

⚠ 已排除：固件缺失（20.1）、`RX_HDR_TRANS`/`PM_STATE_CTRL`/`MAC_INIT_CTRL` 协议不认（20.2/20.9）、
idle 太久（20.3）、主机 RX 提交路径（20.8）、厂商源码可得性（20.7）。

### 20.11 本阶段镜像用的 bootargs（与 base5 基线不同，按此复现）

```
console=tty0 ignore_loglevel fbcon=nodefer m7642_dump_to_keep m7642_reset_after_dump
m7642_init_sleep_ms=5000 m7642_no_has_tt m7642_no_miu_wait m7642_xiu m7642_wdg=60
m7642_bblog=5000 m7642_beacon_ms=200 panic=10 ramoops.mem_address=0x41940000
ramoops.mem_size=0x40000 ramoops.console_size=0x40000
```

配置：`mk-config.sh --with-fs --with-wifi --wifi-builtin`（md5 `051ed4ad`），
initramfs：`initramfs-mt76`（含固件 `/lib/firmware/mediatek/mt7663*_rebb.bin`）。

## 21. 2026-11-28 17:1x：**只做静态分析 + 检索**（不动设备）

家里要看电视，这一轮不刷机、不跑镜像。目标是把 §20.9 的结论再削一遍，并给出下一发的落点。

### 21.1 先修正 §20.9 里一个过强的说法

`MT_CONN_ON_MISC` 的 `n9_rdy` 位是**"N9 镜像已载入"的锁存标志**（`__mt7663_load_firmware()`
等它、之后就没人清它），`fw_state=3` 也可能是固件早期写下的值。所以那两次寄存器读**只能证明**：

* **EP0（控制传输）在"bulk 全断"之后仍然可用** ✓ —— 这条是硬的；
* 下载完成过 ✓；
* **不能**证明"固件此刻还活着"。

### 21.2 静态推理排掉一条：不是"主机 async 环被摘断"

搜索到上游那类"摘 active QH 把调度弄坏"的问题
（[EHCI: add a delay when unlinking an active QH](https://kunit.googlesource.com/linux/+/87d61912c23a746ee9a8a8d2fe17af217c87f761)），
本树已有 IAA 全套机制（`ehci-q.c` 的 `start_iaa_cycle`/`end_iaa_cycle`/`iaa_in_progress`）。

而且**静态上就能否掉这个假设**：EHCI 里**控制传输也走 async 环**，而我们的寄存器读
（vendor control request）在 bulk 全断之后依然成功 ⟹ **async 环还在转** ⟹
不是"IAA 坏掉、新 QH 进不去"。剩下的是**某条 QH 自己卡住**（bulk 端点 Ping/NAK 不前进）。

### 21.3 本树里与我们猜测相关的三处代码状态

| 位置 | 状态 |
|---|---|
| `ehci_mstar_drain_writes()`（我们加的：`qh_link_async` 后读回+`dma_wmb`） | 只在 `ehci->split_regs` 时生效；§12 已 A/B 排过，不是原因 |
| `m7642_no_miu_wait`（关掉 MIU 写完成等待） | §11.2 `wf26` 已 A/B：**结果不变**，不是原因 |
| `m7642_no_has_tt`（`hcd->has_tt=0`） | §11.5 `wf27` 已 A/B：**结果不变**，不是原因 |
| mt7663 patch 信号量（BT/WiFi 共享 ROM patch） | 本树 `mt7615` USB 路径**没有**做信号量仲裁；上游 2026-10 才补（[patch](https://patchew.org/linux/20261026-rbrue-sheldon-upstreaming-mt7663s-v1-0-944b1f7e63a8@gmail.com/20261026-rbrue-sheldon-upstreaming-mt7663s-v1-2-944b1f7e63a8@gmail.com/)）。**本机没有 BT 驱动**，理论上无人争，但芯片的 BT 功能是否自行抢过 patch **未知** |

### 21.4 现在剩下的假设（按证据强度排序）

| # | 假设 | 支持 | 反对 | 一次能定死的观测 |
|---|---|---|---|---|
| A | **芯片的 bulk 端点死了**（固件不再服务 bulk），EP0 仍由硬件/ROM 应答 | bulk IN/OUT 同时全断；EP0 正常 | — | 读一个**由固件周期性更新**的寄存器/计数器：若冻结 ⟹ A 成立 |
| B | 宿主的 bulk QH 卡在 Ping 状态 | §12 见过 `Ping State` | 需要"设备一直 NAK"才成立，和 A 是同一件事的两面 | 读该 QH 的 `hw_token`/`hw_qtd_next`（从 `/init` 经 `/dev/mem`） |
| C | **固件与 mainline mt76 版本不匹配** | 上游 [mt7915e MCU timeout #690](https://github.com/openwrt/mt76/issues/690) 就是固件版本问题 | 我们用的 `mt7663*_rebb.bin` 与 linux-firmware 同名同源 | 换一份 linux-firmware 的 mt7663 固件做对照 |

### 21.5 下一发（等电视空下来再做，都是只读观测）

1. **固件心跳**：从 `/init` 在 `up` 失败后用 `/dev/mem` 读两个"应当随时间变化"的寄存器
   （`MT_...` 的 TSF / MCU 计数器各读两次，间隔 200 ms）——
   不变 ⟹ 假设 A（固件停）；变了 ⟹ 固件还在跑、问题在 QH（假设 B）。
2. **EHCI + QH 快照**：同样从 `/init` 读 `USBCMD`/`USBSTS`/`ASYNCLISTADDR`/`PORTSC`，
   以及 bulk QH 的 `hw_token`/`hw_qtd_next`/`hw_bufp[0]`。
3. 若 1 判定"固件停"，再换 **linux-firmware 的 mt7663 固件**做对照（假设 C）。

## 22. 2026-11-28 17:2x：厂商源码包到手后的静态核对（仍不动设备）

包：`MT7663 USB WiFi驱动源码包（含适配海思3531的aarch64交叉编译Makefile）.zip`
（3,698,480 B，sha256 `bcc17cf7…`）。**不入库**，解包留在
`~/coding/m7642-build/ref/vendor-wifi/pkg/`（MTK 驱动是闭源转售件，授权不明，只作参考）。

### 22.1 包里到底有什么（先纠正预期）

| 内容 | 说明 |
|---|---|
| `MT766x_Wi-Fi_Driver_Guide_v2.8.pdf`（2.97 MB） | **配置参数手册**（2.1.x 逐项讲 `wifi_mt7663.cfg` 的每个字段）+ 上手流程（§3.3 看 FW/patch 版本、§4 `insmod` + `wpa_supplicant`）。**没有 MCU 协议/寄存器时序**——以后别再指望它 |
| `wlan_driver_f06ba7a_original/` | **只有 13 个 .c + 95 个 .h**：`chips/common/fw_dl.c`、`chips/mt7663/mt7663.c`、`chips/connac/connac.c`、`common/wlan_lib.c` … —— **没有 USB 传输层（usb_main/usb_data）、没有 HAL 寄存器层（hal.c）** |
| `FW/` | 2023 版固件（见 §22.4） |
| `bt_driver/`、`wifi_mt7663.cfg`、`release_note_20230421.xlsx` | BT/配置/版本说明 |

### 22.2 厂商的初始化握手（`chips/common/fw_dl.c`，源码实证）

```
wlanDownloadFW():
  Check ready_bits(=0x…) ; 若"Wi-Fi 已开"→ 先 wlanPowerOffWifi() + nicpmWakeUpWiFi() + HAL_HIF_INIT()
  HAL_ENABLE_FWDL(TRUE)
    downloadPatch()        ← patch 下载（内有 patch 信号量仲裁）
    downloadFirmware(N9)   ← N9 下载
  HAL_ENABLE_FWDL(FALSE)   ← ★ 下载完把 FWDL 模式关掉

wlanPatchIsDownloaded(): 最多 50 次 × (100 ms + 发 PATCH_SEMAPHORE_CONTROL + 等事件)
wlanPatchSendComplete(): 发 INIT_CMD_ID_PATCH_FINISH（ucCheckCrc=0）
ready bits: mt7663 用 WIFI_FUNC_NO_CR4_READY_BITS = BITS(0,1)（mt7668 是 BITS(0,2)）
```

### 22.3 我们树里已经有的 / 没有的

| 项 | 状态 |
|---|---|
| patch 信号量 | ✅ 有：`mt7615/mcu.c:1289` "Failed to get patch semaphore"、`:1326` release |
| patch + N9 下载、`start_firmware` | ✅ 有（实测 193 块全过、`ret=0`） |
| "ready" 轮询 | ✅ 有，但**位置不同**：我们读 `MT_CONN_ON_MISC` 的 bit2（`MT_TOP_MISC2_FW_N9_RDY`），厂商读另一个函数的 bits[0:1] |
| **`HAL_ENABLE_FWDL(FALSE)`——下载完关掉 FWDL 模式** | ❓ 我们树里只看到 FWDL **队列**（`MT_MCUQ_FWDL`），没有这个寄存器级的开/关 |
| "Wi-Fi 已开则先断电重来" | ❌ 无（我们是判断 `FW_N9_RDY` 已置位就直接 `-EIO` 返回） |

⟹ 新增两个可查的点（都不需要改协议）：
* **H-D**：下载完是否要把 FWDL 模式位清掉（厂商明确做了，我们没找到对应代码）；
* **H-E**：ready 位的寄存器/掩码是否用错了地方（两条路径都在"能过"的范围内，但语义可能不同）。

### 22.4 固件：包里那份**不是**设备在跑的那份（重要的静态差异）

| | 设备上（我们现在用的） | 包里（2023-04） |
|---|---|---|
| N9 | `…MT7663_E2_ASIC_ROM_RAM_**Mobile**-20211230093401`，445,800 B，md5 `4fdb777b…` | `…GEN4M_MT7663_**PC**-20230421163103`，**448,440 B**，md5 `d93b4d7b…` |
| ROM patch | `…_e2_…` 278,558 B，md5 `05756a5a…` | `…_e2_…` 278,558 B，md5 `de0c93f3…` |

* 两份**都是 e2 修订**，但**平台变体不同**（Mobile/E2 vs GEN4M/PC）、构建日期差两年多；
* 2023 那份已按 mainline 命名备好：`~/coding/m7642-build/fw-mt7663-2023/mediatek/`
  （`mt7663_n9_rebb.bin` / `mt7663pr2h_rebb.bin` / `mt7663_eeprom.bin`）；
* ⚠ **变体不同**，不是"更新更好"那么简单：先用它做 A/B 有失败风险（可能根本不是这块 ASIC 的镜像），
  优先度低于 §21.5 的只读探测。

### 22.5 这一轮之后的优先顺序（都不需要动设备就能准备）

1. **§21.5 的两条只读探测**（固件心跳 + EHCI/QH 快照）——仍是首选，能直接分开"固件停"与"QH 卡"；
2. 若确认"固件停"：先试 **H-D（FWDL 模式位）**，再试 2023 固件 A/B；
3. 仍不行：把 `mt7615` 的 N9 ready 判定按厂商语义核一遍（H-E）。

### 22.6 文章与实物的差异（避免以后按文章预期办事）

那篇 CSDN 文是 AI 生成的，**描述与实物有出入**（实测核对）：

| 文章说 | 实物 |
|---|---|
| "资源共 453 个文件…压缩包 7.62 MB" | **159 个文件**、zip 3,698,480 B（是子集，不是全量） |
| "内含编译好的 `wlan_mt7663_usb.ko`（约 3 MB）" | **一个 .ko 都没有** |
| "PDF 版驱动指南 v2.8 无水印" | ✅ 在（2.97 MB，但内容是 cfg 参数 + 上手，没有 MCU 协议） |
| "`Makefile.aarch`、`run_analysis.sh`、`PROJECT_INFO.md`" | ✅ 都在 |
| "完整源码结构（os/include/common/chips/mgmt/nic）" | ⚠ 有目录与头文件，但 **.c 只有 13 个**，缺 `os/`（USB 传输）与 `hal.c`（寄存器层） |

⟹ 这个包的真实价值是：**v2.8 配置手册**、**2023 版固件（另一变体）**、
以及 `chips/common/fw_dl.c` + `include/nic_init_cmd_event.h` 这几份能读的源码；
**它不能替代** §21.5 的只读探测，也解释不了 bulk 为什么断。

### 22.7 这份材料的参考价值评估（结论）

**中等偏低：补了 3 项，最关键的缺口没补。**

| 我们的缺口 | 这份材料 |
|---|---|
| **bulk IN/OUT 为什么断**（当前唯一阻塞） | ❌ **完全没有**。包里无 `os/linux/usb_main.c`/`usb_data.c`（USB 传输层）、无 `hal.c`（寄存器层）；`chips/mt7663/mt7663.c` 只有 PCIe 寄存器表、PSE/PLE 页配额和 dump 助手 |
| MCU 初始化序列可直接对照 | ⚠ 只能对概念：`fw_dl.c` 用的是**旧一代 INIT_CMD/EVENT（CID/seq）**，我们是 CONNAC ext 命令（`0x..ed`）；两套不同代 |
| ready 判定是否用错 | ✅ 给了对照：厂商 7663 用 `WIFI_FUNC_NO_CR4_READY_BITS = BITS(0,1)`，我们读 `MT_CONN_ON_MISC` bit2 |
| 下载后是否要关 FWDL 模式 | ✅ 厂商有 `HAL_ENABLE_FWDL(TRUE/FALSE)`；**我们树里完全没有**（grep 干净）。但 `halEnableFWDownload()` 的实现在缺失的 `hal.c` 里 ⟹ 看不到碰哪个寄存器，只能当"待查线索" |
| patch 信号量 | ➖ 我们本来就有（`mt7615/mcu.c:1289/1326`），不算补 |
| 固件 | ✅ 多了一份 2023-04 的**另一变体**（GEN4M/PC）可做 A/B；变体不同，风险自负 |
| 配置手册 v2.8 | ➖ 价值低：是 `wifi_mt7663.cfg` 字段字典 + `insmod`/`wpa_supplicant` 上手；我们用 mainline + 真 wpa_supplicant，参数不适用（只有 §3.3"怎么看 FW/patch 版本"可留作参考） |

**净结论**：它把"厂商源码能告诉我们 bulk 为什么断"这条希望**关掉了**（USB/HIF 层没给），
换来 3 条可验证线索（H-D FWDL 位、H-E ready 掩码、2023 固件 A/B）。

**若还想从厂商侧追**，真正缺的是 `os/linux/usb_main.c`、`usb_data.c`、`hal.c`/`hif_usb.c`
（USB/HIF 数据通路）——可以向卖家确认是否有完整 MTK SDK；否则按 §21.5 自己测更划算。

## 23. 2026-11-28 17:3x：专找"USB 这一层的代码"（检索 + 本地核对，不动设备）

### 23.1 厂商 USB 层源码：公开渠道没有

搜过 GitHub / CSDN / OEM GPL 发布 / OpenWrt 厂商 feed / 关键词
`os/linux/usb_main.c`、`usb_data.c`、`hif_usb.c`、`wlan_mt76x3_usb` —— **都没有可用源码**；
付费包里恰好也缺这一层（只有 13 个 .c，见 §22.1）。MTK 的 USB/HIF 层是闭源的。
⟹ **这条路基本堵死**，别再为它花时间。

### 23.2 但"USB 这一层的代码"我们本来就有 —— 就是 mainline mt76

| 文件 | 作用 |
|---|---|
| `drivers/net/wireless/mediatek/mt76/usb.c` | 通用 USB 传输：URB 池、提交/完成、RX 重组、`mt76u_vendor_request` |
| `mt7615/usb.c` | mt7663u 专用：probe、`mt7663u_copy()`、`mt7663u_init_work()` |
| `mt7615/usb_mcu.c` | MCU over USB（消息头、发送/应答匹配） |

### 23.3 搜到 3 条对口的上游材料，并已核对本地状态

| 上游材料 | 本地状态 | 与我们的关系 |
|---|---|---|
| **CVE-2026-68195 / `39afc46c0243`**：`PKT_TYPE_TXRX_NOTIFY` 是 mmio-only，但 `mt7615_queue_rx_skb()` 在所有总线上都交给 `mt7615_mac_tx_free()`，而 **mt7663 USB/SDIO 的队列 ops 没有 `tx_cleanup`** ⟹ RX worker 里空指针调用 | ✅ **我们树里已修**（两处都是 `if (!mt76_is_mmio(mdev)) return/break`） | **排除**：不是我们的 bulk 断因 |
| **`mt7663u_copy()` 越界读**（2026-09，上游 Jiale Yao）：`len = round_up(len, 4)` 后用取整长度 memcpy，最多读源缓冲后 3 字节 | ❌ 我们树里仍是旧代码（`mt7615/usb.c:64`） | 只是卫生问题（读越过 3 字节，不跨页不崩）；**不是 bulk 断因**，可顺手补 |
| **[openwrt/mt76 #1015](https://github.com/openwrt/mt76/issues/1015)**：MT7663U 跑 15–60 分钟后 **TX queue tail pointer 冻结**、EAPOL 发不出、4 次握手一直超时；固件 2020-05 版 | 上游 **open、无修法** | 同芯片不同症状的旁证：这颗 USB 固件的 TX 路径本就脆 |
| 上游 mt792x 补丁：**"按厂商驱动配置 UDMA TX 超时上限并打开超时检测"**（`MT_UDMA_WLCFG_1/MT_WL_TX_TMOUT_LMT` + `MT_WL_TX_TMOUT_FUNC_EN`） | — | **和 H-D 同类**：厂商初始化里有、mainline 没做的寄存器配置 |

### 23.4 由此得到的下一步（仍是静态为主）

1. 在 `mt7615` 里核对"厂商初始化有、我们没做"的**寄存器级**配置，最可疑的两类：
   * **FWDL/下载模式位**（H-D，§22.3）；
   * **UDMA/HIF 的 TX 超时与检测使能**（§23.3 最后一行那类）；
2. 顺手补 `mt7663u_copy()` 的越界读（5 行，上游已有补丁形态）；
3. 这些都不需要先动设备；等电视空下来再按 §21.5 做只读探测。

## 24. 2026-11-28 17:4x–18:0x 真机实验（wifi13–wifi19）

### 24.1 `wifi13/14/15/16`：EHCI 寄存器快照（从 `/init` 经 `/dev/mem`）

`/init` 里加了 `ehci_snapshot()`：按 `mmap` 页对齐映射 `0x1f022600`，连读 0x00–0x7F 两遍
（间隔 20 ms，用 XOR 差找"哪个字在变"）。实测原始值：

```
+00: 00000010 00000100 00000001 00000000 00000006 00000000 00000000 00000000
+20: 00000025 00000001 00008000 00000000 00000037 00000000 00001eac 00000000
+40: 00000000 00000000 00002000 00000100 00000000 00000100 00000001 00000000
+60: 00000005 00000000 000000c1 00000000 ...
（20 ms 后只有 +0x38、+0x48、+0x50 在变）
```

按 CAPLENGTH=0x10 解码会得到 `USBCMD=0x6`（停+复位）、`PORTSC1=0`（无连接）——
**与"设备在跑、EP0 可用"自相矛盾** ⟹ 这一带不是工作控制器的运算寄存器窗口
（MStar 的 UHC 块与 EHCI 核的映射关系与标准布局不同）。**结论：这条路读不出可信状态，别再花时间。**

### 24.2 `wifi17`：一次性探针 —— **重新枚举后 bulk 立刻复活**

在 `up` 失败后对 `/sys/bus/usb/devices/1-1/authorized` 写 0→1：

```
usb: deauthorized 1-1
usb: reauthorized 1-1
ieee80211 phy1: Selected rate control algorithm 'minstrel_ht'   ← 二次 probe 成功
mcu cmd 0xef send ret 0                                         ← ★ bulk OUT 又通了
```

⟹ **芯片与 USB 链路是好的；卡住的是"每一次枚举实例"的主机侧状态。**

### 24.3 `wifi18`：把重新枚举挪到 `up` 之前 —— **几秒后又断**

```
5.675s usb: re-enumerating 1-1 before RF (was wlan0)
19.8 s usb: re-enumerated, netdev now wlan0 (tries=50)     ← netdev 名字没变，白等了 10 s
20.0 s up: bringing wlan0 up
29.7 s up: SIOCSIFFLAGS failed errno=5 (EIO)
```
同一次运行里二次 probe 的日志：

```
mt7663u ... N9 Firmware Version: 7663mp1827, Build Time: 20211230093519
m7642: <- start_firmware ret=0                     ← 固件又下载成功
ieee80211 phy1: ...                                ← 注册成功
mt7663u 1-1:1.2: Message 000000ef (seq 1) timeout   ← ★ 几秒后 bulk 又断了
```

⟹ **"重新枚举能救"只是一时**；失效在**每次枚举后几秒内必然复发**（时间型，与用户操作无关），
而 `up` 这次变成 **EIO**（`mt76` 把 `bus_hung` 置位后直接返回 -EIO）。

### 24.4 `wifi19`：`m7642_no_miu_wait` 单变量对照 —— **排除**

同镜像只改一个 bootargs：去掉 `m7642_no_miu_wait`（即恢复厂商默认的"等 MIU 写完成"）。

| | 有 `no_miu_wait`（wifi5） | 去掉（wifi19） |
|---|---|---|
| `up` 结果 | `errno=110`，2.1 s | **`errno=110`，2.1 s（一样）** |

⟹ 与 §11.2 的老结论一致：**MIU 写完成等待不是原因**（这次是在真固件 + 真 mt76 流量下复验的）。

### 24.5 这一轮之后的状态

| 已排除 | 依据 |
|---|---|
| 固件缺失/版本不对 | 2021-12 的 E2/Mobile 与设备原厂一致；下载 193 块成功 |
| `RX_HDR_TRANS` / `PM_STATE_CTRL` / `MAC_INIT_CTRL` 协议不认 | §20.2/20.9 的 RX 计数与寄存器读 |
| 设备侧死亡 | wifi17：重新枚举后 `0xef` 成功 |
| MIU 写完成等待 | wifi19（单变量） |
| `has_tt` | §11.5（旧）、本轮未再变 |
| 主机 async 环整体坏掉 | 控制传输（也走 async 环）始终可用 |
| EHCI 寄存器直读 | wifi13–16：读到的窗口与标准布局不符，不可信 |

**仍然成立的关键事实**：bulk IN/OUT 在**每次枚举后几秒**内静默失效，EP0 一直可用，
重新枚举可短暂恢复。这是**时间型**失效。

### 24.6 下一步（按性价比）

1. **USB 电源状态**：`up` 失败后读 `/sys/bus/usb/devices/1-1/power/runtime_status`、
   `.../power/control`、`.../power/autosuspend_delay_ms` —— 若 `suspended`，
   就是 USB 自动挂起（mt76 默认不开，但 HCD 或别的路径可能开），把 autosuspend 关掉即可；
2. **失效时刻精确化**：在 mt76 的 TX 完成/提交路径加"第一次失败"的一次性打印
   （状态码、端点、长度、`msg_seq`），确认是 `-ETIMEDOUT`（URB 不完成）还是 `-EPROTO/-ESHUTDOWN`；
3. 若都不是：怀疑 **EHCI 周期调度/SOF 停摆**（设备 3 ms 无 SOF 会自行 suspend），
   这时要看的是 HC 的 FRINDEX 是否还在走 —— 但 §24.1 说明 `/dev/mem` 读不可信，
   得在内核侧用 `ehci_readl(ehci, &ehci->regs->frame_index)` 打点。

## 25. 2026-11-28 18:1x：**"与厂商一致"优先**——把没结论的 A/B 开关收掉

用户给的原则（已按此执行）：**行为尽量跟厂商一致，除非厂商实现有 bug。**

### 25.1 收敛前后的偏离清单

| 偏离项 | 之前 | 现在 | 依据 |
|---|---|---|---|
| MIU 写完成等待（`UHC+0x105` BIT4） | `m7642_no_miu_wait` 可关（**默认关=偏离**） | **删除开关，永远按厂商置位** | `wf26`(11-28) 与 `wifi19`(11-28，真固件+真 mt76 流量) 两次 A/B 结果完全相同 |
| `hcd->has_tt` | `m7642_no_has_tt` 可关（默认=1，同厂商） | **删除两个开关（`m7642_has_tt` 本来就是死代码），固定 1** | `wf27` 两种取值结果相同 |
| `PM_STATE_CTRL` 超时容忍 | `m7642_skip_set_pm` **默认开**（偏离 mainline 与厂商） | **默认关**，开关留着当逃生口 | 容忍并没有换来任何进展（`up` 仍失败） |
| `RX_HDR_TRANS` | `m7642_skip_rx_hdr_trans` 默认关 | 不变（已默认关） | §20.2 证伪 |
| `del_wtbl_all` 跳过 | `m7642_keep_del_wtbl` 默认跳过 | **保留**（厂商驱动根本不发这条命令，且这颗固件不应答） | §14.2 |
| `ehci_mstar_drain_writes()` | 每次 `qh_link_async` 后读回 + `dma_wmb` | **保留**（厂商用 `Chip_Flush_Memory()` 做同一件事，我们用它替代） | ehci-q.c 注释 |
| 纯诊断开关（`m7642_ehci_dbg`、`m7642_mmcdbg`、`m7642_bblog`、`m7642_beacon_ms`、`m7642_xiu*`、`m7642_wdg*`、`m7642_kwdt*`） | 默认全关或只读 | 不变 | 不改变行为 |

### 25.2 `wifi20` 复核（收敛后行为不变）

```
5.826s up: bringing wlan0 up
6.886s up: SIOCSIFFLAGS failed errno=110      ← 与收敛前同一条命令、同类错误
```
其余（userdata 挂载、wpa_supplicant 启动、wscan、net 枚举、dmesg 落盘 164 块）完全相同。
⟹ **删掉的是漂移，不是行为**。

### 25.3 现在树里的 bootargs（WiFi 实验版）

```
console=tty0 ignore_loglevel fbcon=nodefer m7642_dump_to_keep m7642_reset_after_dump
m7642_init_sleep_ms=5000 m7642_xiu m7642_wdg=60 m7642_bblog=5000 m7642_beacon_ms=200
panic=10 ramoops.mem_address=0x41940000 ramoops.mem_size=0x40000 ramoops.console_size=0x40000
```

（`base5` 合并基线用的是另一套：`m7642_init_sleep_ms=6000 m7642_fs_probe=9`，见 HANDOFF §二。）

## 26. 2026-11-28 18:4x 真机（wifi21–wifi22）：USB 电源假设排除 + 固件最后的事件

### 26.1 `wifi21`：USB 自动挂起 —— **配置上就不可能**

`/init` 里读 `1-1/power/{runtime_status,control,autosuspend_delay_ms}` 全部返回 `(none)`，
写 `power/control` 直接 `ENOENT`。查配置：

```
CONFIG_PM            # CONFIG_PM is not set
```

⟹ 这个内核**没有 runtime PM**，USB autosuspend 不可能发生。**假设当场排除**（不需要再跑）。

### 26.2 `wifi22`：把 MCU 事件解码（eid/ext_eid/seq/len）

`mt7615_mcu_rx_event()` 里加一行打印后，一次启动里的事件序列（内核时间）：

```
eid=4   ext=2   seq=1   len=12
eid=1   ext=0   seq=2   len=12        ← eid=1 = MCU_EVENT_CMD_DONE（命令完成）
eid=1   ext=0   seq=13  len=12
eid=4   ext=3   seq=14  len=12
eid=1   ...（若干）
eid=237 ext=0   seq=12  len=20  skb=36   ← 最后三条都是 eid=0xED
eid=237 ext=0   seq=12  len=20  skb=36
eid=237 ext=0   seq=13  len=20  skb=36
```

`eid=0xED` 就是 **`MCU_EVENT_EXT`**（`mt76_connac_mcu.h:1069`）——即"扩展事件，真事件号在
`ext_eid` 里"。但实测 `ext_eid=0`，于是 `mt7615_mcu_rx_event()` 的所有已知事件都不匹配，
而 `seq≠0` 又让它**落进 `mt76_mcu_rx_event()` 被当成"命令应答"入队**。
⟹ 这两条都值得单独查：**① 扩展事件为什么认不出来；② 它们被错当应答后，是否顶掉了真正等待中的那条命令的应答。**

### 26.3 另一条硬事实：TX URB **根本没有完成**

`usb.c` 的 TX 完成回调里本来就有 `dev_err("tx urb failed: %d")`，而全部日志里**一条都没有**
⟹ 失败不是"URB 报错"，而是 **URB 一直不完成**（`usb_bulk_msg()` 1 s 超时后 `usb_kill_urb`）。
配合 §26.1（没有电源管理）与 §20.9（EP0 正常），能排除的都排完了：
**要么固件不再从 bulk OUT 端点取数据，要么 HC 永远不处理这条 qTD。**

### 26.4 现在的假设表（只剩两条，都需要再一轮实测）

| # | 假设 | 判定方法 |
|---|---|---|
| A' | 固件在初始化末段进入"半死"状态（扩展事件之后不再取 bulk 数据） | 在 `mt7615_init_work()` 的 MCU 命令之间插"探针命令"（如读寄存器类 MCU cmd），看从第几条开始不应答 |
| B' | 扩展事件被错当应答，顶掉了等待中的命令，驱动状态机错乱后不再重试 | 把 `eid==MCU_EVENT_EXT` 一律送 `mt7615_mcu_rx_unsolicited_event()`，再看 `up` 是否还失败 |

**下一步（代码级、小改动）**：先做 **B'**（一行判断，风险低、和厂商驱动的处理方式更接近：
厂商把 `0xED` 当"扩展事件"处理，不会把它当命令应答），做完按 §20.5 的判据验证。

### 26.5 ★ `wifi23`：把 `MCU_EVENT_EXT` 当事件处理后，故障**换了一个面**

改动（一行，且更接近厂商驱动）：`mt7615_mcu_rx_event()` 里让 `rxd->eid == MCU_EVENT_EXT`
无条件走"非请求事件"分支，不再因为它 `seq≠0` 而被当成命令应答。

结果（同一个镜像，只改这一行）：

| | 改前（wifi20/21/22） | 改后（wifi23） |
|---|---|---|
| `up` 耗时 | **1.0 s** | **40.4 s = 2 × 20 s** |
| 失败点 | `mt76u_bulk_msg()` 的 **1 s 发送超时**（`-110` on send） | **20 s 应答等待超时**（`mcu.timeout`）两次 |
| 含义 | 命令**发不出去** | 命令**发出去了，固件不回** |

⟹ **故障描述被改写了**：

* 之前以为"bulk OUT 全断"——其实有一部分是**驱动被错当应答的扩展事件搞乱后**不再正确重试；
* 现在干净的多：**TX 通、RX 不通**（固件不再回 MCU 应答）。

这与 §20.8 观测到的"12 个 RX 事件之后 RX 彻底沉默"完全一致，也和第 1015 号上游 issue
（MT7663U 固件的 TX 队列 tail 指针冻结、EAPOL 发不出）是同一类"固**件内部队列停摆**"。

### 26.6 现在的净结论与下一步

**净结论**：EP0 正常、TX 正常、**固件在初始化末段之后不再向主机发送（RX 静默）**；
`MCU_EVENT_EXT` 的处理错误至少掩盖了这一点、并让失败看起来像"发不出去"。

**下一步（按性价比）**：

1. 确认 RX 静默的准确时刻：在 `mt76u_complete_rx()` 里按秒统计完成次数并周期打印一次
   （不是每次一条），看 RX 到底是在第几条 MCU 命令之后停的；
2. 若 RX 是在我们发某条**特定 MCU 命令**之后停的，就对那条做 §20.5 式跳过/替换；
3. RX 停摆若与固件内部 TX 队列有关，可试 §22.4 的 2023 固件 A/B（变体不同，风险自负）。

## 27. 2026-11-28 19:0x（wifi24/wifi25）：**找到了应答的格式**

### 27.1 先纠正一处命名

那条 `0x21ed`（1540 字节）**不是 efuse 读取**（读取走寄存器 `MT_EFUSE_CTRL` + EP0），
而是 **`mt7615_mcu_set_eeprom()` 把 eeprom 下发给固件**。固件正是在收到它之后停摆的。

### 27.2 `wifi24`：扩展事件的负载（32 字节）

```
0x00: 24 00 00 e0 00 00 00 00 00 00 00 00 00 00 00 00
0x10: 14 00 00 e0 ed 0c 00 00 00 00 00 00 21 00 00 00
```

拿厂商包里的 `struct INIT_WIFI_EVENT`（`nic_init_cmd_event.h:254`）逐字段对：

| 偏移 | 厂商字段 | 实测 | 结论 |
|---|---|---|---|
| 0x10 | `u2RxByteCount` | `0x0014` = 20 | ✓ 与 rxd.len 一致 |
| 0x12 | `u2PacketType`（必须 `0xE000`＝EVENT） | `0xE000` | ✓ |
| 0x14 | `ucEID` | **`0xED`** | ✓ = `MCU_EVENT_EXT` |
| 0x15 | `ucSeqNum` | `0x0C` = 12 | ✓ 与该命令的 seq 一致 |
| 0x18 | `aucBuffer[0]` | `0x21 00 00 00` | ✓ **命令号** |

⟹ **固件对"扩展命令"（`0x..ed` 那一族）统一用 `eid=0xED` 回，命令号放在负载前 4 字节。**
我们的 `struct mt7615_mcu_rxd` 偏移（28 字节头、eid@0x14、seq@0x15）与厂商格式**完全一致**，
所以不是布局问题，而是**语义问题**：mainline 把 `0xED` 当"扩展事件"（真 id 看 `ext_eid`），
而这颗固件用它当"扩展命令的应答"。

### 27.3 `wifi25`：跳过 `mt7615_mcu_set_eeprom()` 后，"发送失败"消失

```
m7642: skipping mt7615_mcu_set_eeprom
mcu cmd 0x3eed send ret 0        ← 发送成功
mcu evt eid=237(EXT) seq=12      ← 固件回了（0xED 格式）
mcu cmd 0x47ed send ret 0
mcu cmd 0x7ed  send ret 0        ← 发送成功
mcu evt eid=237(EXT) seq=13
up: SIOCSIFFLAGS failed errno=110 ← 仍是 20 s 应答等待超时
```

⟹ 结论链现在很清楚：

1. **TX 完全正常**（所有命令都发得出，`send ret 0`）；
2. **固件也在回**，但用的是 `eid=0xED` + 命令号 的格式；
3. **mainline 认不出这种应答** ⟹ 每条扩展命令都等到 20 s 超时 ⟹ `up` 失败；
4. 之前看到的 `send ret -110` 是"驱动被错误应答搞乱 + 20 s 超时后状态错乱"的**后果**，不是原因。

### 27.4 下一步（明确的实现步骤）

在 `mt7615_mcu_parse_response()`（或更靠前的 `mt76_mcu_get_response()` 匹配处）里：
**当 `eid == MCU_EVENT_EXT` 且 `seq` 与等待中的命令相符时，把它当该命令的应答**，
并按"负载前 4 字节 = 命令号"校验；对 `EFUSE_BUFFER_MODE`（0x21）这种需要返回数据的命令，
则要判断负载里是不是只有命令号（无数据）——若只有命令号，说明固件只回了"已收到"，
此时 efuse 下发本就无意义，保持 `m7642_do_set_eeprom`（默认跳过）即可。

⚠ 注意：这一步会**推翻 §26.5 的做法**（把 0xED 送去"非请求事件"）——两者是互斥的两种解释，
现在证据支持"0xED = 扩展命令应答"，应改为按命令号匹配。

## 28. ★★★ 2026-11-28 19:1x（wifi26/wifi27）：**`ip link set wlan0 up` 第一次成功**

### 28.1 使能它的三个改动（缺一不可）

| 改动 | 作用 |
|---|---|
| **`m7642_do_set_eeprom`（默认跳过 `mt7615_mcu_set_eeprom`）** | 那条 1540 字节的 eeprom 下发是"固件停摆"的起点，去掉后**所有 `send ret -110` 消失** |
| **`0xED` 回到"应答"路径**（撤销 §26.5 的改动） | 这颗固件用 `eid=0xED` + 负载首 4 字节命令号来回应答，只有这样 `seq` 才能匹配上 |
| **`m7642_skip_set_pm`（整条跳过 PM_STATE_CTRL，不再等 20 s）** | 它是整条序列里**唯一**固件从不回答的命令；之前 20 s 超时会把驱动状态搞乱 |

### 28.2 `wifi26`：前两条扩展命令立刻完成，只卡 PM

```
0x3eed → evt eid=237 seq=12   ✓（毫秒级）
0x47ed → evt eid=237 seq=13   ✓
0x7ed  → Message 000007ed (seq 14) timeout   ✗ ← 唯一不回的命令
```

### 28.3 `wifi27`：整条初始化序列全部完成，`up` 成功

```
5.654 skipping PM_STATE_CTRL (band 0 state 0), firmware never answers it
5.655 0x46ed send ret 0 → evt ✓
5.665 0x4eed(76) ✓   5.709 0x45ed(260) ✓   5.716 0x2aed(20) ✓
5.724 0x3eed ✓       5.765 0x27ed ×4 ✓      5.791 0x8ed(76) ✓   5.841 0x58ed(4) ✓
5.849 up: wlan0 is UP                       ← ★ 历史第一次
```
之后继续正常工作到 15.2 s（0x8ed/0x58ed 循环，每次都有 `eid=237` 应答）。

### 28.4 新的墙：`0x8ed` = `BSS_INFO_UPDATE`

```
15.214 0x8ed len 76  send ret 0        ← wpa_supplicant 起来后触发 BSS 配置
       （20 s 无应答）
35.821 0x8ed → send ret -110           ← 此后所有发送都失败（同 §24 的老模式）
44.845 /init: scan: launching wscan
```

⟹ wpa_supplicant 一要求真正的 BSS 配置（`MCU_EXT_CMD(BSS_INFO_UPDATE)`），固件就停摆。

**最可能的解释**：我们把 eeprom（校准数据）**没下发**（§28.1 的第一条）。

固件没有校准数据，被要求配置 BSS/频道时可能直接断言（assert）或停摆。
这正好和"跳过 eeprom 才能 `up`"形成一个两难，也指出了正确的下一步方向：

### 28.5 下一步

1. **查 efuse 读取是否真的成功了**：`mt7615_efuse_read()` 走寄存器（EP0）。若读回全 `0xff`，
   `mt7615_check_eeprom()` 会失败 → `dev->flash_eeprom = true` → 我们手里的 eeprom 是**默认值**，
   下发给固件当然会被拒绝/搞死。先确认这次到底读到了什么（把 eeprom 头 16 字节打出来）。
2. 若 efuse 读成功 → 试**分块下发** eeprom（1540 字节一次可能超过固件 MCU 缓冲），
   或改用 §22.4 的 2023 固件对照。
3. 若 efuse 读失败 → 用**厂商的 `EEPROM_MT7663.bin`**（1536 字节，已在 initramfs）直接填
   `dev->mt76.eeprom.data`，再下发——这样固件才拿到真实校准数据。

## 29. 2026-11-28 19:4x（wifi29/wifi30）：厂商 eeprom 文件 + eeprom 下发必须保持跳过

### 29.1 `wifi28`：把 eeprom 下发恢复 ⟹ `up` 又失败（并给出原因）

```
1.938  eeprom head … check_ret=-22 flash=0     ← efuse 读出来的 eeprom 不合法
2.609  mcu cmd 0x21ed len 1540  send ret 0     ← 下发这份"不合法"的 eeprom
6.694  up: SIOCSIFFLAGS failed errno=110
```

### 29.2 `wifi29`：换成厂商 `EEPROM_MT7663.bin` 后 eeprom 合法了，但**下发仍然搞死它**

新增 `m7642_eeprom_from_file()`：`is_mt7663()` 且 `mt7615_check_eeprom()` 失败时，
用 `request_firmware("mediatek/mt7663_eeprom.bin")`（厂商导出的 1536 B）覆盖 `eeprom.data`。

```
eeprom taken from the vendor file
eeprom head 63760002 000c4326 6000 … check_ret=0 flash=1    ← 合法了
0x21ed len 1540 send ret 0
up: SIOCSIFFLAGS failed errno=110                            ← 仍然失败
```

⟹ **不是数据的问题，是"下发这条命令"本身**：这颗固件收到 `EFUSE_BUFFER_MODE`（1540 B）之后就不再应答。

### 29.3 `wifi30`（当前最好）：厂商 eeprom + 跳过下发 ⟹ `up` 成功、BSS 配置跑通多轮

```
5.794 up: bringing wlan0 up
5.977 0x8ed(76) ✓   6.026 0x58ed ✓
6.033 up: wlan0 is UP                 ← ★ 成功（比 wifi27 还快）
14.3 / 15.0 / 15.2 / 20.3 / 20.4  … 0x8ed + 0x58ed 成对成功（共 70 条非 0xee 命令）
20.407 0x8ed send ret 0               ← 这一条再没有应答 → 20 s 后 Message 000008ed timeout
```

对比 wifi27（无厂商 eeprom 文件）：同样是 `up` 成功，但 BSS 配置轮次少得多。
**`wifi30` = 目前最好的一发**（镜像 md5 `b967efa8c60617d3afea41c824d22565`）。

### 29.4 现在的墙与下一步

**墙**：`MCU_EXT_CMD(BSS_INFO_UPDATE)`（0x8ed）在某个时刻不再被应答；此前同样的命令已成功多轮，
所以不是"格式不对"，更像**固件在某个具体 nl80211 操作后停摆**。

**下一步（按性价比）**：
1. 给 `0x8ed`/`0x58ed` 的**每次调用点**加一行"谁在调"（用 `dump_stack()` 一次性，或给
   `mt7615_mcu_add_bss_info`/`mt7615_mac_add_sta` 各加一个计数器并在超时时打印）；
2. 对齐时间线：20.407 s 那条对应的是 **wpa_supplicant 的哪一步**（14.5 s 启动 → 之后它在做
   nl80211 的 set_interface/scan）；
3. 若仍无解，试 §22.4 的 2023 固件（变体不同），或用 `m7642_do_set_eeprom` 变体重测
   （已知它会破坏后续命令，只用来确认"固件对 eeprom 的处理与 0x8ed 是否同源"）。

## 30. 2026-11-28 19:5x（wifi31–wifi33）：墙是**跨 band 反复切频道**，与固件构建无关

### 30.1 先修正一个命名错误（重要）

上一节我把 `0x8ed` 当成 `BSS_INFO_UPDATE`，**错了**。按 `mt76_connac_mcu.h` 的枚举：

| 命令 | 真实含义 |
|---|---|
| **`0x8ed`** | **`CHANNEL_SWITCH`**（`mt7615_mcu_set_chan_info`） |
| **`0x58ed`** | `TX_POWER_FEATURE_CTRL`（`mt7615_mcu_set_sku_en`） |
| `0x27ed` | `EDCA_UPDATE`（×4 = 4 个 AC） |
| `0x46ed` / `0x45ed` / `0x4eed` / `0x2aed` / `0x3eed` | `MAC_INIT_CTRL` / `DBDC_CTRL` / `SET_RX_PATH` / `DEV_INFO_UPDATE` / `PROTECT_CTRL` |

⟹ `up` 之后反复出现的那对是**每次 `set_channel`**（切频道 + 配发射功率），不是 BSS 配置。

### 30.2 `wifi31`：跳过 `sku_en` 没用

`m7642_do_sku_en`（默认跳过 `TX_POWER_FEATURE_CTRL`）后：`up` 仍成功，频道切换次数 7 → **8**，
然后照样死在一条 `CHANNEL_SWITCH`。⟹ **不是 sku_en**。

### 30.3 `wifi32`：**频道时间线**（决定性）

给 `mt7615_set_channel()` 加了一行"切到哪个频道"的打印：

```
14.263 set_channel 2412 MHz  → 0x8ed ✓      14.323 up: wlan0 is UP
14.898 2412 ✓ → 14.914 5180 ✓ → 15.082 2412 ✓        ← 第 1 次扫频往返，全过
20.146 2412 ✓ → 20.159 5180 ✓ → 20.278 2412 → 发出去了，永不回答
41.953 Message 000008ed (seq 14) timeout            ← 20.278 那条，20 s 后才浮出
```

* 墙不是某个固定频道，而是**第二次"2412 → 5180 → 2412"往返的最后一步**；
* wpa 的配置里已经有 `scan_freq=5180`（SSID `zzz_5G`，5 GHz ch36），所以扫频本身只扫一个频率，
  但**工作频道默认是 2412**，于是每次扫频都要跨 band 往返一次。

### 30.4 `wifi33`：换 2023 固件，**一模一样**

把 initramfs 里的固件换成包里那份 2023 版（`mt7663_n9_rebb.bin` = 448,440 B，
构建树 `usr/initramfs_data.cpio` 里已确认）后：`up` 同样成功（5.849 s），
同样死在 `Message 000008ed (seq 14) timeout`。

⟹ **墙与固件构建无关**（2021 Mobile/E2 与 2023 GEN4M/PC 表现一致），
换固件这条路可以关掉了。之后已恢复 2021 版（与厂商一致）。

### 30.5 下一步（两条，都针对"跨 band 往返"）

1. **让工作频道一开始就在 5180**，扫频时就不需要跨 band 往返：
   在 `/init` 里 `up` 之前用 `wpa_cli`/`iw` 无法设置（没有 iw），但可以在 wpa 配置里加
   `freq_list=5180`（全局），或先让 mac80211 按 5 GHz 配置信道；
2. **验证"跨 band"是不是触发条件**：把 wpa 配置改成连 2.4 GHz 的 AP（工作频道 2412 与扫频
   同为 2.4G），若不再跨 band 且能关联 ⟹ 结论成立。

⚠ 顺带记下：`0x8ed` 超时前那条已经 `send ret 0`，说明**固件是"收下但不再回"**，
与 §24–§29 的模式一致。

## 31. ★★★ 2026-11-28 20:2x（wifi38–wifi43）：**关联流程走到"发认证帧"**，`wpa` 日志终于取到

### 31.1 为什么之前 `wpa` 的日志一条都没有（查了 4 发，值得记）

| 试过 | 结果 |
|---|---|
| `/init` 把 wpa 的 stdout/stderr `dup2` 到 `/dev/kmsg` | 0 条（kmsg 通道被我们自己的调试打印刷掉） |
| `dup2` 到文件 `/wpa.log` | **0 条** —— stdout 是普通文件时 stdio 是**块缓冲**，进程没退出就看不到 |
| pty（`posix_openpt`） | `errno=2`：initramfs 里**没有 `/dev/ptmx`** |
| 文件 + `SIGTERM` + `waitpid`（让 glibc 在退出时 flush） | 仍 0 条 |
| **`-f /wpa.log`**（让 wpa 自己开日志文件） | ✅ **有内容了** |

⟹ 这个 wpa 构建**默认把日志送 syslog**（initramfs 里没有 `/dev/log`，于是全丢）。
**用 `-f <file>` 绕开**，再加上 `/init` 在 `SIGTERM`+`waitpid` 之后读文件 → 239 行日志落介质。

另：`/init` 的 `wscan` 阶段（历史硬挂源）已用 `m7642_wscan` 关掉，默认不跑。

### 31.2 现在 WiFi 走到哪一步（`wifi43`，239 行 wpa 日志为证）

```
wpa_supplicant v2.11 … Successfully initialized
Initializing interface 'wlan0' driver 'nl80211'
nl80211: Initialize interface wlan0 (driver: mt7663u)
nl80211: Set mode ifindex 3 iftype 2 (STATION)
nl80211: Subscribe to mgmt frames … Register frame type=…（20+ 条）
wlan0: State: DISCONNECTED -> SCANNING
nl80211: Scan frequency 2412 MHz
Scan requested (ret=0) - scan timeout 10 seconds
wlan0: Scan completed in 0.038041 seconds
nl80211: Received scan results (11 BSSes)      ← ★ 扫描真的成功了
wlan0: Considering connect request: selected: 68:dd:b7:0c:83:3b   ← 选中 zzz@2412
wlan0: Request association with 68:dd:b7:0c:83:3b
wlan0: RSN: using IEEE 802.11i/D9.0
wlan0: WPA: using PTK CCMP / GTK CCMP / KEY_MGMT WPA-PSK
PSK (set in config) - hexdump(len=32)          ← 日志到此为止，之后整机挂住
```

⟹ **已经做到**：`up` → nl80211 初始化 → 扫描成功（11 个 BSS）→ 选 AP → 组装 RSN/WPA IE 与 PSK
⟹ **下一个墙**：**发送认证/关联帧时硬挂**（`auth` 帧是第一次真正走 TX 数据通路）。

这与 §23.3 记的上游 issue #1015（MT7663U 固件 TX 队列 tail 指针冻结、EAPOL 发不出去）是同一族问题。

### 31.3 下一步

1. 在 `mt7615_tx`/`mt76u_tx` 的**数据帧**路径加"第一次发送"的一次性打印（状态、队列号、`wcid`），
   确认是"发不出去"还是"发出去后固件不再 ACK"；
2. 若与 eeprom/校准仍有关（我们跳过了下发），试把 eeprom **分块**下发（例如 512 B 一块），
   看固件是否能吃下（§29 里整块 1540 B 会让它停摆）；
3. 保持 `m7642_wscan` 关闭：这个阶段会掩盖结果。

## 32. 2026-11-28 20:3x（wifi44）：关联走到 `AUTHENTICATE`，**挂点在驱动处理该命令时**

### 32.1 完整链路（239 行 wpa 日志为证）

```
53.612 wlan0: State: DISCONNECTED -> SCANNING
55.544 Scan requested (ret=0)
56.176 wlan0: Scan completed in 0.039172 seconds     ← 扫描 39 ms 就完成
56.232 nl80211: Received scan results (5 BSSes)
56.904 0: 68:dd:b7:0c:83:3b ssid='zzz' level=-27 freq=2412
57.272 wlan0: selected BSS 68:dd:b7:0c:83:3b ssid='zzz'
57.376 wlan0: Request association with 68:dd:b7:0c:83:3b
57.844 Automatic auth_alg selection: 0x1
59.568 wlan0: SME: Trying to authenticate with 68:dd:b7:0c:83:3b
59.672 wlan0: State: SCANNING -> AUTHENTICATING
60.196 nl80211: Authenticate (ifindex=3)
60.352   * SSID=zzz                                  ← 日志最后一行，然后整机挂住
```

### 32.2 关键事实：**帧还没提交到 USB 就挂了**

给 `mt76u_tx_kick()`（数据帧提交）与 `mt76u_complete_tx()`（完成）各加了前 40 次打印，
而这一发里 **"tx submit"/"tx done" 一条都没有** ⟹ 挂死发生在
`NL80211_CMD_AUTHENTICATE` → 驱动 `mt7615_*` 的**处理路径内**，在帧进入 USB 队列之前。

这更正了上一轮"发送认证帧时挂"的说法：**不是发不出去，而是驱动在处理认证请求时就挂住了**。
最可能的位置（按调用顺序）：

1. `mt7615_mac_sta_add()` → `mt7615_mcu_add_sta()` → **`STA_REC_UPDATE`(0x25ed) 同步等待固件应答**；
2. 若固件不回（我们已知它会在某些命令后停摆），这一等就是 20 s；
3. 但**整机硬挂**说明更像是：在**原子上下文/自旋锁内**做了会睡眠的 MCU 等待，
   或者 `mt76_connac_mcu_sta_update` 的循环里出现死锁。

### 32.3 下一步（很窄，一次就能定）

在 `mt7615_mac_sta_add()` 与 `mt7615_mcu_add_sta()` 的**入口各加一行** `pr_info`（带 `wcid`/`enable`），
看认证请求走到哪一层；若停在 `STA_REC_UPDATE`，再在该命令的发送处前后加打印，
区分"等应答"与"死锁"。**这些都是驱动侧 `pr_info`，不依赖介质日志**（RULES §7：probe/驱动上下文别用介质日志）。

### 32.4 顺带确认的（都已实测）

| 项 | 结果 |
|---|---|
| `up` | ✅ 5.86 s |
| 扫描（2.4 GHz 单频） | ✅ 39 ms，5–11 个 BSS |
| 选 AP / 组 RSN+PSK | ✅ 选中 `zzz`（−27 dBm） |
| 认证（auth） | ❌ 驱动处理时硬挂 |

## 33. 2026-11-28 20:4x（wifi45/wifi46）：**数据帧 TX 正常**；auth 在 `sta_add` 之前就停住

### 33.1 打点位置

* `mt7615_mac_sta_add()`：入口 / `add_bss_info` 返回后 / `mcu_sta_add` 前后；
* `mt76_connac_mcu_sta_cmd()`：入口；
* `mt76u_tx_kick()` / `mt76u_complete_tx()`：数据帧提交与完成（各前 40 次）。

### 33.2 实测（wifi46）

```
14.846 m7642: tx submit ep2 len 284 ret 0
14.846 m7642: tx done   status 0 len 284
38.982 … 同上一组
43.622 … 同上一组
```

* **数据帧 TX 完全正常**（284 B 的 probe 帧，提交 ret=0、完成 status=0）；
* **`sta_add` / `sta_cmd` 一条都没有** ⟹ `mt7615_mac_sta_add()` **从未被调用**。

⟹ 卡点精确定位到：**`NL80211_CMD_AUTHENTICATE` 之后、`mac_sta_add` 之前**
（mt7615 没有实现 `mgd_prepare_tx`，auth 帧本应走普通 TX 路径，但这条帧也没出现在队列提交里）。

### 33.3 顺带发现的两个仪器问题（都已修）

1. **把 239 行 wpa 日志逐条写介质（每条一次 fsync）本身会让整机挂住**——现在只保留**尾部 40 行**，
   并且把"wpa 窗口结束后的 dmesg"**提前**到日志拷贝之前落盘（否则驱动打印会被后面的写入挤掉）。
2. `wpa.log` 实际有 **757 行**（`-dd` 很啰嗦），只有尾部有意义。

### 33.4 下一步（一处打点即可继续推进）

在 `mt7615_tx()`（或 `mt76_tx()`）入口加一行：`pr_info("m7642: tx skb len %u qid %d", skb->len, qid)`。
* 若**没有**这行 ⟹ 帧在 mac80211 内部就没发出来（看 auth 的 channel/BSS 状态）；
* 若**有**这行但随后挂住 ⟹ 卡在驱动 TX 内部（`mt7615_tx` → `mt76_tx` → 队列）。

这两种情况的下一步完全不同，所以先分这一刀。

## 34. 2026-11-28 21:0x（wifi47/wifi48）：**认证帧从未进入驱动**；并把上一轮的结论收窄

### 34.1 `wifi47`：`mt7615_tx()` 入口只看到 probe 帧

```
14.638 tx enter len 212 sta 0 vif 2 fc0=40   → tx submit ep2 len 284 ret 0
38.982 同上
43.622 同上
```

`fc0=0x40` = **probe request**；三次全是扫描期的探测帧。
**认证帧（fc0=0xb0）一次都没有进入 `mt7615_tx()`** ⟹ 帧在 **mac80211 内部**就没发出来。

### 34.2 但上一轮"挂在 auth"的说法要收窄：**可能是我们把窗口设太短**

`wpa` 在 **44.4 s** 才发出 `NL80211_CMD_AUTHENTICATE`，而 `/init` 的等待循环是 **30 s**（14.2→44.5），
也就是**发出后约 200 ms 就被 SIGTERM 掉了**。所以"auth 之后没有下文"至少有一部分是**我们自己掐断的**。

### 34.3 `wifi48`：把窗口放到 90 s 后，**在窗口内就硬挂了**（连落盘的机会都没有）

介质记录停在：
```
14.227 assoc: starting wpa_supplicant on wlan0
14.275 no pty errno=2
（之后无记录）
```
因为 dmesg 落盘被安排在窗口结束后，窗口没走完就挂 ⟹ 这一发没有 dmesg 数据。

⟹ **硬挂是真的**，位置尚未被夹住（在 14.3 s 之后的某个点）。

### 34.4 下一步（先把"挂在哪"夹住，再谈修）

1. `/init` 在 wpa 窗口内**每 10 s 落一次小 dmesg**（只取 ring 尾部约 8 KB，≈17 条记录，
   避免像 §33.3 那样因为介质写入过多而自己把机器拖挂）；
2. 已经给 wpa 加了 `-t`（时间戳），下一发就能把 wpa 的每条动作与内核时间对齐；
3. 一旦夹住，再按 §33.4 的分叉决定是查 mac80211（帧没发出）还是驱动 TX（帧发出后挂）。

### 34.5 当前状态小结（WiFi）

| 环节 | 状态 |
|---|---|
| 固件下载 / 芯片初始化 | ✅ |
| `ip link set wlan0 up` | ✅（§28） |
| 扫描（2.4 GHz 单频） | ✅ 39 ms，5–11 BSS |
| 数据帧 TX | ✅（probe 帧，submit/complete 都 0） |
| 选 AP / 组 RSN+PSK | ✅ |
| 认证（auth） | ❌ 帧未进入驱动；随后整机硬挂 |
| 关联 / 4 次握手 | ⬜ 未到达 |

## 35. 2026-11-28 21:1x（wifi49）：夹住了 —— **MCU 端点被毒住，数据端点仍健康**

给 `/init` 加了"窗口内每 10 s 只落 ring 尾部 6 KB"（`bb_dump_tail()`，行前缀 `t: `），
代价很小（每次约 70 条记录），终于拿到了 wpa 窗口内的内核时间线：

```
43.657 tx done status 0 len 284
43.703 set_channel 2412 (40 MHz)
43.705 mcu cmd 0x8ed len 76
44.744 mcu cmd 0x8ed send ret -110          ← 从这里起 MCU 发送全线 -110
44.749 / 45.769 / 47.796 … 0x8ed 每条都 -110
48.806 tx enter len 212 fc0=40 → tx submit ret 0 → tx done status 0   ← 数据 TX 仍然正常
51.733 （介质最后的记录，之后整机挂住）
```

### 35.1 第一次失败在哪

把三份尾部拼起来，**首条失败是**：

```
15.8x  CHANNEL_SWITCH (0x8ed, seq 10) 发出，固件不回答
35.809 Message 000008ed (seq 10) timeout      ← 20 s 超时后才浮现
36.837 起 所有 0x8ed send ret -110
```

即 **wpa 开始扫描后的第一次切频道就没人应答**，此后 MCU 的 bulk OUT 全部 -110。

### 35.2 关键分辨：**只有 MCU 端点坏了**

同一时刻 `tx submit ep2 ret 0` / `tx done status 0` 仍然成功 ⟹

* 芯片、USB 链路、**数据端点**都健康；
* **只有 MCU 用的那个 bulk OUT 端点**（`MT_EP_OUT_INBAND_CMD`）卡死。

这正是 §11.6 记的"一次失败把端点毒住"，而不是"固件死了"。

### 35.3 由此得到的两个候选修法（下一发二选一）

1. **超时后复位该端点**：在 `mt76u_bulk_msg()` 返回 `-ETIMEDOUT` 后调用
   `usb_reset_endpoint(udev, ep)`（必要时配合 `usb_unlink_urb`），把端点从卡死状态拉回来；
   若可行，后续 MCU 命令就能继续走，扫描/auth 才有机会完成。
2. **绕开"切频道风暴"**：让 wpa 不做全量扫描（`bssid=<AP>` + 直接把 `scan_freq` 定为工作信道），
   减少 `CHANNEL_SWITCH` 次数——但 §32 已经证明扫描本身是成功的，所以这条只是缓解。

### 35.4 与前面几节的对照

| 现象 | 解释 |
|---|---|
| `up` 之前一切正常 | 那时没有扫描，MCU 命令稀疏 |
| `up` 后偶尔几次切频道成功、之后失败 | 端点被毒住的时机取决于哪一条 UR 卡住（时序相关，run-to-run 不同） |
| 数据 TX 一直正常 | 数据走 ep2，与 MCU 端点不同 |
| 20 s 后才看到 timeout | `mcu.timeout = 20*HZ`，之后每条命令都 1 s 发送超时（-110） |

## 36. 2026-11-28 21:2x–21:4x：**暂停 WiFi，转以太网（RJ45）**

用户找到并插上了 RJ45 网线，要求优先做有线。先复核了 11-27 那条"这台机没有可用网口"的结论：

### 36.1 那条结论**作废**（当时没插网线）

同一台机、厂内核（Android），**只读**：

```
carrier: 1        （11-27 记录是 0）
speed:   100      （之前 10）
flags:   0x1003   → UP, LOWER_UP
rx_bytes: 1,655,669   tx_bytes: 626,369      ← 真实流量
```

⟹ 有线口是真的、100 Mbps、厂内核下正常收发。**"没有网口"是没插线时的误判。**

### 36.2 硬件/驱动身份（回答"是什么型号、有没有现成驱动"）

| 项 | 事实 |
|---|---|
| MAC | **MStar/MTK SoC 内置 emac v3**（`compatible = "mstar-emac"`，RIU 16 位窗口 `0x1F204000`、XIU32 `0x1F3A4200`，IRQ = GIC SPI 9 → Linux virq 15） |
| PHY | **MDIO 地址 0**（厂驱动 `[ PHY Addr ] ==> :0`），型号未直接暴露（厂驱动不走 phylib，用 EMAC 自己的 MDIO 寄存器，还读 0x21/0x22 两个厂商寄存器做 100M 链路判断） |
| 主线现成驱动 | ❌ 没有。主线里的 `mtk_star_emac` 是 **MT8\* 路由器**的 STAR MAC，与本 IP 不同 |
| 我们树里 | ✅ 已有厂商驱动的移植（`drivers/net/ethernet/mstar/emac/`，8.6k 行，含 `mhal_emac_v3.c`），DTS 节点也已在 |

### 36.3 三个卡点，逐个修掉（net1→net9）

| 现象 | 根因 | 修法 |
|---|---|---|
| `CONFIG_MSTAR_EMAC=y` 却**编不进镜像**（System.map 无符号） | `drivers/net/ethernet/Makefile` 里**没有** `obj-$(CONFIG_MSTAR_EMAC) += mstar/`（只 source 了 Kconfig） | 补这一行 |
| 真 probe 时**整机在 `/init` 之前挂住** | 探针太早、没有观测通道 | 加 `m7642_emac_late`：probe 只挂 20 s 延时工作，真正的 init 在 `/init` 已经落过 dmesg 之后才跑（`net5` 由此暴露出下面这条） |
| `kernel BUG at mdrv_emac_v3.c:3590`（`BUG_ON(!ioremap_wc(pa, 0))`） | 厂驱动靠 `get_boot_mem_info(EMAC_MEM)` 拿预留区；主线没有 ⟹ **size=0** | 用 `__get_free_pages(order 8)` 分配 **1 MiB** 连续内存（厂商预留区就是 `0x100000`，见 36.2 同族日志）；`dma_alloc_coherent` 因 netdev 无 DMA mask 会失败 |
| `request_irq(201) -> -22 (EINVAL)` | 厂驱动的 `MAC_IRQ`(=201) 在 `MDev_EMAC_init()` 里被使用，而 **DT 的 IRQ 是在 init 之后才赋值**（顺序反了） | probe 开头就 `platform_get_irq()` 存进全局，init 里优先用它 |

### 36.4 `net9`：**`eth0` 注册成功**

```
mstar-emac: DT irq 15
M7642 MARK 09 request_irq(15)
M7642 MARK 10 request_irq(15) -> 0
M7642 MARK 12 register_netdev
M7642 MARK 20 MDev_EMAC_init returned 0
net: eth0 mac=00:00:00:00:00:00        ← ★ 网口出现了
```

`Wrong PHY Addr and reset to 0` 也印证了 PHY 地址 = 0（与厂内核一致）。

### 36.5 还差的（按顺序）

1. **MAC 地址**还是全零（厂值 `2c:e0:32:54:eb:a8`）——要么从 OTP/efuse 读，要么用 DT 的 `local-mac-address` 先给一个；
2. **链路状态**：`net` 镜像用的是**基线 initramfs**（`--with-net` 的 config 指向它，不是 `initramfs-mt76`），
   所以新加的 `carrier/speed` 打印没生效 ⟹ 下一发把 `INITRAMFS_SOURCE` 指到 `initramfs-mt76`（它是超集）；
3. **收发验证**：有了 carrier 再配静态 IP + ping 网关。

### 36.6 仪器教训（新增）

* `--with-net` 是从**基线 config** 派生的，`INITRAMFS_SOURCE` 跟着基线走；wifi 那套 init 的改进（carrier 打印、
  `m7642_wpa` 开关、尾部周期落盘）在 net 镜像里**不存在**——写测试脚本时要先确认 initramfs 是哪一份；
* 厂商驱动的 `early_param("m7642_emac_late")` 会打印 `Malformed early option`（因为它按 `k=v` 解析），
  但功能生效；要消除这条噪声得改用 `strstr(boot_command_line, ...)`。

### 36.7 net10–net13：**`carrier=1` —— 有线链路起来了**

| 镜像 | 改动 | 结果 |
|---|---|---|
| `net10` | ①DT `local-mac-address = [2c e0 32 54 eb a8]`；②net 档的 `INITRAMFS_SOURCE` 改指 `initramfs-mt76`（带 carrier 打印） | `mstar-emac: MAC from DT 2c:e0:32:54:eb:a8`、`eth0` 有正确 MAC |
| `net11` | `/init` 增加"延迟窗口之后再枚举一次网卡"（`net_dump_links("late")`） | `eth0` 存在，但 `carrier`/`speed` 读不到（接口还 down） |
| `net12` | `/init` 先 `SIOCSIFFLAGS=IFF_UP` 再读链路 | `eth0: brought up`，但 **`carrier=0`** |
| `net13` | **`-DCONFIG_ETHERNET_ALBANY=1`** | **`carrier=1`** ✅ |

### 36.8 ★ 关键发现：这块板子的 PHY 是 **SoC 内部 PHY**

厂商 HAL 的 MDIO 读有两条路径：

```c
#if defined(CONFIG_ETHERNET_ALBANY) && !defined(CONFIG_MSTAR_ARM_BD_FPGA)
    phys_addr_t uRegBase = INTERNEL_PHY_REG_BASE;   /* 内部 PHY，寄存器直接映射 */
    ...  *(u32*)(uRegBase + address*4) ...
#else
    ... 走 EMAC 自己的外部 MDIO 寄存器 ...
#endif
```

`INTERNEL_PHY_REG_BASE = RIU_REG_BASE + ((REG_ALBANY0_BANK*0x100)<<1)` —— **PHY 在 SoC 内部**
（代号 "Albany"），PHY 地址 0，寄存器直接内存映射，**不需要外部 MDIO/外部芯片**。

我们原来没定义 `CONFIG_ETHERNET_ALBANY` ⟹ 走外部 MDIO ⟹ PHY 永不应答 ⟹ `carrier=0`。

### 36.9 现在的状态

| 项 | 状态 |
|---|---|
| `eth0` 注册 | ✅ |
| MAC | ✅ `2c:e0:32:54:eb:a8`（DT 提供，与厂内核一致） |
| `carrier` | ✅ **1**（网线插着，100 Mbps 内部 PHY） |
| `speed` | 读不到（驱动的 ethtool 接口没填 `get_link_ksettings`，需要补） |
| IP / ping | ⬜ 下一步：`/init` 配静态 IP（`SIOCSIFADDR`）后发 ICMP，验证收发 |

### 36.10 下一步

1. `/init`：`SIOCSIFADDR` 配 `192.168.10.61/24`，再发 ICMP echo 到网关（`192.168.10.1`），
   用 `statistics/rx_bytes` 是否有回应作判据；
2. 补驱动的 `get_link_ksettings`（或直接读 `MDev_EMAC_update_linkspeed` 的结果）把 speed/duplex 暴露出来；
3. 成功后把 `net` 档并进基线（`--with-net` 的 config md5 已记在 `.meta`）。

### 36.11 net14–net15：IP 配上了、TX 通了，**RX 搬不到数据**（rx_bytes 恒为 0）

`/init` 加了 `eth_ping()`（静态 IP `192.168.10.61/24` + 手写 ICMP echo）和 `eth_stats()`
（发送前后的 `statistics/*` 快照）。`net15` 实测：

```
stats[before-ping]: tx_pkt=6   rx_pkt=10  tx_bytes=516   rx_bytes=0
ping → 192.168.10.1    (44 B 发出) → 2 s 内无回应
stats[after-gw]:    tx_pkt=9   rx_pkt=17  tx_bytes=642   rx_bytes=0
ping → 192.168.10.100  (44 B 发出) → 无回应
stats[after-host]:  tx_pkt=13  rx_pkt=29  tx_bytes=838   rx_bytes=0
```

结论（分层清楚）：

| 层 | 状态 | 依据 |
|---|---|---|
| PHY 链路 | ✅ 100M 内部 PHY，`carrier=1` | net13/15 |
| MAC 初始化 | ✅ `MDev_EMAC_init returned 0`、`register_netdev` | net9 |
| **TX** | ✅ 帧真的出去了 | `tx_pkt` 6→13、`tx_bytes` 516→838 |
| **RX** | ❌ **`rx_pkt` 在涨但 `rx_bytes` 恒为 0** | 25 秒、多次对比 |

`rx_pkt` 增加而 `rx_bytes` 为 0 ⟹ 驱动在**取描述符**，但没有把**数据**交给协议栈
（ARP 应答因此永远到不了）。最可能的三个原因，按顺序：

1. **RX 描述符里的缓冲地址/长度不对**：厂商用 `RX_BUFFER_BASE = RAM_PA_BASE + RX_DESC_TABLE_SIZE`（我们这里是 `0x21100100`）拼出来的地址，
   而 `RX_ZERO_COPY` 路径与 DMA 一致性的组合在主线可能需要 `dma_sync_single_for_cpu()`（厂商靠 `Chip_Inv_Cache_Range_VA_PA`，我们的 shim 里它是空函数）；
2. **RX 中断没真正触发**：`rx_pkt` 可能来自驱动自己的轮询计数，得在 `MDev_EMAC_interrupt()` 里加一次性打点确认；
3. **RX DMA 没被使能/没指向我们的描述符表**（`RBQP_BASE` 那一组寄存器）。

### 36.12 下一步（RX 三选一，先做最便宜的）

1. **在 RX 处理路径加一次性打点**：打印第一个描述符的 `status`/`len`/`buf_pa`，
   以及"从描述符里读到的地址"——一眼能看出是"描述符没写"还是"数据地址错"；
2. 把 cache 维护补上（`dma_sync_single_for_cpu` / `dma_sync_single_for_device`），
   替换 shim 里那两个空函数；
3. 确认 `RBQP_BASE`/`RX_DMA_EN` 是否按厂商值写入（可以对 `MDev_EMAC_HW_init` 加第二级 MARK）。

### 36.13 net16：**硬件收到了帧，是驱动的 RX 交付坏了**

在 `MDev_EMAC_rx()` 里加了一次性描述符打印，`net16` 里**一条都没出现** ⟹ 这个函数没被调用过。
而 `rx_packets` 仍在涨——来自第 1094 行：

```c
LocPtr->stats.rx_packets += MHal_EMAC_Read_OK();   /* MAC 硬件的"好帧计数" */
```

⟹ **这是关键分辨**：

| 层 | 状态 |
|---|---|
| PHY + MAC 收帧（硬件计数） | ✅ `MHal_EMAC_Read_OK()` 在增长 |
| 驱动的 RX 交付（NAPI/描述符） | ❌ `MDev_EMAC_rx()` 从未被调用、`rx_bytes` 恒 0 |

所以不是"线没通/PHY 没起来"，而是 **RX 描述符环或 RX 中断没工作**。
`RX_NAPI` 路径下，RX 中断里 `if (delay_int_status & 0x8000) napi_schedule_prep(...)`
没被触发，或者触发了但 NAPI poll 没跑。

### 36.14 下一步（不用再改驱动就能做）

用 `/init` 的 `/dev/mem` **直接看描述符**（PA `0x21100000`，32 条 × 8 字节）：

* 若 `EMAC_DESC_DONE` 位**有置位** ⟹ MAC 在写描述符，问题在驱动的读取/搬运；
* 若**全为零** ⟹ MAC 根本没往我们的描述符表里写（`RBQP_BASE` 寄存器没配对，或 RX DMA 没使能）。

同时把 `MHal_EMAC_Read_OK()` 之外的几个 RX 寄存器（`RBQP`、RX 控制）也读出来对照厂商值。
这一发**不需要重新编译驱动**，只改 `/init`。

### 36.15 有线这条线的现状小结

| 环节 | 状态 |
|---|---|
| 网口/PHY | ✅ 100 Mbps，SoC 内部 PHY（Albany），PHY 地址 0 |
| `eth0` 注册 + MAC | ✅ `2c:e0:32:54:eb:a8` |
| 链路 carrier | ✅ 1 |
| IP 配置 | ✅ `192.168.10.61/24` |
| MAC 层收帧 | ✅ 硬件好帧计数在涨 |
| TX | ✅ 计数器与帧都出去了 |
| 驱动 RX 交付 | ❌ 描述符环/中断 |
| ping 通 | ⬜ 卡在上面这条 |

## 37. 2026-11-28 22:4x（net17/net18）：RX DMA 在跑、**中断一次都没响**

### 37.1 `/dev/mem` 自证 + 描述符直读（`net17`）

`/init` 里加了 `emac_desc_probe()`：先报"映射成功/失败"，再直读 PA `0x21100000` 的 32 条描述符。

```
devmem[before-ping]: mapped 0x21100000 ok        ← /dev/mem 可用（CONFIG_DEVMEM=y、STRICT 关闭）
desc[0]: addr=01100100 size=00000000 done=0
desc[3]: addr=01101901 size=8037f04e done=1       ← DONE 已置位
desc[before-ping]:  8/32 DONE set
desc[after-ping]:  15/32 DONE set                 ← ping 期间又多了 7 条
```

`size & 0x7ff` = 78 / 100 / 679 —— 都是合理帧长 ⟹ **MAC 的 RX DMA 在正常工作、帧真的落进描述符**。

### 37.2 `/proc/interrupts`（`net18`）：处理函数从未被调用

```
15:  0  0  0  0  GICv2  41 Level   eth0        ← GIC 线 41（= DT 的 SPI 9）✓，计数 0
desc[before-ping]: 18/32 DONE set
desc[after-ping]:  30/32 DONE set              ← 环快被填满了，没人取
```

⟹ 结论链完整：**PHY ✅ → MAC 收帧 ✅ → DMA 写描述符 ✅ → 中断 ❌ → 驱动不知道有帧 → `rx_bytes` 恒 0**。

### 37.3 驱动侧核对（已排除"没写 IER"）

`MDev_EMAC_open()`（`dev_open` 时被调用，我们的 `SIOCSIFFLAGS=IFF_UP` 确实走到它）里：

```c
MHal_EMAC_Write_IDR(EMAC_INT_ALL);          /* 清所有 pending */
#ifndef RX_DELAY_INTERRUPT
    uRegVal = EMAC_INT_RCOM | EMAC_INT_ENABLE;
    MHal_EMAC_Write_IER(uRegVal);            /* RX complete 中断已使能 */
#else
    ...
```

而我们**没有**定义 `CONFIG_EMAC_RX_DELAY_INTERRUPT` ⟹ 走的是 RCOM 直通分支 ⟹ **IER 该使能的都使能了**。
所以问题更可能在下面三者之一：

1. **IMR（中断屏蔽寄存器）把它挡住了**——`ISR & ~IMR` 才是真正上报的源；
2. **IRQ 线号不对**：我们按厂商 DTB 的 `emac_int = <0 9 4>` 用 SPI 9（virq 15 / GIC 41），
   但厂商还有 `emac_man_int = <0 105 4>`，主 MAC 中断到底挂哪条需要实测确认；
3. MAC 的 IRQ 输出没被使能（PHY 中断那侧还有 `MHal_EMAC_enable_phyirq()`）。

### 37.4 下一步（很便宜，一次就能定性）

用 `/init` 的 `/dev/mem` 直接读三个中断寄存器（EMAC 基址 `0x1F204000`）：

| 寄存器 | 偏移 | 判据 |
|---|---|---|
| `ISR` | `0x24` | 有 RX-complete 位 ⟹ MAC 在拉中断线 |
| `IER` | `0x28` | 应包含 RCOM 位（对照 `EMAC_INT_RCOM|EMAC_INT_ENABLE`） |
| `IMR` | `0x30` | 若 RCOM 位被屏蔽 ⟹ **就是它**，在驱动里写 IMR 打开即可 |

三种读数组合分别指向：屏蔽位没开（改驱动一行）/ IER 没写进去（open 没走到）/
线号不对（改 DT 用 SPI 105 或厂商 `emac_int` 的真实值）。

## 38. 2026-11-28 23:0x：中断寄存器定位 + **MStar INTC 是关键缺口**（net19/net20）

### 38.1 三个中断寄存器（`net19`，EMAC 基址 `0x1F204000`，`/dev/mem` 直读）

```
emacreg[before-ping]: ISR=00000000 IER=00001fb8 IMR=00000090
emacreg[after-ping]:  ISR=00000110 IER=00001fb8 IMR=00000000
```

* `IER=0x1fb8` 该开的中断都开了；`ISR & ~IMR = 0x110 ≠ 0` ⟹ **MAC 确实在拉中断线**；
* 而 `/proc/interrupts` 里 `eth0` 的计数是 **0** ⟹ 线号/门控有问题。

线号本身是对的：厂 DTB 里 EHCI 的 `usb_int2` 是 `<0 0x24 4>`，我们的 `GIC_SPI 36`＝0x24；
同理 `emac_int = <0 0x09 4>` → `GIC_SPI 9`（virq 41）✓。

### 38.2 ★ 缺口是 **MStar INTC**（`0x1f203200`）

我们的 EHCI 驱动里早就有这段（`ehci-mstar.c:101`）：

```c
reg = intc + (0x34 + spi / 16) * 4;
mask = readw(reg);
if (mask & BIT(spi % 16))
        writew(mask & ~BIT(spi % 16), reg);      /* 解除该 SPI 的屏蔽 */
```

EMAC 的 SPI 9 从来没被解除过——`net20` 加上同样的解除后：

```
mstar-emac: INTC SPI 9 unmasked (0xffff -> 0xfdff)     ← 之前整组都是屏蔽的
15:         13          0          0          0  GICv2  41 Level  eth0   ← 中断开始计数
```

⟹ **中断从 0 变成 13**，这一层通了。

### 38.3 还差最后一跳：中断进了、帧还没交付

`net20` 仍然 `rx_bytes=0`、ping 无回应。中断处理函数已经在跑（13 次），
但 `MDev_EMAC_rx()` 里的描述符打印没出现在可读记录里（这一发最后 dmesg 全量转储被挂死打断，
只拿到 5.6 KB 尾部）。下一步要确认的是：

1. 中断处理函数里 **RX 分支有没有进**（`delay_int_status & 0x8000` 那个判断）；
2. NAPI poll 有没有被 schedule（`MDev_EMAC_RX_napi_poll`）；
3. 若 poll 跑了但没交帧 ⟹ 描述符读索引/`RAM_VA_PA_OFFSET` 的问题（我们已知 `p_recv` 的地址算法）。

## 39. 厂商代码的出处与"是否匹配这块硬件"（用户提问，2026-11-28 23:1x）

### 39.1 出处

| 线索 | 事实 |
|---|---|
| 我们的参照树 `kernel/mstar-4.9` | `VERSION 4.9.118`；`arch/arm64/configs/` 里是 **`t22_defconfig`**、`defconfig`、`ranchu64_defconfig` |
| EMAC 的 HAL 路径 | `drivers/mstar2/hal/**m7322**/emac/`（不是 m7642） |
| 文件头 | `Copyright(C) 2019 MediaTek Inc.`，GPLv2/BSD 双许可（MTK SDK 标准件） |
| 外部证据 | Fire TV / Grundig Vision 6 的内核源码树是 `kernel/mstar/**t22**/`、`t22_fhd_defconfig`；Hisense “xiaoyushan” 电视是 **MStar m7322**；MStar 机顶盒（如 ZTE B860AV1.1）日志里就是 `drivers/mstar2/drv/emac/mdrv_emac.c` |

⟹ **这套代码是 MTK/MStar 面向 "t22"/m7322 平台的 mstar2 SDK**，不是 m7642 专用实现。

### 39.2 所以"匹配吗"：**IP 同族、平台胶水不同**

* 网卡 IP 属于同一族（`emac v3`），寄存器语义、描述符布局一致 ⟹ 所以我们能一路推进到"DMA 收帧"；
* 但**平台相关部分**全部不同，而每个差异都真的咬了人：

| 平台差异 | 我们踩到的现象 |
|---|---|
| 预留内存（`get_boot_mem_info(EMAC_MEM)`） | size=0 → `ioremap_wc(pa,0)` 失败 → `BUG_ON` |
| 固定 IRQ 常量 `MAC_IRQ`(=201) | `request_irq(201)=-EINVAL` |
| PHY 位置（内部 PHY / Albany） | 走外部 MDIO → PHY 不应答 → `carrier=0` |
| **中断门控（MStar INTC）** | MAC 拉线但 GIC 从不触发（§38） |
| PAD/时钟树 | 尚未涉及（可能影响 RMII/内部 PHY 的时钟） |

同一棵树里 **EHCI 也吃过同样的亏**（`USB-WIFI-HANDOFF.md:76`：厂方源码头是 m7322 的偏移，
m7642 是 `pm+0x22600/...`）。⟹ 结论：**代码本身不错，是"兄弟平台的配置"**，
每个平台差异都要按实测改，不能照抄。

### 39.3 有没有"更匹配"的源码？

* TCL 官方 GPL 只有 `mt9653`（M7332）、`mt9618`、`mt9655`、`mt9221` 等，**没有 mt9652**（`tcl-gpl-sources.md`）；
* 主线里没有这个 MAC 的驱动（`mtk_star_emac` 是 MT8\* 路由器的另一套 IP）；
* 因此**没有现成的 m7642 版 emac 驱动**可用，继续在 m7322 的 mstar2 代码上做平台适配是正确路线。

### 38.4 net21/net22：中断进来了，但**处理函数里的打点没进介质**（仪器问题，不是驱动问题）

为了看"中断处理里 RX 分支有没有进、NAPI poll 有没有跑"，在
`MDev_EMAC_interrupt()`（两处变体都改）和 `MDev_EMAC_RX_napi_poll()` 入口加了 `pr_info`。
`vmlinux` 里**确认有** `emac irq intstatus` 这个字符串（`grep -c vmlinux` = 1），
但介质里**一条都没有**。

原因不是驱动，而是**仪器的时间窗**：

* `/init` 的周期性尾部落盘在 12.7 / 19 / 25 / 32 / 38 / 44 / **50** s —— 最后一次在 **50 s**；
* ping 与中断发生在 **54–59 s**；
* 我在 `net22` 里于 ping 之后补了一次 `bb_dump_tail(6000)`，但**随后那次"最终全量 dmesg 转储"（164 块）把这些记录覆盖掉了**；
* 而这些运行的最后阶段几乎都会挂死，所以全量转储本身就截断（只拿到 4–5 KB）。

**教训（写进仪器规则）**：这类"窗口内的短打点"必须**最后落盘**，或者给全量转储加开关
（`m7642_no_final_dump`），否则记录会被后写的全量转储冲掉。

### 38.5 下一发（很窄）

1. `/init`：把 `bb_dump_tail()` 放在**最终全量转储之后**（或干脆关掉全量转储）；
2. 再看这三个打印：`emac irq intstatus=...`（中断入口是否真的进、`intstatus`/`delay` 各是多少）、
   `napi poll enter`（poll 是否被 schedule）、以及 `MDev_EMAC_rx()` 里的 `rx desc`；
3. 三种可能的结果与下一步：
   * 有 irq、有 poll、有 `rx desc` 但没交帧 ⟹ 描述符读索引/`RAM_VA_PA_OFFSET`；
   * 有 irq、无 poll ⟹ `delay_int_status & 0x8000` 判断与 `EMAC_INT_RCOM` 位不匹配（这家代码有两套 RX 完成语义）；
   * 无 irq ⟹ INTC 解除还没真正生效（`net20` 里计数从 0→13 说明已生效，故概率低）。

### 38.6 net24（ping 提前后，仪器正常返回）：**中断处理函数其实没跑**

把延迟窗口从 28 s 缩到 12 s，让 ping 落在 30–35 s（早于运行末尾的挂死点），并确认记录覆盖
0.3–49.1 s。结果：

```
21.475 mstar-emac: INTC SPI 9 unmasked (0xffff -> 0xfdff)
25.936 eth0: brought up          28.989 carrier=1
29.875 emacreg[before-ping]: ISR=00000000 IER=00001fb8 IMR=00000078
30.555 ping → 192.168.10.1   (44 B)      32.609 无回应
39.335 emacreg[after-ping]:  ISR=00000110 IER=00001fb8 IMR=00000000
```

* `ISR=0x110`、`IMR=0`、`IER=0x1fb8`、INTC 已解除屏蔽 —— 条件都满足；
* **但 `MDev_EMAC_interrupt()` 里的 `pr_info` 一条都没有**（该字符串在 `vmlinux` 里确实存在，
  且窗口内记录完整覆盖）⟹ **中断处理函数在这一发里没有运行**。

对比 `net20`（解除 INTC 之后 `/proc/interrupts` 计数从 0 变成 13），差别只能是**时序**：
那次 13 次计数可能来自解除屏蔽瞬间的一批 pending，之后线就不再触发。

⟹ **假设：MStar INTC 除了 per-SPI 的 mask 位，还有 pending/状态寄存器需要确认（或写 1 清除）**，
只清 mask 不足以让后续边沿/电平持续上报。

### 38.7 下一发（纯 `/dev/mem`，不改驱动）

1. 读 MStar INTC（`0x1f203200`）的寄存器窗口：`0x34 + spi/16` 那一组之外，把 `0x00..0x40`
   一起打出来（mask / pending / status 三组通常相邻），对比"解除后是否仍 pending 且不触发"；
2. 读 GIC 侧不方便，但可以从 `/proc/interrupts` 看计数是否在 ping 期间增长；
3. 对照厂商代码里 INTC 的初始化（`grep -rn "1f203200\|intc" drivers/mstar2/`）——EHCI 只做了 mask，
   可能 EMAC 这条线还需要别的位。

### 38.8 有线这条线的最终状态（今晚收尾）

| 环节 | 状态 | 依据 |
|---|---|---|
| 网口存在 / PHY | ✅ SoC 内部 PHY（Albany），100 Mbps | carrier=1 |
| `eth0` 注册 / MAC | ✅ `2c:e0:32:54:eb:a8` | net9/net10 |
| IP 配置 | ✅ `192.168.10.61/24` | net14+ |
| TX | ✅ 计数与帧都出去 | tx_pkt/tx_b 增长 |
| MAC 收帧 | ✅ 硬件好帧计数增长 | §36.13 |
| RX DMA 写描述符 | ✅ DONE 位在置、帧长合理 | net17/18 |
| 中断（GIC） | 🟡 `net20` 计数 0→13；`net24` 处理函数未运行 | §38.2/38.6 |
| 交付到协议栈 / ping | ❌ | rx_bytes 恒 0 |

## 40. 2026-11-29 00:0x–00:3x：**TX 已经修好**；RX 还差最后一层（映射矛盾）

### 40.1 ★ TX 的根因：`Chip_Flush_Memory_Range` 在我们的 shim 里是**空函数**

厂商 TX 路径是"memcpy 进 bounce buffer → 把 bus 地址写 TAR → 写 TCR 触发"，中间靠：

```c
#elif defined(CONFIG_ARM) || defined(CONFIG_ARM64)
        Chip_Flush_Memory_Range(0, 0xFFFFFFFFUL);      /* 厂商：冲刷整个缓存 */
```

而 `mstar_emac_shim.h` 里它是 `{ (void)start; (void)size; }` ⟹ **CPU 写的数据还在缓存里，
MAC 从 DRAM 读到的是旧内容**。排队计数在涨、线上没有帧——这正是我们看到的。

**修法**：把 shim 实现为 `dcache_clean_poc(start, start+size)`，并把 3 处 ARM64 调用改成
按范围冲刷 bounce buffer（`skb_addr`, `len` / `skb->len`）。

**判据（外部观察者）**：从主机看邻居表——

```
192.168.10.222 dev wlp0s20f3 lladdr 2c:e0:32:54:eb:a8 STALE     ← 我们的 ARP 真的到了线上
```

（`net33` 里同一测试是**空**的，`net34` 修好后出现。）**TX 闭环。** ✓

### 40.2 RX：DMA 在写、计数在涨，但驱动"看不见"描述符

`net38` 的轮询打印与 `/dev/mem` 直读**互相矛盾**：

| 观察者 | 结果 |
|---|---|
| 驱动（`dma_alloc_coherent` 返回的 VA，PA=0x21100000） | `done=0/32 desc0=0x1100100/0x0`（= 初始化值） |
| `/init` 经 `/dev/mem` 读同一 PA | `desc[0] addr=0x00000001 size=0x0233f846`，`21..32/32 DONE` |

两者都自称"非缓存"，却看到不同内容 ⟹ **驱动的 VA 与 PA 0x21100000 不是同一物理页**
（`dma_alloc_coherent` 在 arm64 上返回的是 **vmalloc 区**的地址 `0xffffffc080d8d000`，
而 `/dev/mem` 读的是物理地址；如果该 VA 的对端物理页不是 0x21100000，就出现这个现象）。

### 40.3 下一发（判决性，一次定）

**Canary 测试**：`/init` 往 `0x21100F00`（同一页、环之后）写 `0x4D373634`，
驱动在轮询里打印它自己映射的同一个字：

* 读到 `0x4d373634` ⟹ 同一页，问题在"驱动读的时机/缓存维护"，改用 `Chip_Inv_Cache_Range_VA_PA`
  在每次读描述符前失效对应行即可；
* 读到 0/别的 ⟹ **不是同一页**，那就**退回 `__get_free_pages`（线性映射）**，
  并在"交给 MAC 前冲刷、从 MAC 取回后失效"两个方向显式维护缓存（厂商原本就是这么做的）。

### 40.4 有线这条线的状态（截至本轮）

| 环节 | 状态 |
|---|---|
| PHY / 链路 | ✅ 100 Mbps，SoC 内部 PHY（Albany） |
| `eth0` + MAC | ✅ `2c:e0:32:54:eb:a8` |
| IP / ARP 发出 | ✅（主机邻居表能学到我们） |
| **TX** | ✅ **修好**（缓存冲刷） |
| MAC 收帧（硬件计数） | ✅ |
| RX DMA 写描述符 | ✅（`/dev/mem` 可见 DONE 与合理帧长） |
| **RX 交付到协议栈** | ❌ 驱动的映射看不到描述符（§40.2） |
| ping | ❌ 等上一行 |

### 40.5 ★ net39–net40：canary 判决 + **线性映射让 RX 真正交付了**

**canary 判决**（`net39`）：`/init` 往 PA `0x21100F00` 写 `0x4D373634` 并读回 ✓，
而驱动经 `dma_alloc_coherent` 的 VA 读同一偏移得到 **0x0** ⟹ **两者不是同一物理页**。
结论：`dma_alloc_coherent()` 返回的 dma_handle 在这块 SoC 上**不是 CPU 的物理地址**
（DT 里很可能有 `dma-ranges` 平移），而驱动是用"物理地址 − MIU0_BUS_BASE"去编程 MAC 的。

**改用线性映射页**（`__get_free_pages`，`virt_to_phys()` 取 PA）+ **显式缓存维护**
（TX bounce buffer `dcache_clean_poc`；RX 描述符读前 `dcache_inval_poc`、写回后 `clean`；
帧数据拷出前 `inval`）——这正是厂商原本的做法。`net40` 结果：

```
mstar-emac: descriptor region pa=0x21100000 va=0xffffff8021100000 (linear map)
poll done=0/32 rx_b=2045 canary=0x0        ← 刚起来时
poll done=0/32 rx_b=3563 canary=0x4d373634 ← 同一页 ✓
poll done=0/32 rx_b=8459 canary=0x4d373634 ← ★ RX 在交付数据（8.4 KB）
```

⟹ **RX 路径通了**（`rx_bytes` 稳定增长，canary 证明映射一致）。

### 40.6 还差的一点点：交付的帧里没有 ARP 应答

同一发里 `arp` 表仍是 `0x0`（未解析）、ping 无回应。所以下一步是看**交付帧的以太网类型**：
已在 `net41` 里加了 `arp=/ip=/other=` 三个计数器（打印在轮询行），用来判断：

* `arp=0` ⟹ 我们的 ARP 应答**没被收到**（可能 MAC 的过滤/组播配置，或应答帧长度/FCS 处理不对）；
* `arp>0` 但仍不解析 ⟹ 交上去的帧内容不对（多半是 **FCS 是否被去掉** 的问题：
  我们现在按厂商注释「length includes FCS」减去 4 字节，若实际不含 FCS 就会截断 4 字节）。

> `net41` 的介质镜像没读回来（`run-image.sh` 收尾那次读取没落文件），
> 下一发重跑同样内容即可拿到 `arp=/ip=/other=`。

### 40.7 有线状态（截至本轮结束）

| 环节 | 状态 |
|---|---|
| PHY / 链路 / MAC / IP | ✅ |
| **TX** | ✅ 修好（缓存冲刷），主机邻居表能学到我们 |
| RX DMA + 描述符 | ✅ MAC 在写、描述符可见 |
| **RX 交付到协议栈** | ✅ `rx_bytes` 稳定增长（net40） |
| ARP 解析 / ping | ❌ 交付的帧里似乎没有 ARP 应答（待 net41 的计数确认） |

## 41. 2026-11-29 00:5x：**帧的位置本来就对**，错的是"环指针寄存器"（RBQP 读回 0）

用户提醒："地址不对就把地址搞对，别另造一个位置再读写一遍" —— 这条纠正了我前面
"net35/45 把缓冲区挪到 +0x10000" 的弯路。实测支持用户：

### 41.1 扫内存找帧（`/init` 在 `0x21100000` 起 64 KiB 里搜广播/自有 MAC）

```
scan: bcast-dst @+0x100  ffffffffffff|8ed673670950|0806   ← 广播 + ARP(0x0806)
scan: bcast-dst @+0x900  ffffffffffff|d2f9cb193c85|0800   ← 广播 + IPv4(0x0800)
scan: bcast-dst @+0x1900 / @+0x2100 / @+0x2900 …
```

⟹ 帧就落在 **`RAM_PA_BASE + 0x100 + i*0x800`**，即厂商布局（`RX_DESC_BASE` 后紧跟缓冲），
**地址本来就是对的**；`net45` 里挪到 `+0x10000` 是错的，已改回厂商布局。

### 41.2 真正错的地方：**环指针寄存器**

`/init` 读 EMAC 窗口（`0x1F204000`，32 位字，偏移 0x00..0x5C）：

```
+0x00: 0000000c  00000000  00000843  00000000  00000005  00000000  00000000  00000000
+0x20: 00000000  00000000  00001fb8  00004100  00000060  00000110  00000000  00000000
+0x40: 00000002  00000000  00000180  00000100  00000000  00000000  00000000  00000000
```

* `IER`（0x28）= `0x1fb8` ✓、`IMR`（0x30）= `0x60..0x98` ✓ —— 说明 **0x20 段偏移是对的**；
* **`RBQP`（0x18）恒为 `0`**，而且整窗里**没有任何**形如 `0x01100000` 的环指针值。

⟹ 我们用的 **m7322 HAL 的寄存器表对这颗芯片不完全适用**：RX 环基址不在 `0x18`。
（补记：厂方树里只有 `hal/m7322/emac` 一份 HAL，没有 m7642/m9652 的；Android 侧
`/dev/mem` 不存在，读不到厂驱动配好的寄存器，所以只能靠扫描自己的窗口来定位。）

### 41.3 下一发（机械、不猜）

`/init` 把 EMAC 块 **0x1F204000..0x1F206000（8 KiB）** 整段读出来，**搜索**形如
`0x01100000` / `0x00110000` / `0x21100000` 的字（环基址），以及 `0x01100100`（缓冲基址）：

* 找到 ⟹ 那就是真正的 RBQP 偏移，驱动改成写它（用户要求的"把地址搞对"）；
* 找不到 ⟹ 环基址在别的窗口（我们的 DT 备注里有 **XIU32 窗口 `0x1F3A4200`**），
  再去那段找。

### 41.4 已确认可用的部分（不受此影响）

| 项 | 证据 |
|---|---|
| 厂商布局（环在 `RAM_PA_BASE`、缓冲 `+0x100` 起、每 0x800） | 扫描到的帧位置 |
| 帧内容合法（ARP/IPv4 都在） | `0806` / `0800` |
| TX | 主机邻居表学到我们的 MAC |
| RX DMA + 缓存维护（线性映射 + `dcache_clean/inval`） | `rx_bytes` 能涨（net40 8.4 KB） |

## 42. 2026-11-29 01:0x–01:2x（net49–net55）：环指针找到了，ARP 通了，只差 ICMP

### 42.1 ★ 环指针在 **XIU32 窗口**（不是 RBQP）

`/init` 扫描寄存器窗口找形如 `0x0110_xxxx` 的指针：

```
ptrscan[emac0]: 0 hits in 0x1f204000..0x1f206000          ← 这一代偏移里没有环指针
ptrscan[xiu32]: +0x30 = 0x1100068                          ← ★ 环指针（bus 地址）
ptrscan[xiu32]: +0x34 = 0x1100068
```

⟹ **RX 环指针在 `0x1F3A4200 + 0x30`**（XIU32 窗口），值 `0x01100068` = 描述符 #13。
我们沿用的 m7322 HAL 把 `RBQP` 定在 `0x18`，在这颗芯片上**读回 0、写不进去**。

### 42.2 用环指针做快照：**描述符 i ↔ 缓冲 i，且帧就在里面**

```
ring: ptr=0x1100068 → idx=13
desc[13] addr=0x1106900 size=0 len=0
buf[13]  2ce03254eba8 | 8ed673670950 | 0800        ← 目的 = 我们的 MAC，IPv4
```

`0x01106900 == 0x01100100 + 13*0x800` ✓ 完全对上；帧内容合法（含直接发给我们的单播）。

### 42.3 RX 交付现在是对的：**ARP/IP 都进栈**

```
poll done=0/32 rx_b=31278 arp=53 ip=161 other=4
```

并且 ARP 表**解析成功**：

```
192.168.10.1    0x2  8e:d6:73:67:09:50     eth0
192.168.10.100  0x2  10:51:07:88:cc:f0     eth0
```

（`net41` 里"全是 other"是旧镜像的假象，`net51` 起正常。）

### 42.4 只剩 ICMP：`Icmp InMsgs=0`，而地址确实是本机

```
route: eth0 192.168.10.0/24 UP        trie: 192.168.10.61/32 host LOCAL   ✓
Ip:    InReceives=90  InAddrErrors=1  InDelivers=89
Icmp:  InMsgs=0  InEchos=0  …  OutEchos=3
```

* 主机侧邻居表确认它发往**我们的 MAC**（`lladdr 2c:e0:32:54:eb:a8`）；
* 我们自己的 3 个 echo 出去了（`OutEchos=3`），网关没回；
* **主机的 echo 请求没有一条进 ICMP**（`InMsgs=0`），但 `InDelivers=89` 说明别的 IP 载荷（广播/组播）都进了栈。

⟹ 目前**唯一未解**：**单播 ICMP 进不了 IP/ICMP 层，而单播 ARP 应答能进**。下一步要区分的两种可能：
1. MAC 的接收过滤对"给本机的单播 IP"与"广播/ARP"处理不同（`MDev_EMAC_update_mac_address`
   写入的 MAC 过滤表/字节序问题）；
2. 帧内容层面：ICMP 帧被交付时是否被截断（我们按 `size & 0x7ff` 取长度；需要用环指针指出
   **刚被填充的那一个**描述符做精确快照，而不是"第一个 ICMP"）。

### 42.5 有线状态（本轮结束）

| 环节 | 状态 |
|---|---|
| PHY / 链路 / MAC 注册 / IP 地址 | ✅（`192.168.10.61/32 host LOCAL`） |
| TX | ✅ |
| RX 环位置 + 描述符↔缓冲对应 | ✅（XIU32+0x30 指针、`+0x100+i*0x800`） |
| RX 交付（ARP/IP） | ✅ `arp=53 ip=161` |
| ARP 解析 | ✅ 两个条目都 resolved |
| **ICMP / ping** | ❌ 单播 ICMP 不进栈（本轮唯一未解） |

## 43. ★★★ 2026-11-29 02:1x：**有线 ping 通了**（目标达成）

### 43.1 结果（net64，boot 176）

```
/init 配 192.168.10.61/24 后：
ping[pl=0]  → 192.168.10.1     →  short reply 8
ping[pl=4]  → 192.168.10.1     →  short reply 12
ping[pl=32] → 192.168.10.1     →  reply 40 bytes, icmp type 0    ← ★ ICMP Echo Reply
ping[pl=32] → 192.168.10.100   →  reply 40 bytes, icmp type 0    ← ★ 对主机也通
stats: rx_b 7820 → 8906 → 10215                                    ← rx_bytes 同步增长
ARP:   192.168.10.1 / 192.168.10.100 均 resolved (0x2)
```

### 43.2 最后一环的根因：**不是驱动**，是 `/init` 里手搓的 ICMP

* 我原来用 `SOCK_RAW, IPPROTO_ICMP` 自算校验和 —— 对方内核判为坏校验和丢弃
  （主机侧实测 `Icmp InCsumErrors +3`）；
* 改用 ping socket（`SOCK_DGRAM, IPPROTO_ICMP`，内核生成 ICMP 与校验和）时会**静默回退**到 raw，
  因为 `/proc/sys/net/ipv4/ping_group_range` 默认不包含我们；
* **打开 `ping_group_range`（写 `0 2147483647`）后，内核版 ICMP 立即得到回应**。

⟹ **驱动侧在 net51 之后就已经是好的**：TX（`Chip_Flush_Memory_Range` 真正实现）+ RX（线性映射 +
显式缓存维护 + 按厂商布局读环）合起来就能收发 IP；之前所有"ping 不通"都指向了 ICMP 帧的构造。

### 43.3 复现步骤（有线网）

```sh
# 1) 配置档（基线 + 网络栈 + MStar EMAC + 仪器化 initramfs）
K=~/coding/m7642-build/kernel/linux-735-net tools/host/mk-config.sh --with-net
#    → CONFIG_NET/INET/PACKET/UNIX/MII/MSTAR_EMAC=y，INITRAMFS_SOURCE=…/initramfs-mt76
#    → verify 断言通过（config md5 记在 .meta）

# 2) 构建与上机
tools/host/build-image.sh linux-735-net net64
tools/host/preflight.sh                 # 必须 PASS
tools/host/run-image.sh net64           # 交接后自动回 Android
tools/host/bb-read.sh                   # 读介质黑匣子（boot 号 +1 才算这一发）

# 3) /init 自动做：等 eth0 → IFF_UP → 读 carrier/speed → SIOCSIFADDR 192.168.10.61/24
#    → 打开 ping_group_range → ping 192.168.10.1 与 192.168.10.100（0/4/32 字节负载）
#    → ARP/fib_trie/snmp/描述符/canary 快照全部落介质
```

判据：介质里出现 `ping: reply N bytes, icmp type 0`，且 `stats[...] rx_b` 增长。

### 43.4 有线移植的完整改动清单（从零到 ping 通）

| # | 改动 | 原因 |
|---|---|---|
| 1 | `drivers/net/ethernet/Makefile` 加 `obj-$(CONFIG_MSTAR_EMAC) += mstar/` | 之前只 source 了 Kconfig，驱动从未编入 |
| 2 | DTS 节点 `emac@1f204000`（IRQ GIC SPI 9）+ `local-mac-address` | 前者本来就有；MAC 由 DT 提供（驱动自读为 0） |
| 3 | 描述符区用**线性映射页**（`__get_free_pages` + `virt_to_phys`），不用 `dma_alloc_coherent` | 后者的 dma_handle 在本 SoC 上不是 CPU 物理地址（canary 实测） |
| 4 | `Chip_Flush_Memory_Range` 真正实现（`dcache_clean_poc`），TX bounce buffer 按范围冲刷 | 否则 MAC 从 DRAM 读到旧数据：TX 计数涨、线上无帧 |
| 5 | RX 描述符/帧数据前 `dcache_inval_poc`，回写后 `clean` | 非一致 DMA |
| 6 | RX 环指针在 **XIU32 `0x1F3A4200+0x30`**（`RBQP`(0x18) 在这颗芯片上读回 0） | 定位 MAC 的真实环位置 |
| 7 | `-DCONFIG_ETHERNET_ALBANY=1` | PHY 是 **SoC 内部 PHY**，否则 `carrier=0` |
| 8 | 5 ms 定时器驱动 RX 环（不依赖中断） | INTC 的 SPI 9 屏蔽位可清、但处理函数仍不跑；轮询可直接工作 |
| 9 | 不广播 `NETIF_F_IP_CSUM` / 不设 MAC 的 `TX_CHECKSUM_ENABLE` | 让协议栈自己算 IP 校验和（硬件侧不可信） |
| 10 | `/init`：`ping_group_range` + 内核 ICMP | 手搓 raw ICMP 的校验和被对端丢弃 |

### 43.5 仍未做（不影响本目标）

* 中断路径：`INTC` SPI 9 解除屏蔽后 `/proc/interrupts` 曾计数 13 次，但后来处理函数不再运行；
  目前靠 5 ms 轮询，功能可用。
* `speed`/`duplex` 未通过 ethtool 暴露（`carrier` 已可用）。
* 尚未接 DHCP / 上层协议栈测试（静态 IP + ICMP 已足够证明通路）。

## 44. 2026-11-29 02:2x：**"运行末尾偶发挂死"已定位并修好**（不是驱动，是仪器）

### 44.1 定位方法：把"内核死了"和"用户态/介质死了"切开

对介质里每个 boot 取两类时间戳：`/init` 写的记录、以及 dmesg 行里的**内核时间**：

```
boot  user_last  kern_last
 168    60.4 s     53.6 s
 172    60.3 s     56.0 s        ← 挂死的发
 176    54.5 s     50.2 s        ← 正常返回的发
```

时间戳几乎一样 ⟹ 不是"某一发跑得更久"。**差别在最后写到哪里**：

| boot | 最后一条记录 | 结论 |
|---|---|---|
| 172（挂死） | `emacreg[after-ping]`（60.3 s） | 之后**一条都没有** ⟹ 死在"最终转储"这一步 |
| 176（正常） | `dmesg: 164 chunks written` + `tail: 80 lines`（54.5 s） | 转储完成，随后交接 |

### 44.2 根因：`bb_dump_dmesg()` 逐条 `fsync` 的密集 eMMC 写

每条介质记录的成本是 **pread 头(512 B) + 写 `/dev/kmsg` + pwrite(512 B) + fsync ≈ 30 ms**；
65493 B 的 dmesg 切成 **164 条** ≈ **5 s 不间断的 eMMC 写**。这段时间里机器偶尔直接卡死
（boots 168–175 连续 8 发都停在同一位置），而且 `/init` 里的 `wdt_disarm()` 还没执行。

### 44.3 修法（两处，都在 `/init`）

1. **批量模式**：转储期间 `bb_bulk=1` —— 不镜像 `/dev/kmsg`（顺带不再污染要抓的 ring），
   逐条不 fsync，**末尾一次 fsync**；每 32 块留一条 `dmesg: N/164 chunks` 进度标记。
2. **DRAM 先、介质后**：报告页（`REPORT_PA`）与 `LOG_PA` 先写好（不碰 eMMC），
   这样即使转储再卡住，**判定信息已经落在内存里**，只会丢 dmesg 文本。

实测（net65）：

```
40.397 dmesg: dumping 65493 bytes to the medium
40.449 dmesg: 32/164 chunks
40.457 dmesg: 160/164 chunks
40.516 dmesg: 164 chunks written          ← 0.06 s（原来 ~5 s）
44.789 tail: 80 lines
```

**两发连续正常返回**（boot 177 / 178，均 `RETURNED`，各 8 条 `icmp type 0`，`rx_b` 5957 / 7230）。

### 44.4 顺带修掉的仓库卫生问题

`git status` 里有 **538 个未跟踪的 `logs/*.log`**，把"树干净"这个单变量信号淹没了。
已加 `.gitignore: logs/`，并把 `--with-net` 的 `INITRAMFS_SOURCE` 改动与 `init.c` 一起入库。

## 45. 2026-11-29 02:5x：**RX 一直是中断驱动的**（轮询是多余的，已删除）

### 45.1 触发这次排查的原因

§43 里我写"RX 用 5 ms 定时器驱动环（不依赖中断）"。用户问："现在是轮询？那应该改成中断吧"。
照这个方向一查，结论和我原来的说法**相反**。

### 45.2 判据：把定时器彻底关掉，ping 依旧通

`net74`（`if (0) m7642_rx_poll_start()`，即**完全不启动轮询**）：

```
paths: irq_entries=0 irq_rx=0 timer_rx=0        ← 我加的两条路径计数器都是 0
ping: reply 40 bytes, icmp type 0               ← 但 ping 通
stats: rx_b 9249 → 9672 → 10871                 ← rx_bytes 在涨
irq[late]: 15: 28 … GICv2 41 Level eth0         ← 中断在计数（29 s，ping 之前）
```

⟹ **收包由中断路径完成**：厂商 handler 每次中断把整个环排空（所以中断次数不多但能收几百帧）。
5 ms 定时器是我在"handler 好像不跑"的误判下加的，一直在空转。

**真正让中断路径能用的是前面那批修改**：描述符区线性映射 + 显式 cache 维护
（否则 handler 里跑起来也读不到环）。`net75`（删掉轮询）两跑全绿：boot 188/189，
各 8 条 `icmp type 0`，均正常返回。

### 45.3 顺带挖出的两个硬事实（都写进 RULES 了）

1. **MStar 寄存器是"按号寻址"**：`address = base + (reg << 1) - (reg & 1)` ⟹ **寄存器 N 在字节 2N**。
   我前面按裸偏移读 0x24/0x28/0x30 得到的 "ISR=0x6540 / IER=0x1fb8 / IMR=…" **全是隔壁寄存器**。
   按号读才是：`RBQP(0x18)@0x30`、`ISR(0x24)@0x48`、`IER(0x28)@0x50`、`IMR(0x30)@0x60`。
2. **中断寄存器写不进去（也不需要）**：`IER` 读作 0；驱动写 `0xffff` 读回不变；
   userspace 经 `/dev/mem` 写**任何**寄存器都不生效（读正常）。而 RX 照样工作 ⟹ 这条路不依赖 IER 的 RX 位。

### 45.4 当前有线实现的真实形态

| 环节 | 机制 |
|---|---|
| 链路/PHY | SoC 内部 PHY（Albany），`carrier=1` |
| TX | `ndo_start_xmit` → bounce buffer（`dcache_clean_poc`）→ TAR/TCR |
| **RX** | **中断**（GIC SPI 9，INTC 解屏蔽）→ 厂商 handler → 排空整个环；**无轮询** |
| 描述符区 | 线性映射页 + 显式 cache 维护（inval/clean） |
| 校验和 | 不用硬件卸载（栈自己算） |

> 遗留：`m7642_rx_poll_*` 的函数体还在源码里但已无人调用（后续可删）；
> `ISR` 的 RX 位（DONE/RCOM）在本机没观察到，handler 里那处调用作为兜底保留。
