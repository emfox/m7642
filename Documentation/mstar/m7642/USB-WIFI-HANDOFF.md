# USB WiFi（MT7663）移植状态

> **⚠ 跑镜像的入口变了（2026-12-01 20:0x）**：现在用 `tools/host/boot-file.sh <tag>` 从
> `/boot/our.img` 启动（[RULES.md](RULES.md) §1）。本文里"把镜像弄上板"的步骤属于**旧做法**
> （刷 recovery 槽 + BCB），已统一存档在 [OLD-recovery-slot.md](static/OLD-recovery-slot.md)；
> 本文其余内容（原理 / 判据 / 当轮记录）不受影响。


> **2026-11-26 22:5x 更新（重要）**：USB 栈已经重写成上游形态并在真机上跑通，
> 见 **[USB-UPSTREAM.md](USB-UPSTREAM.md)**。要点：
> - 新分支 `m7642-usb-upstream`（base `m7642-7.3.5`），6 个提交、~1200 行，替换掉本文件描述的
>   2.2 万行整体移植（旧分支保留在 tag `vstack-20261126`）；
> - **中断通了**：根因是 MStar legacy INTC（`0x1f203200`）的源屏蔽位默认全 1，GIC 的 unmask
>   到不了它；SPI 36 = `0x1f2032d8` bit4。**2 ms 轮询已删除**，枚举全程中断驱动；
> - **`dma-ranges` 必须挂在父节点**（`usb-dma-window` simple-bus），挂在设备节点上会被
>   `__of_get_dma_parent()` 静默跳过 —— 这是"描述符永远 Active"的第二个真因；
> - 端口 3 的窗口是 `0x1f0_22600/22900/22400/22000`（`0x1f222xxx` 不是 EHCI）。
>
> 下面第一~七节保留为**历史记录**（那一轮是怎么一步步找到地址/布局/PHY 的），仍有参考价值；
> 但"当前状态"与"剩下的事"以 USB-UPSTREAM.md 为准。

> 目标：mainline Linux 7.3.5 上让 USB 口的 MT7663（`0e8d:7663`）工作（枚举 → mt76 → wpa_supplicant）。
> 工作分支：`~/coding/m7642-build/kernel/linux-git` 的 **`m7642-usb-mstar`**（基线 `m7642-7.3.5` 保持干净）。
> 路线：**整体移植厂方 EHCI 栈**（用户选定）。

## 一、当前状态（2026-11-26 20:4x）★ 枚举成功

```
[2.63] usb 1-1: new high-speed USB device number 2 using Mstar-ehci-3
[2.99] usb 1-1: New USB device found, idVendor=0e8d, idProduct=7663, bcdDevice= 1.00
       （随后读配置描述符 9 / 273 字节，全部正常）
```

**2/2 复现**（`out/m7642-usm63.img`，两次都是 20 s 返回、EV-VERDICT RAN、枚举成功）。

- 用的是**我们自己的 7.3.5 内核 + 移植过来的厂方 EHCI 驱动**，不经过厂内核
- 还剩两件事：① 中断仍然不通（靠 2 ms 轮询 `ehci_irq` 代偿）；② 没有 WiFi 驱动（配置里没有 mt76/mt7615）

## 二、★ 让枚举成功的那个根因：地址空间（这一条解释之前所有"控制器不干活"）

**这颗 USB MAC 看不到 CPU 物理地址。总线（DMA）地址 B 对应物理地址 `B + 0x20000000`。**

厂内核里的铁证：它把周期帧表写成 `PERIODICLISTBASE = 0x21049000`，而那页实际在
**PA `0x41049000`**，内容是整页 `21047382`（QH 指针）：

```
0x21049000 (寄存器里的地址)  → 读出来是别的东西（文本/垃圾）
0x41049000 (= 0x21049000 + 0x20000000) → 21047382 21047382 … ✓ 帧表
```

我们之前一直把**物理地址**写进寄存器 ⟹ 控制器去 `+0x20000000` 之外找描述符，永远找不到，
而且**不会报任何错**（不高位、不 HSE），所以表现为"qTD 永远 Active、调度引擎毫无动静"。

### 修法（通用机制，不是打补丁）

DTS 里给 EHCI 节点加一层带 `dma-ranges` 的 simple-bus，让**通用 DMA API** 负责换算：

```dts
usb_dma_window: usb-dma-window {
	compatible = "simple-bus";
	#address-cells = <2>; #size-cells = <2>;
	ranges;                                       /* MMIO 仍 1:1 */
	dma-ranges = <0x0 0x0 0x0 0x20000000 0x0 0x80000000>;
	Mstar-ehci-3 { compatible = "Mstar-ehci-3"; interrupts = <GIC_SPI 36 …>; };
};
```

配套三件事（缺一不可）：

