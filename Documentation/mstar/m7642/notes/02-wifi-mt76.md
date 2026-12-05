# 02 · WiFi：MT7663 USB（mt76）

## ★ 2026-12-05 最新状态（先看这段）

* 核心修复（MT7663 用**非 UNI** `mcu_ops` = `sta_update_ops`，cmd `0x2aed`；并去掉 `mt7615_start`
  顶部那次会卡死的 `MT_CONN_ON_MISC` 读）**已提交**：`linux-git` `78eccc501` ✓
* 该提交**已进 `base003` 的 198 条补丁序列** ✓（`patches/019x`），补丁副本另存于
  `Documentation/mstar/m7642/wifi-24g/mt7615-non-uni-mcu-ops.patch` ✓
* 现状不变：2.4G 关联 `COMPLETED` ✓、RX `ok=400` ✓、SLAAC 拿到地址 ✓；四次握手仍时好时坏
  （上游 `openwrt/mt76#1015`）✗
* ⚠️ **`base003` 的 initramfs 里没有 WiFi 的 `.ko`**（`CONFIG_MODULES` 关着；base002 起就把那
  19 个加载不了的 `.ko` 删了）。要做 WiFi 实验请另建工作区并显式开 `CONFIG_MODULES=y` ✓


## 现在是什么状态

MT7663（`0e8d:7663`）在 mainline 7.3.5 + 我们移植的 MStar EHCI 上**能枚举、能下载固件、
能起来到 `wlan0` 有 MAC、能关联、能收发数据帧** —— 2026-12-03 18:4x 有一次完整的
"关联 + ping 网关 + ping 远端 + TCP-OK"；2026-12-04 22:0x 用**随机 MAC**（`mac_addr=1`）复现到
`ping 9/10`、远端 6/6、TCP-OK。**但**：① 用电视自己的 MAC（`b8:ab:62:09:23:7c`）会被 AP
`AUTH-REJECT`，这是"时好时坏"的真因；② 2026-12-04 18:4x 在严格基线 `exact1` 上
`ip link set wlan0 up` 直接 `RTNETLINK answers: Connection timed out` ⟹ `ndo_open()` 卡死
⟹ **WiFi 现在不是可用的兜底通路**，基线的管理通路只有厂方 `eth0`。③ bulk 通路的历史硬挂点
（同一 bulk IN 端点提交第 2 条 URB 就整机硬挂）在早期把这条线封过一次，后来靠换驱动路径绕开了，
**机理始终没有查清**。

---

## 1. USB 层：让枚举成功的那个根因（地址空间）

**这颗 USB MAC 看不到 CPU 物理地址：总线（DMA）地址 `B` 对应物理地址 `B + 0x20000000`。**

厂内核铁证：它把周期帧表写成 `PERIODICLISTBASE = 0x21049000`，而那页实际在 PA `0x41049000`：

```
0x21049000（寄存器里的地址）      → 读出来是文本/垃圾
0x41049000（= +0x20000000）       → 21047382 21047382 …  ✓ 帧表
```

把**物理地址**写进寄存器 ⟹ 控制器去窗口外找描述符，永远找不到，**且不报错**（不高位、不 HSE）
⟹ 表现为"qTD 永远 Active、调度引擎毫无动静"。

**修法（通用机制，不是补丁）**：DTS 给 EHCI 节点加一层带 `dma-ranges` 的 simple-bus：

```dts
usb_dma_window: usb-dma-window {
	compatible = "simple-bus";
	#address-cells = <2>; #size-cells = <2>;
	ranges;                                       /* MMIO 仍 1:1 */
	dma-ranges = <0x0 0x0 0x0 0x20000000 0x0 0x80000000>;
	Mstar-ehci-3 { compatible = "Mstar-ehci-3"; interrupts = <GIC_SPI 36 …>; };
};
```

配套三件（缺一不可）：

1. **关掉厂方 `BUS_PA_PATCH`** —— 查表式 PA↔bus 换算，与 `dma-ranges` 重复，表外地址直接 `BUG()`。
2. **URB 数据走低地址 local-mem 池**：`usb_hcd_setup_local_mem(hcd, 0x23400000, 0x03400000, 4M)`
   —— 第三个参数是**总线地址**。高位 DRAM 的 URB 缓冲会被 SWIOTLB 反弹，而**反弹区不跟随
   `dma-ranges`**，收到的数据读回全是 0（症状：`device descriptor read error -71`）。
3. 驱动按 **DT 节点名**匹配端口（挂到 simple-bus 下后 `dev->name` 变成
   `usb-dma-window:Mstar-ehci-3`）。

**`dma-ranges` 必须挂父节点**；挂在设备节点上会被 `__of_get_dma_parent()` **静默跳过**
（这是"描述符永远 Active"的第二个真因）。

### 1.1 厂方 `Chip_Flush_Memory()` 的真身

反汇编厂方二进制：它**不是** m7322 的 MIU-pipe 握手（那个函数在厂方二进制里就是 `ret`），
而是**一次非缓存 RIU 读（`pm+0x2024E8`）+ `dmb ish`** —— 排空 CPU 写缓冲。
我们照此实现 `m7642_miu_pipe_flush()`（在 `qh_refresh`/`ehci_work` 调用）。

