# USB WiFi（MT7663）移植交接（2026-11-26，14 轮实测后暂停）

> ## ⏸ 状态：用户已要求暂停（2026-11-26）
> 移植**停在**第五节那个矛盾上，未完成。恢复工作前请先与该文档第六节的两个方向确认一次
> （boot 槽启动差异 或 整体移植 EHCI fork），不要在原地继续试地址。
> 本轮之后的所有自动轮次都没有再改动驱动/DT，只做了静态查证与文档。


> 这份文件取代 `usb-port.md` 里零散的轮次记录作为**入口**；`usb-port.md` 保留逐轮的原始数据。
> 目标：在 mainline Linux 7.3.5 上让 USB 口的 MT7663（`0e8d:7663`）工作（枚举 → mt76 → wpa_supplicant）。
> **当前状态：未达成。卡点已收敛为一个具体矛盾，见第五节。**

## 一、先读这个：基线与运行方式（都验证过）

| 项 | 值 |
|---|---|
| 基线镜像 | `out/m7642-klog.img`（`1a26bcfeb43321a4812b0d7f192db2a9`）——05:23 版，`/init` 把 dmesg 写到 PA `0x23082000` 后交接厂内核 |
| 运行路线 | **`adb reboot recovery`**（实测可用）；BCB 路线当天三次全挂，未复验前**不要用** |
| 判定 | `tools/host/run-image.sh <tag>`：刷写→全槽 md5→启动→读回报告页/日志页→打印 VERDICT |
| 构建 | `tools/host/build-image.sh linux-735-base <tag>`：dtbs（**先删 .dtb 和 m7642-dtb.o**）→ vmlinux/Image→容器 |
| 关键配置 | 必须确认 `CONFIG_DEVMEM=y`、`CONFIG_MAGIC_SYSRQ=y`、`CONFIG_DEVTMPFS=y`、内建 initramfs；缺一项就会得到"内核挂住"的假阴性 |
| adb | `~/coding/m7642/tools/tv/adb/platform-tools/adb`；**同一时刻只允许一个 adb 操作者**（用 pidfile 串行化） |

## 二、已确证的事实（每条都有实测）

1. **`Mstar-ehci-3` 就是 WiFi 那颗控制器**：解绑它 `0e8d:7663` 从 `/sys/bus/usb/devices` 消失，重绑回来；
   `/sys/kernel/devices/Mstar-ehci-3/usb3/3-1`，IRQ 68（GIC SPI 36），480 Mbps。
2. **厂方代码路径已完整读出并复刻**（`ehci-mstar.c` probe）：
   `set_utmi_param`（chirp 0x80 / squelch 0x02 / disconnect 0x60 / eye 98-02-10-01）
   → `Titania3_series_start_ehc`（414 行原样，含 MIU 编程）
   → `usb_bc_enable(hcd,false)`（BC 检测关闭，三个 16 位写）
   → `usb_add_hcd()`，到这里 EHCI 核心才第一次读寄存器。
3. **厂方地址权威来源**：`mstar_pm_base = ioremap(0x1f000000, 0xa00000)`，其 VA 现场读为
   `0xffffff800a000000`（两条独立证据：镜像内 PA `0x21558048` 的全局值；`/proc/vmallocinfo`
   在 `kptr_restrict=0` 下的 `phys=1f000000` 条目）。
   由此 port 3 = `pm + 0x22600` = **PA `0x1f222600`**（UTMI `0x222900`、USBC `0x222400`、BC `0x222000`）。
4. **布局是分裂式（`split-registers` 正确）**：厂方 VA 读出
   `+0 = 0x10, +4 = 0x100, +8 = 0x01, +0x10 = 0x06`
   ⟹ caps=`0x01000010`（CAPLENGTH 0x10 / HCIVERSION 0x0100）、HCSPARAMS=1 口、HCCPARAMS=6。
