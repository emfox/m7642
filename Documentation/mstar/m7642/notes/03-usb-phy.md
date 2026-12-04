# 03 · USB / EHCI / UTMI PHY

## 现在是什么状态

USB 侧**已经没有未知量**：四路 EHCI 的基址、寄存器布局、访问器、UTMI 上电序列、中断根因全部
实测确定，代码已上游化成 **6 个提交约 1200 行**（替代旧的 22645 行整体移植），
在 `0x1f022600` 这一路（端口 3，MT7663 所在）上 **MT7663 枚举成功、中断驱动、3/3 复现**。
PHY 侧不需要另写："能直接搬厂方 `Titania3_series_start_ehc()`"，唯一实质差异是 UPLL 段
（m7642 只对 `UTMI+0x44` 置 bit0，没有 `0x10e0` 那次写）。**剩下没做的**：没有 `mstar,m7642-intc`
irqchip 驱动（现在是 glue 里手工清 legacy INTC 的屏蔽位）；WiFi 本体一旦有 bulk 流量就整机硬挂
（见 [02](02-wifi-mt76.md)）；`0x1f222600` 常被误当 EHCI，实际是 eMMC 的 FCIE0。

---

## 1. 哪几路控制器/端口是活的

`hc_capbase` 四路解出来都是 `CAPLENGTH=0x10 / HCIVERSION=0x0100`、`hcs_params=1`
（单端口，与 sysfs `maxchild=1` 一致）、`hcc_params=6`（64 位寻址）⟹ **逻辑上就是标准 EHCI**。

基址（相对 `pm` = `0x1f000000`，Windows `ioremap(0x1f000000, 0xa00000)`）：

| 端口 | 平台设备 | 总线 | irq | ehc | utmi | usbc | bc |
|---|---|---|---|---|---|---|---|
| 1 | `Mstar-ehci-1` | usb2 | 39 | `0x04800` | `0x07500` | `0x00E00` | `0x46C00` |
| 2 | `Mstar-ehci-2` | usb1 | 65 | `0x01A00` | `0x07400` | `0x00F00` | `0x46C40` |
| **3** | `Mstar-ehci-3` | **usb3（MT7663）** | **68** | **`0x02600`** | **`0x02900`** | **`0x02400`** | **`0x02000`** |
| 4 | `Mstar-ehci-4` | usb4 | 94 | `0x4E2800` | `0x4E2400` | `0x4E2200` | `0x4E2640` |

端口 3 的绝对地址（**这就是"PHY 窗口"**）：

```
UHC  (EHCI 寄存器组)  0x1f022600     ← pm + 0x22600
UTMI (PHY)            0x1f022900
USBC                  0x1f022400
BC                    0x1f022000
```

⚠️ **`0x1f222600` 不是 EHCI**：`pm + 0x22600` 是 `0x1f022600`，而 `RIU_BASE + 0x22600`
（= `0x1f222600`）是 **eMMC 的 FCIE0**。同一访问器下读 `0x1f222600` 的 offset 0 得到
`0x00000000`/`0x00009680`，没有 `0x01000010`。差一个 `0x200000`（RIU_BASE = pm + 0x200000）。

**端口 3/4 与 m7322 的 HAL 头完全不同**：m7322 写的是 `UHC2=0x27200`、`UHC3=0x44C00`，
m7642 实际是 `0x02600` 和 `0x4E2800`。前两路（`0x4800`/`0x1A00`）两代一致。
⟹ **不能照抄 `kernel_mstar` 树里的 m7322 头文件**。

**活性的唯一证据**：厂内核 `/proc/interrupts` 里只有 `68:` 有计数（30583 / 26774），
且端口 3 的 `USBCMD=0x00010b31`（多 PSE|ASE）、`USBSTS=0xC000`（PSS|ASS 在跑）、
`FRINDEX=0x3317`（帧计数在走），其余三路 `USBCMD=0x00010b01`、`USBSTS=0`、`FRINDEX=0`。
⟹ **只有端口 3 在工作，MT7663 挂在 bus3。**

### 1.1 寄存器布局（非标准，必须记准）