⚠️ m7322 的 `pm+0x203140` 在本 SoC 上读 **`0xffff`**（bit12=1 会让 do/while 立刻退出 = 空操作），
**完成位不能照抄**。

### 1.2 厂方在 bulk 路径上做了三处冲刷（我们一处都没有）

| 位置 | 厂方代码 | 注释/说明 |
|---|---|---|
| `ehci-q.c:1198` | `qh_link_async()` 之后 `Chip_Flush_Memory()` | 新 QH 挂上异步链立刻冲刷 |
| `ehci-q.c:1346` | 改完 `prev->hw->hw_next` 之后 `Chip_Flush_Memory()` | 注释直指症状："wifi driver uses urb with 32KB buffer for iperf test would makes bulk-in timeout." |
| `ehci-hcd.c:478` | `ehci_work()` 入口 `Chip_Read_Memory()` | 反方向：冲刷读缓冲 |

加上 `arch/arm64/mm/dma-mapping.c` 里 `__swiotlb_map_page`/`map_sg`/`sync_single_for_device`/
`sync_sg_for_device` **四个入口全冲刷**。我们的树：`grep -rn "Chip_Flush\|flush_miu\|miu_pipe"`
→ **零命中**；现有同步只有 `wmb()`，而 arm64 上 `wmb()` 是 `dmb ishst`：**只保证顺序，不保证到 DRAM**。

⟹ `dma-ranges` 解决的是**地址换算 + 一致性**，不解决"CPU 的 posted write 还堵在 MIU 写缓冲里，
USB 主设备已经去 DRAM 读了"。厂方是**两个机制都做**。

### 1.3 顺带查出的四个确定问题（会污染判读）

| # | 问题 | 证据 |
|---|---|---|
| 1 | **`has_tt` 是死代码**：只定义了 `static bool mstar_has_tt` + `early_param("m7642_has_tt")`，**从没有 `hcd->has_tt = ...`** | `ehci-mstar.c:120-127`；厂方设了（`ehci-mstar.c:989`） |
| 2 | ⟹ dmesg 里 `new high-speed USB device` 是**硬编码常量**，不是测量 | `ehci.h:697-706`：`has_tt` 为假时无条件返回 `USB_PORT_STAT_HIGH_SPEED`。**曾据 `m7642_has_tt` 下的结论全部作废** |
| 3 | `localmem_pool` + sg URB 会 `-EFAULT` | `hcd.c:1439` 走 `hcd_alloc_coherent()`，对 sg URB 返回 `-EFAULT`（`hcd.c:1208-1211`）；现在没炸只因为 `sg_tablesize` 停在 0 |
| 4 | DTS 里 UHC `reg` 只有 `0x100`，厂方用到 `0x105`/`0x118` | `m7642.dtsi:200`；应改 `0x200` |

已落地修法：`hcd->has_tt = 1;`（`usb_add_hcd()` 之前，照厂方）+ 两处
`ehci_mstar_drain_writes()`（读 `USBSTS` 做非 posted 访问 + `dma_wmb()`，分别紧跟 `qh_link_async()`
与 `ehci_work()` 入口）。⚠️ 这是**替代品不是等价物**。

---

## 2. bulk 通路：历史硬挂（机理未闭环）

把 mt76 全部做成**模块**（`CONFIG_MODULES=y`，`/init` 逐个 `init_module(2)`）后内核才启得动，
于是能把挂点夹到"第一条 bulk IN 的提交"：

| 镜像 | 变化 | 结果 |
|---|---|---|
| `mod1` | 模块化加载 libarc4/cfg80211/mac80211/mt76… | ✅ 第一个能启动的 WiFi 内核 |
| `mod14` | probe 停在 power-on 之后 | ✅ RAN，`rev=76630010`（芯片 ID 读到了） |
| `mod16` | 停在 `mt76u_alloc_mcu_queue()` | ❌ 挂：128 个 RX URB **能分配**，提交时挂 |
| `mod17` | 停在 `mt76u_submit_rx_buffers()` 之前 | ✅ RAN ⟹ **一提交就挂** |
| `one1` / `qd1b` / `qd3` | 队深 1（编译期 / insmod 参数） | 单跑 RAN，**两跑都硬挂** ⟹ "N=1 能过"**不成立** |
| `n2`/`n4`/`n8`/`n16`、`gap2`（间隔 1 s） | 每队列 2/4/8/16 条 | ❌ **N=2 就挂**，隔 1 秒也挂 |
| `flush1` | glue 里加厂方 MIU 冲刷（`readw(RIU+0x4e8)` + `dma_wmb()`） | ❌ 仍挂 ⟹ 冲刷不是全部原因 |
| `a32full` | 32 / 128 字节对齐对照 | ❌ 两种都挂 ⟹ **对齐不是原因** |

**已排除**：设备 probe、驱动注册（`wu8` 代码在核里但不注册）、本移植的 USB 驱动（`wu9` 关掉
EHCI/PHY 照样挂）、local-mem 池（`wu5`/`mod18`）、内核数据体积（`bloat1` 10.44 MB 能跑）、
固件提供方式（`wu1` 编进内核 / `wu3` 无固件都挂）、PAGE_POOL 连带项（去掉 `select PAGE_POOL` 编不过）。

**修正后的判断**：这颗 UHC 在我们这套 EHCI 驱动下，**bulk 通路一旦有真实流量就整机硬挂**
（无 printk、无 panic），且挂点会随流程漂移，"条数边界"是在自己挂点位置上量到的伪边界。