5. **厂方上电序列在我们的内核里能完整跑完**（里程碑 ms=1..6 全部在 +20 s 返回；
   真实挂死是 +121~132 s，两者可区分）。
6. **时钟/PM 不是原因**：`clkgen 0x1f201000` 前 8 dword 两个内核**逐字节相同**；
   `clk_ignore_unused` 打开后 `caps` 仍是 0。
7. **不是 DT 解析问题**：内核拿到的 resource 就是 `0x1f222900/0x1f222400/0x1f222600/0x1f222000`。
8. **不是 OTG 分支问题**：`_USB_ENABLE_OTG_P2` 未定义，厂方对 port 3 传的 flag 也是 0。
9. **不是 probeRW 字节读问题**：加 `op=r32` 后 32 位读与字节读结果一致。

## 三、工具（都已入库，可直接复用）

| 工具 | 用途 |
|---|---|
| `probes/probeRW` | 物理内存读写；`op=r`(字节)/`r32`(32 位)/`w`/`f`/`wt`(写后读回，可写性探测)。**给这颗 SoC 用必须用 r32/wt** |
| `probes/pmbase` | 读厂内核的 `mstar_pm_base` VA，并透过该 VA 读 USB 窗口 |
| `tools/host/run-image.sh` | 唯一可信的上机判定循环（pidfile 串行化 adb） |
| `tools/host/build-image.sh` | 构建 + 容器化（含 DTB 陈旧陷阱防护） |
| `tools/host/rw.sh` | 单次物理读（用 `rw.sh <addr> <len> <out>`，**已被 r32 取代，注意其字节读局限**） |

**给厂内核编模块**：`make -C kernel/mstar-4.9 M=<dir> ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- modules`
（需 `export PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin:$PATH`；vermagic `4.9.118+` 匹配）。
厂内核**未开 `CONFIG_KALLSYMS_ALL`**，数据符号查不到；`/proc/kcore` 也没编。

## 四、方法学教训（血账，别再犯）

1. **同一镜像会时通时挂**（`usce`/`usch` 各出现一次 RAN 一次挂）⟹ **每个结论至少两跑**，
   单次"挂住"不算证据。
2. **诊断代码必须在参数门控之内**：probe 里曾留一份**未门控**的 RIU 扫描块，每次启动都读
   `0x1f222600`，导致连续一整天所有"挂死"都是自伤。
3. **`make` 失败时仍会用旧 `.dtb` 编 Image**，而 `| tail` 又把退出码吞掉 ⟹ 连续三次改的是空气。
   `build-image.sh` 现在删 `.dtb`+`m7642-dtb.o`、开 `pipefail`、dtbs 失败即中止。
4. **probeRW 是逐字节读的**，对这颗 SoC 的 RIU 窗口不可信；用 `r32`。
5. 后台任务输出**不要接 `tail`**（会缓冲到结束才出），用 `tee` 到文件。

## 五、当前唯一的卡点（写清楚，避免下轮重复劳动）

同一物理地址 `0x1f222600`，两个内核读到不同的值，且**我们的写不生效**：

| 读数 | 厂内核（驱动在跑） | 我们内核（序列前后都一样） |
|---|---|---|
| `+0x22600` 起 4 dword | `10 100 01 00` | `00 00 00 e600` |
| `+0x22400`（usbc） | `0x228` | `0x28`（序列后）／`0`（序列前） |
| `+0x22900`（utmi） | `0x1` | `0xfeff` |

**对照**：同一次运行里 `0x1f204800`（另一颗已知可用的 EHCI）在我们内核读出 `10 100`，
与厂内核**完全一致** ⟹ 我们的 RIU 映射是对的，问题只在这一段窗口。

