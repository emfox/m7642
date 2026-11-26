# USB WiFi（MT7663）移植状态

> 目标：mainline Linux 7.3.5 上让 USB 口的 MT7663（`0e8d:7663`）工作（枚举 → mt76 → wpa_supplicant）。
> 工作分支：`~/coding/m7642-build/kernel/linux-git` 的 **`m7642-usb-mstar`**（基线 `m7642-7.3.5` 保持干净）。
> 路线：**整体移植厂方 EHCI 栈**（用户选定）。

## 一、当前状态（2026-11-26 18:0x）

**设备已经被认成 high-speed 并同意被复位使能了（`new high-speed USB device`）。
剩下两件事：① 芯片不产生中断（`ehci_irq` 计数恒 0，GIC 侧 hwirq 68 已使能但从不 pending）；
② 第一个控制传输超时（`device descriptor read/64, error -110`）。**

- 工具链正常：每轮 `build-image.sh` → `run-image.sh`，**每次上机都有完整 dmesg**（见第二节，本轮最大的方法学进步）
- 最近镜像 `out/m7642-usm13.img`（`ba09d7b9…`），启动 25 s 返回，判定 RAN
- 基线镜像 `out/m7642-klog.img`（`1a26bcfe…`）仍可用

```
[1.06] Mstar-ehci-3: EHCI Host Controller / hub 1-0:1.0: 1 port detected
[1.08] [usb-diag] usb_add_hcd(Mstar-ehci-3, irq=13) -> 0
[2.39] usb 1-1: new high-speed USB device number 2 using Mstar-ehci-3   ← HS ✓
[2.54] [usb-diag] poll1 PORTSC=0x0000000d ccs=1 pe=1
       [usb-diag] poll1 gicd hwirq68: en=1 pend=0        ← 线没被拉起
       [usb-diag] poll1 irqs=0                            ← 中断处理从未进入
[7.40] usb 1-1: device descriptor read/64, error -110
```

端口寄存器与厂方**完全一致**（`bmcs=0x508` = bit10 high-speed、`USBSTS=0xe000` 语义、
`FRINDEX` 递增、`CONFIGFLAG=1`、`PORTSC=connect|PE`），所以寄存器这一层已经没问题。

## 二、★ 观测通道：内核侧 dmesg 信标（本轮新增，务必先用它）

以前的判据只有"盒子回不回来"，一个挂死等于零信息。现在：

- `arch/arm64/kernel/m7642-logdump.c`：`postcore_initcall` 里起一个 1 Hz timer，
  每秒把 dmesg 写进 **报告页 `0x23081000` + 日志页 `0x23082000`**（格式与 `/init` 相同，
  `ver=4` 区分：`/init` 写 `ver=3`）
- DTS `reserved-memory` 新增 `m7642-channel@23081000`（**mapped，不是 no-map**）：
  这两个页从页分配器里摘出去了，所以周期性 dump 不会写坏内核自己的内存
- 单 CPU 自旋不会阻止另一个 CPU 上的 timer ⟹ **probe 挂死也能读到它死前最后几行**
- `run-image.sh` 不用改：它本来就是读这两个页

## 三、本轮解决的问题（每一条都是实测确认的）

