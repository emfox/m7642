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
