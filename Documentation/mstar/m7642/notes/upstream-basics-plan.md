# 把这块板子的“基础信息”送进上游：需要什么、我们已经有什么

整理日期 2026-12-08。基于当前树里的实际文件，不凭印象。

## 一、上游接受一块新 arm64 板子的最小集合

| # | 内容 | 说明 |
|---|---|---|
| 1 | **DT binding（YAML）** | 每个新 `compatible` 一份，先于驱动/先于 dts 提交 |
| 2 | **SoC `.dtsi`** | `arch/arm64/boot/dts/<vendor>/<soc>.dtsi`：cpus/psci/timer/gic + 各外设节点 |
| 3 | **板级 `.dts`** | `model`/`compatible`、memory、chosen/stdout-path、regulator、各外设 enable |
| 4 | **MAINTAINERS 条目** | 至少一个愿意回邮件的人（可以是我们自己）|
| 5 | **Kconfig / Makefile** | `dts/Makefile` 里加 `dtb-$(CONFIG_ARCH_...)` |
| 6 | **可启动** | `make dtbs` 干净、能在真板上起来（这是硬门槛）|

上游**不需要**的东西（常见误解）：

- 不需要“寄存器定义头文件” —— 寄存器地址属于 DT 节点 + 驱动内部常量，不进 `include/`；
- 不需要 `#ifdef` 版本号、不需要私有 `/proc` 接口、不需要把厂方代码整包搬过来；
- 不需要一开始就支持全部外设 —— **能启动 + 有 console** 就可以先送第一版。

## 二、我们已经有的（都在树里）

| 内容 | 位置 | 状态 |
|---|---|---|
| SoC dtsi | `arch/arm64/boot/dts/mstar/m7642.dtsi`（303 行）| ✅ 有，但**只覆盖一小部分** |
| 板级 dts | `arch/arm64/boot/dts/mstar/m7642-tcl-65s535d.dts`（340 行）| ✅ 有：`model` / `compatible` / 3 段 memory / `reserved-memory` / `chosen`+`stdout-path` / `simple-framebuffer` |
| cpus / psci / timer / gic | 同上 | ✅ |
| 串口 | `uart0`、`uart2` | ✅ 节点在，驱动用标准 8250 ✓ |
| USB | `ehci1/2/3` + 4 个 PHY | ✅ 节点+**自己的 binding**（`mstar,m7642-ehci.yaml`）|
| 厂商前缀 binding | `mstar/mstar.yaml` | ✅ 已有（`mstar` 前缀合法）|
| 兄弟 SoC 的驱动 | `drivers/clk/mstar/`（msc313 cpupll/mpll）、`mstar,msc313e-wdt.yaml` 等 | ✅ **可参考/可复用写法** |

## 三、缺的（按上游优先级）

| 优先级 | 缺什么 | 上游会不会卡 | 备注 |
|---|---|---|---|
| **P0** | **eMMC/SD 节点 + binding** | 会 —— 没有它板子没有 rootfs | 驱动已有（`mstar-mci` 移植），但**要改成 upstream 风格 + binding** |
| **P0** | **Ethernet 节点 + binding** | 会 | 我们已有 `cdns,macb` 的 `mstar,m7642-emac` binding 草案；TX 未解决前不能发 |
| **P1** | **时钟** | 大概率会 | 见下一节，这是最实质的工作 |
| **P1** | **pinctrl** | 会（外设要 pinmux）| 现在完全没有 `pinctrl-*` |
| **P1** | **RIU / syscon 节点** | 会（多个驱动共用同一寄存器窗口）| 现在是各自 `ioremap`，上游要求 `syscon`/`regmap` |
| **P2** | **watchdog** | 会（**必须**，否则板子挂死无法自恢复）| 现有 `m7642-wdt.c` 在 `arch/arm64/kernel/`，要改成 `drivers/watchdog/` + binding |
| **P2** | **RTC / thermal / GPIO** | 可后补 | |
| **P2** | **display** | 可后补（`simple-framebuffer` 先顶着 ✓）| |