| # | 问题 | 真相 | 修法 |
|---|---|---|---|
| 1 | 盒子 204/241 s 才回来、报告页没写 | **厂方上电序列里 `while (CA_END == 0);` 是死循环**，CA 校准永远不完成（因为地址全错，见 #2） | 改成 100 ms 限时轮询，超时打印并**中止序列**，让内核继续跑到 `/init` |
| 2 | 端口 3 的寄存器读出来全是 0 | 厂方源码树里的 `_MSTAR_*2_BASE` 是 **m7322** 的值（`0x27200/0x27000/0x44C00`）。m7642 的真实窗口（厂方二进制反汇编）是 **`pm+0x22600/0x22900/0x22400/0x22000`**，即 PA **`0x1f02_2600`** 一带 | 改 `ehci-mstar-40932.h`（顺手改 `m7642-usb-eco.h`） |
| 3 | `request interrupt 228 failed` (-EINVAL) | `ENABLE_IRQ_REMAP` 把 DT 的 IRQ 换成厂方内部号 `E_IRQEXPL_UHC2P2`(228)，那不是 Linux virq | DT 优先，仅当解析失败才回退 |
| 4 | `usb_add_hcd` 成功但**永远看不到设备** | **操作寄存器布局不是标准 EHCI**：本芯片 `CONFIGFLAG` 在 `caps+0x1c`、**`PORTSC` 在 `caps+0x20`**（标准是 0x44），`bmcs` 在 0x30。用标准偏移时所有操作寄存器都读错，PORTSC 恒为 `0x20` | 移植厂方 `ehci_def.h` 的 `MP_USB_MSTAR` 分支（`ehci_regs` 布局） |
| 5 | 设备被报成 full-speed | 端口速度在 **`bmcs` 的 bit 10:9**（厂方 `ehci_mstar_port_speed`），原移植里没有 `bmcs` 成员，占位代码读的是 PORTSC 的 bit 27:26（恒 0） | 按厂方实现读 `bmcs` |
| 6 | — | UPLL：m7642 机器码只在 `UTMI+0x44` 置 bit0（不是 m7322 的 `0x10e0` 序列），而 `ENABLE_UPLL_SETTING` 没定义 ⟹ 整段被编译掉 | 按 m7642 补上 |
| 7 | 设备被报 full-speed（PHY 已正常） | 厂方驱动 probe 结束时**把 PHY 放进省电模式**，而端口复位必须先把 PHY 唤醒——厂方的 `core/hub.c` 补丁就是干这个的（我们一直没打） | `hub_port_reset()` 里复位前 `usb_power_saving_enable(hcd,false)` + 清 `UTMI+0x52`，复位后恢复 |
| 8 | — | qTD/QH 的 dma pool 必须 **128 字节对齐**（`_USB_128_ALIGMENT=1`，厂方 `ehci-mem.c` 有此补丁，我们只对齐了结构体没对齐 pool） | 四个 pool 全部改 128 |
| 9 | — | squelch 默认值：厂方四个控制器回读 `UTMI+0x2a` 都是 `0x6e` ⟹ squelch=0x0e，我们头文件是 0x02 | 改 `UTMI_DISCON_LEVEL_2A` |

### 关键地址（已定稿，不要再改）

| 用途 | 地址 |
|---|---|
| `Mstar-ehci-3` 的 UHC（EHCI 寄存器组） | **`0x1f022600`**（`pm+0x22600`） |
| UTMI | `0x1f022900`（`pm+0x22900`） |
| USBC | `0x1f022400`（`pm+0x22400`） |
| BC | `0x1f022000`（`pm+0x22000`） |
| GIC | SPI 36，本内核里 virq **13**（动态 sparse 分配，`hwirq=68` 已核对） |

> ⚠ 旧文档里的 `0x1f222600` 是**算术笔误**（多算了一个 0x200000）。这个笔误让前面几轮
> 一直在 0x1f22_xxxx 找控制器，而正确的窗口在 0x1f02_xxxx。判据：`0x1f204800`（port 1）
> 在 `pm+0x204800`，port 3 在 `pm+0x22600`——同一个 `mstar_pm_base`，没有额外偏移。

## 四、厂方内核（golden）参考数据

`artifacts/usb/factory-*.txt`：在 Android（厂内核）里用 `probeRW op=r32` 抓的**活体**寄存器：

```
0x1f022600: 00000010 00000100 00000001 00000000 00000006 …   caps
caps+0x1c = 1        CONFIGFLAG
caps+0x20 = 0x00000805  PORTSC: connect|PE   ← 设备在跑 480 Mbit
caps+0x28 = 0xe000   USBSTS: RECL|PSS|ASS
caps+0x30 = 0x508    bmcs: bit10=1 ⟹ (bmcs>>9)&3 == 2 ⟹ high speed
caps+0x38 = 递增      FRINDEX
```

新增探针：`probes/hcdinfo`（用 `usb_bus_type`/root-hub 找到 `usb_hcd`，打印 `regs`/`caps`/
`PORTSC`——注意厂内核里平台设备的 drvdata 是空的，只能从根 hub 反推）、
`probes/probeG`（按符号名 dump 机器码，`artifacts/disasm/ehci_hub_status_data.asm` 就是它抓的）。