1. **关掉厂方的 `BUS_PA_PATCH`**（`ehci-mstar-40932.h` 里本来是 `#define`！）。
   它是查表式的 PA↔bus 换算，和 `dma-ranges` 重复，且在表外地址上直接 `BUG()`。
2. **URB 数据用低地址 local-mem 池**：`usb_hcd_setup_local_mem(hcd, 0x23400000, 0x03400000, 4M)`
   —— 第三个参数是**总线地址**。高位 DRAM 的 URB 缓冲区会被 SWIOTLB 反弹，而**反弹区不跟随
   `dma-ranges`**，收到的数据读回来全是 0（症状：`device descriptor read error -71`）。
3. 驱动按 **DT 节点名**匹配端口（挂在 simple-bus 下后 `dev->name` 会变成 `usb-dma-window:Mstar-ehci-3`）。

## 三、此前修掉的其它真错误（都保留在分支里，仍然必需）

| # | 问题 | 真相 | 修法 |
|---|---|---|---|
| 1 | 盒子 204/241 s 才回来、报告页没写 | 厂方上电序列里 `while (CA_END == 0);` 是死循环 | 100 ms 限时轮询 + 超时中止序列 |
| 2 | 端口 3 寄存器全 0 | 厂方源码头是 **m7322** 的偏移；m7642 是 `pm+0x22600/0x22900/0x22400/0x22000`（PA `0x1f02_26xx`） | 改 `ehci-mstar-40932.h` |
| 3 | `request interrupt 228 failed` | `ENABLE_IRQ_REMAP` 用的是厂方内部 IRQ 号，不是 Linux virq | DT 优先，仅解析失败才回退 |
| 4 | 看不到设备 | 操作寄存器布局非标准：`PORTSC` 在 `caps+0x20`、`CONFIGFLAG` 在 0x1c、`bmcs` 在 0x30 | 移植厂方 `ehci_def.h` 的 `MP_USB_MSTAR` 分支 |
| 5 | 报 full-speed | 端口速度在 `bmcs` bit 10:9 | 按厂方实现读 |
| 6 | PHY 不工作 | m7642 的 UPLL 只置 `UTMI+0x44` bit0；且 probe 后不能进省电（厂方连着设备时 `UTMI+0x00=0x0001`） | 两处都按厂方状态 |
| 7 | full-speed（PHY 已好） | 厂方 `core/hub.c` 补丁：**端口复位前必须先把 PHY 唤醒** | 移植该补丁 |
| 8 | qTD/QH 内存 | 需要 128 字节对齐的 dma pool | `ehci-mem.c` 改 128 |
| 9 | — | squelch 默认值厂方是 `0x0e`（`UTMI+0x2a` 回读 `0x6e`） | 改 `UTMI_DISCON_LEVEL_2A` |

### 观测通道（这个方法本轮依然依赖）

- `arch/arm64/kernel/m7642-logdump.c`：`postcore_initcall` 起 1 Hz timer，把 dmesg 写进
  **报告页 `0x23081000` + 日志页 `0x23082000`**（DTS 里 `reserved-memory` 保留、mapped）
  ⟹ 内核**在 `/init` 之前挂死也能读**
- `/init` 仍按老通道写（`ver=3`；信标写 `ver=4`），`run-image.sh` 不用改

## 三·补、其它已解释清楚的事实（写下来防止重复劳动）

1. **描述符 cache 一致性**：在 `dma-ranges` 之前，控制器读到的 qTD 永远是旧内容
   （手搓 async head 实验：清 cache 后门铃 1 µs 返回 `IAA`，不清则毫无反应）。
   当时在 `ehci-q.c` 里加了手工 clean/inval —— **`dma-ranges` 之后不再需要**
   （DMA API 自己管一致性），现在这些调用被 `#if 0` 掉，上游化时直接删除。
2. **厂方 `Chip_Flush_Memory()` 的真身**：反汇编厂方二进制可见它不是 m7322 的 MIU-pipe 握手
   （那个函数在厂方二进制里就是 `ret`），而是**一次非缓存 RIU 读（`pm+0x2024E8`）+ `dmb ish`**
   ——排空 CPU 写缓冲。我们按这个实现了 `m7642_miu_pipe_flush()`（在 `qh_refresh`/`ehci_work` 调用）。
   注意 m7322 的 `pm+0x203140` 在本 SoC 上读 `0xffff`，别照抄。
3. **URB 数据必须走低地址池**：`usb_hcd_setup_local_mem(hcd, PA 0x23400000, bus 0x03400000, 4 MiB)`。
   高位 DRAM 的 URB 缓冲区会被 SWIOTLB 反弹，而**反弹区不跟随 `dma-ranges`**，
   收到的描述符读回全 0（症状：`device descriptor read, error -71`）。
   第三个参数是**总线地址**（传物理地址会得到 `0x03400000` 这种不存在的地址）。