| 项 | 值 |
|---|---|
| 访问粒度 | MStar 的 USB 块是 **16 位寄存器**：逻辑偏移 N 的低半字在字节 `2N`、高半字在 `2N+4` |
| `CAPLENGTH` | `0x10` |
| `CONFIGFLAG` | `regs + 0x1c`（规范 0x40） |
| `PORTSC` | `regs + 0x20`（规范 0x44）；标准 0x44 读到的是常量 `0x20` |
| `bmcs` | `regs + 0x30` |
| **端口速度** | **`bmcs` bit 10:9**（`bmcs=0x508` → high speed）。`PORTSC` bit27:26 **恒 0**，连上设备也是 0 |

访问器形状（厂方 `ehci.h`，`MP_USB_MSTAR==1`）：

```c
regs = (u32 *)(((uintptr_t)regs & ~0xffUL) + (((uintptr_t)regs & 0xffUL) << 1));
result = (readl(regs) & 0xffff) | ((readl(regs + 4) << 16) & (0xffff << 16));
```

UTMI 那些字节寄存器干脆手写 `*2`（`writeb(readb(UTMI+0x0*2) | (BIT7|BIT6|BIT1), UTMI+0x0*2)`）。

**上游化的做法**：`ehci.h` 加 1 个 `split_regs:1` 位 + `ehci_split_reg()`；`ehci-platform.c` 认
`split-registers` 属性；`generic-ehci.yaml` 登记该属性与 `mstar,m7642-ehci`。选"属性"而不是
"按 compatible 判 vendor"，因为它描述的是硬件事实（这堆寄存器就是 16 位宽）。
其余 EHCI 核心（`ehci-hcd.c`/`ehci-hub.c`/`ehci-q.c`）**一字未改**，quirk 只体现为
`ehci_cfgflag_reg()`/`ehci_port_status_reg()` 两个访问器调用。

---

## 2. 地址空间：这颗 USB MAC 看不到 CPU 物理地址

**总线（DMA）地址 `B` 对应物理地址 `B + 0x20000000`。**

厂内核铁证：`PERIODICLISTBASE = 0x21049000`，那页内容是文本/垃圾；
而 **PA `0x41049000`**（= 寄存器值 + `0x20000000`）是一整页 `21047382`（QH 指针）⟹ 帧表在那儿。

把物理地址写进寄存器 ⟹ 控制器去窗口外找描述符，**且不报任何错**（不高位、不 HSE）
⟹ "qTD 永远 Active、调度引擎毫无动静"。

**修法**：DTS 给 EHCI 节点加一层带 `dma-ranges` 的 simple-bus（见 [02](02-wifi-mt76.md) §1），
**`dma-ranges` 必须挂父节点** —— `of_dma_configure()` 从 `__of_get_dma_parent(dev->of_node)` 开始找，
**设备节点自己身上的 `dma-ranges` 会被静默忽略**。
实测：挂在设备节点上时描述符 dma 地址 = 物理地址（QH 在 PA `0x00c00000`），
控制器去 bus `0x00c00000` = PA `0x20c00000` 读到全 0，qTD 永远不执行（`-110`）；
改成 `usb-dma-window` 后 `bus_dma_limit=0x7fffffff`，立刻枚举。

**配套三件（缺一不可）**：

1. 关掉厂方 `BUS_PA_PATCH`（查表式换算，与 `dma-ranges` 重复，表外地址直接 `BUG()`）。
2. URB 数据走**低地址 local-mem 池** `usb_hcd_setup_local_mem(hcd, 0x23400000, 0x03400000, 4M)`
   —— 第三个参数是**总线地址**。高位 DRAM 缓冲会被 SWIOTLB 反弹，而**反弹区不跟随
   `dma-ranges`**，收包读回全 0（症状：`device descriptor read, error -71`）。
3. 按 **DT 节点名**匹配端口（挂 simple-bus 下后 `dev->name` 变成 `usb-dma-window:Mstar-ehci-3`）。

**排查顺序（可复用的判据链）**：