## 四、最实质的一块：时钟

**现状**：`m7642.dtsi` 里 **一个 `clocks = ` 都没有**（实测 0 处），所有时钟都是 bootloader 设好的。
上游对此的态度是：**能跑起来可以先不写 clock 驱动**，但要用 `fixed-clock` 明确声明频率，
并且在提交说明里写清“时钟由 bootloader 配置，后续会补 clock driver”。

具体三步：

1. 在 dtsi 里加 `clk_25m: clock-25m { compatible = "fixed-clock"; clock-frequency = <25000000>; }` 之类，
   把 uart/usb/mmc 的 `clocks =` 指过去；
2. 后续写 `drivers/clk/mstar/clk-m7642.c`：PLL 表 + gate/mux/divider，
   **可以参考同目录已有的 `clk-msc313-cpupll.c` / `clk-msc313-mpll.c`**（同族，写法直接可用）；
3. binding `mstar,m7642-clks.yaml`。

## 五、建议的提交顺序（第一批，不碰以太网）

```
1/5  dt-bindings: arm: mstar: add M7642 and the TCL 65S535D Pro board
2/5  arm64: dts: mstar: add the M7642 SoC skeleton   (cpus/psci/timer/gic/uart)
3/5  arm64: dts: mstar: add the TCL 65S535D Pro board (memory/chosen/stdout)
4/5  dt-bindings: usb: document the M7642 EHCI        (已有节点，补 binding)
5/5  arm64: dts: mstar: enable USB on the TCL board
```

这一批的共同点：**只描述已经能工作的东西**（串口 + USB 都是既有的 8250/ehci 驱动 ✓），
不依赖任何我们自己的私有驱动 ✓ —— 这是最容易被接受的第一批。

之后按 P0→P2 逐个追加：eMMC → pinctrl/RIU → clocks → watchdog → ethernet。

## 六、两个会拖慢评审的点（要提前准备说法）

1. **RIU 总线**：这颗 SoC 的外设寄存器大多在一个“每寄存器 8 字节步距”的窗口里
   （`reg-shift = <3>` 那种）。上游会要求用 `syscon`/`simple-mfd` 建模，而不是每个驱动自己 `ioremap`。
2. **厂商前缀**：`mstar` 已在 `bindings/arm/mstar/mstar.yaml` 里 ✓（同族的 msc313 系列在列），
   但 **m7642 与这块板子的 `tcl,65s535d-pro` 都还没有条目** ✗ —— 第一批提交里要加 ✓。

## 七、结论

- **“寄存器定义”不是上游要的东西** —— 要的是 **binding + dts + 驱动里的常量**；
- 真正需要补的**基础件**是：**eMMC、pinctrl、syscon/RIU、时钟**，其中**时钟工作量最大**；
- 第一批提交可以**完全不涉及以太网**，用“串口 + USB”就能开个头。

---

## 八、目录归属：arm64 与 linux-chenxing（armv7）的分工

**结论：我们的位置已经是对的，不需要挪。**

| 内容 | arm64（M7642，我们的）| arm32（linux-chenxing，MSC313 系列）|
|---|---|---|
| 平台 Kconfig | `arch/arm64/Kconfig.platforms` → **`ARCH_MSTAR`** ✓ 已有 | `arch/arm/mach-mstar/Kconfig` → **`ARCH_MSTARV7`** ✗ 不同符号 |
| DTS | `arch/arm64/boot/dts/mstar/` ✓ 已有（`subdir-y += mstar` 已挂）| `arch/arm/boot/dts/mstar/` |
| 机器相关代码 | 无（arm64 不需要 `mach-*`）| `arch/arm/mach-mstar/mstarv7.c` |

`ARCH_MSTAR` 的 help 已经写明："MStar TV SoCs, now part of MediaTek. Currently covers
the m7642, marketed as the MT9652." ✓

### 驱动和 binding 是**两个架构共用**的（这才是可复用的部分）