**观测手段全部用尽**（这是当时最主要的阻塞）：无串口（用户那台新电视没有、不拆机）；
fbcon 活着（`simple-framebuffer 1920x1080x32`、`fb0: simplefb registered!`）但面板全程只显示
bootloader logo；GICv2 无 pseudo-NMI；SoC WDT 不咬；**内核线程/工作队列里 panic 换不来 tramp 交接，
只有 `/init` 用户态 panic 可以**（`wdg5` 证明看门狗 5.455 s 真的跑了）。

**一个独立 bug（与 WiFi 无关，没查清）**：存在 **text 尺寸悬崖** ——
`_etext` `0x610000` 能跑、`0x620000`/`0x630000` 挂（2/2 复现），与数据体积无关
（`bloat1` 加了 3.5 MB **数据**照样跑通）。用 `CONFIG_CC_OPTIMIZE_FOR_SIZE=y` 把 WiFi 内核
`_etext` 压到 `0x510000` **仍然挂** ⟹ WiFi 挂死与 text 体积无关。
⚠️ 未确认：这个悬崖的根因（怀疑与 head.S 的 2 MB 对齐补丁 / `.pi.text` 位置有关）。
**这条与 2026-12-04 那条"initramfs 大 1 MB 就起不来"（见 [04](04-boot-mboot.md)）是不同现象**。

---

## 3. 起来之后：固件、MCU、三道墙

### 3.1 固件（第一道墙，已修）

```
mt7663u 1-1:1.2: mediatek/mt7663pr2h.bin not found, switching to mt7663pr2h_rebb.bin
mt7663u 1-1:1.2: failed to load mediatek/mt7663pr2h_rebb.bin
```

⟹ `wlan0 up` 直接 `errno=5 (EIO)`。厂方 blob 在 `~/coding/m7642-build/fw-mt7663/`：
`WIFI_RAM_CODE_MT7663.bin` → `mediatek/mt7663_n9_rebb.bin`，
`mt7663_patch_e2_hdr.bin` → `mediatek/mt7663pr2h_rebb.bin`。放回
`initramfs-mt76/lib/firmware/mediatek/` 后固件下载成功（`-> start_firmware ret=0`，fwdl **193 块**）。

⚠️ 另一条独立事实：**固件塞进 initramfs 曾让内核在 `/init` 之前挂死**（同 config 同代码，
移出立刻恢复）。后来 `wu1`/`wu3` 证明这条不能解释 mt76 配置的挂死，但"initramfs 变大就起不来"
这个现象在 2026-12-04 被受控实验证实（见 [04](04-boot-mboot.md)）。

### 3.2 MCU 沉默（第二道墙，误判过一次）

probe 期一共收到 **11–12 个** MCU 事件，然后全静默（最后一条在 **3.951 s**）：

| 命令 | 名称 | 结果 |
|---|---|---|
| `0x10`/`0x1`/`0x2`/`0x7` | PM_STATE_CTRL 等 | ✓ 有应答 |
| `0x21ed` | EFUSE_BUFFER_MODE | ✓ 有应答 |
| `0x3eed` | PROTECT_CTRL | 迟到 1.4 s |
| `0x47ed` | RX_HDR_TRANS | `ret 0` 之后再无 RX |
| `0x7ed` | PM_STATE_CTRL（up 时） | ✗ 超时 -110 |
| `0x46ed` | MAC_INIT_CTRL | ✗ 超时 -110 |

**已证伪**：跳过 `RX_HDR_TRANS`（`wifi7`）之后 RX 事件数与沉默时刻**完全一样**（12 / 3.951 s）
⟹ 它不是元凶；"跳过它 PM 就通了"的说法作废。那个开关（`m7642_skip_rx_hdr_trans`）已改成默认关。

**`send ret 0` 只代表 USB 发送成功，不代表固件应答** —— 这是当时误判的来源。

**`up` 一共花 23 s** = 一条 MCU 命令的等待窗口（`mt7615` 把 `mcu.timeout` 写死成 **20 s**，
`mt7615/usb.c` 里那句"给 5 s"是死代码）。RX 侧 URB 状态日志 **0 条** ⟹ 主机 USB 栈是好的，
是设备侧停摆。

### 3.3 与厂商的关系：源码没有，二进制有

| 找过的地方 | 结果 |
|---|---|
| 厂商 4.9 树 `drivers/net/wireless/mediatek/` | 只有 mainline `mt7601u`，**连 mt76 都没有** |
| 设备上 | ✅ `/vendor/lib/modules/wlan_mt76x3_usb.ko`（2,553,664 B，md5 `16e01e74be40c4c2d6488fb2d28b0301`，vermagic `4.9.118+`，stripped）+ `wlan_mt76x3_usb_prealloc.ko` |
| 同一颗芯片在 Android 上 | `link/ether b8:ab:62:09:23:7c`，正常工作 |

⟹ **硬件、固件、USB 全都没问题**，差别只在主机侧驱动（mainline mt76 7.3.5 vs MTK 的 4.9 fork）。

### 3.4 那份付费源码包：能读协议，不能编译