因为 `CAPLENGTH` 是只读寄存器，"厂方 0x10 / 我方 0x00"不可能来自状态差异，只可能是：
- (a) 这一段在我们内核里被**别名**到别处（例如被 `devm_ioremap` 的单窗映射或某个 bank-select 影响）；
- (b) 该窗口需要厂方在**启动路径**（boot 槽 / mboot）上做的某种 select，而 recovery 启动没有。

## 六、下一步的三个选项（按我的推荐排序）

1. **把我们的镜像刷进 `boot` 槽跑一次**（厂方 boot 镜像已备份在 `.work/vendor-boot.img`）：
   与厂内核同启动路径，可一次性判定 (a)/(b)。风险：启动失败时只能靠 recovery 槽 + 插座/红外救，
   需要用户批准。
2. **继续用写探测定位别名**：在我们的内核里对 `0x1f222600` 做 `wt`（写花样→读回→还原），
   若写不生效而相邻页生效，可定位别名边界。
3. **整体移植 `ehci-hcd.c` + `ehci-mstar.c` 这套 fork**：核心 49 处 MStar 条件块
   （`ehci-hcd.c` 24、`ehci-hub.c` 6、`ehci.h` 13、`ehci-timer.c` 6），逻辑与厂方 100% 一致，
   不依赖对硬件的猜测；工作量大但路径确定。

## 七、如果要从头复现（最短路径）

```bash
# 1) 基线可信？
tools/host/run-image.sh klog          # 期望 RETURNED +20s、magic M764、VERDICT RAN
# 2) 构建当前 USB 版本（序列on/BC off/MIU on/诊断读回）
tools/host/build-image.sh linux-735-base usbX && tools/host/run-image.sh usbX
# 期望：RAN；dmesg 里 phy ... 序列跑完；ehci-platform 1f222600 ... -110
# 3) 厂内核侧探测
adb push probes/probeRW/probeRW.ko probes/pmbase/pmbase.ko /data/local/tmp/
#    probeRW: insmod ... addr=<hex> len=<hex> op=r32 ; rmmod probeRW ; cat probeRW.out
#    pmbase : insmod pmbase.ko ; rmmod pmbase ; dmesg | grep pmbase
```

## 八、静态侧已排除的假设（不动机器，纯读代码/DTB）

| 假设 | 依据 | 结论 |
|---|---|---|
| 存在 RIU "bank select" 寄存器切换 | 厂方树里 `bank_config`/`bank_sel`/`riu_bank` 全无 MStar 实现（只有无关的 powerpc/opl3） | ❌ 排除 |
| 该窗口受 TrustZone 保护、非安全访问被过滤 | `tzpc`/`trustzone` 在 `drivers/mstar2/`、`arch/arm64/` 里**没有任何编程代码**（只有无关的 `CT_CA9X4_TZPC` 定义）⟹ TZ 由 mboot/ATF 统一配置，两个内核一致 | ❌ 排除 |
| 厂方 DTB 里 USB 节点还带有时钟/phandle/bank 属性 | 厂 DTB 中所有 usb 相关节点只有 `compatible`（外加中断节点的 `interrupts`） | ❌ 排除 |

顺带确认的中断号（厂 DTB）：`usb_int=6`、`usb_int1=33`、`usb_int2=36`、`usb_int3=62`。
其中 **36 就是 WiFi 那口**，两面一致；我方 dtsi 的 `ehci1` 写的是 SPI 7（厂方为 6），
是个次要差异，与当前卡点无关，但重新开工时应顺手对齐。

⟹ 至此"地址别名 / 保护 / DT 属性"三类解释都已排除，剩下只有第六节列的两个方向：
**boot 槽启动差异**，或**整体移植那套 EHCI fork**。

## 九、静态对比：`ehci_reset()` 与主线逐行相同（所以 `-110` 不是缺厂方补丁）

厂方 `ehci-hcd.c:300` 的 `ehci_reset()` 与主线 7.3.5 **完全一致**，只有两处 `#if`：

