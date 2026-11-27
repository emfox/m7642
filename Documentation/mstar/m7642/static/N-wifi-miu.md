# N — MT7663 USB bulk 整机硬挂：我们删掉了厂方的 MIU 写管道冲刷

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