| 类别 | 目录 | 能否复用 linux-chenxing |
|---|---|---|
| 时钟 | `drivers/clk/mstar/` | ✅ **能**（`clk-msc313-cpupll.c` / `clk-msc313-mpll.c` 就在同目录，写法可直接照搬）|
| 看门狗 | `drivers/watchdog/`（`msc313e_wdt`）| ✅ 能（binding 已有 `mstar,msc313e-wdt.yaml`）|
| 以太网 | `drivers/net/ethernet/mstar/`（厂方）/ `.../cadence/`（macb）| ✅ 参考 |
| binding | `Documentation/devicetree/bindings/{arm,clk,usb,...}/mstar*` | ✅ 能（同一批文件）|

**所以"不能复用"只针对 DTS 和 Kconfig** ✓；**驱动/binding 都在共用目录，同族的实现可直接参考甚至共用** ✓。

---

## 九、干净 DTB 的上机验证（2026-12-08，已通过）

**做法**：在开发树上临时用干净 dtsi/板级 dts（+ 一行 `bootargs = "m7642_bblog=5000 panic=10"`）
编一份镜像（内核走 `.incbin` 内置 DTB），上电后读 eMMC 黑盒。

**结果**（boot 242）：

```
1.69 s   macb: test start          ← initramfs 起来了
5.89 s   macb: eth0 no             ← 预期：干净 DTS 没有以太网节点
         跑到 jiffies 回绕（300+ 秒）← 稳定存活 5 分钟以上
```

**证明**：干净 DTS 里的 **PSCI + 4×Cortex-A73、GIC-400、12 MHz timer、memory**
都是对的 —— 少任何一个都到不了 initramfs ✓。

**同时确认了一个重要事实**：eMMC 驱动（厂方 `mstar-mci`）**不是 DT 驱动**
（自己 `platform_device_register`，没有 `of_device_id`）⟹ 干净 DTB 里没有 mmc 节点，
`/dev/mmcblk0p12` 照样存在、黑盒照样能写 ✓。这也意味着**将来要上游 eMMC 必须改成 DT 驱动** ✗。

**观测通道的结论**：没有串口、没有网络时，**黑盒是唯一通道**；而黑盒依赖 eMMC，
eMMC 又恰好不依赖 DT ⟹ 所以"精简 DTB"的验证可以闭环 ✓。

---

## 十、内核树升级到 mainline（决定：保留历史，换网络后做）

**决定 2026-12-08：选 C —— 等能拉大文件的网络，做完整 fetch，保留逐提交历史。**

### 已就绪的部分

| 事项 | 状态 |
|---|---|
| 补丁分支 | **`m7642-upstream-mainline`**，基于 mainline `36727e33d`（**v7.4-rc6**）✓ |
| 补丁 | 4 个，8 文件 +156 行，`git am` 干净应用 ✓ |
| `base-commit` | cover letter 末尾写明 `base-commit: 36727e33d` ✓ |
| 开发树 `m7642-dev` | 仍在 v7.3.5（303 提交、116 文件），**可用** ✓ |

### 网络测量（2026-12-08）

| 代理端口 | curl 小请求 | git 大传输 |
|---|---|---|
| 7890 | ✅ 176 KB/s | ❌ `预期 'acknowledgments'` / TLS 中断 |
| 7891 | ❌ 不通 | — |
| 7892 | ✅ 306 KB/s | ❌ 同样协议错误 |

也试过 `http.version=HTTP/1.1` 与 `protocol.version=0` ✗ —— 长时间传输都被切断 ✗。
完整历史约 **5–6 GB**，按 306 KB/s ≈ 4–5 小时 ✗。

### 下次的做法（C 方案）

```bash
cd ~/coding/m7642-build/kernel/linux-git
git config http.proxy http://127.0.0.1:<可用代理>
git fetch --unshallow upstream master        # 5-6 GB，好网络下几分钟到十几分钟
# 在独立分支上合并，不动 m7642-dev，直到验证通过
git checkout -b m7642-dev-7.4r6 m7642-dev
git merge upstream/master                    # 预计冲突：MAINTAINERS、Kconfig.platforms、kernel/panic.c 等
# 编译 + 上机启动验证，通过后再把 m7642-dev 指过来
```

