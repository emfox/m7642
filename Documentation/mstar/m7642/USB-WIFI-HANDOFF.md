# USB WiFi（MT7663）移植状态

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