4. **中断**：`ehci_irq` 从不被调用（GIC 侧 `hwirq 68 en=1 pend=0`，厂内核同一条线有 5969 次中断）。
   现在用 2 ms hrtimer 轮询 `ehci_irq()` 代偿（`m7642_start_irq_poll`）。
   上游化时这条必须删掉或换成真正的修复。

## 四、关键地址（定稿）

| 用途 | 地址 |
|---|---|
| `Mstar-ehci-3` UHC（EHCI 寄存器组） | `0x1f022600`（`pm+0x22600`） |
| UTMI / USBC / BC | `0x1f022900` / `0x1f022400` / `0x1f022000` |
| GIC | SPI 36，本内核 virq 13（sparse 动态分配，`hwirq=68` 已核对） |
| USB MAC 的 bus→PA | **PA = bus + 0x20000000** |
| URB 数据池 | PA `0x23400000` +4 MiB = bus `0x03400000` |

## 五、剩下的事

1. **中断**：`ehci_irq` 计数恒 0，GIC 侧 hwirq 68 `en=1 pend=0`（厂内核同一条线有 5969 次中断）。
   目前用 2 ms hrtimer 轮询 `ehci_irq()` 代偿，功能上够用；根治要查这颗 UHC 为什么不拉线
   （已排除：`hcmisc` bit2、park/PSE、PHY 省电、MIU lower-bound、BOOT 差异）。
2. **WiFi 驱动（已配好，但内核会挂住 —— 下一步要二分）**：
   - 本树有专门的 `CONFIG_MT7663U`（`drivers/net/wireless/mediatek/mt76/mt7615/usb.c`，
     USB ID `0e8d:7663`），固件名正是 `mediatek/mt7663pr2h_rebb.bin`（ROM patch）和
     `mediatek/mt7663_n9_rebb.bin`（N9 固件）—— 都已在
     `~/coding/m7642-build/initramfs/lib/firmware/mediatek/` 里
   - 需要的配置（注意依赖链是**层层门控**的）：
     `NET` → `NETDEVICES` → `WLAN` → `WLAN_VENDOR_MEDIATEK` → `MT76_CORE`/`MT76_USB`
     → `MT7615_COMMON` → `MT7663U`，再加 `CFG80211`、`MAC80211`
     （当前内核原本 `CONFIG_NET is not set`，整棵 wireless 树都没被解析）
   - 配置已存：`probes/configs/m7642-735-wifi-usb.config`（历史镜像 `out/m7642-usm64.img`）
   - **★ 已查明当时为什么"跑不回来"：不是网络栈，而是 initramfs 里那 720 KiB 固件。**
     证据链（同一代码、同一 config）：
     * `initramfs/lib/firmware/mediatek/*.bin` 在 ⟹ `NO RETURN`（430 s / 201 s 两次）
     * 只把这两个 .bin 移出 initramfs ⟹ **立刻 RAN 并枚举成功**（bl2 就是这样验的）
     ⟹ 挂死与 `CONFIG_NET`/`NETDEVICES`/`mt76` **无关**（那几个符号当时都在）。
   - **所以下一轮要试的第一件事**：网络栈配置 + 固件改用
     `CONFIG_EXTRA_FIRMWARE="mediatek/mt7663pr2h_rebb.bin mediatek/mt7663_n9_rebb.bin"`
     + `CONFIG_EXTRA_FIRMWARE_DIR="~/coding/m7642-build/fw-mt7663"`
     （固件编进内核，initramfs 保持现在这 788 KiB 不变）。
   - 判断成功：dmesg 里出现 `mt7663u`/`mt76x0` 探针与 firmware 加载信息、
     且 `ls /sys/class/net` 里有 `wlanX`（首版 initramfs 里没有 ip 工具，看 dmesg 即可）。
   - 已知可用镜像：**基线 bl2**（`out/m7642-bl2.img`，md5 `5c6bf281…`，2 跑枚举成功，
  见 [BASELINES.md](BASELINES.md)）。历史上第一张枚举成功的镜像是 `out/m7642-usm63.img`
  （`489f6522…`）。
- ⚠ **固件不要塞进 initramfs**：把两个 mt7663 固件放进 `initramfs/lib/firmware/` 会让内核在
  `/init` 之前挂死（同 config 同代码，移出去立刻恢复）。改用 `CONFIG_EXTRA_FIRMWARE`。

   **二分顺序（每级两跑）**：`NET+NETDEVICES` → `+WLAN` → `+CFG80211` → `+MAC80211`
   → `+MT76_CORE/MT76_USB`（不装 mt7663u）→ `+MT7663U`。每级都跑 `run-image.sh`，
   哪一级开始 `NO RETURN`，问题就在那一层。
3. 之后的 wpa_supplicant 需要真正的用户态（initramfs 里加 busybox/wpa_supplicant），
   或改用「内核侧自动连接」的临时代码验证链路。