### 备选（不需要网络，已确认可行）

`git diff 988117cc1..m7642-dev`（116 文件、+38k 行）直接应用到 `upstream/master` 的干净树上，
解冲突后作为"squash 提交"。**代价：丢失逐提交历史** ✗ —— 因此本次不采用。

---

## 十一、四个子系统的上游化障碍（2026-12-08 评估）

测量基准：`git diff --shortstat 988117cc1..m7642-dev -- <目录>`，即**我们相对 v7.3.5 基线的真实改动**。
（不要用 `upstream/master..m7642-dev`：那是两棵不同基线的树，会得出 493 文件 / 1.7 万行的假数字 ✗）

| 子系统 | 文件 | 新增/删除 | 硬障碍 | 评审风险 | 工作量 | 建议 |
|---|---|---|---|---|---|---|
| **以太网**（macb）| 2 | +1020/−23 | **TX 不通** ✗ + 5 处框架扩展 | 中高 | 数天（TX 通后）| **第二优先** |
| **USB**（ehci）| 11 | +607/−32 | **改 EHCI 核心** | **高** | 2–4 周 | 第三 |
| **eMMC**（mstar-mci）| 17 | **+15117** | 厂方 HAL 风格、**非 DT 驱动** | 中 | **重写，数周** | 最后 |
| **WiFi**（mt76）| 15 | +4412/−105 | **固件协议私有** + 大量 hack | **极高** | 数月 | **不建议** |

### 以太网

- **障碍 1（决定性）**：发送不工作 ✗。不能发帧的网卡不可能被合并。
- **障碍 2**：在 macb 里加了 5 处框架扩展（访问器钩子、3 个 quirks、自定义 TX、自定义 ring 分配器）
  ⟹ 维护者会质疑"这还是 macb 吗"。
- 有利：代码量小、binding 已就绪、同族有 linux-chenxing 先例、**Daniel Palmer / Willy Tarreau 已在批次 1 的 CC 名单里**。
- **待办：等他们对 TX 的答复**（批次 1 的 cover letter 里没有提问 ✗，需要单独发一封提问，
  稿子在 `notes/emac-tx-question.md`）。

### USB

- 改的是**共享核心**：`ehci.h` +116、`ehci-hub.c` +34、`ehci-q.c` +25、`ehci-mem.c`、`ehci-hcd.c` +20。
- 三处非标准：**16 位拆分寄存器**、**私有 operational 寄存器映射**、**128 字节描述符对齐**。
- 正解：把它们做成**通用机制**（`ehci_ops` / platform data），落在 `ehci-platform.c`，
  而不是 MStar 专属条件判断。
- 我们的 `ehci-mstar.c`（407 行）本身思路清楚，能工作（WiFi 就挂在它上面）。

### eMMC

- **15,117 行**、**344 处 `#if/#ifdef`**、**170 个 CamelCase 函数**、**704 个 `eMMC_debug()` 调用**。
- **不是 DT 驱动**：自己 `platform_device_register`，**0 个 `of_device_id`**，依赖 `eMMC_config.h` 的编译开关。
- 结论：**只能重写**。MMC 驱动形状成熟，2–3k 行干净驱动可行；可先做"只读 rootfs"的最小版本。

### WiFi

- **最硬的障碍是固件**：厂方官方 V3 固件（`pr2h` + `n9_v3`）在上游 mt76 上**过不了下载握手**；
  我们能用是因为换成了 `n9_rebb` 固件 + `prefer_offload_fw=0` ⟹ 私有固件协议，上游无法接受。
- 其余改动多为让"不支持的组合"跑起来的 hack：`force_ep_idx`、`m7642_mcu_dbg`、端点复位、
  `dmas_vendor`、`no_wtbl_key` 等。
- 结论：**留在本地补丁**。它是这台机器上网的唯一方式，但没有上游化路径。

### 建议顺序