## 五、当前的障碍：没有中断 + 首个控制传输超时

### ★★★ 已确定的核心机制（2026-11-26 19:2x–19:4x）：描述符留在 CPU cache 里

这是"控制器从不取 qTD"的真正原因，用三个可控实验钉死的（都在保留页 `PA 0x23083000`
上手搓 async head + 门铃）：

| 实验 | 结果 |
|---|---|
| head → 自己，**清 cache** | `STS_IAA` 1 µs 内出现 ⟹ 控制器确实读了这块内存 |
| head → 自己，**不清 cache** | 完全没有 IAA |
| head → **厂/驱动自己的端点 QH**（dma_pool 的 `0x20c00080`），清 cache | `STS_IAA` 1 µs 出现 ⟹ **dma_pool 内存可达** |

⟹ UHC 是直接读 DRAM 的；我们的描述符写入根本没离开 CPU cache，硬件看到的是旧内容。
（这同时解释了上一次"链到端点 QH 失败"：它在旧 QH 上就走不下去了。）

**已修**（`ehci-q.c`，`m7642_clean_cache_range_pa()`）：
- `qtd_fill()` 填完 qTD 就 clean
- `qh_link_async()` 里 clean QH，以及被改写 `hw_next` 的**列表头**
- unlink 路径上 clean 上一个 QH / qTD

修好之后行为确实变了：控制器开始走驱动的列表，**卡点前移到 URB 数据缓冲区**
（qTD 的 `buf` 指向 `0x99a00000`，DRAM 顶端那一带）。

### 已修：URB 数据缓冲区（低地址 DMA 池）

`usb_hcd_setup_local_mem(hcd, phys, bus, size)` 的第三个参数是**总线地址**（不是物理地址）：
- 传物理地址 `0x23400000` ⟹ `hcd_alloc_coherent()` 把 **`0x03400000`** 写进 qTD 的 buf
- 传 `0x43400000` ⟹ qTD buf 读回 **`0x23400000`** ✓（就是池子，在 DRAM 里）

⟹ 这颗 SoC 的 **USB DMA 路径上存在 `-0x20000000` 的换算**（与厂方 `BUS2PA/PA2BUS` 同源）。
现在 DTS 保留了 `PA 0x23400000 + 4 MiB`（`no-map`，因为 `memremap(WC)` 拒绝映射 System RAM），
驱动把这块交给 USB core 做 URB 数据 bounce。

### ★ 用非缓存视角读回：问题被压缩成一句话

`dcache_inval_poc()`（丢弃脏行、不写回）之后读同一块内存 = **硬件看到的内容**。结果：

```
head@20c00000 dram: 20c00082 00008000 00000000 00000000 00000001 20c01000
head@20c00000 cpu : 20c00082 00008000 00000000 00000000 00000001 00000040
epqh@20c00080 dram: 20c00002 40406000 40000000 00000000 20c01200 00000001
qtd @20c01200 dram: 20c01100 00000001 00080e80 23400000 ...
```

指针域两边一致 ⟹ 描述符**是**相干的，qTD 在 DRAM 里也确实是 `Active`（`0x00080e80`），
硬件确实没执行它；`USBSTS` 全程没有错误位（无 `USBERRINT`/HSE）。

而且：**手搓一套完整 SETUP**（保留页里 head QH → qTD → DMA 池里的 GET_DESCRIPTOR(8) 包，
全部 clean 到 DRAM，`ASYNCLISTADDR` 指过去，等 20 ms）——qTD 的 token 依旧是
`0x00080e80 act=1`，但紧接着打异步门铃 **`IAA` 1 µs 就回**。

⟹ **QH 遍历是好的，qTD 执行从来没开始过。** 问题范围就这么大。

#### 本轮最后两个复测（都无效）

- `USBCMD` 提前打开 park + PSE（做成厂方的 `0x00010b31`）⟹ 无效
- `hcmisc` bit2（厂方连着设备时 `0xc5`、空闲 `0xc1`）⟹ 无效
  （这两条之前测过，但那时 qTD 还是"陈旧 cache"状态；现在描述符已证明正确，重测仍无效）

#### 下一轮（围绕"qTD 为什么不被执行"）