## 六、工具

| 工具 | 用途 |
|---|---|
| `tools/host/run-image.sh <tag>` | 刷写+启动+读回+判定（pidfile 串行化 adb） |
| `tools/host/build-image.sh linux-735-base <tag>` | 构建+容器化（DTB 陈旧防护） |
| `probes/probeRW` | 厂内核里读写物理内存（`op=r32` / `op=wt`） |
| `probes/probeG` | 按符号名 dump 厂内核机器码 / 调函数 |
| `probes/hcdinfo` | 厂内核里打印 `usb_hcd` 的 `regs`/`caps`/`PORTSC` |
| `artifacts/usb/` | 厂方活体寄存器基线 dump |
| `artifacts/disasm/` | 厂方关键函数机器码（`Chip_Flush_Memory`、`ehci_urb_enqueue`…） |

## 七、血账（方法学，别忘）

1. **同一镜像会时通时挂** ⟹ 每个结论至少两跑。
2. **诊断代码必须参数门控**；并且**调试代码自己也可能是 bug**（这一轮的 `__va(dma)` 崩溃就是）。
3. **`make` 失败仍会用旧 `.dtb`**，`| tail` 会吞掉退出码 ⟹ 用 `build-image.sh`。
4. `probeRW` 逐字节读对 RIU 不可靠，用 `r32`。
5. 改了 initramfs 的 `init.c` 必须手工重编 `init`。
6. **厂内核不能拿来做 `unbind/bind` 实验**：adb 就走这颗 WiFi。
7. 最省时间的一步永远是「先反汇编厂方二进制 / 先读回厂内核活体寄存器」，而不是猜代码。

## 八、2026-11-26 23:0x：在 up1（上游形态）基线上的 WiFi 二分

USB 侧换到上游形态（[USB-UPSTREAM.md](USB-UPSTREAM.md)）后，重新做 WiFi 配置二分。
三个镜像，其余完全相同（都是 up1 的代码 + `PHY_MSTAR_M7642_USB2` + `USB_EHCI_MSTAR`）：

| 镜像 | 配置差异 | 结果 |
|---|---|---|
| `wu1` | 完整栈：`NET`+`NETDEVICES`+`WLAN`+`CFG80211`+`MAC80211`+`MT76_CORE/USB`+`MT7615_COMMON`+`MT7663U`，固件走 `CONFIG_EXTRA_FIRMWARE`（720 KiB 编进内核，initramfs 不变） | ❌ **`/init` 之前挂死**（NO RETURN 180 s） |
| `wu2` | 同上但 **`# CONFIG_MT7663U is not set`**（连带 mt76 全部不编） | ✅ 跑通并枚举 |
| `wu3` | `CONFIG_MT7663U=y` 但 **`CONFIG_EXTRA_FIRMWARE=""`**（固件缺席） | ❌ **同样挂死** |

结论（本轮确定的）：
1. 挂死**与网络栈无关**：`NET/NETDEVICES/WLAN/CFG80211/MAC80211` 全开也能跑通（wu2）。
2. 挂死**与"固件编进内核 vs 放进 initramfs"无关**：wu1（编进内核）与 wu3（根本没有固件）
   都挂。历史结论"把 720 KiB 固件放进 initramfs 才挂"因此只能解释那条特定路径，
   **不能**解释现在这条 ⟹ 更可能是 `mt7663u` 的 probe 路径（`mt76_usb_init`/RX 提交）在
   这颗 UHC 上停住了。
3. 下一步需要**可观测量**：`/init` 之前的挂死目前拿不到 dmesg（信标写了 DRAM，但没有 panic
   就没有 tramp 交接，读不回来）。做法：加一个**工作队列**（不是 timer，见 RULES）实现的
   30 s 看门狗，超时 `panic()` ⟹ tramp 交接 ⟹ `run-image.sh` 就能读到死前最后的 dmesg。
   有了它再二分 `mt7663u` 的 probe 步骤（`mt76_usb_init` → `mt76x02` 类初始化 → 固件请求）。

### 八·补、第二轮：把"看不到"当成问题本身（23:1x–00:4x）

wu1/wu2/wu3 的结论不足以动手修，因为**挂死时没有任何可观测数据**。又做了十发，
全部同一份 up1 代码、只改配置或镜像形式（每发一次真机上机）：