```
1. 等批次 1（已发，2026-12-08）评审结果
2. 以太网：单独发 TX 提问（notes/emac-tx-question.md）→ 通了就是 1020 行的干净系列
3. USB：先把三处非标准行为设计成通用机制，再提（2–4 周）
4. eMMC：重写（数周）；或先只做只读 rootfs 的最小驱动
5. WiFi：不提
```

### 补充更正之二（2026-12-08）：写其实早就通了

上一版更正说 eMMC "只读可用"，这个结论来自 `patches/README.md` 的状态表，
**它与 `notes/01-emmc-storage.md` §5 的实测证据矛盾**。证据是硬的：

```
m7642: wtest: kernel_write -> 4096
m7642: wtest: fsync -> 0                  # 不挂，约 1.0 s
m7642: wtest: RESULT nw=4096 nr=4096 diff=1   # 0 字节不同
# 切回厂内核读同一扇区：40 41 42 43 44 45 46 47 = "ABCDEFGH" ✓
```

⟹ **读、写、fsync 都成立**（4 KiB、单块、对齐）；`patches/README.md` 的"任何写失败"是**未更新**的旧状态。

已知边界：**多块 / 跨页 / 非对齐写尚未验证**；`fsync` 约 **1.0 s / 4 KiB**（`FLUSH_CACHE` 忙等）。
工具：`m7642_emmc_wtest`（`arch/arm64/kernel/m7642-emmc-wtest.c`，cmdline `m7642_emmc_wtest=NNN`）。

### 补充更正之一（2026-12-08，eMMC 的真实状态）

讨论 eMMC 上游化时我一度说"eMMC 工作"，**这是错的** ✗。准确状态是 **只读可用**：

| 项 | 状态 | 出处 |
|---|---|---|
| probe / `mmcblk0` + 26 个分区 | ✅ | `patches/README.md` |
| 第一次块读（1024@1024）| ✅ | 同上 |
| **第二次块读** | ❌ **挂死**（无 panic、`hung_task` 不报）| 同上 |
| `mount(p26, ext4)` | ⚠️ 间歇；一次失败会毒化下一次 | 同上 |
| **任何写** | ❌ 失败 | 同上 |
| 可用的基线 | **`ext4 (ro,relatime,norecovery)`**，只读、从不写 | 同上 |

**这条线其实已经做过**（2026-11 至 12-04），成果是 `Documentation/mstar/m7642/patches/` 下的
**42 个补丁**（`0001`–`0042`，154,403 行新增），导出命令在 `patches/README.md`；
源分支 `5g-attempts` **已不存在**，补丁是唯一记录。

系列里记录的三类未解决差异（`patches/README.md`）：

1. `ClearEvents_Reg0()` vs 厂方 `ClearEvents()` —— 已改回厂方行为，**但没解决挂死** ✗；
2. 三个编译开关与厂方相反（`ENABLE_FCIE_ADMA` / `ENABLE_eMMC_INTERRUPT_MODE` / `ENABLE_EMMC_ASYNC_IO`
   厂方全 1、我们全 0）⟹ 走的是厂方**从未编译过**的分支；实测 ADMA=1 会在第一次 32 MiB 写时打死机器，
   中断=1 编译不过（缺 `E_IRQ_NFIE`）；
3. 四行 `while(1)`（`ClearEvents`/`ClearEvents_Reg0`/`Reset`）+ 读路径缺 `dmalen >= 0x200` 保护。

⟹ **对上游化的影响**：eMMC 的障碍不只是"厂方风格要重写"，还有**未解决的写路径 bug**。
基于 `mstar-fcie.c` 重写时这个 bug 同样要解决，但新结构（1000 行 vs 15,117 行）更容易定位，
而且这 42 个补丁把**所有试过并否掉的假设**都记下来了（ADMA、中断模式、ClearEvents、DMA 长度），是现成的资料。

### 待修正：已发出的 cover letter 有一处过度陈述

批次 1 的 cover letter 写着 "eMMC and USB have drivers that work on this board" ——
对 USB 成立（host 可用、WiFi 挂在上面），**对 eMMC 不成立**（只读）⟹ v2 时应改为
"eMMC reads work but writes do not"。