| 现象 | 结论 |
|---|---|
| qTD `Active` 一直在、`USBSTS` 无错、门铃 `IAA` 秒回 | 引擎会走 QH，但取不到/不执行 qTD |
| 手搓 async head（保留页）+ 清 cache → `IAA` 出现；不清则没有 | 描述符必须真正落到 DRAM |
| 非缓存视角读回（`dcache_inval_poc` 后读） | 描述符相干、qTD 确实 Active ⟹ 不是 cache 问题 |
| 换 `dma-ranges` → 立刻出现真实错误 `-71` | 地址空间对了，传输真的开始了 |
| `-71` 来自 `get_bMaxPacketSize0` 的 `-EPROTO` | 收到的描述符内容是错的（全 0） |
| 打印 URB 缓冲 `PA 0x1_803e3040`、`dma 0x59a00800` | 高位缓冲走了 SWIOTLB 反弹 |
| 加低地址 local-mem 池（bus 基址 `0x03400000`） | **枚举成功** |

---

## 3. 中断：根因在 MStar legacy INTC，不在 GIC

| 事实 | 值 |
|---|---|
| GIC 侧 | SPI 36，本内核 virq 13（sparse 动态分配，`hwirq=68` 已核对）；`GICD: hwirq 68 en=1 pend=0 act=0` ⟹ **线没被拉起，不是没使能** |
| 真根因 | **MStar legacy INTC（RIU，PA `0x1f203200`）每个源的屏蔽位默认全 1，GIC 层的 unmask 到不了它** |
| 具体位置 | SPI 36 → 寄存器 `0x1f2032d8`（= `0x34 + n/16`）的 **bit 4**（= `n%16`），**1 = 屏蔽** |
| 厂方活体值 | `0xffe9`（bit4 = 0） |
| 修法 | 清掉那一位；不清则 `pend=0` 永远 |

厂方 `/proc/interrupts` 对照：`68: 5969 5511 GIC-0 68 Level ehci_hcd:usb3` ⟹ SPI 36 没写错。
清掉后 **2 ms 轮询已删除，枚举全程中断驱动**。

⚠️ **`ENABLE_IRQ_REMAP` 那套不能照抄**：厂方 `E_IRQEXPL_UHC2P2`(228) 不是 Linux virq，
DT 给的是 SPI 36 ⟹ `request interrupt 228 failed`。以 DT 优先，仅解析失败才回退。

**没做完的**：`mstar,m7642-intc` irqchip 驱动。做完之后 glue 里那句写寄存器可以删掉，
且这颗 SoC 上所有外设（IR / eMMC / CEC…）的中断都会一起活过来。
参考实现：厂方 `chip_irq.c` 的 `chip_irq_unmask()`。

---

## 4. PHY：厂方怎么做，我们的移植怎么做

### 4.1 厂方序列（`Titania3_series_start_ehc()`，`ehci-mstar.c:282`，由 `ehci_mstar_hw_init()` @667 调）

**结论：能直接搬。** 设备上的机器码与 m7322 源码**同构**，两个特征值逐字命中：

| 源码 | 机器码 |
|---|---|
| `writew(0x2084, UTMI+0x2*2)` | `movz w1, #0x2084` / `strh w1, [x19, #0x4]` |
| `writew(0x8051, UTMI+0x20*2)` | `movn w1, #0x7fae`（= 0xFFFF8051）/ `strh w1, [x19, #0x40]` |

逐条对照（偏移全部按 `*2` 出现在指令里）：

| 源码动作 | 反汇编 |
|---|---|
| `UTMI+0x2*2 ← 0x2084`（TESTPKG 分支） | `0x37c0 movz w1,#0x2084` + `strh [x19,#0x4]` |
| `UTMI+0x20*2 ← 0x8051` | `0x37d0 movn w1,#0x7fae` + `strh [x19,#0x40]` |
| `UTMI+0x0 \| BIT7\|BIT6\|BIT1` | `0x37ec movn w0,#0x3d`；`orr`；`strb [x19]` |
| `UTMI+0x52*2 \| 0x3F` | `0x37fc add x26,x19,#0xa4`；`0x380c orr #0x3f` |
| `USBC ← \| (BIT1\|BIT3)` | `0x3824 movz w0,#0xa`；`strb [x27]` |
| `USBC ← (& ~BIT1) \| BIT5`（释放 UHC reset + 打开 XIU） | `0x3840 movn w0,#0x22`；`and`；`orr #0x20` |
| `UHC+0x40*2` VBUS | `0x3854 add x24,x23,#0x80` |
| `UTMI+0x2a*2` squelch | `0x38c0 add x0,x19,#0x54` |
| `UTMI+0x3c*2` CA_START/CA_END | `0x38cc add x20,x19,#0x78`（含 `#0xfff0` 掩码） |
| `UTMI+0x22*2` UPLL | `0x3d98 add x3,x27,#0x44`，**语义不同** |