| 镜像 | 变量 | 结果 |
|---|---|---|
| `wu4` | `MT7663U=y` + 30 s 看门狗（`late_initcall`） | ❌ 不回 |
| `wu5` | wu4 + 关掉 `usb_hcd_setup_local_mem` | ❌ 不回 |
| `wu6` | `MT7663U` → `MT76x0U`（`0e8d:7663` 只被 `mt7615/usb.c` 认，**不会 probe**） | ❌ 不回 |
| `wu6p` | wu6 的 PLAIN 镜像（无 trampoline，指望 `panic=10` 重启） | ❌ 不回（不可用作判据，见下） |
| `wu7` | wu6 + 看门狗 5 s（postcore） | ❌ 不回 |
| `wu8` | wu6 但把 `module_usb_driver(mt76x0_driver)` 注释掉（**代码在核里、不注册驱动**） | ❌ 不回 |
| `wu9` | 完整 WiFi 栈但**关掉本移植的 EHCI/PHY 驱动** | ❌ 不回 |
| `bloat1` | up1 + 3.5 MB 惰性数据（Image 10.44 MB，与 wu6 同量级） | ✅ 跑通 + 枚举 |
| `wdg5` | up1 + `m7642_wdg=5 m7642_wdg_nopanic`（看门狗只打印） | ✅ 跑通，日志里 **5.455 s 出现 watchdog 行** |
| `s1b`/`s5b`/`s3b` | mt76 配置 + `/init` 日志窗口 1 s / 500 ms / 3 s | ❌ 全部不回 |

**已经排除的（都是真机证据）**：
1. **不是设备 probe**：wu6/wu8 用的驱动不会认领 `0e8d:7663`，照样挂。
2. **不是本移植的 USB 驱动**：wu9 把 EHCI/PHY 关掉，照样挂。
3. **不是 local-mem 池**：wu5。
4. **不是内核体积**：`bloat1` 与 wu6 体积相当（10.44 vs 10.33 MB），却能跑通并枚举。
5. **不是固件提供方式**：wu1（`EXTRA_FIRMWARE`）与 wu3（无固件）都挂。
6. **不是"从内核上下文 panic"**：wdg5 证明看门狗真的在 5.455 s 跑了；同样的看门狗打开
   panic（wdg4）盒子就不回来 ⟹ **只有 `/init` 从用户态 panic 才能换到交接**，
   内核线程/工作队列里 panic 换不来。所以 "NO RETURN" **不能**当作"挂死早于 5 s"的证据。

**时间二分（用新工具做的）**：`/init` 的日志窗口现在可以用 `m7642_init_sleep_ms=N`
（内核命令行，默认 10000）控制。健康内核 0.69 s 进用户态，所以：
- 窗口 3000 ms ⟹ 落盘在 ~3.7 s：不回
- 窗口 1000 ms ⟹ ~1.7 s：不回
- 窗口 500 ms ⟹ ~1.2 s：不回

⟹ **mt76 配置的内核在 ~1.2 s 之前就死了**（也就是说：用户态刚起来、USB 还没枚举完）。

**上一轮的一处错误（已修正）**：`odd1`（up1 + `NET_DEVMEM`/`PAGE_POOL`/`IO_URING_ZCRX`）
其实是空转 —— `up1` 没有 `CONFIG_NET`，这三个符号被 olddefconfig 直接丢弃，所以它什么也没测。
而且它们本来也**不能独立开关**：`mt76/Kconfig` 里 `select PAGE_POOL`，`NET_DEVMEM` 是
`def_bool y`（依赖 PAGE_POOL + DMA_SHARED_BUFFER）。⟹ 它们是 mt76 的**后果**，不是变量。

**还想分离 PAGE_POOL 但做不到**：`wu10` 试着把 `mt76/Kconfig` 里的 `select PAGE_POOL` 去掉，
结果 **编不过**（mt76 的 rx 路径直接用 page_pool API）⟹ 这条路无法把"mt76 代码"和
"PAGE_POOL 连带项"分开。

**踩到并已修好的两个坑**：
1. `CONFIG_MODULES=n` 时 `module_param` 根本不解析（内核会报 "Unknown kernel command line
   parameters"），参数必须用 `__setup()`/`early_param()`。wdg1/wdg2 因此白跑。
2. 看门狗一开始"没触发"其实是我自己的参数名写错；修好后 wdg5 证明它 5.455 s 正常跑。

⟹ 现在的事实是：**只要 mt76 的代码在核里（哪怕不注册驱动、哪怕本移植的 USB 驱动关掉、
哪怕体积和它一样大），内核就在 ~1.2 s 之前停住**。这条已经是"内容相关、非体积、非执行路径"
的怪现象，必须拿到早段日志才能继续。

**下一轮的第一件事（需要硬件或人眼，二选一）**：
1. **串口**：UART0 pad 已在 DTS 配好、cmdline 一直有 `console=ttyS0,115200n8` + earlycon。
   USB-TTL 接上去，1.2 s 之前的所有 printk 都能看到。
2. **人眼**：fbcon 一直在 `console=tty0` 上画。让盒子停在那次挂死上（不要断电），
   拍一张屏幕照片就是同样的信息 —— 这条不需要任何硬件。

