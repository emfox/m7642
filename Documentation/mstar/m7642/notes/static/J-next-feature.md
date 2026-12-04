# 在 `emmc1` 基线上，下一个该移植什么（2026-11-27 23:2x）

## 现状（`emmc1` 基线能做什么）

* 内核启动到 `/init`，dmesg 通道通（30 KB+/跑）；
* **eMMC 读写完整**：26 个分区可访问（含 `p12 dtb` / `p22 system` / `p26 userdata`），
  4 KiB 写 + fsync + 读回一致，介质侧已由厂内核交叉验证；
* USB EHCI 起来、**`0e8d:7663` 枚举**（up7 的老能力保留）；
* 观测手段：dmesg（经 /init dump，最多 64 KB）+ 记录页（`0x23090000`，复位后仍可读）；
  **硬挂仍然会丢数据**（WDT 能自回但不保 DRAM）。

## 推荐：下一个移植 **emac（有线以太网）**

### 为什么是它

| 理由 | 依据 |
|---|---|
| **它绕开 USB bulk 那个死结** | 目标 4（网络）现在只剩 bulk 硬挂这一堵墙；emac 是另一条路，能直接把"网通"这件事做出来，不必先修 USB 传输 |
| **DT 已经写好了** | `m7642-tcl-65s535d.dts:187` 已有 `emac: ethernet@1f204000`，`compatible = "mstar-emac"`，注释里写着 `SPI 9 = emac, SPI 105 = emac management`（来自厂 DTB）——**不用再挖寄存器** |
| **有可反汇编/可对照的厂方实现** | `mstar-4.9/drivers/mstar2/drv/emac/mdrv_emac_v3.c`（4,639 行）+ HAL `mhal_emac_v3.c`（1,606 行）。mci 就是这么过来的：厂方代码给语义，mainline 骨架给形式 |
| **顺带得到一个"不依赖 Android"的远程通道** | 现在所有读数都要经 Android 的 adb；emac 起来后可以直接 ping/ssh 到我们自己的内核，以后每发实验的读数成本都会降 |
| **多一个 goal 收敛** | 网络（目标 4）从"驱动能用但 bulk 挂"变成"真的能上网" |

### 代价（诚实估计）

1. **网络栈一行都没有**：`.config` 里 `CONFIG_NET/INET/NETDEVICES/PHYLIB/MII` **全都没设**。
   第一步只是配置（`mk-config.sh` 里加几行 + 一次构建），但会显著增大内核镜像，需要复验不触碰
   text 悬崖（文档里 `textbloat` 那轮说过 2.7 MB text 就起不来）。
2. **驱动要新写/mainline 化**：厂方那 6.2k 行是"shim + HAL"，直接搬很难看也难维护。
   mci 的经验是：**照 HAL 的寄存器语义，写一个 ~800–1500 行的 netdev 驱动**（`ndo_start_xmit` /
   NAPI / `phylib` 管 PHY / MDIO 走 SPI 105 那条）。
3. **要一根网线**（板上有 RJ45 才成立；厂 DTB 里有 emac 与 `emac_man_int`，基本可以认为有口）。

### 第一发（不写驱动也能做）

只做**配置 + 一个"驱动不存在"的验证**：打开 `CONFIG_NETDEVICES` 等，构建 `netstack1`，确认
（a）镜像仍 `RAN`、（b）`dmesg` 里出现 `net: ...` 与 `emac` 平台设备的 `probe failed -ENODEV`（说明 DT 节点被识别）。
这一发零驱动代码，却能把"网络栈进来会不会把内核搞挂/撞 text 悬崖"先探掉。

## 备选（按性价比排序）

2. **eMMC 黑匣子**（不是"移植"，但是乘数）：把里程碑/dmesg 尾写进 eMMC（写已经通了），
   **硬挂也不丢**。这是 WiFi bulk、SMP、XIU 三条线共同缺的那一环；工作量小（一个 `kthread`
   + 环形缓冲 + `kernel_write`），建议在 emac 之后立刻做。