1. 从 **DRAM** 读回 QH 覆盖区（`hw_current`/`hw_qtd_next`/`hw_token`）确认 overlay 的
   `Active` 位（bit 7）是 1 —— mainline 的 `qh_refresh()` 会置它；若硬件要求它才去取 qTD，
   这一位就是关键。
2. 找 UHC 自己的"包引擎使能"位：把 USBC/UTMI/BC 里所有还没归因的位列一遍（`usbc 0x40=0xb007`、
   `0x44=1`、`hcmisc` 等），逐个用 `op=wt` 在厂内核里做可写性 + 影响面探测。
3. **反汇编厂方的提交路径**（我们只反汇编过 probe）：`ehci_urb_enqueue` / `qh_refresh` /
   `qtd_fill` 的机器码，看它是否在提交后写了我们没写的寄存器（工具：`probeG sym=... len=4096`）。
   这是目前唯一还没用过的、能直接照抄的"厂方事实"。
4. 检查 `FRINDEX`/`ITC`/microframe 时序：qTD 的 `S-bits`（start split）与 CH 位在 HS 下应为 0，
   但如果 QH 的 `hw_info2`（我们读到 `0x40000000`，即 MULT=1）被芯片当成 split 参数，也可能导致
   永不开始 —— 试把手搓 QH 的 `info2` 显式清 0 再看。

### 仍然卡住的一步（旧记录，保留）

- 端口 high speed ✓、描述符已 clean ✓、qTD 的 buf 已指向可达的池子 ✓
- **但第一个 SETUP 还是不完成**，而且 `USBSTS` 里**没有任何错误位**（无 `USBERRINT`、无 HSE）
  ⟹ 硬件并没有去执行那个 qTD，而不是执行失败。
- 已知唯一能让控制器"走起来"的配置：**从端点 QH（`0x20c0_0080`）起走**（门铃 `IAA` 秒回）；
  从驱动的**列表头**（`0x20c0_0000`）起走则毫无动静。把 `ASYNCLISTADDR` 直接改成端点 QH
  也没有改善 ⟹ 差异不在入口地址，而在**列表头那个节点本身**，或控制器对"head"的处理。

#### 下一轮（精确到动作）

1. **用非缓存映射读回 DRAM 里的描述符**（内核里 `memremap(pa, size, MEMREMAP_WB)` 或新建一个
   `probeRW` 式的 uncached 读），确认"驱动写的 head/qTD"在 DRAM 里到底是什么样。
   现在所有 dump 都是 CPU 视角（cache），判断不了。
2. 据此对比：head 的 `hw_next`/`hw_info1`（`QH_HEAD`=bit15）、qTD 的 `token` 是否和驱动认为的一致。
3. 若 head 内容正确却仍不执行 ⟹ 试"把 head 也 regular QH 化"（`hw_info2`/`hw_current` 显式清零），
   或把 head 换到另一个 128 字节对齐地址再试。
4. 顺手把中断补上（现在靠 2 ms 轮询 `ehci_irq` 代偿；`irqs=0`、GIC `hwirq 68` 已使能但 `pend=0`）。

- 试过 `usb_hcd_setup_local_mem(hcd, 0x23400000, 0x23400000, 4M)`（厂方 flags 里本来就有
  `HCD_LOCAL_MEM`）想让 URB 数据走一块**低地址 DMA 池**，结果 `memremap(WC)` 对 System RAM
  返回 `-ENXIO`；加 `no-map` 后池子建起来，但驱动拿到的 DMA 地址是 **`0x03400000`**
  （PA `0x23400000` 减了 `0x20000000`）——那不是 DRAM，也不是控制器能读的地方。
  ⟹ 这条路上有一个 **`±0x20000000` 的平移**，和厂方 `BUS2PA/PA2BUS`（`BUS_PA_PATCH`）是同一件事，
  必须先把"这颗 MAC 的 bus 地址空间到底是什么"定清楚。
- 手搓实验里 0x23083000（PA）控制器能读，所以平移不是全局的；更可能是
  **local-mem pool 那条路径**额外做了一次 `dma_to_phys()`。

#### 下一轮（按顺序，都很便宜）