`MT7663_AARCH`（卖家给的）里有 `common/wlan_lib.c`（11720 行 / 159 个函数）—— **协议本身是完整的**，
但 **Makefile 需要 103 个 `.o`，包里只有 13 个 `.c`**，缺 90 个（`ais_fsm`、`assoc`、`auth`、`bss`、
`cnm`、`cmd_buf`、`gl_cfg80211`、`gl_kal`…，`os/`、`nic/`、`mgmt/`、`hif/` 全缺）。
⟹ **无法构建厂方驱动做对照**。

---

## 4. 厂商配置 `wifi_mt7663.cfg` 里到底有什么

`MT7663_AARCH/wifi_mt7663.cfg`（**92 行，60+ 项**），关键值：

```
LdpcRx 1   GfTx 0  GfRx 0   Sta2gBw 1  StaBw 2  Nss 2
RxMaxMpduLen 1   RxNapi 1   AdvPws 0   EapolOffload 0
SetChip0 KeepFullPwr 0        ← 厂方真实配置是 0（允许休眠）
DbdcMode 0   Wow 1  WowEnable 1   HybridBaSize 64  HybridTh -65
```

两个直接结论：

1. **`KeepFullPwr` 不是 RX 的闸门** —— 厂方自己配 `0`（允许芯片休眠）却能正常收发。
   我们发 `0x2a {1,0,0,0}`（保持全功率）只是"更保险"，不是缺失项。
2. `GfTx 0 / GfRx 0`（Greenfield 关）、`Sta2gBw 1`（2.4G 40 MHz）⟹ 能力上报可能与厂方不同，
   但那是"能力差异"，不是"数据帧不交付"。

配套的 `MT766x_Wi-Fi_Driver_Guide_v2.8.pdf`（2.97 MB）是**配置参数手册**
（2.1.x 逐项讲 `wifi_mt7663.cfg` 的每个字段）+ 上手流程（§3.3 看 FW/patch 版本、§4 `insmod` +
`wpa_supplicant`）。**没有 MCU 协议 / 没有寄存器时序** —— 以后别再指望它。

---

## 5. `wlan_lib.c` 逐条比对：我们缺什么

厂方 19 个发命令点，我们实现了 5 条（`0x07`、`0x2a`、`0x31`、`0x70` ×2），另在别处实现了
`0x05`/`0x09`/`0x0a`/`0x12`/`0x13`/`0x16`/`0x1c`/`0x1d`。

| 厂方函数 | 命令 | id | 长度 | 我们 | 备注 |
|---|---|---|---|---|---|
| `wlanProcessCommandQueue` | ADD_REMOVE_KEY | `0x07` | 64 | ✅ | 四次握手依赖它 |
| `wlanUpdateBasicConfig` | BASIC_CONFIG | `0x02` | 12 | ❌ | CSUM offload / native80211 / dbg level |
| `wlanFeatureToFw` / `wlanCfgParse` | GET_SET_CUSTOMER_CFG | `0x70` | 284 | ✅ | 键值对 |
| `wlanLoadManufactureData` | **SET_PHY_PARAM** | **`0x31`** | **144** | ✅ | 原始 efuse；**命令号刚从 `0x48` 修正过来** |
| 同上 | SET_NVRAM_SETTINGS | `0x48` | **512** | ❌ | 数据来自 NVRAM 文件，包里没有 |
| 同上 | SET_PATH_COMPASATION | `0x43` | 2 | ❌ | 需 efuse 值 |
| 同上 | SET_CHANNEL_PWR_OFFSET | `0x41` | 12 | ❌ | 需 efuse |
| 同上 | SET_EDGE_TXPWR_LIMIT | `0x36` | 4 | ❌ | 2.4G 边带功率 |
| `wlanLoadManufactureData_5G` | EDGE_TXPWR_LIMIT_5G | `0x40` | 4 | ❌ | 5G |
| `wlanLoadManufactureData` | SET_80211AC_TX_PWR | `0x42` | 12 | ❌ | 各 AC 功率 |
| `wlanKeepFullPwr` | KEEP_FULL_PWR | `0x2a` | 4 | ✅ | 指南默认 1 |
| `wlanSendNicPowerCtrlCmd` | NIC_POWER_CTRL | `0x04` | 4 | ❌ | 芯片上下电 |
| `wlanQueryNicCapability(V2)` | GET_NIC_CAPABILITY(_V2) | `0x80`/`0x8a` | 0 | ❌ | mt76 用 UNI 版 |
| `wlanAccessRegister` | ACCESS_REG | `0xc0` | 8 | ❌ | 我们有 debugfs 等价物 |
| 其余 | `0x85`/`0x87`/`0x00` | — | — | ❌ | 统计 / LTE / 开机握手 |

**`wlanAdapterStart` 顺序里我们缺的**：`wlanInitFeatureOption`（读 cfg，我们只在关联时发 `0x70`）、
`wlanSendDummyCmd`、`wlanUpdateBasicConfig`(`0x02`)、`wlanLoadManufactureData` 的
`0x48`/`0x41`/`0x42`/`0x43`/`0x36`。

**数据来源是硬约束**（`struct REG_INFO`，`wlan_lib.h:825`）：`0x48`/`0x41`/`0x42`/`0x36`/`0x43`
全部取自 `prOldEfuseMapping` ← `prNvramSettings`（`WIFI_CFG_PARAM_STRUCT`，`ASSERT(sizeof==512)`），
也就是厂方的 **NVRAM 文件**（`EEPROM_MT7663.bin` 一类），**包里没有**
（`FW/` 只有 `WIFI_MT7663_RAM_CODE` 和 `mt7663_patch_e2_hdr.bin`）。