3. **WiFi 收口**：需要先有黑匣子，否则还是"挂死无数据"。
4. **ext4 挂载**（目标 5 的另一半）：分区现在可见了，`CONFIG_EXT4_FS` 打开后挂 `p22 system` 只读验证，
   成本很低，可以顺手做。
## ⚠ 先纠正一条：**emac 不是可选项——这块板子没有可用的以太网口**

2026-11-27 23:3x 用厂内核（Android）实测，推翻了我先前"emac 最划算"的建议：

| 读数 | 值 | 含义 |
|---|---|---|
| `/sys/class/net/` | 有 **`eth0`**，MAC `2c:e0:32:54:eb:a8` | MAC 存在 |
| `/sys/class/net/eth0/device` | `/sys/devices/virtual/net/…` | netdev **没有 parent 设备**（老厂驱动的写法，不证明有口）|
| `carrier` / `operstate` / `speed` | `0` / `down` / **`10`** | 固定 10 Mbps、无链路 |
| `/sys/class/mdio_bus/` | **只有 `fixed-0`** | **没有真实 PHY**，是 fixed-link |
| `/sys/bus/platform/devices/emac` | 存在，**已绑定 `Mstar-emac`** | 驱动在跑 |
| 活 DT `/proc/device-tree/emac/` | **只有 `compatible`+`name`**，**没有 `reg`/`interrupts`/`phy-mode`/`fixed-link`** | DT 里**根本没有描述硬件资源** |

⟹ SoC 的 EMAC 块在、驱动也在跑，但它接的是 **fixed-link（无 PHY）**、DT 里连寄存器窗口都没有，
`eth0` 只是给上层框架看的一个"有线网卡"。**这台机没有可用的有线网口**（至少厂内核从未把它当网口用）。
**emac 这条建议作废**，不要再提。

## 修正后的推荐：**WiFi（MT7663）收口**，但先做一步"黑匣子"

目标 4（网络）**只能走 USB WiFi**（emac 已排除），而 WiFi 现在卡在 **bulk 一有真实流量就整机硬挂**。
硬挂时没有任何扳机、DRAM 全丢 ⟹ 每条线索都会消失。而 eMMC 写现在已经通了……

### 第一件（必做，工作量小）：**eMMC 黑匣子**
把里程碑/dmesg 尾部周期性写进 eMMC 的空白区（`dtb` 分区 +64 KiB 那块已验证可写，或用 `userdata` 尾部），
**硬挂也不丢**。这是 WiFi bulk、SMP、XIU 三条线共同缺的那一环，也是"把硬挂变成可读现场"的最后一块拼图。
* 落点：`dtb+64 KiB`（4 KiB 环形缓冲，页序号 + 时间戳 + 最后 N 行 dmesg）
* 触发：`kthread` 每 200 ms 写一次；或 `panic`/`BUG` 前写一次（配合已有的 `m7642_panic_dump`）
* 判据：人为制造一次硬挂（`bt1r`），断电重启后用 Android 读那块扇区，看到挂死前的最后几行

### 第二件：**WiFi bulk 收口**
有了黑匣子，`bt1r`/`bt2r` 那几发（1 条 URB / 2 条连发 / 8 KiB / 跨页）才有意义：
现在还缺的是"挂死瞬间 EHCI 与 UHC 窗口的寄存器值"，黑匣子可以把它们一起写下去。

### 第三件（顺手）：**ext4 只读挂载**
分区现在可见（`p22 system`、`p26 userdata`），`CONFIG_EXT4_FS` 打开后只读挂一下即可 —— 这是目标 5
"ext4 / 根文件系统"的另一半，成本很低。



2. **eMMC 黑匣子**（不是"移植"，但是乘数）：把里程碑/dmesg 尾写进 eMMC（写已经通了），
   **硬挂也不丢**。这是 WiFi bulk、SMP、XIU 三条线共同缺的那一环；工作量小（一个 `kthread`
   + 环形缓冲 + `kernel_write`），建议在 emac 之后立刻做。
3. **WiFi 收口**：需要先有黑匣子，否则还是"挂死无数据"。
4. **ext4 挂载**（目标 5 的另一半）：分区现在可见了，`CONFIG_EXT4_FS` 打开后挂 `p22 system` 只读验证，
   成本很低，可以顺手做。