1. 读 `hcd_alloc_coherent()`（`drivers/usb/core/hcd.c`）看它对 localmem pool 的地址做了几次换算，
   决定 `usb_hcd_setup_local_mem(hcd, phys, dma, size)` 的第三个参数到底该填什么
   （若它期望 bus 地址，就填 `phys + 0x20000000` 或 `phys - 0x20000000`，一次实验就能定）。
2. 或者不用 pool：把 URB 数据缓冲区**强制留在低 256MB**（例如把 `dma_mask` 设成
   `DMA_BIT_MASK(28)` 并让 SWIOTLB 反弹；注意本机 SWIOTLB 落在 `0x99a00000`，也在高位，
   所以要先确认它到底在哪）。
3. 判据：`usb 1-1: New USB device found, idVendor=0e8d, idProduct=7663`。

### ★★ 次选假设（已基本排除）：SoC MIU 的"每个主设备一张表"，我们没配

厂方 ABI 里（`drivers/mstar2/hal/m7322/miu/mhal_miu.c`）有一张 **MIU client 表**，
把每个总线主设备（R2_I/R2_D/BDMA/EVD/EMAC/**USB_UHC0..3_RW**/FCIE/SDIO…）登记进
`MIU_CLIENT_GPx` 的 16 个槽位。**本端口的 UHC2 是 GP2 的第 14 槽**。

厂内核会加载 MIU 驱动（`/sys/bus/platform/drivers/Mstar-miu`），我们内核里**没有**这个驱动。
MIU 的 client 项管的是这个主设备的内存访问（保护范围 + 仲裁）。若某项没被正确配置，
该主设备的事务会被**静默丢弃**：没有完成、没有 HSE，CPU 侧读同一块内存却完全正常 ——
与观察到的现象逐条吻合（qTD 永远 Active、门铃不 IAA、寄存器/端口却都正常）。

> 注意：MIU **不是**"给主设备开窗"那么简单，`mhal_miu` 里还有 protect（`0x201A00` 一带）
> 和 arb（`0x61500` 一带）两套寄存器，且这些是 m7322 的 RIU 索引，m7642 需实测确认。

#### 下一步（按顺序）

1. 在**厂内核**里读 MIU protect/arb 相关寄存器（先用 `Mhal_MIU_*` 的符号反汇编拿到 m7642 的真实
   偏移，再用 `probeRW op=r32` 读活体），并在**我们内核**里读同一批地址对比。
2. 若差异在"UHC2 的 client 项"，就把最小配置写进我们的 DTS/驱动（不需要整个 MIU 驱动）。
3. 判据：手搓 async head 的门铃测试（见下）应出现 `IAA SEEN`，然后 qTD 的 `Active` 会清掉。

### ★ 新事实（2026-11-26 19:1x）：两个调度引擎都不干活

| 试验 | 结果 |
|---|---|
| 用 hrtimer 每 2 ms 手动调 `ehci_irq()`（绕过不工作的中断） | 处理器真的跑起来了（~200 次/秒），**传输照样超时** |
| 看**端点 QH 的 qTD** | `token=0x00080e80`：`Active=1`、pid=SETUP、len=8、buf 有效 ⟹ **控制器从没碰过它** |
| **async-advance 门铃**（写 `CMD_IAAD`，等 `STS_IAA`） | **IAA 从不出现**，`usbcmd` 里 IAAD 位一直是 1 ⟹ 异步列表从未被走 |
| 打开 periodic（PSE）后看 `STS_FLR` | 也没有 ⟹ **连帧列表都没被走** |

同时 **端口引擎是好的**：设备能训成 high speed（`bmcs=0x508`）、`PORTSC` 有 connect+PE、
寄存器组与厂方逐字节一致（caps/ops/USBC/UTMI 全对）。

⟹ 结论：**问题不在 EHCI 编程，也不在中断，而在"控制器读不到我们的描述符内存"**（或写不回去）。
寄存器/序列/端口都对齐厂方了，剩下的差异只可能在 SoC 侧的内存通路。