| 命令 | 数据来源 | 能否忠实实现 |
|---|---|---|
| `0x31` SET_PHY_PARAM (144 B) | 芯片 efuse（`prRegInfo->aucEFUSE`） | ✅ 我们有 `dev->mt76.eeprom.data` |
| `0x48`/`0x41`/`0x42`/`0x36`/`0x43` | NVRAM 文件 | ❌ 文件缺失（瞎填不做） |

⚠️ **`0x31` 曾经从未真正送达**（命令号错发成 `0x48`）—— 等于固件一直没收到射频校准。
这是"该补的第一条"。

---

## 6. 关联链路：三个已量化的墙 + 一条根因

- **TX 正常**：`m7642_txstat: submit N done N`（零滞留），数据帧能发出去。
- **认证帧从未进入驱动**（`wifi47`/`wifi48`）：`auth` 在 `sta_add` 之前就停住。
- **MCU 端点被毒住，数据端点仍健康**（`wifi49`）。

### 6.1 一个把整条线误导了三小时的坑：handover stub 写坏 initramfs

症状：任何"基线 + 一个子系统"的构建都在 **0.144 s – 2.4 s 之间无声猝死**（无 panic/oops，
4 核硬挂要断电，1 核会被 SoC 复位救回 +20 s），看起来"和配置有关"，而且两个坏配置的
**配置交集是空的**（`net1` 差 75 项、`base3` 差 24 项，交集 0）⟹ 不可能有共同开关。

定位路径（都可复用）：

| 手段 | 做法 |
|---|---|
| 找 `show_mem()` 的调用者 | `mm/show_mem.c` 入口插 `dump_stack()` → 栈是 `__show_mem ← do_populate_rootfs ← async_run_entry_fn` ⟹ **initramfs 解包失败** |
| 让错误文本可见 | `panic_show_mem` 是先 `show_mem()` 再 `panic(fmt)` ⟹ 错误串永远排在 Mem-Info **之后**；改成先 `pr_emerg`：`M7642 INTRAMFS ERR: junk within compressed archive` |
| 确认存档在内存里坏没坏 | `unpack_initramfs()` 入口算全量 + 32 段校验和，**立刻 `m7642_logdump_flush()`**（box 1 ms 后就死） |

结果：文件侧 `sum=6b11562b5fc6bbbd`、内存侧 `sum=f3e3b99ce685c56`，头都是 `1f8b0800`，
chunk 0..3 逐段相同 ⟹ **内核 0.34 s 读到的存档已经被别人写坏了**。

**根因**：`probes/handoff/build-postmmu.sh` 给 stub 的保存区用的是**写死的内核镜像虚拟地址**：

```sh
# SAVE_VA lives in the image's .bss ...      ← 这句假设早就过期了
SAVE_VA=${SAVE_VA:-0xffffffc08061a000}
TABLE_VA=${TABLE_VA:-0xffffffc080601000}
```

内核一变长，这两个地址就不再落在 `.bss`，而是落进 **`.init.data` —— 内置 initramfs 中间**。
stub 在开机第一个检查点（`d0=save`）写 24 字节保存记录（`"M764" "SAEV"` + 寄存器状态）
⟹ gzip 存档里 24 个字节被改（实测 **VA `0xffffffc08061a610` / PA `0x208b9f96`**）。

链条：`存档被改 → unpack 出非 070701/非 NUL 字节 → "junk within compressed archive" →
panic_show_mem 在 async work（`kworker/u17:0`，0.34 s）里 panic → 那时 trampoline 交接还不成立
→ 整机静默停 → /init 从未运行 → 介质无记录、boot 计数不动`。

**所以它"只跟镜像大小有关"**：基线镜像的 `.init.data` 整段在 `0x61a000` 以下（不受影响），
任何"基线 + 一个子系统"都会把 `.init.data` 推过那个地址。

**修法**：新增 `arch/arm64/kernel/m7642-handover.c`，`.bss` 里 4 KiB 对齐的两块
`m7642_handover_save` / `m7642_handover_table`（`__used`，内核永不触碰）；`build-postmmu.sh` 从
**System.map 解析**这两个符号并**硬断言**：存在、类型 `b/B`、在 `[_text,_end]` 内、
不与 `__initramfs_start` 重叠，缺一即**拒绝构建**。
顺手修掉一个静默回退：System.map 不带 `0x` 前缀 ⟹ 原来 `hex($SAVE_VA-$KOFF)` 抛 `NameError`
后落到陈旧常量，这正是旧地址能活这么久的原因。

验证（`base5`，两次一致，+98 s / +104 s）：4 核 `SMP: Total of 4 processors activated`、
eMMC I/O 阶梯 15/15、`mount userdata(rw)` rc=0 + `diff=0`、重挂成功、内核黑匣子 boot 5→6→7。
镜像 `out/m7642-base5.img` md5 `5f23c31bde75601bc83ddf49ed40ea91`，配置 md5 `65369358`。

→ 容器/save 区的布局细节见 [04-boot-mboot.md](04-boot-mboot.md)。

---