### 4.2 唯一的实质差异：UPLL

m7322 源码：

```c
reg_t = readw(UTMI+0x22*2);
if ((reg_t & 0x10e0) != 0x10e0) writew(0x10e0, UTMI+0x22*2);
reg_t = readw(UTMI+0x24*2);
if (reg_t != 0x1) writew(0x1, UTMI+0x24*2);
```

m7642 机器码里**没有** `movz #0x10e0`、也没有对 `UTMI+0x48` 写 1；对 `UTMI+0x44` 做的是
**字节级读改写、只置 bit0**：

```
0x3d98  add  x3, x27, #0x44
0x3d9c  ldrb w1, [x3]
0x3da8  orr  w1, w1, #0x1
0x3dac  strb w1, [x3]
```

⟹ **这一段按 m7642 写，其余照抄。**

### 4.3 哪些 `#ifdef` / flag 分支真的会执行

`ehci_mstar_hw_init()` 的 `flag` 从 0 开始，只可能被两个宏置位：

| 端口 | `_USB_UTMI_DPDM_SWAP_Px` | `_USB_ENABLE_OTG_Px` | flag |
|---|---|---|---|
| 1（usb2） | 0 | 已定义 | `EHCFLAG_ENABLE_OTG` = 0x8 |
| 2（usb1） | 0 | 未定义 | 0 |
| 3（usb3, MT7663） | — | 未定义 | 0 |
| 4（usb4） | — | 未定义 | 0 |

`EHCFLAG_TESTPKG` / `EHCFLAG_DOUBLE_DATARATE` / `EHCFLAG_DPDM_SWAP` 的具名常量**没有任何地方置位**
⟹ 那三段是死代码。**现场证据**：端口 3 的 `0x1f202904` 读 `00 a0 00 00`（reg 0x02 = `0xa000`），
TESTPKG 会写 `0x2084` ⟹ 确实没执行。
⚠️ 早期"TESTPKG 已确认执行"的结论**是错的**，错在把"编进了二进制"当成"会执行"。

**四个 PHY 参数取编译期默认值**（活体 DT 的 `Mstar-ehci-N` 节点一个属性都没有，
`of_property_read_u8()` 全部失败）：

| 参数 | 值 | 来源 |
|---|---|---|
| squelch | `0x02` | `UTMI_DISCON_LEVEL_2A & 0x0f`，即 `(0x60\|0x02) & 0x0f` |
| disconnect | `0x60` | `UTMI_DISCON_LEVEL_2A & 0xf0` |
| chirp | `0x80` | `UTMI_CHIRP_DCT_LEVEL_42 & 0xf0` |
| eye[0..3] | `10 02 00 81` | `UTMI_EYE_SETTING_2C..2F`（前六个变体全 `#if 0`） |

⚠️ squelch = `0x02` ≠ 0 ⟹ `if (u_param->squelch)` 成立 ⟹ 那次 `UTMI+0x54` 写入确实发生。
厂方活体 `UTMI+0x2a` 回读 `0x6e`（disconnect `0x60` | squelch `0x0e`）—— 施工时曾把 squelch
对齐到 `0x0e`，但**这不是枚举成功的关键**（见 §4.5）。

### 4.4 我们写出来的 PHY 驱动

`drivers/phy/mstar/phy-mstar-usb.c`（约 310 行 / 提交里 580 行含 binding）：

```c
static void __iomem *reg16(void __iomem *base, unsigned int reg)    { return base + reg * 2; }
static void __iomem *reg16_hi(void __iomem *base, unsigned int reg) { return base + reg * 2 - 1; }
```

顺序完全照 `Titania3_series_start_ehc()`：置端接覆盖 → UPLL → 释放 UHC reset → squelch →
CA 校准（带 **100×10 µs 超时**，**没有照抄厂商的死循环**）→ UHC select（OTG 口跳过）→ VBUS →
撤端接覆盖 → UHC MIU 效率 → TX/RX 模拟微调 → 硬件 chirp/disconnect 电平 → eye 参数 → 一串 ECO。

