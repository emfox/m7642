# USB 移植逐轮日志（历史）

> **⚠ 跑镜像的入口变了（2026-12-01 20:0x）**：现在用 `tools/host/boot-file.sh <tag>` 从
> `/boot/our.img` 启动（[RULES.md](RULES.md) §1）。本文里"把镜像弄上板"的步骤属于**旧做法**
> （刷 recovery 槽 + BCB），已统一存档在 [OLD-recovery-slot.md](static/OLD-recovery-slot.md)；
> 本文其余内容（原理 / 判据 / 当轮记录）不受影响。


> ⚠ **本文件是逐轮历史，结论以 [USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md) 为准。**
> 下列中间结论**已被实测否定，不要采用**：
> - "布局是扁平 32 位、`split-registers` 是错的" ⟹ 已被下一轮数据否证：**分裂式正确**；
> - "probeRW 字节读不可信导致结论无效" ⟹ 已用 `op=r32` 复测，两种读法结果一致，问题在地址/状态；
> - "时钟被 `clk_disable_unused` 关掉" ⟹ `clk_ignore_unused` 打开后 `caps` 仍为 0，且 `clkgen` 两内核逐字节相同；
> - "厂内核里读不到 = 地址错" ⟹ 后期证明 `0x1f222600` 就是正确的 port 3 窗口。
> 已修正的关键事实（以 HANDOFF 为准）：`Mstar-ehci-3` 拥有 7663；`mstar_pm_base = 0xffffff800a000000`；
> port 3 = `0x1f222600`；`ehci_reset()` 与主线相同；`MP_USB_MSTAR` 未启用曾使厂方代码整段被编译掉。

# USB / EHCI / PHY 移植：实测阶梯（2026-11-26 11:53–12:10）

> 全部在新基线上做：`linux-735-base` + `tools/host/build-image.sh` / `run-image.sh`。
> 每级一次上机，判定靠读回报告页 + dmesg（挂住则 = 不回来，无日志）。

## 阶梯与结果

| 镜像 | 变量（只改一个） | 结果 | 关键证据 |
|---|---|---|---|
| `base0` | 未加 USB | RAN | dmesg 11971 B |
| `usba` | `USB_SUPPORT`+`USB_EHCI_HCD_PLATFORM`+`PHY_MSTAR_M7642_USB2` 编入，`ehci3` disabled，序列关 | **RAN** | `usbcore: registered new interface driver hub`；PHY 驱动 probe 无输出（未仪表前） |
| `usbb` | `ehci3` = okay（PHY 仍关序列） | **RAN** | `ehci-platform 1f202600.usb: error -16: can't request region for resource [mem 0x1f202600-0x1f2027ff]` |
| `usbc` | 修掉 `-EBUSY`（`uhc` 改为 `devm_ioremap`），EHCI 真的去碰控制器 | **挂**（+123 s，报告页非 M764） | — |
| `usbd` | **只**在 probe 里跑厂方 PHY 序列，`ehci3` disabled | **挂**（+223 s） | — |

`d2713cdb`（usbd）、`01fb367f`（usbc）、`88e275d9`（usbb）、`6e96d34e`（usba）。

## 两条确定的根因

1. **`uhc` 窗口被 PHY 独占** ⟹ `ehci-platform` 探针 `-EBUSY`。
   `m7642.dtsi` 里 `usb_phy3` 的第三个 `reg` 就是 EHCI 自己的寄存器块
   `0x1f202600`，`devm_platform_ioremap_resource_byname("uhc")` 会把它登记成独占资源。
   已改为 `devm_ioremap()`：**只用不占**。
   —— 上一轮"EHCI 不工作/挂住"很大一部分就是这个，而不是 PHY 序列。
2. **挂点在厂方上电序列内部**（`Titania3_series_start_ehc`）。
   `usbc`（碰控制器但 PHY 没上电）也挂，`usbd`（只跑序列、控制器关）也挂 ⟹ 两条路都停在这段
   寄存器序列上。`MIU_select_setting_ehc` 由 `do_miu`（默认 false）挡住，**没有**参与。

## 观测能力的边界（重要）

- 跨越 Android 启动**没有任何 DRAM 区能存活**：实测写 `0x41900000`、`0x23080000` 后正常重启，
  前者被 Android 自己的 ramoops 重写成 `DBGC`，后者被清零。
- 所以"挂住"只能靠**不回来**判（1-bit）。要让挂住也可读，唯一办法是让内核在挂之前
  主动 handover（例如在序列里插里程碑 + `panic()`），下一轮就用这个办法二分。

## 下一轮（已定）