拿到那几行之后：把 `mt76/Kconfig` 的 `select PAGE_POOL` 与 mt76 的代码存在性分开
（例如只把 `mt76_connac_lib` 之类"一定不会被调用"的目标编进去），基本就能定位到
是哪个对象/哪段代码把内核带走的。

### 八·补·三、第四轮：屏幕通道没成，但发现一个独立 bug（"text 悬崖"）

**观测通道结论**：`fbcon` 是活的（dmesg 里 `simple-framebuffer ... 1920x1080x32`、
`Console: switching to colour frame buffer device 240x67`、`fb0: simplefb registered!`），
但**面板上全程只有 bootloader 的 logo**（用户连续三次确认）。用户这台新电视**没有串口、
也不愿拆机** ⟹ 早段挂死在软件侧没有任何通道可读。

**顺带发现的一个独立、可复现的问题（与 WiFi 无关）**：给 up1 内核加 *nop 膨胀* 可以造出
"内核 text 超过某个尺寸就完全不启动"的现象：

| 镜像 | 构造 | `_etext` | 结果 |
|---|---|---|---|
| `bloat1` | up1 + 3.5 MB **数据** | 0x390000 | ✅ 跑通 |
| `tb610` | up1 + 2.5 MB **text**（nop） | 0x610000 | ✅ 跑通 |
| `tb620` | up1 + 2.7 MB text | 0x620000 | ❌ 挂 |
| `textbloat` | up1 + 2.8 MB text | 0x630000 | ❌ 挂（**2/2 复现**） |

⟹ 存在一个 **0x610000~0x620000 之间的 text 尺寸悬崖**，与配置无关、与数据体积无关。
还没查清根因（怀疑与 head.S 的 2 MB 对齐补丁 / `.pi.text` 位置有关），**但它不是 WiFi 挂死的原因**：
用 `CONFIG_CC_OPTIMIZE_FOR_SIZE=y` 把 WiFi 内核的 `_etext` 压到 **0x510000**（远低于悬崖），
**仍然挂死**（`os1`）。所以"WiFi 挂死"是 mt76 特有的，与 text 体积无关。

**目前的判定顺序（都排除过）**：不是 probe、不是驱动注册、不是本移植的 USB 驱动、
不是 local-mem 池、不是内核体积/数据、不是固件提供方式、不是 PAGE_POOL 连带项（编不过）、
也不是 text 体积。**剩下的可能**：mt76 代码/数据在核内以某种方式扰动启动（链接布局、
或者某个只被 mt76 用到的 CPU 特性/指令），以及"运行时加载"能否绕开还不清楚。

**下一发（不需要串口）**：把 mt76 全部做成**模块**（`CONFIG_MODULES=y`），内核镜像里
完全不含 mt76 代码，由 `/init` 在 dmesg 通道就绪之后 `insmod`。若内核能起、mt7615 能探到，
WiFi 就通了；若 insmod 时挂死，至少能确认"是 mt76 代码被执行"而不是"在核里"。

### 八·补·四、第五轮 ★ 突破：mt76 做成模块后内核能启动，挂死点定位到"第一条 bulk IN 的提交"

**屏幕/串口两条路都封了**（fbcon 活但面板只显示 bootloader logo；用户那台新电视无串口、不拆机）。
于是把观测做成"可控加载"：**`CONFIG_MODULES=y`，mt76 全部编成模块**，由 `/init` 用
`init_module(2)` 逐个加载，并且支持"只加载前 N 个"和"最后一个放在 fork 的子进程里加载"
（父进程 4 s 后照常落盘 dmesg + panic → 换交接）。

新增镜像与判据（配置 `probes/configs/m7642-735-wifi-mod.config`）：

| 镜像 | 变化 | 结果 | 说明 |
|---|---|---|---|
| `mod1` | 模块化，加载 libarc4/cfg80211/mac80211/mt76… | ✅ RAN | **第一个能启动的 WiFi 内核**；mac80211 缺 arc4 符号（补 libarc4 即可） |
| `mod2` | 补 libarc4（顺序对） | ❌ 挂 | 加载 mt7663u 时整机硬挂 |
| `mod9` | 全 9 个模块，最后一个在 fork 子进程里 | ❌ 挂 | **父进程也没能 dump+panic** ⟹ 是整机硬挂，不是单线程卡住 |
| `mod14` | probe 停在 power-on 之后 | ✅ RAN | `rev=76630010`（芯片 ID 读到了）、power-on/MCU 路径 OK |
| `mod16` | probe 停在 `mt76u_alloc_mcu_queue()` | ❌ 挂 | 128 个 RX URB **能分配**但提交时挂 |
| `mod17` | 停在 `mt76u_submit_rx_buffers()` 之前 | ✅ RAN | 128 个 URB 分配完毕，**一提交就挂** |
| `mod18` | 同 mod9 但**关掉 local-mem 池** | ❌ 挂 | local-mem 池不是原因 |