DT：四个 PHY 节点 `phy@1f207500` / `1f207400` / `1f202900` / `1f6e2400`，用
`reg-names = "utmi","usbc","uhc"` 传三个窗口，EHCI 节点各挂 `phys = <&usb_phyN>`。
可覆盖属性：`mstar,squelch`(0x02)、`mstar,disconnect`(0x60)、`mstar,chirp`(0x80)、
`mstar,eye-param`(`10 02 00 81`)、`mstar,otg-port`（有则跳过 UHC select）。

⚠️ **`uhc` 窗口就是 EHCI 自己的寄存器文件**，两个节点地址重叠 ⟹ 驱动必须用 `devm_ioremap()`
而不是 `devm_platform_ioremap_resource_byname()`（后者 `request_mem_region` 独占，直接 `-EBUSY`）。

**厂方上电序列里唯一的死循环**：`while (CA_END == 0);`。改成 100 ms 限时并允许中止之后，
`usm4` 的"挂"（+242 s / +241 s、报告页没写）消失 ⟹ **挂点就是它，不是硬件**。

### 4.5 做掉的 A/B（都在真机上跑过）

| 问题 | 实验 | 结果 | 处置 |
|---|---|---|---|
| 128 字节 qTD/QH 对齐是否必需 | `ehci-mem.c` 对齐改回 32（`ab32`） | **仍能枚举**（`0e8d:7663`） | 保留 128（厂方如此、注释写明本芯片按 128 字节行取/回写），但"枚举不需要它"记在此；真实流量下是否必需**仍未验** |
| 端口复位前唤醒 PHY 是否必需 | 去掉 `hub_control` 里的 `phy_power_on()`（`abphy`） | **仍以 high-speed 枚举** | 我们从不给 PHY 断电 ⟹ 那次唤醒本来是空操作；改成 probe 里 `phy_init` 后调一次 `phy_power_on()`，删掉 `hub_control` 覆写（少 15 行 + 一处 hack） |
| PHY 序列里的 `pr_info` 噪声 | 9 处 → 2 处（`clean1`） | 枚举不受影响 | 已删 |

**当初让 HS 真正通的那一步**（`usm15`）：照厂方 `core/hub.c` 补丁，
在 `hub_port_reset()` 复位前调 `usb_power_saving_enable(hcd, false)`
⟹ `new high-speed USB device`、`bmcs=0x508`。qTD 对齐 128（`usm16`）与 chirp 补全（`usm21`）
都没改变 `-110`。

---

## 5. 五个真错误（一次一轮，每轮都有 dmesg 作证）

| 轮 | 镜像 | 现象 | 根因 |
|---|---|---|---|
| 1 | `usm5` | `CA_END never set ca=0x0000`、所有窗口读 0 | 端口 3 用的是 **m7322** 的基址（`0x227200` 等），m7642 应为 `pm+0x22600/0x22900/0x22400/0x22000` |
| 2 | `usm6` | 窗口值正确（`10 100 1 0`）、CA iters=0，但 `request interrupt 228 failed` | `ENABLE_IRQ_REMAP` 的 228 不是 Linux virq；DT 给的是 SPI 36 |
| 3 | `usm7` | `usb_add_hcd -> 0`、`1 port detected`、**没有设备** | 操作寄存器布局非标准：`PORTSC` 在 `caps+0x20`，标准 0x44 读到常量 `0x20` |
| 4 | `usm9` | `PORTSC ccs=1 pe=1`，仍无设备 | 同上 |
| 5 | `usm10/12` | `new full-speed USB device number 2` 后无下文 | 端口速度在 `bmcs` bit10:9，代码读 `PORTSC` bit27:26（恒 0）⟹ 误报 full speed |

---

## 6. 上游化结果与验收

**6 个提交约 1200 行**（其中 470 行是逐字保留的厂方 PHY 时序），替代旧的 22645 行：

| # | 提交 | 量 |
|---|---|---|
| 1 | `usb: ehci: support the MStar UHC operational register map` | ~90 行 |
| 2 | `usb: ehci: use 128-byte descriptor alignment on the MStar UHC` | 6 行 |
| 3 | `phy: mstar: add the m7642 USB2 UTMI PHY driver` | ~580 行 |
| 4 | `usb: host: add the MStar m7642 EHCI glue` | ~215 行 |
| 5 | `arm64: dts: mstar: describe the USB port the WiFi module sits on` | ~60 行 |
| 6 | `arm64: m7642: dmesg beacon`（**仅 bring-up，不上游**） | 70 行 |