在 `m7642-usb-seq.c` 的 ~95 个寄存器访问之间插里程碑（`MSTAMP()`），用 `-DM7642_MS=<n>`
选择"走到第 n 个里程碑就 panic" ⟹ panic 被 tramp 截住 ⟹ 盒子回来 = 该里程碑到了；
不回来 = 挂在该里程碑之前。二分 8~10 次即可定位到具体寄存器。

---

# 第二轮（2026-11-26 12:5x–13:2x）：序列跑通，卡在端口

## 三处地址错了，不是序列错

用 probeRW 在厂内核活着的时候读寄存器（不是二分 95 次写）定位到：

| 用途 | 我们 DT 里写的 | 实测正确 |
|---|---|---|
| WiFi 那颗 EHCI（`Mstar-ehci-3`, IRQ 68 = SPI 36, 带 `0e8d:7663`） | `0x1f202600` | **`0x1f6e2800`**（`CAPLENGTH=0x10/HCIVERSION=0x0100`，`USBCMD.RUN=1`，`FRINDEX` 在走） |
| 它的 UTMI | `0x1f202900` | **`0x1f6e2400`**（内容与 port0/1 的 UTMI 一致） |
| 它的 USBC | `0x1f202400` | **`0x1f6e2200`**（内容与 port1 的 USBC 一致） |

`usb_phy3` 那份是猜的，已删除；`ehci3` 的 `phys` 指向 `usb_phy4`。

## 结果（image `usbj` `071aecac`）

```
m7642 usb: CA done, polls=0, utmi+0x78=0x7e32      ← 厂方上电序列第一次跑通
phy phy-1f6e2400.phy.0: sequence done
ehci-platform 1f6e2800.usb: USB 2.0 started, EHCI 1.00
hub 1-0:1.0: 1 port detected
```

## 两个"会一直骗人"的构建陷阱（已修进 build-image.sh）

1. `dtbs` 因 `duplicate_node_names` 失败，但 `make` **仍然用旧的 .dtb 编 Image** ⟹ 连续三次上机改的是空气（日志一直是旧的 `1f202900.phy`）。
2. `make ... | tail` 把退出码吞了，失败看起来像成功。
   ⟹ 现在删 `.dtb`+`m7642-dtb.o`、开 `pipefail`、`dtbs` 失败直接中止。

## 还没通的：端口上没有设备

- 根 hub 报 `1 port detected`，但**没有 `usb 1-1: new high-speed USB device … 0e8d:7663`**；`/init` 已加 4 秒延迟再 dump，仍然没有。
- 在厂内核里读 `PORTSC`（reg 0x44）也是 0，而三个候选窗口的 `0x34/0x40/0x54` 值完全相同 ⟹ **怀疑这几个窗口存在地址别名**，`0x1f6e2800` 未必是 WiFi 那一颗的真实寄存器组。
- 下一步（按性价比）：① 在我们的 PHY 驱动 probe 时把 `0x1f6e2800` 前 0x100 字节 dump 进 dmesg，看**初始化前**的 PORTSC/端口号与 HCCPARAMS；② 试 vendor 的 "UHC select enable"（`USBC+0x02*2` bit0）与端口映射位；③ 若确认别名，再用 unbind/bind 与 `FRINDEX` 变化做关联锁定真窗口。

---

# 第三轮（2026-11-26 14:2x–14:5x）：端口定位仍未完成

## 厂方完整逻辑（已照搬进驱动）

```
set_utmi_param(of_node)   chirp=0x80 squelch=0x02 disconnect=0x60 eye=98/02/10/01
ehci_mstar_hw_init()      Titania3_series_start_ehc（414 行原样）
usb_bc_enable(hcd,false)  bc+0xc*2 &= ~0x40 ; bc+0x3*2-1 &= ~0x40 ; utmi+0x1*2-1 &= ~0x40
usb_add_hcd()             到这里 EHCI 核心才第一次读寄存器
```

`bc_base` 只有赋值、从不使用；`_MSTAR_EHC*/COMP_PORT` 在厂方构建里未定义（已排除 companion 路由）。

## 否证的地址（都在真机上验过）

| 地址 | 结果 |
|---|---|
| `0x1f202600` | `caps=0x04210275`，不是 EHCI |
| `0x1f222600`（反汇编解出的 port3） | 厂内核读：`CAPLENGTH=0`；整页 4KB 无 EHCI 特征 |
| `0x1f227200`（厂方源码宏 UHC2） | 全 0；我们内核让 EHCI 核心去读它会挂死 |
| `0x1f220000–0x1f229000` | 4KB×4 扫完，无 EHCI |
| `0x1f230000–0x1f280000` | 64KB×5 扫完，无 EHCI |
| `0x1f210000–0x1f21c000` | 有页会把设备挂死，未扫完 |