⟹ **挂死点 = `mt76u_submit_rx_buffers()` → 第一条 bulk IN 的 `usb_submit_urb()` → 我们 EHCI 的 enqueue 路径 → 整机硬挂（IRQ 已死）。**
控制传输（枚举、读芯片 ID、MCU 命令）都正常，所以问题只在 **bulk IN 的提交**这一段。

**下一轮的三条线索（按性价比）**：
1. 厂方 `ehci-q.c` 在 `qh_link_async()` 之后调 `m7642_miu_pipe_flush()`，`ehci-hcd.c` 还有
   `_USB_XIU_TIMEOUT_PATCH`（把 `ehci_readl/writel` 包在自旋锁里）——这两处的症状描述
   正是"bulk 提交时 XIU 卡住"。**先把 MIU 冲刷以 glue 的 `.urb_enqueue` 包装形式加回来**试一发。
2. 128 字节对齐在这条路径上重做 A/B（`ehci-mem.c` 一行）。
3. 若仍是硬挂：在 `ehci_urb_enqueue` 里加"里程碑写报告页"，并把硬挂变成可 panic
   （给可疑的 `ehci_handshake` 加超时 panic），就能拿到栈。

**工具（都在 `~/coding/m7642-build/initramfs/init.c`，内核命令行开关）**：
`m7642_load_mods`、`m7642_mods=N`、`m7642_fork_last`、`m7642_init_sleep_ms=N`、`m7642_paint`。

### 八·补·五、第六轮：把"bulk 提交硬挂"切成 1 vs 2 条

在模块化配置上（mt76 全是模块、`/init` 逐个 insmod）继续二分：

| 实验 | 做法 | 结果 |
|---|---|---|
| `flush1` | glue 里加厂方 MIU 冲刷（`readw(RIU+0x4e8)` + `dma_wmb()`，包在 `.urb_enqueue` 之后） | ❌ 仍挂 ⟹ 冲刷不是全部原因 |
| `one1` | `mt76u_submit_rx_buffers()` 只提交 **1** 条 URB（两条 RX 队列各 1 条） | ✅ RAN，两条都 `rc=0` |
| `n16` / `n8` / `n4` / `n2` | 每个队列提交 2/4/8/16 条 | ❌ **N=2 就挂** |
| `gap2` | 提交第 1 条 → `msleep(1000)` → 提交第 2 条 | ❌ 仍挂 |

⟹ **同一 bulk IN 端点上"第二条 URB"一提交就整机硬挂**；与"第一条的完成事件插进来"无关
（`gap2` 隔了 1 秒照样挂）。EP0 上的多条控制 URB 在枚举时是正常的，所以差别在 **bulk**。

**现在的判断**：第二次 `usb_submit_urb` 里我们驱动要做的事（追加 qTD 到正在运行的 QH、
或随后的门铃/寄存器写）在这颗 UHC 上把总线/XIU 卡死；CPU 随后死在一次不可中断的
寄存器/描述符访问里，所以既没有 printk 也没有 panic —— 这正是厂方 `_USB_XIU_TIMEOUT_PATCH`
想在描述的现象。

**下一轮的候选（按性价比）**：
1. 在 glue 的 `.urb_enqueue` 里对"同一端点第二次提交"做**分段标记**（把阶段号写进保留页），
   并把可疑的等待改成超时 panic —— 目标是把硬挂变成可控 panic，拿到栈。
2. 直接对照厂方 `ehci-q.c` 在 `qh_append_tds()`/`qh_link_async()` 附近的改动（除 MIU 冲刷
   之外还有 128 字节对齐、`has_tt`、`i_thresh` 等，已逐个在此配置下重测）。
3. 试把 `_USB_XIU_TIMEOUT_PATCH` 的语义（寄存器访问串行化 + 超时）以 glue 形式实现。

### 八·补·六、第七轮：一次无效结果的复盘 + 当前精确状态

**先说一个坑（我自己踩的）**：第 8 轮末尾我用 `git checkout` 恢复了 DTS，顺手把
`m7642_load_mods m7642_mods=9 m7642_fork_last` 也一起回退了，于是 `a32n2`/`a32n128`
两发**根本没加载模块**，它们的"RAN"是空转。重跑（`a32full`，命令行确认带开关、
`ehci-mem.c` 确认 32）后：**仍然硬挂**。

⟹ 结论修正：**32 / 128 字节对齐都不是 bulk 硬挂的原因**（两种都在全量提交时硬挂）。

**当前精确状态（可复现）**：
1. WiFi 内核只有把 mt76 做成**模块**才启动得了（内建必挂，原因仍未查清，暂时绕开）。
2. 模块加载后，`mt7663u` 的 probe 一路正常：`usb_reset_device` → `__mt76u_init` →
   读芯片 ID（`rev=76630010`）→ power-on/MCU → 128 个 RX URB **分配** 全部 OK。
