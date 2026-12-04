# 上游化计划（UPSTREAM-PLAN）

> **2026-11-27 05:3x 状态**：本计划已执行完毕（三项收尾里的 A/B 与 DT 池都做了，只剩
> "128 字节对齐在真实 USB 流量下是否必需"这一条要等 WiFi 跑通才能验），结果见
> **[USB-UPSTREAM.md](USB-UPSTREAM.md)**。要点：
> - 分支 `m7642-usb-upstream`（base `m7642-7.3.5`），6 个提交 ~1200 行；
> - `CONFIG_MP_USB_MSTAR` 消失，`drivers/usb/core/` 零改动，`ehci-q.c` 零改动；
> - `drivers/usb/host/ehci-mstar.c` 是 ~230 行的小 glue（对照 `ehci-brcm.c`）；
> - PHY 时序进 `phy-mstar-m7642-usb2.c`（`phy_ops`），DT 走 binding；
> - **bl2 判据成立且是中断驱动**（2 ms 轮询已删除），3/3 复现。
>
> 下面保留原计划文本，作为"当初怎么想的"的记录；第 3、4 条（验收判据/commit 模板）已按其执行。

> 目的：把 `m7642-usb-mstar` 分支上的移植成果，**重写成上游能接受的最小形态**。
> 原则：上游只收「运行时能判定 + 最小代码 + binding 文档」，**不收 per-board 编译开关**
> （所以 `CONFIG_MP_USB_MSTAR` 必须消失）。
>
> 现状：能枚举 MT7663（见 `BASELINES.md` bl2），但代码是「整体移植厂方驱动」，核心文件里
> 现在还有若干 SoC 分支——那些都是债。

## 一、三类东西，三种去处

### ① 纯数据 → 设备树（零代码，最值钱）

| 实测事实 | 上游机制 | 现状 |
|---|---|---|
| **bus 地址 = PA − 0x20000000** | `dma-ranges` | ✅ 已按上游方式做（simple-bus + dma-ranges） |
| 16 位寄存器 / 2× 偏移 | `ehci-platform` 的 **`split-registers`** | ✅ 上游已有此属性（先例） |
| 端口号 / IRQ(SPI 36) / 时钟 / 复位 | `interrupts` / `clocks` / `resets` | DT 已写 |
| UTMI 模拟参数（squelch `0x0e`、chirp `0x80`、eye `10 02 00 81`、disconnect `0x60`） | DT 属性 `mstar,utmi-*` + `device_property_read_u8()` | 厂方驱动已按 `utmi,*` 读，只差改名+进 binding |
| 端口 3 基址 `0x1f022600/0x1f022900/0x1f022400/0x1f022000` | glue 里的具名常量或 DT `reg` | 已在头文件 |

### ② 需要重写的代码

| 现在的东西 | 上游形态 | 目标文件 |
|---|---|---|
| 整体移植的 `ehci-mstar.c`（1300+ 行） | **小 glue**（几十行），参照 `ehci-brcm.c` / `ehci-exynos.c`（同目录有 17 个兄弟） | `drivers/usb/host/ehci-mstar.c` + Kconfig/Makefile |
| `include/linux/usb/ehci_def.h` 的 `#if MP_USB_MSTAR` 分支（PORTSC 在 `caps+0x20`、`bmcs` 在 0x30） | **私有 struct + accessor** 放 glue 里；或给核心加 `hcd->*` quirk 标志 | 核心公共 struct 不动 |
| PHY 上电 414 行 + 省电时序（现在改在 `core/hub.c`／`ehci-mstar.c`） | `struct phy_ops{.init/.power_on/.power_off/.set_mode}` | `drivers/phy/mstar/phy-mstar-m7642-usb2.c`（已有一版可改）+ binding |
| `BUS2PA/PA2BUS` 查表（`BUS_PA_PATCH`） | **不上游**，被 `dma-ranges` 取代 | 已关 |
| `CONFIG_MP_USB_MSTAR` | **必须消失**，改成 `compatible` 运行时匹配 | — |
| 端口按名字匹配（`Mstar-ehci-3`） | `compatible` + DT 节点 | — |

### ③ 明确不上游（本地脚手架，留在本仓库）

`arch/arm64/kernel/m7642-logdump.c`（dmesg 信标）、卡死看门狗、2 ms 轮询 `ehci_irq`、
`m7642-restart.c`、`m7642-dtb.S`、`drivers/usb/core/hcd.c` 的 `m7642_sync_urb()`、
`ehci-q.c` 的手工 cache clean/inval、低地址 local-mem 池。

> 这些是「设备不自洽」的症状而不是特性。真要上游，必须先用**标准机制**表达：
> `dma-ranges`（地址）、`dma-coherent`（一致性）、PHY 时序（上电），
> 而不是在核心文件里加 SoC 分支。

## 二、提交顺序（每条都能单独过审）

1. `Documentation/devicetree/bindings/usb/mstar,m7642-ehci.yaml`
2. `Documentation/devicetree/bindings/phy/mstar,m7642-usb2-phy.yaml`
   + `drivers/phy/mstar/phy-mstar-m7642-usb2.c`（+ Kconfig/Makefile）
3. `drivers/usb/host/ehci-mstar.c`（+ Kconfig/Makefile）——只做「取资源 → phy_init/power_on → usb_add_hcd」
4. 板级 DT：`arch/arm64/boot/dts/mstar/m7642.dtsi` + `m7642-tcl-65s535d.dts`（`dma-ranges`/`phys`/`interrupts`）
5. 若必须动核心：**一个 quirk 一条 commit**，message 里放实测证据

## 三、验收判据（"准备提交"长什么样）

```sh
git grep -inE "mstar|m7642" -- drivers/usb/core drivers/usb/host/ehci-hcd.c \
                              drivers/usb/host/ehci-q.c drivers/usb/host/ehci-hub.c
```
- 结果只应剩 Kconfig/Makefile 的那几行；
- `drivers/usb/core/hub.c`、`drivers/usb/core/hcd.c` 零改动；
- 每个 quirk 都能用一句"实测到某个寄存器值"解释；
- 行为不变：**bl2 的判据（MT7663 枚举）仍然成立**，且用上游形态重建后能跑。

## 四、每个上游 commit 该写什么（模板）

```
usb: ehci-mstar: <一句话结论>

<为什么会错/为什么必须这么写，2-4 句>

Measured on TCL 65S535D (m7642), factory kernel + our kernel:
  * <寄存器/地址> = <值>  → <含义>
  * <对照> = <值>         → <排除的可能>

Signed-off-by: ...
```

素材来源：`Documentation/mstar/m7642/USB-WIFI-HANDOFF.md`、`confirmed-facts.md`、
`artifacts/usb/factory-*.txt`、`artifacts/disasm/*`。**这些不上游**，但每条 commit 的关键数值都来自这里。