## 新事实

- 厂内核 4 个 root hub **全部 `MxCh=1`**（单口控制器），不是"4 口共基址"。`Bus=03` 是唯一有流量/中断的（`Alloc=16us #Int=1`）⟹ 确认 usb3＝WiFi。
- 三个已知 EHCI（`0x1f204800`/`0x1f201a00`/`0x1f6e2800`）在厂内核**和我们内核**里 `PORTSC` 都是 0。
- `/proc/kcore` 未编译，拿不到厂内核内存里的 `hcd->rsrc_start`。

## 下一轮

反汇编要重做：厂方源码有 **port1..port5 五个分支**，子代理只对 4 个名字做了映射，很可能**整体错位一格**。
用硬件已验证的锚点（`ehci-1`→`0x1f204800`、`ehci-4`→`0x1f6e2800`）先定住分支与名字的对应关系，
再取"其 UHC 不属于 {0x204800, 0x201a00, 0x6e2800}"的那个分支——那就是 WiFi 的控制器。

---

# 第四轮（2026-11-26 15:2x）：找到 flakiness，重启判读规则

## 铁一样的事实

- **`Mstar-ehci-3` 就是 WiFi 那颗**：解绑它 → `0e8d:7663` 从 `/sys/bus/usb/devices` 消失；
  重新绑定 → 回来（`/sys/devices/Mstar-ehci-3/usb3/3-1`）。
- 反汇编三重锚定：`ehci-3` = uhc `0x1f222600` / utmi `0x1f222900` / usbc `0x1f222400` /
  bc `0x1f222000` / IRQ 68。
- 厂方上电序列在我们的内核里**能跑完**（里程碑 ms=1..6 都在 +20 s 返回；真实挂住是 +121..132 s，
  两者可区分，所以 panic→交接这条 1-bit 通道可信）。

## ★ 新发现：这条路径是 flaky 的

**同一份镜像**（`usce` `54fb24fb`）：第一次 **挂**（+132 s），第二次 **RAN**（-110 干净失败）。
`usc8` 也是 RAN。⟹ 判读规则必须改：**每个结论至少重复两次**，单次"挂住"不再算证据。

最可能的机制：`clk_disable_unused()`（late_initcall）恰好落在我方 PHY 探测之后、`ehci-platform`
探测之前——

```
[1.069] phy ... phy init (序列跑完)
[1.078] clk: Disabling unused clocks     ← USB 块没有 clk consumer，可能就在这一刻被关掉
[1.091] ehci-platform 1f222600.usb: EHCI Host Controller
[1.5xx] ehci-platform ...: can't setup: -110
```

之前那次 `clk_ignore_unused=true` 的诊断只跑了一次（挂了就作废了）——按新规则它**必须重测 2 次**，
这是下一轮的第一件事。

## 当前可复现的基线（供下一轮对照）

`linux-735-base` + 我们的 phy 驱动（序列on、BC off、MIU on、诊断读回 4 个窗口）→ 大多数时候能启动，
`phy ... caps=0 hcs=0 usbcmd=0x02000001 portsc=0`，`ehci-platform` -110。

## 第五轮（2026-11-26 15:3x–15:4x）：时钟假设被否，flakiness 再次确认

- `clk_ignore_unused` 生效（dmesg 有 `clk: Not disabling unused clocks`）时，`caps` **仍然是 0**
  ⟹ **不是未用时钟被关掉**。
- 同一镜像 `usch` `15fb50eb`：第 1 次 RAN，第 2 次挂（+134 s）⟹ flakiness ≈ 50%，与代码无关。
- 因此"caps=0"是一个**稳定**现象（两次都读到 0），而"挂死"是随机的。

## 下一轮的对照实验（关键）

`skip_seq=true`（完全跳过厂方序列和 MIU 编程）跑两次：
- 若 RAN 且 `caps=0x01000010` ⟹ **是我们的序列把控制器弄坏了**（顺序/缺步骤），方向彻底改变；
- 若仍是 0 或挂 ⟹ 序列无关，问题在访问路径本身。

（早期 `usbt` 做过类似的，但那次镜像里还带着未门控的扫描块，结论无效。）

## 第六轮（2026-11-26 15:4x–16:0x）：`caps=0` 与序列无关

`skip_seq=true`（完全不动序列、不跑 MIU）连跑两次：**2/2 RAN，`ehci-platform` 仍然 `-110`**。
⟹ 厂方上电序列**不是** `caps=0` 的原因；而且不带序列时盒子很稳定（2/2 不挂），
带序列时 flaky —— 序列引入的是"偶发挂死"，不是"caps 读不到"。