本轮已经试过、都**没用**：
- 打开 park mode + PSE（`USBCMD` 做成和厂方一样的 `0x00010b31`）
- 清掉 "MIU lower bound address subtraction"（`USBC+0x0f*2-1` bit0）
- 把 DMA mask 压到 1 GB（想逼 SWIOTLB 反弹到低内存；分配位置没动，SWIOTLB 也没启用）
- 移植厂方 `Chip_Flush_Memory()` / `Chip_Read_Memory()`（`_USB_T3_WBTIMEOUT_PATCH` 段）——
  现在已按**厂方二进制反汇编**忠实实现（见下），仍无效
- **手搓 async head**：在保留页 `PA 0x23083000` 手写一个合法 QH，把 `ASYNCLISTADDR`
  指过去再打门铃 ⟹ `IAA` 仍然不出现 ⟹ **不是地址范围问题，控制器任何地址都不取描述符**
- 把 UTMI 省电关掉（厂方连着设备时 `UTMI+0x00=0x0001`，我们是 `0x4cc3`）⟹ 无效，
  但这条差异本身是真的，已改

### `Chip_Flush_Memory()` 的真身（厂方二进制反汇编，`artifacts/disasm/`）

```
ldr x1, [mstar_pm_base]
add x1, x1, #0x202, lsl #12      ; pm + 0x202000
ldrh w1, [x1, #1256]             ; pm + 0x2024E8  ← 一次非缓存 16 位读
str  w1, [uncached_buf]
dmb  ish
```

即"**把 CPU 写缓冲排空**"，不是 m7322 的 MIU pipe 握手（`_chip_flush_miu_pipe` 在厂方
二进制里干脆就是 `ret`）。我们之前轮询的 `pm+0x203140` 在本 SoC 上读 `0xffff`，
所以旧实现是"瞬间报成功"的空操作。现在已按上面的原样实现。

### ★ MIU pipe flush：厂方 m7322 的寄存器在本 SoC 上是空的

`_chip_flush_miu_pipe()`（m7322 HAL）用 `pm+0x203114` bit0 触发、`pm+0x203140` bit12 等完成。
**厂内核里 `0x1f203140` 读出来就是 `0xffff`**（我们读同一地址也是 `0xffff`）⟹
这对寄存器在 m7642 上无效，我们的 flush 是"立刻报成功"的假动作。要找到 m7642 真正的
write-back flush（或者证明这台机器不需要它）。

### 已排除（本轮最后几轮）

| 试验 | 结果 |
|---|---|
| squelch 改 0x0e（对齐厂方 `UTMI+0x2a=0x6e`） | 无变化 |
| 序列后清 `UTMI+0x52`（端接 overwrite） | 无变化 |
| qTD/QH pool 改 128 字节对齐（厂方 `ehci-mem.c` 补丁） | 无变化 |
| 补完厂方 chirp 补丁（复位期间压平 eye 参数 + UTMI 复位脉冲） | 无变化 |
| **`hcmisc` bit2**（厂方连着设备时是 0xc5，我们 0xc1；可写，写后确实变 0xc5） | **仍 `irqs=0`**，不是这一位 |

⟹ 中断线在芯片内部就没被拉起，且与 PHY 配置/端接/pool 对齐/chirp 补丁都无关。
剩下的方向：① 厂方 `hcd_readb/hcd_writeb` 的真实语义（我们实现成平坦的，
若厂方是 2× 分裂映射，那么所有用它们的地方都写错了地址）；② 找 SoC 级（RIU）里
USB 中断的使能位（厂方 `chip_int.h` 只有 EMAC 的用法可参考）；
③ 用 `op=wt` 在**厂内核**里对 `hcmisc`/`bmcs` 做可写性探测，反推哪一位是中断门控。

### 事实（全部实测）

