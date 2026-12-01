# USB 栈上游化结果（USB-UPSTREAM）

> **⚠ 跑镜像的入口变了（2026-12-01 20:0x）**：现在用 `tools/host/boot-file.sh <tag>` 从
> `/boot/our.img` 启动（[RULES.md](RULES.md) §1）。本文里"把镜像弄上板"的步骤属于**旧做法**
> （刷 recovery 槽 + BCB），已统一存档在 [OLD-recovery-slot.md](static/OLD-recovery-slot.md)；
> 本文其余内容（原理 / 判据 / 当轮记录）不受影响。


> 对应 [UPSTREAM-PLAN.md](UPSTREAM-PLAN.md) 的执行结果。2026-11-26 22:5x 定稿。
> 分支：`~/coding/m7642-build/kernel/linux-git` 的 **`m7642-usb-upstream`**（base `m7642-7.3.5`）。
> 旧的整体移植分支 `m7642-usb-mstar`（2.2 万行）保留在 tag `vstack-20261126`，仅作参照与回退。

## 一、结论

**MT7663 在"上游形态"的栈上枚举成功，且是中断驱动（没有轮询）。3/3 复现。**

```
[0.619] ehci-mstar 1f022600.usb: USB 2.0 started, EHCI 1.00
[0.687] hub 1-0:1.0: 1 port detected
[2.399] usb 1-1: new high-speed USB device number 2 using ehci-mstar
[2.547] usb 1-1: New USB device found, idVendor=0e8d, idProduct=7663, bcdDevice= 1.00
[2.557] usb 1-1: New USB device strings: Mfr=5, Product=6, SerialNumber=7
[2.565] usb 1-1: Product: Wireless_Device   Manufacturer: MediaTek Inc.
```

判据与 `BASELINES.md` 的 bl2 完全相同（`0e8d:7663`、`device descriptor read` 无错）。

代码规模：**6 个提交、约 1200 行新增**（其中 470 行是逐字保留的厂方 PHY 时序），
替代了旧分支的 22645 行。核心文件里的 SoC 分支只剩引擎需要的那一处寄存器布局访问器。

## 二、提交（每个都能单独过审）

| # | 提交 | 内容 | 量 |
|---|---|---|---|
| 1 | `usb: ehci: support the MStar UHC operational register map` | `ehci.h` 加 `mstar_uhc` 标志 + `ehci_cfgflag_reg()`/`ehci_port_status_reg()`/bmcs 速度解码；`ehci-hcd/hub/dbg/timer.c` 的调用点改为访问器 | ~90 行 |
| 2 | `usb: ehci: use 128-byte descriptor alignment on the MStar UHC` | `ehci-mem.c` 的 dma_pool 对齐 | 6 行 |
| 3 | `phy: mstar: add the m7642 USB2 UTMI PHY driver` | PHY 驱动（`phy_ops`：init/power_on/power_off/exit）+ 厂方时序（已去掉调试 pr_info）+ binding | ~580 行 |
| 4 | `usb: host: add the MStar m7642 EHCI glue` | glue：取资源 → `phy_init`/`phy_power_on` → DT `memory-region` 的 URB 池（`dma_map_resource` 换算总线地址）→ `usb_add_hcd`；顶层中断屏蔽位 | ~215 行 |
| 5 | `arm64: dts: mstar: describe the USB port the WiFi module sits on` | dtsi（`usb-dma-window` + ehci3 + phy3）+ 板级 DTS（4 MiB DMA 池） | ~60 行 |
| 6 | `arm64: m7642: dmesg beacon` | **仅 bring-up，不上游**：`/init` 之前的挂死可读 | 70 行 |

第 6 条是本地脚手架；前 5 条是候选上游系列。

## 三、本轮新测到的事实（都活着读过，不是抄源码）

| 事实 | 值 / 证据 |
|---|---|
| 端口 3 的四个窗口 | UHC `0x1f022600`、UTMI `0x1f022900`、USBC `0x1f022400`、BC `0x1f022000`。**`0x1f222600` 不是 EHCI**（同一访问器下 offset 0 读到 `0x00000000`/`0x00009680`，没有 `0x01000010`） |
| 寄存器布局 | 16 位成对：逻辑偏移 N 的低半字在字节 `2N`、高半字在 `2N+4`；`CAPLENGTH=0x10`；`CONFIGFLAG` 在 `regs+0x1c`、`PORTSC` 在 `regs+0x20`（规范 0x40/0x44）；`bmcs` 在 `regs+0x30` |
| 端口速度 | PORTSC bit27:26 恒 0（连上设备也是 0）；真值在 `bmcs` bit10:9，`bmcs=0x508` → high speed |
| **`dma-ranges` 必须挂在父节点** | `of_dma_configure()` 从 `__of_get_dma_parent(dev->of_node)` 开始找，**设备节点自己身上的 `dma-ranges` 会被静默忽略**。实测：挂在设备节点上时描述符 dma 地址 = 物理地址（QH 在 PA `0x00c00000`），控制器去 bus `0x00c00000` = PA `0x20c00000` 读到全 0，qTD 永远不执行（`-110`）。改成 `usb-dma-window`（simple-bus + `dma-ranges`）后 `bus_dma_limit=0x7fffffff`，QH 落在 bus `0x00c00000`，立刻枚举 |
| **中断根因** | MStar legacy INTC（RIU，PA `0x1f203200`）每个源的屏蔽位默认全 1，**GIC 层的 unmask 到不了它**。SPI 36 → 寄存器 `0x1f2032d8`（`0x34 + n/16`）的 bit 4（`n%16`），1 = 屏蔽。厂方活体值 `0xffe9`（bit4 = 0）。清掉后 GIC 立刻来中断；不清则 `pend=0` 永远 |
| PHY 时序 | 与厂方同源；CA 回读 `UTMI+0x78 = 0x7192`（与厂方活体值一致）；`UTMI+0x2a = 0x6e`（disconnect 0x60 | squelch 0x0e） |