## 一个必须复查的方法学问题

`probeRW` 是**逐字节**读的（`p[i]`，volatile u8*）。如果这颗 SoC 的 RIU 窗口只接受 32 位访问
（我们已实测 `readw` 会挂），那么 **probeRW 对所有 USB 窗口的读数都不可信**——这能解释
"厂内核里 probeRW 读 `0x1f222600` 是 0，而厂方驱动的 readl 却能正常工作"。

下一轮第一件事：给 probeRW 加 `op=r32`（`readl` 逐 4 字节），重新核对
`0x1f222600/0x1f222400/0x1f222900/0x1f222000` 四个窗口，并把之前所有基于 probeRW 字节读的
结论（包括"三个已知 EHCI 的 PORTSC=0"）全部重新验一遍。

## 第七轮（2026-11-26 16:0x）：32 位读比对，`probeRW` 升级

给 `probeRW.ko` 加了 `op=r32`（`readl` 逐 4 字节，用厂内核树 `4.9.118+` 重编，vermagic 匹配），
在**厂内核**里重读各窗口（32 位读 vs 原字节读结果相同）：

| 地址 | r32 读数（前 4 个 dword） | 判定 |
|---|---|---|
| `0x1f204800` | `00000010 00000100 00000001 00000000` | 真 EHCI（分裂式：低 16 位/高 16 位在不同字） |
| `0x1f222600` | `00000000 00000000 00000000 00009680` | 不是 EHCI |
| `0x1f202600` | `00000275 00000421 0000026d 00000015` | 不是 EHCI |
| `0x1f202900` | `00000000 0000a000 00000000 00000000` | 不是 EHCI |
| `0x1f202400` | `0000801f 00000200 00000056 00000000` | 不是 EHCI |

`0x1f222000–0x1f223000` 整页用 r32 扫过：**没有** EHCI 能力块。

⟹ "字节读不可信"这条假设**排除**（两种读法结果一致）。
⟹ 已知的 4 个候选页（`0x1f200000`/`0x1f210000`/`0x1f21x000`/`0x1f22x000`/`0x1f230000–0x1f290000`/
`0x1f6e0000`）里，EHCI 只有 `0x1f204800`、`0x1f201a00`、`0x1f6e2800` 三个。

## 结论：厂方 ehci-3 的真实寄存器地址仍未定位

反汇编给出的 `0x1f222600` 在这台机器的任何读法下都不是 EHCI，但
`Mstar-ehci-3` 确实是 WiFi 的控制器（解绑即掉设备）。两者矛盾，说明：
要么反汇编那三个 store 的**字段归属仍然错位**，要么这颗芯片的 ehci-3 **不是标准 EHCI 布局**。

下一步（二选一）：
1. 让 `probeRW` 加 `op=w32`，在**厂内核**里把 `0x1f222600` 的候选位置写一个已知值再读回，
   用"可写性"而不是"能力块特征"来定位（EHCI 的能力寄存器是只读的，但操作寄存器可写）；
2. 或者直接按用户建议**整体移植 `ehci-mstar.c`**：它自己解引用 `hcd->regs`（厂方 VA），
   不经过设备树，能一次性绕过"地址从哪来"这个问题。

## 第八轮（2026-11-26 16:1x）：一条被忽略的判据边界——晚读 = 读一个已下电的块

证据链：
1. 厂方 EHCI 核心读 caps 与主线**完全相同**（`ehci_readl(&caps->hc_capbase)`）；
   `ehci-mstar.c` 是被 `#include` 进 `ehci-hcd.c` 的同一编译单元（`ehci-hcd.c:1506`）。
2. 因此厂方**开机约 1 s** 时必须读到合法 caps，否则它的 probe 会像我们一样 `-110`；
   但事实是 `Mstar-ehci-3` 绑定成功、`0e8d:7663` 正常工作。
3. 而我用 probeRW 读 `0x1f222600` 是**开机十几分钟后**，读到 0。

⟹ **凡是"十几分钟后读到 0"的读数都不能用来判断地址对错**——那块在这期间已经被
`usb_power_saving_enable(hcd, true)`（厂方 probe 里就会调）之类下电了。
⟹ 之前基于晚读的结论（"`0x1f222600`/`0x1f202600` 不是 EHCI"）**全部要重判**。

## 下一个实验（低成本、决定性）