3. **同一 bulk IN 端点上提交第 2 条 URB 时整机硬挂**（N=1 正常、N=2 挂、间隔 1 s 也挂）。
   控制传输（EP0 上多条）正常；厂方 MIU 冲刷、32/128 对齐都试过，无效。
4. 硬挂 = 既无 printk 也无 panic（`fork` 出去的父进程都来不及 dump），所以拿不到栈；
   这台机器又没有串口/屏幕/pseudo-NMI（GICv2）/可用 WDT。

**下一轮的三条候选**（都需要真机，单发 ~5 分钟）：
1. **`maxcpus=2`**：若副 CPU 能起来，让看门狗跑在 CPU1 上，硬挂时由 CPU1 触发 panic
   → 拿到栈（风险：文档里 SMP 一直没验证，可能起不来）。
2. 在 `ehci_urb_enqueue` 的"同端点第二条"路径上做**阶段标记写保留页**，配合
   "把阶段标记改成 panic"（若挂点在此之前，就能读到标记 → 逐步逼近）。
3. 试 `hcd->has_tt = 1`（厂方设过）与厂方 `_USB_XIU_TIMEOUT_PATCH` 的串行化语义。

### 八·补·七、第八轮：队深 1 也不成立 —— 记两条教训

**教训 1（方法论，重复踩了两次）**：实验用的内核命令行开关（`m7642_load_mods`/`m7642_mods=`/
`m7642_mod_args=`…）写在板级 DTS 的 `bootargs` 里，用 `git checkout` 恢复 DTS 时会被一并回退，
于是那几发**根本没加载模块**却报 “RAN”。⟹ **每发实验先 `grep "Kernel command line" <readback>`
确认开关真的进了内核**，再判读结果。

**教训 2（结论要两跑）**：之前 `one1`（队深 1、带打印）单跑 RAN，我据此得出
"1 条能过 / 2 条就挂" 的边界。把队深改成 insmod 参数（`m7642_rx_limit=1`）后重跑
`qd1b`：**2/2 都硬挂**（命令行已确认带开关）。

⟹ 修正后的判断：**"N=1 能过" 不成立**。更可能是**多个挂点**：少提交时 probe 往前进到
别处（固件加载/MCU 命令）再挂，所以"条数边界"是我在自己的挂点位置上量的伪边界。
真正的表述应该是：**这颗 UHC 在我们这套 EHCI 驱动下的 bulk 通路，超过"零星几条"就整机硬挂**，
而且挂点会随流程漂移。

**下一轮（唯一还没试的观测手段）**：`maxcpus=2` —— 让第二个 CPU 起来。若 SMP 能起：
- 让监控/看门狗跑在 CPU1，硬挂时由 CPU1 采现场（`sysrq l` 对不可中断的核无效，
  但 CPU1 可以直接读 CPU0 的栈）；
- 若 SMP 起不来（文档里从未验证），这条也封，那就只剩"改驱动、靠功能性判据试错"。

### 八·补·八、第九轮：收口（这条线到此为止）

**再确认的两件事**：
1. 厂方 `ehci-q.c` 的全部改动只有 MIU 冲刷 + 注释 + 空的 `#if` 块（无隐藏 quirk）；
2. 队深 1 用 insmod 参数重做（`qd3`）**仍然硬挂**。`one1`（编译期 1）那次 RAN 只有单跑，
   按 RULES 不能当证据 —— 所以"少提交就不挂"这一点**不成立**。

**结论（可以写进历史的）**：
- 这颗 UHC 在我们这套 EHCI 驱动下，**bulk 通路一旦有真实流量就整机硬挂**（无 printk、无 panic）；
  控制传输、枚举、读芯片 ID、power-on/MCU 命令都是好的。
- 这**不是本次上游化引入的回归**：旧的整厂方栈（`vstack-20261126`）在 WiFi 配置下同样
  从未跑到 `wlanX`，症状一致。
- 所有可用的观测通道都用尽了：无串口（用户那台新电视没有、不拆机）、屏幕只显示
  bootloader logo（fbcon 活着但面板不扫我们那块 buffer）、GICv2 无 pseudo-NMI、
  SoC WDT 不咬、内核态 panic 换不来 tramp 交接（只有 `/init` 用户态 panic 可以）。

**要继续这条线，需要下面任一条外部条件**：
1. 一台**能接串口**的机器/同型号旧电视，或把主板拿到台面上；
2. 一个**独立的 arm64 平台**（另一块板、PCIe USB 卡、或 QEMU+该 IP 的模型）能跑这份驱动；
3. 或者接受"盲改 + 功能性判据"的试错（每发都要真机、无现场），预期效率很低。

**任务①不受影响**：`m7642-usb-upstream` 的 5 个上游提交 + 4 个 bring-up 提交，`up7` 基线
（MT7663 枚举，6 次成功验证）仍然成立。