```c
#if (MP_USB_MSTAR==1) && defined(ENABLE_UHC_RUN_BIT_ALWAYS_ON_ECO)
	ehci_writel(ehci, ehci_readl(ehci, &ehci->regs->hcmisc) | BIT7, &ehci->regs->hcmisc);
#endif
#if (MP_USB_MSTAR==1)   /* 清 SW frame index 标志 */
```

关键：第一处在 `ehci_handshake()` **之后**才执行 ⟹ 它**不可能**修复"复位位不清"，
而且它被 ECO 宏门控。第二处只清一个软件标志。

⟹ 我们的 `-110`（`can't setup: -110` = HCRESET 握手超时）**不是因为少了厂方的复位补丁**，
而是"写进 `CMD_RESET` 的那一位永远不会被硬件清掉"——与我们读 `caps` 得 0、`usbcmd`
读数与厂方不同（厂 `0xb31` vs 我们 `0x02000001`）是**同一个现象**：**我们写的那个地址没有
真正落到这颗控制器上**。

## 十、由此推出的唯一剩余解释与下一步

同一映射（`0x1f204800` 对照一致）⟹ **映射正确**；
同一 PA ⟹ 数据不同 ⟹ 只可能是**别处有一个选择位**决定 `0x1f222xxx` 这段解码到谁。
厂方驱动/启动路径把它设成 USB 控制器，我们没有。

**下一步（需要上机，一轮即可）**：把更多 PM/RIU 控制页在**两个内核**里各 dump 一次做差分，
找那个不同的位。候选页（按可疑度）：
- `0x1f200000`–`0x1f2000ff`（PM bank 低区；厂方读数全 0，我们未测）
- `0x1f203000`（`stall_debug_init` 曾 ioremap 过）
- `0x1f21f000`–`0x1f221000`（与 port 3 紧邻；`mdla_dsp_pll_bank_config` 映射过 `0x1f221000`）
- `0x1f247000`（`mdla_tzpc_nonpm_bank_config` 映射过）

差分方法已就绪：厂侧用 `probeRW op=r32`，我方在 PHY probe 里 dump（`m7642_riu + offset`）。

## 十一、静态分析到顶：相关代码在闭源模块里，但时间线指向 boot 路径

全树搜 `0x1f247000` / `0x1f21f000` / `0x1f221000` 等候选选择页的**字面量：一个都没有**。
而 `/proc/vmallocinfo` 显示这些页是被 **闭源模块** 触碰的（`[utpa2k]`、`[kdrv_alg]`、`[kdrv_xc]`），
例如 `mdla_tzpc_nonpm_bank_config+0x28/0x40 [utpa2k] phys=1f247000`。

⟹ 如果存在那个"选择位"，它的设置代码**不在我们能读的源码里**，静态分析到此为止。

### 但时间线把矛头指回 boot 路径

厂方 EHCI 在**开机约 1 秒**读 caps 就成功，而 Android 的模块（`utpa2k` 等）要晚得多才加载
⟹ 选择位（如果存在）**不可能由模块设置**，只能由 **mboot / ATF** 在交棒前设好。

而我们的内核是从**recovery 槽**启动的，厂内核是正常启动——**mboot 在两条路径上对 USB 的配置
完全可能不同**。

⟹ **最便宜且决定性的实验仍然是第六节第 1 条：把我们的镜像刷进 `boot` 槽跑一次**
（厂方 boot 备份：`~/coding/.work/vendor-boot.img`，33 554 432 B）。
- 若在 boot 槽下 `caps` 读到 `0x10`、EHCI 起来 ⟹ 根因就是"recovery 启动下 USB 未被配置"，
  之后要么让我们的内核自己补那段配置，要么接受"从 boot 槽跑"的开发方式；
- 若仍是 0 ⟹ 排除 boot 路径差异，只剩整体移植那条路。

**这一条需要用户批准**（启动失败时只能靠 recovery 槽 + 插座/红外救回）。