厂内核正常启动后**尽早（adb 一可用，约 20 s）**读一次这几个窗口，并与晚读对比：
- 若 20 s 时 `0x1f222600` 能读到合法 caps ⟹ 地址是对的，我们缺的是"让块在 recovery 启动下也上电"的那一步；
- 若 20 s 时仍是 0 ⟹ 那 mboot 在 recovery 与正常启动两种路径下对 USB 的配置不同（这是新方向）。

## 第九轮（2026-11-26 16:1x）：DT 解析核对 + 分支差异排除

- 内核解析出的 DT 地址确认无误：`utmi=0x1f222900 / usbc=0x1f222400 / uhc=0x1f222600 /
  bc=0x1f222000`（长度 0x100/0x100/0x200/0x100）。
- `_USB_ENABLE_OTG_P2` **未定义**（只有 `_USB_ENABLE_OTG_P0`），所以厂方对 port 3 传的
  `flag` 也是 0，序列走的分支与我们**完全相同**。
- 用 32 位读按页扫 `0x1f222000–0x1f227000`（5 页 ×4 KiB）：**没有 EHCI 能力块**；
  `0x1f227000` 之后三页读取会把设备弄挂。

## 现在的硬矛盾（写清楚，避免下轮重复）

1. 厂方核心读 caps 与主线**同源**（`ehci->caps = hcd->regs`，`ehci_readl(&caps->hc_capbase)`）。
2. 反汇编三重锚定（IRQ 68 与 `0x22600` 同一个分支块、port1/port4 与硬件吻合）指向
   `ehc_base = 0x1f222600`。
3. 但该地址在厂内核（早读/晚读、字节读/32 位读）和我们内核（两种映射）都不是 EHCI 能力块。

⟹ 三者不能同时成立。剩下只有两种可能：
   (a) 反汇编对 port3 那个分支的**三个 store 字段**仍错位（尽管 IRQ 锚定过）；
   (b) 该块的访问需要一个我们还没做的前置（既不是时钟、不是序列、不是映射方式、不是 OTG flag）。

## 下一轮

用 `op=w32`（写后读回）在**厂内核**里对 `0x1f222000–0x1f222700` 做**可写性**探测：
EHCI 的能力寄存器只读、但 USBCMD/PORTSC 可写；能写进去的窗口才是控制器。
这比继续找 caps 特征更直接，且半径只有 7 页。

## 第十轮（2026-11-26 16:1x）：可写性探测——窗口是"16 位寄存器挤在 32 位槽"的活块

给 `probeRW` 加 `op=wt`（保存→写 `0xa5a5a5a5`→读回→还原），对 `0x1f222600` 起 0x200 字节逐 4 字节探测：

```
0x1f222604: orig=00000000 wrote=a5a5a5a5 readback=0000a5a5
0x1f22260c: orig=00009680 wrote=a5a5a5a5 readback=0000b7a5
0x1f222614: orig=00000010 wrote=a5a5a5a5 readback=0000a5b5
0x1f222634: orig=0000ff00 wrote=a5a5a5a5 readback=0000ff00   ← 只读
```

结论：
1. **这个窗口是活的**（写入会在 16 位粒度生效、且能还原），不是未上电的空洞；
2. 它是 **16 位寄存器、每两个挤在一个 32 位槽**的布局（写 32 位只影响低 16 位）；
3. 关键原始值：`0x1f222614 = 0x10`（CAPLENGTH 典型值）、`0x1f222620 = 0x01`（N_PORTS?）、
   `0x1f22261c = 0x02`、`0x1f22260c = 0x9680`。

⟹ EHCI 寄存器组**确实在这块里**，只是**偏移约定**与我们假设的 `byte = 2×reg` 不同。
下一轮直接按"16 位寄存器 = 32 位槽里的低半字"读取 0x1f222600 起的 0x40 个槽位，
按 `CAPLENGTH=0x10 / HCIVERSION=0x0100` 反推真正的寄存器 0 在哪。

## 第十一轮（2026-11-26 16:2x）：两种偏移约定都不成立

`0x1f222600` 起 0x100 字节（64 个 32 位槽）：

```
0x600=0x0002 0x604=0x0002 0x608=0 0x60c=0x9680 0x610=0x0163 0x614=0x0010
0x618=0 0x61c=0x1002 0x620=0x0001 0x624=0x0200 0x628=0x0505 0x62c=0x0005
0x630=0x0006 0x634=0xff00 0x638=0x0003 0x63c=0x1100 0x640=0x0003 …
```

**所有槽的高 16 位都是 0** ⟹ 16 位寄存器是"每 4 字节一个槽、值在低半字"。
按 `CAPLENGTH=0x10` 后接 `HCIVERSION=0x0100` 两种约定搜索：**都找不到**。