## 7. 打通与"时好时坏"的真因：AP 拒绝电视自己的 MAC

### 7.1 决定性对照（同一驱动、同一 AP、同一密码，2026-12-03 22:0x）

| 配置 | BSSID | MAC | 结果 |
|---|---|---|---|
| `wpa43.conf` | 不钉 | 原 MAC `b8:ab:62:09:23:7c` | ✗ ping 0/10 |
| `wpa24b.conf` | 钉 `68:dd:b7:0c:83:3b` | 原 MAC | ✗ `CTRL-EVENT-AUTH-REJECT … status_code=1` |
| **`wpa24c.conf`** | **不钉** | **随机 MAC（`mac_addr=1`）** | ✅ **HANDSHAKE-OK / COMPLETED / ping 9/10 / 远端 6/6 0% 丢包 / TCP-OK** |

⟹ **钉 BSSID 不是原因，MAC 才是。**

### 7.2 机理

`b8:ab:62:09:23:7c` 就是这台电视的 WiFi MAC（Android 用同一个）。AP 侧还留着电视 Android 的会话
⟹ 我们的新关联被当成重复设备，直接 `AUTH-REJECT status_code=1`（unspecified failure）。
换 MAC 后立刻一切正常 ⟹ **驱动本身没有问题**。

**因此基线必须写清楚**：验证要用 `mac_addr=1`（或 `ip link set wlan0 address 02:xx:…`）；
用原 MAC 时会随机成功/失败，取决于 AP 里有没有残留会话 —— 这就是"时好时坏"的来源。
18:4x 那次成功是当时 AP 侧没有残留会话（用户正好在改网络配置）。

### 7.3 两次实测数据（随机 MAC）

```
2026-12-03 22:0x  ping 网关 9/10（RTT 2.65~107 ms）；远端 6/6；TCP-OK
                  RX 33865 B/183 包；TX 3366 B/31 包；txstat submit 69 done 69
2026-12-03 18:4x  ping 网关 15/20~17/20；远端 3/5~4/5；TCP-OK
                  RX 149496 B/685 包；TX 9042 B/81 包；txstat submit 87 done 87
                  ARP 8e:d6:73:67:09:50 REACHABLE
```

⚠️ `BASELINES.md` 里那条 18:4x 的 `wpa43.conf` **没写 `mac_addr=1`**，按 §7.1 那是碰运气成功 ——
不要用它当"标准配方"，用 `mac_addr=1` 的版本。

### 7.4 复现配方（已验证）

```sh
mount -t debugfs none /sys/kernel/debug
ip link set wlan0 up
ip addr flush dev wlan0 && ip addr add 192.168.10.250/24 dev wlan0
ip route replace 192.168.10.1/32 dev wlan0 src 192.168.10.250
wpa_supplicant -B -i wlan0 -c /root/wpa24c.conf -Dnl80211   # 里面必须有 mac_addr=1
# 等 "Key negotiation"
ip neigh del 192.168.10.1 dev wlan0        # 让真 ARP 跑一遍
ping -I wlan0 -c10 192.168.10.1
```

**注意**：一台 AP 一次关联（同一 boot 内二次关联不稳，实验前冷启动）；换了信道/BSSID 后静态 ARP
会失效；若 ping 不通但 `ip neigh` 能 REACHABLE ⟹ 单播 TX 有问题，若 ARP 都不解析 ⟹ RX/TX 都断。

---

## 8. 2026-12-04 的现状：`ndo_open()` 卡死，WiFi 不是兜底

严格基线 `exact1`（`eth0` 正常）上机实测：

```
# ip link set wlan0 up
RTNETLINK answers: Connection timed out
# ip link show wlan0
3: wlan0: <BROADCAST,MULTICAST> mtu 1500 qdisc noop state DOWN ...
```

命令本身也挂住 ⟹ **`ndo_open()` 卡死**，与 `load-wifi.sh:40` 记录的
"`wlan0 registered but ip link set wlan0 up returned EIO`"是同一问题。

⟹ **基线的管理通路只有厂方 `eth0`**（`load-wifi.sh:32` 就是把 IP 配在 `eth0` 上）。
**WiFi 不是可用的兜底** —— 这一点在动 `MSTAR_EMAC` 或改 DT `compatible` 之前必须知道，
否则一改就失联（本日已实际踩到：DT 改成 `cdns,macb` 后 `eth0` 消失，上机后无法取证）。

已备好但跑不起来：`tools/tv/debian/wifi-24g`（`/etc/init.d/wifi-24g` + `rc2.d/S99wifi-24g` +
`wpa_supplicant-24g.conf`，SSID `zzz`）—— 两个原因：`/run` 在只读根上（`/init` 没给 `/run`、
`/tmp` 挂 tmpfs），且 `ip link set wlan0 up` 仍超时。

⟹ 要让 WiFi 成为真兜底，得先修 `ndo_open` 挂死（与 macb 的 `ndo_open` 挂死是同一类问题，
见 [06-ethernet.md](06-ethernet.md)）。

---

## 9. 一份可照抄的配置清单