**验收判据**（全部满足）：

```sh
git grep -inE "mstar|m7642" -- drivers/usb/core drivers/usb/host/ehci-hcd.c \
                              drivers/usb/host/ehci-q.c drivers/usb/host/ehci-hub.c
# → 零命中
git grep -n MP_USB_MSTAR | wc -l   # → 0，符号本身也已不存在
```

行为不变：`bl2`/`up7` 判据成立（`0e8d:7663`、`device descriptor read` 无错）。

```
[0.619] ehci-mstar 1f022600.usb: USB 2.0 started, EHCI 1.00
[0.687] hub 1-0:1.0: 1 port detected
[2.399] usb 1-1: new high-speed USB device number 2 using ehci-mstar
[2.547] usb 1-1: New USB device found, idVendor=0e8d, idProduct=7663, bcdDevice= 1.00
[2.565] usb 1-1: Product: Wireless_Device   Manufacturer: MediaTek Inc.
```

**残留的已知"不干净"处**（都写在代码注释里）：① `ehci-mstar.c` 直接清顶层 INTC 屏蔽位
（正解是写 irqchip 驱动）；② 4 MiB local-mem 池曾经是板级常量 —— **已改为 DT**：
板级 DTS 用 `memory-region = <&usb_dma_pool>`，驱动用 `of_reserved_mem_lookup()` 取物理基址、
`dma_map_resource()` 走 `dma-ranges` 得总线地址，再交给 `usb_hcd_setup_local_mem()`
（实测 `dtpool` 仍枚举成功）。

---

## 7. DT 侧的原始状态（为什么"以前根本看不见设备"）

厂内核的 DT 节点**只有 `compatible`，没有 `reg`、没有 `interrupts`**：

```
Mstar-ehci-3 { compatible = "Mstar-ehci-3"; };
```

⟹ 厂内核里 `irq_of_parse_and_map()` 拿不到东西，全靠
`strncmp(dev->name, "Mstar-ehci-3")` 分支赋基址和 irq（中断号写死在
`MSTAR_EHCx_IRQ` 宏里，`ENABLE_IRQ_REMAP` 打开）。主线要改成 DT 驱动，就得补 `reg` + `interrupts`
—— 这反而是好事。

---

## 8. 方法论（抓寄存器/机器码的手段）

`/proc/kallsyms` 在这台机器上**全是 0**（`kptr_restrict=2`，root 也一样），所以走内核内解析：

1. `probeG.ko sym=<name> len=<n>` → 用 `kallsyms_lookup_name()` 拿活体地址、dump 机器码；
2. 本地 `aarch64-linux-objdump -D -b binary -m aarch64 -M no-aliases --adjust-vma=<真实地址>`；
3. 在 probe 里找 `str x?,[x21,#560/568/576/584]` 四连写 → 结构体字段 = utmi/ehc/usbc/bc，
   常量就是四路基址；`movz w23,#0x27/#0x41/#0x44/#0x5e` 证实硬编码 irq 39/65/68/94；
4. 回读硬件验证（只看已确认的小窗口，不扫）。

**技巧**：抓到机器码后先用**源码里的特征立即数**去 grep 反汇编（`0x2084`、`0x8051`、`0x10e0`、
`0xfff0` 这种不像位掩码的裸值）。命中一两个就足以判定"这版代码和源码是不是同一支"；
**命中为 0 的地方往往就是两代芯片真正的差异点**。

`rw32.sh <addr> <len>` 是厂内核活体读窗口的现成工具（`probeRW op=r32`，自动 adb 重连）。
⚠️ `probeRW` 逐字节读对 RIU **不可靠**，用 `r32`；`rung.sh` 结尾 `cat | head -80` 会截断 dump。

**血的代价（规则）**：曾按 `0x100` 步长扫 `0xFD200000 + 0..0x40000` 找 EHCI 签名 ——
**设备当场重启**。USB 块里有未实现空洞，读到会 external abort，arm64 直接 panic。
⟹ **不要在 MMIO 空间盲扫**，只读已确认的小窗口，一次一个。