⟹ 这个窗口是活的（wt 探测能写能还原），但它**不是 EHCI 寄存器组**。
结合前几轮：`ehc_base = 0x1f222600` 这个反汇编结论与硬件不符，而厂方驱动又确实工作在
`Mstar-ehci-3` 上 —— 两者只能靠**直接读出厂内核里 `mstar_pm_base` 的值**来终结。

## 下一轮（唯一还没用的权威手段）

给**厂内核**写一个小模块：用 `kallsyms_lookup_name("mstar_pm_base")` 取到那个全局的地址，
读它的值（这是 `ioremap(0x1f000000,0xa00000)` 的返回值），打印出来。
有了它就能：
- 确认 `_MSTAR_USB_BASEADR` 到底等于 `pm_base` 还是 `pm_base + 0x200000`（这决定 +0x200000 是否已在里）；
- 直接算出 `ehc_base` 的 VA 并用 `readl` 实测 caps——和厂方驱动走**完全同一条路径**。

这是把"地址到底是多少"彻底终结的一步，而且只需要一个几十行的模块（厂内核树和工具链都已就绪）。

## 第十二轮（2026-11-26 16:3x）★ 地址确认 + 布局是"扁平"不是"分裂式"

拿到厂内核 `mstar_pm_base` 的两条独立证据：
- PA `0x21558048`（反汇编里 `ehci_mstar_probe` 的 `ldr x1,[x0,#72]`）读出的 u64 = `0xffffff800a000000`；
- `/proc/vmallocinfo`（`kptr_restrict=0` 后地址不再屏蔽）：
  `0xffffff800a000000-0xffffff800aa01000  phys=1f000000  ioremap  10489856`
  ⟹ `mstar_pm_base = ioremap(0x1f000000, 0xa00000)` 的 VA 就是 `0xffffff800a000000`。

用**这个 VA、厂方同一条访问路径**读（`pmbase.ko`）：

```
control pm+0x204800 caps=00000010
port3   pm+0x22600 caps=00000010  hcs=00000001  usbcmd=00000b31  portsc=0
```

⟹ **`0x1f222600` 就是 EHCI，且是扁平 32 位布局**（CAPLENGTH=0x10 在字节 0）。
⟹ 我们 DT 里的 **`split-registers` 是错的**：扁平布局下 `0x1f204800` 能起来纯属巧合
（caps 低半字 0x10、byte4 低半字 0x100，分裂拼出来正好是合法的 `0x01000010`），
而 USBCMD/PORTSC 等寄存器会全部读错位置。

## 下一轮（两条同时做）

1. **去掉 `split-registers`**（三个 usb 节点），让主线按扁平布局访问——这是布局层面的正确修法；
2. 我们的内核里 `pm+0x22600` 读出来是 0，而厂内核同一地址是 0x10 ⟹ 还存在**状态差异**
   （厂方驱动在 probe 时把块上电/配置过；我们的序列虽然跑完，但 `caps` 仍 0）。
   用 `pmbase` 的读法在我们的内核里也读一遍（大窗口 ioremap + 0x22600），确认是否映射方式问题。

## 第十三轮（2026-11-26 16:4x）：修正——`split-registers` 是对的

上一轮"扁平布局"的结论**被自己否掉**。透过厂方 VA 读全 8 个 dword：

```
pm+0x22600: 10 00 00 00 | 00 01 00 00 | 01 00 00 00 | 00 00 00 00 | 06 00 00 00
pm+0x204800: 10 00 00 00 | 00 01 00 00 | 01 00 00 00 | 00 00 00 00
```

- **分裂式**：caps = `readl(0)&0xffff | readl(4)<<16` = `0x01000010`（CAPLENGTH=0x10 / HCIVERSION=0x0100 ✓），
  HCSPARAMS = `readl(8)` = `0x01`（N_PORTS=1 ✓），HCCPARAMS = `readl(0x10)` = `0x06` ✓ —— 完全自洽；
- 扁平：HCSPARAMS 会读成 `0x100`（N_PORTS=0），不成立。

⟹ **`split-registers` 保留**，DT 不用改。

## 剩下的唯一障碍：同一物理地址，两个内核读到的值不同

| 窗口 | 厂内核（驱动在跑） | 我们内核（序列跑完） |
|---|---|---|
| `pm+0x22600` (uhc) | `0x00000010` | `0x00000000` |
| `pm+0x22400` (usbc) | `0x00000228` | `0x05010028` |
| `pm+0x22900` (utmi) | `0x00000001` | `0xfffffeff` |