WiFi 镜像用 `mk-config.sh --with-fs --with-wifi --wifi-builtin`（md5 `051ed4ad`）：
无线栈全部 `=y` 内置（initramfs 里没有 `lib/modules`，模块那条路是空的），
`INITRAMFS_SOURCE=initramfs-mt76`。依赖链是**层层门控**的：
`NET` → `NETDEVICES` → `WLAN` → `WLAN_VENDOR_MEDIATEK` → `MT76_CORE`/`MT76_USB` →
`MT7615_COMMON` → `MT7663U`，再加 `CFG80211`、`MAC80211`。

⚠️ **`init_sleep_ms` 从 45000 降到 5000 是关键**：45 s 空闲会让整机在 wpa 阶段硬挂，5 s 就不会 ——
之后所有 WiFi 实验都用短 sleep。

## 2026-12-05 01:3x：★★★ 2.4G 打通的**驱动根因**找到了 —— `mcu_ops` 选错

### 结论

**`mt7615/mcu.c` 里 MT7663 的 `dev->mcu_ops` 必须是**非 UNI**那套（`sta_update_ops`），
而不是 `uni_update_ops`。**

```c
if (selected_rom == MT7663_OFFLOAD_ROM_PATCH) {
	dev->fw_ver  = MT7615_FIRMWARE_V3;
	dev->mcu_ops = &sta_update_ops;   /* 原来是 &uni_update_ops */
}
```

### 证据链

| | 用 `uni_update_ops` ✗ | 用 `sta_update_ops` ✓ |
|---|---|---|
| MCU 命令 | `0x20001`（`mt7615_mcu_uni_add_dev`）| **`0x2aed`**（`mt7615_mcu_add_dev`）|
| 固件反应 | **永不回** ✗ → 20 s timeout → `wlan0` DOWN | **`mcu rsp cmd=0x2aed want_seq=10 got_seq=10`** ✓ |
| `ip link set wlan0 up` | `RTNETLINK answers: Connection timed out` ✗ | **退出码 0，`wlan0 UP`** ✓ |
| `iw dev wlan0 scan` | — | **扫到 8 个 AP** ✓ |

**关键对照**：`out/m7642-wifi243.img`（能用的那个）dmesg 里就是
`mcu send cmd=0x2aed from mt7615_mcu_add_dev` ✓ —— 也就是说 `wifi243` 走的一直是非 UNI ✓，
是后来的改动把它切到了 UNI ✗。

### 还需要的第二件事：MAC 随机化（三处都要）

AP 拒绝电视自己的 MAC `b8:ab:62:09:23:7c`。**只写 `mac_addr=1` 不够** ✗
（`wpa_cli status` 里 `address=` 仍是原 MAC ✗）。必须三处都写：

```
mac_addr=1              # 全局
preassoc_mac_addr=1     # 全局
network={ ... mac_addr=1 }   # network 块里
```

写全之后：`address=56:73:b6:e4:80:2c` ✓、`wpa_state=COMPLETED` ✓、`freq=2412` ✓、`ssid=zzz` ✓

### 实测记录

```
t=12s: COMPLETED
bssid=68:dd:b7:0c:83:3b   freq=2412   ssid=zzz
address=56:73:b6:e4:80:2c
dmesg: wlan0: RX AssocResp from 68:dd:b7:0c:83:3b (capab=0x31 status=0 aid=12)
       wlan0: associated
       mstar: sta_event AUTHORIZE -> re-sending the station record
```

**⚠️ 遗留**：关联成功后板子**挂住**了（adb/ssh 都不通 ✓）—— 与
`confirmed-facts.md:16145` 记的"不可稳定复现"一致 ✗。**驱动层的 `mcu_ops` 修复是确定正确的** ✓，
稳定性问题另算 ✓。

**工具**：`tools/tv/debian/wifi-24g`（SSID/PSK 可用环境变量覆盖 ✓）

## 2026-12-05 01:5x：WiFi 现状 —— **RX 通了、关联通了、TX 会把板子堵死**

### 已经好的（都是实测 ✓）

| 项 | 结果 |
|---|---|
| `ip link set wlan0 up` | ✅ 退出码 0 ✓ |
| 扫描 | ✅ 8 个 BSS ✓ |
| 关联 + 四次握手 | ✅ `COMPLETED`（最快 5 秒 ✓）|
| 随机 MAC | ✅ `address=56:73:b6:e4:80:2c` ✓ |
| SLAAC | ✅ 拿到 `fd88:d2e4:6221:0:...` ✓ |
| **RX 路径** | ✅ **`rx urb census: ok=400 eproto=0 timeout=0 other=0`** ✓ |
| 9 个模块参数 | ✅ 全部生效（`mt7663_usb_sdio_common` 里 `dmas_vendor=Y`、`no_wtbl_rates=Y`、`skip_wtbl_poll=Y`；`mt76_usb` 里 `force_ep_idx=5`）✓ |

### 坏的：**一发数据就堵死** ✗

- `ping -I wlan0` → **ssh 会话无响应** ✓、`ip addr add ... dev wlan0` 同样 ✓
- 但 **`eth0` 的 ICMP 仍然通** ✓ ⟹ **板子没死** ✓、**内核没 panic** ✓、`load average 1.05` ✓ 有任务卡住 ✓
- 与 `confirmed-facts.md` 记的 **"TX URB 永不完成"** 完全一致 ✗

**⟹ 结论：TX 路径仍未修好** ✗ —— 而 `SUCCESS-2026-12-03.md` 记的那次 ping 15/20 成功，
说明当时 TX 是通的 ✓ ⟹ **`dmas_vendor`/`force_ep_idx` 之外还有别的差异** ✗（**未定位** ⚠️）