| 项 | 值 | 说明 |
|---|---|---|
| `ehci_irq` 进入次数 | **0**（5 s 内 8 次采样） | 处理函数从未被调用 |
| GICD hwirq 68（SPI 36） | `en=1 pend=0 act=0` | **中断线没有被拉起**，不是"没使能" |
| 厂方 `/proc/interrupts` | `68: 5969 5511 GIC-0 68 Level ehci_hcd:usb3` | 同一条线在厂内核正常触发 ⟹ SPI 36 是对的 |
| USBINTR | `0x37`（INT\|ERR\|PCD\|FATAL\|IAA） | 控制器侧已开启 |
| USBSTS | `0x8004`（PCD\|ASS） | PCD 已置位但线仍未拉起 |
| 控制 QH 覆盖区 | `info1=40406000`（addr0/EP0/MPS64/**HS**）`qtd_next=20c01200 token=0` | QH 本身正常 |

⟹ 芯片把"事件"记在 USBSTS 里，却没有把它的 IRQ 输出拉起来。可疑点（下一轮按顺序验）：
1. `hcmisc`（`caps+0x24`）：我们 `0xc1`，厂方**连着设备**时 `0xc5`（bit2）。其它空闲端口都是 `0xc1`。
2. 厂方 `core/hub.c` 的 `_USB_HS_CHIRP_PATCH` 段还有一半没打：**复位循环内部**
   先把 eye 参数压成 `0x10/0x00/0x00/0x00`、复位完成后恢复，并在复位前检查/置 `RUN`。
   这段用 `hcd_readb/hcd_writeb`；我们的实现是**平坦**的（`hcd->regs + offset`），
   而厂方语义很可能带 2× 分裂映射——先核对这一点，再照抄。
3. 首个控制传输超时也可能只是"没有中断 ⟹ 完成事件没人收割"（qTD 覆盖区的 `token=0`
   说明控制器可能已经跑完了）。所以**中断优先**。

判据：任何一轮修好后应当同时出现 `irqs>0` 与 `idVendor=0e8d idProduct=7663`。

## 六、再往后（顺序）

1. HS 起来后应能读到 `idVendor=0e8d idProduct=7663`（厂方 `/sys/bus/usb/devices/3-1/speed` = **480**）
2. 驱动：本树 `mt7615` 支持 MT7663（`mt7615/usb.c` 里有 `MT7663_FIRMWARE_N9`/`MT7663_ROM_PATCH`），
   固件名对应 `~/coding/m7642-build/fw-mt7663/mediatek/mt7663_n9_rebb.bin` 与 `mt7663pr2h_rebb.bin`。
   需要 `CONFIG_MT7615E`/USB、`CONFIG_MT76_CONNAC_LIB`、`CONFIG_MAC80211`、`CONFIG_CFG80211`
   + 固件进 initramfs 或 `CONFIG_EXTRA_FIRMWARE`
3. 真正跑传输时才有意义的两块厂方 hunk（现在可以确认**不需要**）：
   `core/hcd.c` 的 `BUS_PA_PATCH` 段在厂方构建里也未定义（已 grep 确认），所以没有 PA↔BUS 平移

## 七、工具

| 工具 | 用途 |
|---|---|
| `tools/host/run-image.sh <tag>` | 刷写+启动+读回+判定（pidfile 串行化 adb） |
| `tools/host/build-image.sh linux-735-base <tag>` | 构建+容器化（DTB 陈旧防护） |
| `probes/probeRW` | 厂内核里读写物理内存：`op=r32`（32 位）/`op=wt`（写后读回） |
| `probes/probeG` | 按符号名 dump 厂内核机器码 / 调函数 |
| `probes/hcdinfo` | 厂内核里打印 `usb_hcd` 的 `regs`/`caps`/`PORTSC`（drvdata 是空的，走根 hub） |
| `artifacts/usb/` | 厂方活体寄存器 dump（`factory-*.txt`），比对基准 |

## 八、血账（本轮新增）

1. **`| tail` 会吞掉 make 的退出码**，`make` 失败仍用旧镜像 —— `build-image.sh` 已 `pipefail`，
   但**手工 make 时别接 `tail`**。
2. **改 initramfs 里的 `init.c` 后要手工重编 `init`**（`aarch64-…-gcc -static`），
   否则镜像里还是旧 init；一次 sed 把注释的 `*/` 吃掉，`sleep()` 被吞，白跑一轮。
3. **厂内核里的 `unbind/bind` 不能用来观测**：adb 走的就是这颗 USB WiFi，解绑即断线。
4. 厂内核的 dmesg ring 很小，Android 起来 10 s 就开始滚 ⟹ 想抓厂方启动日志必须**在
   `boot_completed` 后 2 s 内**读，否则只剩寄存器这一条路。
5. 同一镜像"挂住"也曾是**内核侧死循环**而不是硬件问题；先加限时/信标，再谈别的。