这是**块状态差异**，不是地址或布局。下一步：对照厂方 probe 在"序列之后、EHCI 读 caps 之前"
还写了什么（`usb_power_saving_enable` 是之后才调的，`usb20mac_sram_power_saving` 在本树里
未编译），以及序列里对 `USBC+0` 的 XIU 使能（bit5）在我们内核里是否真的写进去了
（用 `op=wt` 在**我们内核**里验证写是否生效）。

## 第十四轮（2026-11-26 16:2x）：同页对比——时钟相同，窗口内容不同

我们内核（序列跑完后，透过 RIU 大映射）与厂内核同址对比：

| 项 | 厂内核 | 我们内核 |
|---|---|---|
| `clkgen 0x1f201000` 前 8 dword | `180 1498 110 0 23cc 1 ff00 b` | **完全相同** |
| `uhc 0x222600` 前 4 dword | `10 100 1 0` | `13 0 0 2800` |
| `usbc 0x222400` | `0x228` | `0x28` |
| `utmi 0x222900` | `0x1` | `0xfeff` |
| `bc 0x222000` | `0x0` | `0x8002` |

结论：
1. **时钟/PM 页两边一模一样** ⟹ 之前"块没上电"的猜测也不成立；
2. 我们内核**能读**这个窗口（值非 0），但 `CAPLENGTH` 这种**只读**寄存器在厂方是 `0x10`、
   在我们这边是 `0x13` ⟹ **两边读到的不是同一个寄存器组**：要么我们的写把窗口动了，
   要么存在地址别名（同一 PA 在不同映射/时刻解到不同块）。

⟹ 下一步：在**我们内核**里用同一个 `m7642_riu` 读 `0x1f204800`（已知好用的 EHCI）做对照：
- 若读到 `0x10` ⟹ 我们的映射没问题，差异只能来自"我们的写改变了窗口解码"；
- 若读不到 ⟹ 我们的 RIU 大映射本身有问题（例如被 `devm_ioremap` 的窗口映射覆盖/别名）。

---

# 第十五轮起（2026-11-26 17:1x–18:0x）：把"看不见"这件事彻底解决，控制器真的起来了

> 详细状态与结论见 [USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md)。这一节只记过程与判据变化。

## 先解决观测，再解决内核

1. **内核侧 dmesg 信标**（`m7642-logdump.c`）：1 Hz timer 把 dmesg 写进报告页/日志页，
   DTS 把这两页（`0x23081000..0x23092000`）加进 `reserved-memory`（mapped，非 no-map）。
   ⟹ 从此"挂住"也能读：单 CPU 自旋不阻止另一个 CPU 上的 timer。
2. 顺手把厂方上电序列里**唯一的死循环**（`while (CA_END == 0);`）改成 100 ms 限时并允许中止。
   `usm4` 双跑都"挂"（+242 s / +241 s、报告页没写）⟹ 挂点就是这个死循环，**不是硬件**。

## 五个真错误（一次一轮，每轮都有 dmesg 作证）

| 轮次 | 镜像 | 现象 | 根因 |
|---|---|---|---|
| 1 | `usm5` | `CA_END never set ca=0x0000`、所有窗口读 0 | 端口 3 基址是 **m7322** 的值（`0x227200` 等），m7642 应为 `pm+0x22600/0x22900/0x22400/0x22000` |
| 2 | `usm6` | 窗口值正确（`10 100 1 0`、CA iters=0），但 `request interrupt 228 failed` | `ENABLE_IRQ_REMAP` 的 `E_IRQEXPL_UHC2P2`(228) 不是 Linux virq；DT 给的是 SPI 36 |
| 3 | `usm7` | `usb_add_hcd -> 0`、`1 port detected`、**没有设备** | 操作寄存器布局不是标准 EHCI：`PORTSC` 在 `caps+0x20`，标准 0x44 读到的是常量 0x20 |
| 4 | `usm9` | `PORTSC ccs=1 pe=1`，仍无设备 | 同上（布局修好后端口才看得见设备） |
| 5 | `usm10/12` | `new full-speed USB device number 2` 后无下文 | 端口速度在 `bmcs` bit 10:9，占位代码读 PORTSC bit 27:26（恒 0）⟹ 误报 full speed |

## 判据学（这几条以后别再踩）

- **厂方正解 = 反汇编 + 活体寄存器 dump**，不是源码树里的头文件。这一轮所有地址/布局错误
  都源自"源码树是 m7322 的"。
- 比对要在**同一阶段**比：厂内核 dmesg ring 很小，Android 起来 10 s 就滚掉启动日志，
  所以厂方基线只能靠 `probeRW op=r32` 抓活体寄存器（`artifacts/usb/factory-*.txt`）。