### 下一步的候选（按可能性）

1. **`TX_AGG` / `UDMA_TX_CFG`** —— 厂方值可能和 `dmas_vendor` 一起才完整 ✓（`SUCCESS` 只提了 RX 侧的
   `RX_AGG_PKT_LMT`，TX 侧没提 ✓）
2. **`flat_sta_rec` 的 136 字节记录**里 TX 相关的字段 ✓
3. 用 `m7642_txstat`（`submit`/`done` 计数 ✓）确认是**提交不出去**还是**完成不回来** ✓ ——
   `SUCCESS` 记的是 `submit 68 done 68` ✓ 零滞留 ✓，现在应该不是 ✓

## 2026-12-05 02:0x：四次握手超时 —— 精确失败原因

冷启动 + 完整配方（`ip addr flush` ✓、`ip route replace ... src` ✓、三处 `mac_addr=1` ✓）后：

```
t=3s  AUTHENTICATING
t=18s ASSOCIATING
t=33s SCANNING                       ← 回落
dmesg: wlan0: deauthenticated from 68:dd:b7:0c:83:3b
              (Reason: 15=4WAY_HANDSHAKE_TIMEOUT)
```

**⟹ 关联能成 ✓，但**四次握手（EAPOL）超时** ✗** ⟹ 单播 TX 或 RX 有一侧没通 ✓

### 关键对照：**同一天早些时候成功过**

用同样的驱动修复（`sta_update_ops`）+ 三处 `mac_addr=1`，**成功过** ✓：

```
t=5s: COMPLETED
bssid=68:dd:b7:0c:83:3b   freq=2412   ssid=zzz
address=56:73:b6:e4:80:2c
dmesg: RX AssocResp ... status=0 aid=12
       wlan0: associated
       mstar: sta_event AUTHORIZE -> re-sending the station record
rx urb census: ok=400 eproto=0 timeout=0 other=0
```

**⟹ 所以是**不稳定**，不是全坏** ✓ —— 与 `confirmed-facts.md:16145` 的"不可稳定复现"一致 ✓

### 排查要点（按会话里 §7 的经验）

1. **一台 AP 一次关联** ✓ —— 同一 boot 内二次关联不稳 ✓，每次实验前**冷启动** ✓
2. **每次关联都是新随机 MAC** ✓（`26:a3:25:ae:3b:fb`、`aa:e0:20:5a:c0:9f` ✓）⟹ AP 侧可能留残留会话 ✓
3. 判据：`ip neigh` 若 REACHABLE 而 ping 不通 ⟹ **单播 TX 问题** ✓；ARP 都 INCOMPLETE ⟹ **RX/TX 都断** ✓
4. `m7642_txstat` 的 `submit`/`done` 能区分"提交不出去"和"完成不回来" ✓ ——
   能工作的状态是 `submit 69 done 69` 零滞留 ✓

## 2026-12-05 02:1x：EAPOL / 四次握手超时 —— **上游已知的固件级 bug**

### 会话里早已引用过

`session-5271096a` 里引用了上游 issue：
[TX Queue Tail Pointer Freeze Causing WPA2 4-Way Handshake Timeout · openwrt/mt76 #1015](https://github.com/openwrt/mt76/issues/1015)

> MT7663U USB WiFi adapter experiences a **firmware-level bug where the TX queue tail pointer freezes**,
> **preventing EAPOL frames from being transmitted** and causing **persistent 4-way handshake timeouts**

**与我们的 `Reason: 15=4WAY_HANDSHAKE_TIMEOUT` 是同一个故障** ✓ —— 而且是**固件级**的 ✗

### 判据（会话 `session-a41bc755` 的推理，已验证）

- EAPOL 是**数据帧**（ethertype `0x888e`），走正常 TX 路径 ✓
- `wpa_state=COMPLETED` ⟹ 我们的 EAPOL 确实到了 AP ✓
- 关联成功但握手超时 ⟹ **单播 TX 有一侧没通** ✓
- `ip neigh` REACHABLE 而 ping 不通 ⟹ 单播 TX ✓；ARP 都 INCOMPLETE ⟹ RX/TX 都断 ✓

### 另一条相关上游缺陷（同属"USB 上 TX 路径没走对"）

**wifi: mt76: mt7615: drop TXRX_NOTIFY on non-mmio buses**：
`PKT_TYPE_TXRX_NOTIFY` 是 mmio-only 事件，但在 mt7663 **USB/SDIO** 上也会被派发到
`mt7615_mac_tx_free()` → `mt76_queue_tx_cleanup()` → **`queue_ops->tx_cleanup()` 在 USB 上是 NULL**
⟹ RX worker 里空指针 ✓。**不是我们的超时，但同源** ✓

### 现状判断

**已知固件级问题、无已发布解法** ✗。我们树上的 9 个参数
（`dmas_vendor` / `force_ep_idx` / `no_wtbl_*` / `skip_wtbl_poll` / `flat_sta_rec` / `wmm_parms` /
`feature_to_fw` / `vendor_bss`）正是为压制它 ✓。
**今天实测：能 `COMPLETED` 一次、不能稳定** ✓ —— 与上游描述的"时好时坏"一致 ✓