对照：这些数值都来自 `artifacts/usb/factory-*.txt` 与本轮 probeRW 的活体读数。

## 四、验收判据（UPSTREAM-PLAN 第三节）

```sh
git grep -inE "mstar|m7642" -- drivers/usb/core drivers/usb/host/ehci-hcd.c \
                              drivers/usb/host/ehci-q.c drivers/usb/host/ehci-hub.c
```

- 结果：**全部零命中**（`drivers/usb/core/` 的 `hub.c`/`hcd.c`/`urb.c`/`message.c` 一字未改，
  `ehci-hcd.c`/`ehci-hub.c`/`ehci-q.c` 里连 "mstar" 字样都没有：quirk 只体现为
  `ehci_cfgflag_reg()`/`ehci_port_status_reg()` 两个访问器调用，定义在 `ehci.h`）
- `git grep -n MP_USB_MSTAR | wc -l` = **0**
- `CONFIG_MP_USB_MSTAR`：符号本身已不存在
- 行为不变：**bl2 判据成立**（见上）

残留的已知"不干净"处（都写在代码注释里）：
1. `ehci-mstar.c` 里直接清顶层 INTC 屏蔽位（正解是给这颗 INTC 写 irqchip 驱动）；
2. 4 MiB local-mem 池的地址是板级常量（应当由 DT 描述并按 phandle 取）。

## 五、这一轮做掉的 A/B（都在真机上跑过）

| 问题 | 实验 | 结果 | 处置 |
|---|---|---|---|
| 128 字节 qTD/QH 对齐是否必需 | 把 `ehci-mem.c` 的对齐改回 32（`ab32`） | **仍能枚举**（`0e8d:7663`） | 保留（厂方就是这么设的、且注释写明是本芯片按 128 字节行取/回写），但把"枚举不需要它"记在这里，等 WiFi 真跑起来再复核 |
| 端口复位前唤醒 PHY 是否必需 | 去掉 `hub_control` 里的 `phy_power_on()`（`abphy`） | **仍以 high-speed 枚举** | 我们从不给 PHY 断电，所以那次"唤醒"本来就是空操作。改成 probe 里 `phy_init` 之后调一次 `phy_power_on()`，删掉 `hub_control` 覆写（少 15 行 + 一处 hack） |
| PHY 时序里的 `pr_info` 噪声 | 逐条删除（9 处 → 2 处） | 枚举不受影响（`clean1`） | 已删除并折进 PHY 提交 |

对应镜像：`ab32` / `abphy` / `clean1`（见 `BASELINES.md` 的说明与 `probes/configs/`）。

## 六、还没做的

1. **`mstar,m7642-intc` irqchip 驱动**。做完之后 glue 里那句写寄存器可以删掉，且这颗 SoC 上
   所有外设（IR/eMMC/CEC…）的中断都会一起活过来。参考实现：厂方 `chip_irq.c` 的
   `chip_irq_unmask()`（`kernel-lab/.../hal/m7322/cpu/arm64/`）。
2. **A/B 复核**：三项都已在第五节做掉；唯一还挂着的是"128 字节对齐是否在真实
   USB 流量（WiFi）下必需"——等 WiFi 跑起来才能验。
3. ~~local-mem 池改为 DT 描述~~：**已做**。板级 DTS 用 `memory-region = <&usb_dma_pool>`，
   驱动用 `of_reserved_mem_lookup()` 取物理基址、`dma_map_resource()` 走 dma-ranges 得到总线地址，
   再交给 `usb_hcd_setup_local_mem()`。驱动里不再有板级常量（实测 `dtpool` 仍枚举成功）。
4. 中断极性/复位后补写（厂方提醒 "reset UHC reinit UART interupt to active low"）——本轮没遇到，
   但移植 suspend/resume 时会需要。
5. **WiFi 本体**（`mt7615`/`MT7663U` + 固件 + `wpa_supplicant`），见 [USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md)
   第五节；USB 侧现在已不再是瓶颈。

## 七、工具（本轮新增）

| 工具 | 用途 |
|---|---|
| `~/coding/m7642-build/diag/rw32.sh <addr> <len>` | 厂内核活体读窗口（probeRW `op=r32`，自动 adb 重连）。本轮所有寄存器事实都是它读出来的 |
| `tools/host/run-image.sh <tag>` | 不变；本轮 = `up1`（上游形态）与 `wu1`（+ WiFi 配置） |