- 厂内核里 **`unbind/bind` 不能用**：adb 跑在这颗 WiFi 上，解绑即断线。
- 自己改 initramfs 的 `init.c` 后必须手工重编 `init`；一次 sed 吃掉注释结尾，`sleep()` 被吞，
  白跑一轮（日志只到 1.2 s）。

## 本轮最后一串（`usm14`–`usm22`）：HS 通了，卡在中断

| 镜像 | 改动 | 结果 |
|---|---|---|
| `usm14` | squelch 0x0e（对齐厂方回读的 `0x6e`）+ 序列后清 `UTMI+0x52` | 仍 full-speed |
| `usm15` | **`hub_port_reset()` 复位前 `usb_power_saving_enable(hcd,false)`**（厂方 `core/hub.c` 补丁） | **`new high-speed USB device`、`bmcs=0x508`** ✓ |
| `usm16` | qTD/QH dma pool 改 128 字节对齐（厂方 `ehci-mem.c` 补丁） | 仍 `-110` |
| `usm17/18` | 打印 async/端点 QH 覆盖区 | QH 正常（addr0/EP0/MPS64/HS，`qtd_next` 有效） |
| `usm19` | `ehci_irq` 计数 | **`irqs=0`**：中断处理从未进入 |
| `usm20` | 直接读 GICD（0x16001000） | hwirq 68 `en=1 pend=0 act=0` ⟹ **线没被拉起**，不是没使能 |
| `usm21` | 补完厂方 chirp 补丁（复位期间压平 eye 参数 + UTMI 复位脉冲） | 无变化 |
| `usm22` | 实验：置 `hcmisc` bit2 | 见 HANDOFF（若仍未通，则不是这一位） |

**厂方 `/proc/interrupts` 对照**（活体，决定性）：

```
68: 5969 5511 GIC-0 68 Level ehci_hcd:usb3     ← 同一条线，厂内核正常触发
```

⟹ SPI 36 没写错；是我们的控制器不拉线。下一步见 HANDOFF 第五节。

---

# 第十六轮（2026-11-26 20:0x–20:4x）：★ 枚举成功

## 一句话

**这颗 USB MAC 看不到 CPU 物理地址**：总线地址 B 对应 PA `B + 0x20000000`。把这条
用 DTS 的 `dma-ranges` 表达出来后，MT7663 立刻完整枚举
（`usb 1-1: New USB device found, idVendor=0e8d, idProduct=7663`，2/2 复现）。

## 怎么找到的（三步）

1. 在**厂内核**里发现 `PERIODICLISTBASE=0x21049000`，但那页内容是文本/垃圾；
   而 **PA `0x41049000`**（= 寄存器值 + 0x20000000）是一整页 `21047382`（QH 指针）⟹ 帧表在那儿。
2. 于是 `PA = bus + 0x20000000`。我们之前一直写物理地址 ⟹ 控制器去错地方找描述符，
   而且**不报错**（所以"qTD 永远 Active、引擎毫无动静"）。
3. 用 `dma-ranges` + 关掉厂方 `BUS_PA_PATCH`（重复换算且会 `BUG()`）+ 低地址 local-mem 池
   （高位缓冲区的 SWIOTLB 反弹不跟随 `dma-ranges`，收包读回全 0 → `-71`）。

## 排查顺序（值得复用的思路）

| 现象 | 结论 |
|---|---|
| qTD `Active` 一直在、`USBSTS` 无错、门铃 `IAA` 秒回 | 引擎会走 QH，但取不到/不执行 qTD |
| 手搓 async head（保留页）+ 清 cache → `IAA` 出现；不清则没有 | 描述符必须真正落到 DRAM |
| 非缓存视角读回（`dcache_inval_poc` 后读） | 描述符相干、qTD 确实 Active ⟹ 不是 cache 问题 |
| 换 `dma-ranges` → 立刻出现真实 USB 错误 `-71` | 地址空间对了，传输真的开始了 |
| `-71` 来自 `get_bMaxPacketSize0` 的 `-EPROTO` | 收到的描述符内容是错的（全 0） |
| 打印 URB 缓冲区 `PA 0x1_803e3040`、`dma 0x59a00800` | 高位缓冲区走了 SWIOTLB 反弹，而反弹地址不跟随 `dma-ranges` |
| 加低地址 local-mem 池（bus 基址 `0x03400000`） | **枚举成功** |

## 仍然不完美的

- 中断还是不通（`irqs=0`、GIC `hwirq 68 en=1 pend=0`），用 2 ms 轮询代偿。
- 还没有 WiFi 驱动；下一步是 `mt7615`（MT7663 支持）+ 固件。
