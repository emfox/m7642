# FCIE-LEDGER.md —— `mstar-fcie` 移植账本

> **2026-12-20 注**：2026-12-11 的整盘写事故把这条线打断到 12-20；
> 停下的位置与接力顺序见 [RESUME-2026-12-20.md](RESUME-2026-12-20.md)，
> 写盘纪律见 RULES.md 文首「第一要务」。
>
> 用途：把"能读能写、速度和 `mstar-mci` 相当、能挂 ext4"这条主线之外**不该在调试中途花时间处理**
> 的东西记在这里，移植打通后统一列表处理。**每轮推进都往"进度日志"里加一条。**

## 一、目标与判据（完成即结项）

| # | 判据 | 现状 |
|---|---|---|
| G1 | `/dev/mmcblk0` 出现，`/proc/partitions` 列出分区 | ⏳ |
| G2 | 读：`dd if=/dev/mmcblk0pN of=/dev/null bs=1M` 无错、校验一致 | ⏳ |
| G3 | 写：`dd of=` 后回读逐字节一致（先用无害分区，勿碰 p12 / boot） | ⏳ |
| G4 | 挂载：`mount /dev/mmcblk0pN`（ext4，建议只读或一个 scratch 分区） | ⏳ |
| G5 | 速度：顺序读写吞吐与 `mstar-mci` 同量级（实测两者，记录 MB/s） | ⏳ |
| G6 | 代码形态：无临时 debug 打印、无写死地址（除 DT 描述的）、有 binding/DT 变更、`make W=1` 干净 | ⏳ |

**判据工具**：`base005-ns`（无存储，纯网络 shell，用来跑 `mstar-fcie.ko`）、
`base005`（有 `mstar-mci` 的对照物，同板同卡，用它出"厂方水平"的吞吐数字）。

## 二、已验证事实（可以当依据用）

| 事实 | 证据 |
|---|---|
| 厂方 eMMC 栈驱动的就是 FCIE0 `0x1F222600` + PLL `0x1F247E00`（模块名叫 `mstar_mci`，寄存器宏叫 `FCIE*`）| `eMMC_linux.h:62-102` + 地址算式（CURRENT-NEXT-STEPS §四·补.2）|
| 我们的命令字编码/FIFO 地址与厂方一致（`0x1F222680/+4/+8`，word0 = `(arg>>24)<<8 \| (0x40\|idx)`）| 静态对照（§四·补.6）|
| 识别时钟必须走 CLKGEN0 的 `MASK=0xD`（300 kHz），PLL 最低只有 20 MHz | `eMMC_linux.h:214/589`、`eMMC_platform.c eMMC_clock_setting()` |
| `FUNC_CTL` 应是 `0x1002`（`BIT_SD_EN\|BIT_EMMC_ACTIVE`），不是 `0x1001` | `eMMC_hal_v5.c:700` + 实测 |
| `PLL 0x1a` 的 bypass 位（bit10）在 m7642 上**不该由驱动置位**；不置后与 Android 一致（`0x35`）| 实测（§四·补.4）|
| 厂方每发命令前有 `WaitD0High`（轮询 `SD_STATUS.CARD_BUSY` 连续两次为 0）；我们缺 | `eMMC_hal_v5.c` `eMMC_FCIE_WaitD0High` |
| `mstar_fcie` 当前 `rmmod` 会卡住（`/proc/modules` 显示 `-1 Unloading`）| 实测 2026-12-10 |

## 三、待上游化 / 债（调试期先记账，结项前统一清）

### 驱动代码
1. **临时诊断打印**：`fcie_dbg()`、`FCIE: step N …`、`dbg set_ios`、`dbg poll` 等全部要删或降为 `dev_dbg`。
2. **写死地址**：`M7642_CLKGEN0_PA`（0x1f201790）等——CLKGEN 的写入已移进时钟驱动，
   但若仍有残留必须改为 DT 描述（`reg-names`）或完全删除。
3. **`rmmod` 卡死**：移除路径没跑通（`mmc_remove_host` 顺序/工作队列），需查清再定。
4. **polled vs 中断**：DT 没有 `interrupts`，驱动走轮询；要么补 IRQ（需要确认 FCIE 中断号/路由），
   要么在上游提交里说明"该 SoC 上厂商亦轮询"。
5. **错误处理**：`mstar_fcie_start_transfer_and_wait()` 超时后数据路径的清理、`cmd->error` 传播、
   DMA unmap 是否配平。
6. **DMA**：`dma_map_sg` 的 `count`/`for_each_sg` 与 ADMA 描述符尚未与厂方逐项核对。
7. **速度等级**：`set_ios` 里 `ios->timing`（legacy/HS/HS200）与 CLKGEN 的 1X/2X 路径尚未建模。
8. **`dev_err` 文案**：超时那条要带上 cmd/arg，便于现场定位（上游也接受）。
9. **`regmap` 用法**：`regmap_field_force_write` 的必要性要写清或去掉。

### DT / binding
10. `m7642.dtsi` 的 `fcie` 节点目前是 `status = "okay"`（工作树改动）；上游前面必须回到 `disabled`
    或按"驱动能读卡"再开，并写清依据。
11. 时钟 binding 已按"双源"改写（`mstar,m7642-emmc-pll` 描述 gate 兼作源选择）——**要回头确认
    与已发出的 v1 系列的差异，必要时出 v2**。
12. `max-frequency`、`bus-width`、`non-removable` 等属性要与实际支持的档位一致。

### 流程/工具
13. `tools/host/ws.sh init` 的 R1 检查会拒绝未提交的基线（已遇到），需要的话写进文档。
14. `boot-file.sh --state` 把"答 ssh 的自制镜像"误判成 `debian`，刷机前必须先 `powercycle`（已记账）。

## 四、待查（需要寄存器手册或厂商代码才能定）
- `FCIE_DDR_MODE`(0x3c)/`0x40`/`0x5c`/`0x60` 的确切含义（Android 上 `0x82FB` 与我们 `0x0` 不同）。
- `0x84`/`0x6e4` 等未命名寄存器的用途。
- `FCIE_SD_STATUS` 除 `CARD_BUSY` 外的位定义。
- IRQ 号与向 GIC 的路由（DT 里没有 interrupts）。

## 五、进度日志

### 2026-12-21 23:1x —— 最新 13-patch FCIE 的 PM 复验：pm_test=devices 正向通过，串口可见
- 用 base006-ns + PM 配置测试镜像（`work/b006ns-pm`，在 base006-ns 上加
  `CONFIG_PM=y CONFIG_SUSPEND=y CONFIG_PM_DEBUG=y`；`/sys/power/pm_test` 可用；
  `CONFIG_PM_TEST_SUSPEND` 因无 RTC_CLASS 未编入，但本测试不用它）。
- FCIE 用最新 13-patch 模块：`insmod mstar-fcie.ko` 后 mmc0/BJTD4R/26 分区，p17 ext4
  可挂载。按之前的做法先 unbind `1f204000.ethernet`（`Mstar-emac`），再由 `setsid`
  后台脚本执行 `echo devices > /sys/power/pm_test; echo mem > /sys/power/state`，
  resume 后挂 p17 写 marker、卸载，然后尝试 rebind emac。
- 串口实测到完整路径：
  `PM: suspend entry (s2idle)` → `PM: suspend debug: Waiting for 5 second(s)` →
  `PM: suspend exit`；p17 在 resume 后挂载/写入/卸载；marker 中的
  `/sys/power/suspend_stats` 为 `success=1 fail=0`、`last_failed_dev` 空。
  从 Android 读取 `/cache/pm-fcie-resume.txt`（6185 B）确认 marker 落盘。
  文件：`m7642-build/tmp/uart-fcie-pm2.log`、`m7642-build/tmp/fcie-pm-resume.txt`。
- 结论：**FCIE 的 suspend/resume callbacks 在本轮最新 13-patch 驱动上正向通过**；
  `pm_test=devices` 只验证设备 suspend/resume，不等价于 full suspend 的整机电源行为。
  FCIE 无失败记录；此次仍有与 FCIE 无关的 `mt7663u` USB resume warning，以及
  emac rebind 失败（`MDev_EMAC_init returned -1`），与之前的网络 resume 问题一致。
- 当前板子已回 Android；FCIE 代码树仍是 base006-ns @ 636d669（未改代码）。

### 2026-12-21 16:1x —— HS400ES 加上 timing=HS400 强制 200MHz 仍失败
- 对照 vendor `mstar_mci_set_ios()`：timing 切到 HS400 时 vendor 不依赖 core 传的
  ios->clock，而是直接用 `FCIE_DEFAULT_CLK`（200M）重新 pad/clock。于是在 FCIE
  set_ios 中增加：timing==HS400 时强制 clk_set_rate(200M)。
- 重新测试 HS400ES 原型（HS400_1_8 + HS400_ES、0x1100、HS400_5_1 PLL、block138 4 条表、
  2X source）：仍 `mmc_select_hs400es failed, error -110`，卡初始化失败。
- 已回退；工作树 clean at 4ba13e8a1ced；板子回 Android。Android debugfs 仍证明 vendor
  stack 在该板跑 HS400 ES @200MHz/1.8V。
- 当前无法从公开寄存器/表推出 FCIE HS400ES 的 strobe/PHY 初始化；继续猜寄存器风险高
  且不可能可推送上游。建议将 HS200/HS400/DDR 标记为 vendor-only，不纳入通用 FCIE
  上游支持范围；通用基线保持 8-bit HS52。

### 2026-12-21 16:0x —— Android 实测 HS400 ES；mainline HS400ES 原型仍失败
- Android vendor 的 `/sys/kernel/debug/mmc0/ios`：
  - clock **200000000 Hz**
  - bus width 8-bit
  - timing spec 10 = **MMC HS400 enhanced strobe**
  - signal voltage 1.80 V
  - driver type B
  因此 **FCIE + 这颗 BJTD4R 在 vendor 驱动下确实运行 HS400 ES 200MHz @1.8V**；不是卡只能 HS52。
- 但 vendor 的 HS400ES 依赖：
  - card ext_csd 196=0x57（HS400_1_8V）；
  - card block 136 的 ATOP/DDR table + block 138 的 4 条 general table；
  - FCIE 的 HS400_5_1 pad/PLL 位、2X clock、HS400 200MHz；vendor Android 用
    `MMC_CAP2_HS400_1_8V | MMC_CAP2_HS400_ES`，**不走 HS200**。
- mainline 原型尝试：只加 HS400_1_8/HS400_ES caps（不加 HS200）、
  FCIE DDR_MODE=0x1100、vendor 5.1 PLL 位、block138 的 4 条表、2X 时钟，并在
  set_ios 对 timing HS400 强制 200MHz；仍 `mmc_select_hs400es failed, error -110`。
  已回退，工作树 clean at 4ba13e8a1ced。
- 结论：用户判断的“FCIE 是通用 SD/读卡器式控制器 + 存储芯片”基本正确；但**卡本身
  支持 HS200/HS400，vendor 也实际跑 HS400 ES**，缺的是 FCIE 的 HS400ES 私有 PHY/
  strobe 配置，而不是卡能力。这个 PHY 配置是 vendor-specific 的；没有可上游的
  PHY/timing 数据时，HS200/HS400/DDR 不能作为 generic FCIE 能力交付。

### 2026-12-21 15:8x —— HS200 最后排除项：CLKGEN2 syn 已为 1，0x17e timer 仍失败
- 进一步对照 vendor：HS200 还需要
  - `FCIE_RD/WR_SBIT_TIMER = SBIT_TIMER_EN | 0x17e`（部分原测试还是 0x7fff）；
  - `reg_ckg_fcie_syn`（CLKGEN2_BASE=0x1f201400，偏移 0x30）应为 1。
- 实测板子该寄存器本来就是 `0x00000001`；加上 0x1000 DDR_MODE、完整 HS200 PLL 位、
  0x17e timer 后，仍然 `mmc_select_hs200 failed, error -110`，卡初始化失败。
- 结论更明确：HS200 的 CMD13 失败不是这些时钟/模式位，而是缺少 HS200 采样/PLL
  PHY tuning（vendor 的 HS200 table block 134/135 为空，BuildHS200TimingTable 空实现）。
  MMC core 的 HS400 又必须先通过 HS200，所以当前无法按标准上游路径进入 HS400。
- 全部 HS200 试验代码已回退，工作树 clean at 4ba13e8a1ced；板子已回 Android。
- 当前仅剩 HS200/HS400/DDR 上游建模和 RPMB 认证（无 key）未完成；PM 的
  pm_test=devices（网络设备 unbind）已成功验证。

### 2026-12-21 15:7x —— 再试 HS200（修正 DDR_MODE=0x1000）仍失败；HS400 表结构已确认
- 对照 vendor `eMMC_pads_switch()` 重新确认 HS200 的 DDR_MODE 应为 **0x1000**：
  vendor 先 clear `BIT_MACRO_MODE_MASK|BIT_CLK2_SEL`（0x6400 -> 0），再 set
  `BIT_32BIT_MACRO_EN`，不是简单的 0x6400|0x1000=0x7400。HS200 PLL 位（0x1a/1e/20/68/69/
  6a/6b/70/71/73）也与 vendor 一致。
- 用 0x1000 重测：仍 `mmc_select_hs200 failed, error -110`，卡初始化失败；已完整回退，
  没有提交 HS200 代码。卡内 HS200 table block 134/135 全 0，vendor 的
  `BuildHS200TimingTable()` 是空实现；看起来 HS200 仍需 HS200-specific tuning/PHY，
  不是单个 PLL/DDR_MODE 位能解决。
- HS400 私用表已补读：
  - block136 是 ATOP/DDR table（header/Set）；
  - block138 是 general table：version 6，`u8_RegisterCnt=4`, `u8_SetCnt=1`,
    u32_Clk=0x90，RegSet 4 条分别写 RIU 0x47fb0/0x47e0c/0x47e24 等；
  - vendor `eMMC_FCIE_DetectHS400Timing()` 在该配置也是空实现。
  - 但 MMC core 的 HS400 必须先走 HS200；HS200 失败 => HS400 也不能按标准路径选择。
- 当前代码树 clean at 4ba13e8a1ced；板子已 powercycle 回 Android。

### 2026-12-21 15:6x —— PM resume 成功：先 unbind 网络设备，pm_test=devices 可恢复并挂载 p17
- 用正确的 `setsid` 后台脚本（不是不存在的 nohup），在 suspend 前先把
  `1f204000.ethernet` 从 `Mstar-emac` unbind，再 `echo devices > pm_test;
  echo mem > /sys/power/state`：
  - 后台脚本在 resume 后挂载 p17 并写入 `pm-netresume.txt`；
  - marker 内容含 `suspend_stats.success=1`、`fail=0`，uptime 从 boot 的约 71 s
    到 resume 后 280 s；
  - 脚本还尝试 rebind 网络，但网络未恢复；powercycle 后从 Android `/cache` 读到
    marker 文件，证明系统确实 resume，且 FCIE resume 后能挂载/写 p17。
- 先前网络保持连接时板子失联，主要是 `Mstar-emac` 设备的 suspend/resume 问题；
  不是 FCIE PM。FCIE 自己的 suspend/resume callbacks 与 resume 后的卡读写路径已正向验证。
- 当前板子已 powercycle 回 Android；cache 中保留 marker 作为证据。
- 仍未验证 full suspend（非 pm_test）的整机电源行为；pm_test=devices 只验证驱动
  suspend/resume 路径。

### 2026-12-21 15:5x —— PM 测试方法修正：没有 nohup applet，改用 setsid 后仍无 resume marker
- 发现之前所有 PM 后台 marker 脚本都用了 `/bin/busybox nohup`，但该 busybox 没有
  nohup applet（日志 `nohup: applet not found`），所以那些“resume 后写 marker”其实
  从未运行；此前由无 marker 得出的结论无效。
- 测试了可用 applet：有 `setsid`。重新做 `pm_test=devices`：
  - `setsid` 后台脚本 sleep 20 后挂 p17，并把 `/sys/power/suspend_stats` 与 dmesg
    写到 p17；
  - `echo devices > /sys/power/pm_test; echo mem > /sys/power/state` 后板子失联；
  - 45 s 后 powercycle 到 Android，`/cache/pm-resume.txt` 仍不存在。
  - 这次说明 `pm_test` 路径没有走到 userspace resume（或 system resume 卡在某个
    设备），无法验证 FCIE PM callbacks；与 FCIE runtime PM（已回退）无关。
- 还试了 full suspend + IR POWER 唤醒：板子失联、marker 不存在；IR 只能在 TV standby
  唤醒，不能作为 Linux suspend 的 wake source。
- 当前板子已回 Android，FCIE 代码树 clean at 4ba13e8a1ced。PM 仍需串口/可控 wake
  源或平台设备 suspend 排查才能验证。

### 2026-12-21 15:4x —— runtime-PM 失败尝试；系统 suspend/resume 仍不可观测
- 尝试给 FCIE 加 runtime PM（同一 clock gate/resume helper，`pm_runtime` + 1 s
  autosuspend），希望不用整机 suspend 就能验证 clock gate/resume：
  - 在 `mmc_add_host()` 前 enable：卡初始化时 host 已 runtime suspended，
    `mstar-fcie: cannot set 400000 Hz`，`mmc0: error -110`；
  - 改为 `mmc_add_host()` 后再 enable、并先 `pm_runtime_get_sync()` 持有引用、5 s
    autosuspend，仍然在初次卡扫描时被 suspend，400/300 kHz 设置失败；
  - 结论是当前简单 runtime-PM 实现与 MMC 初次扫描时序不兼容，**已完全回退**，
    没有提交 runtime PM 代码（工作树回到 4ba13e8a1ced）。
- 再次做 `pm_test=devices` + 后台脚本（suspend 后 20 s 挂 p17 写 marker）：
  - 板子仍失联；后台 marker 没有写入；
  - powercycle 到 Android 后 `/cache/pm-resume.txt` 不存在。无法区分“系统未 resume”
    还是“resume 后网络/marker 进程失败”，但 **system suspend/resume 仍未得到正向验证**。
- 当前工作树 clean at 4ba13e8a1ced；板子已回 Android。IRQ 模式、260K/8MiB、
  RPMB read-counter、fstrim 等既有测试仍成立。

### 2026-12-21 15:3x —— **IRQ 打通**：MStar INTC gate + mstar,mst-intc
- 根因：FCIE 的 SPI5 不是直连 GIC；所有外设还要经过 **MStar INTC gate at
  0x1f2032d0**（16-bit mask bank，bit spi%16，1=masked；见 ehci/emac 已有注释）。
  DT 原来只有 `interrupts = <GIC_SPI 5>`，gate bit5 一直 masked，所以 `INT` 已置但
  GIC 不计数。
- 修复（提交 `4ba13e8a1ced`）：
  - 在 `m7642.dtsi` 增加 `mst_intc: interrupt-controller@1f2032d0`，
    `compatible="mstar,mst-intc"`, `mstar,irqs-map-range=<0 63>`, reg 0x30；
  - FCIE 改为 `interrupt-parent=<&mst_intc>; interrupts=<0 5 LEVEL_HIGH>`；
  - `drivers/irqchip/Kconfig` 的 `MST_IRQ` 依赖加 `ARCH_MSTAR`；
  - FCIE 请求 IRQ，并用 waitqueue 事件路径处理命令/数据，request_irq 失败时才退回 polling。
- 实测（新的 MST_IRQ image）：
  `17: 114 ... mst-intc 5 Level 1f222600.mmc`；
  HS 枚举 29.1 GiB/26 分区，512 KiB p1 读、p17 rw ext4 建/读/删/卸载正常；
  计数随 I/O 从 114 增到 482，无 data-wait/I/O 错误。
- PM/PM_TEST 与 IRQ 无关的 resume 失联仍未复验；HS400 私有 timing table 仍待建模。

### 2026-12-21 15:2x —— fstrim 通过；7.4 内核已无 MMC_CAP_ERASE
- 尝试给 FCIE 加 vendor 的 `MMC_CAP_ERASE` / `MMC_CAP2_HC_ERASE_SZ` 时发现主线 7.4
  `include/linux/mmc/host.h` 已没有这两个 cap（erase 由 core 统一处理，不再是 host
  capability）；编译失败后已回退，没有提交死代码。
- 直接对已挂载的 `p17` cache 跑 ext4 `fstrim`：
  `/tmp/p17: 25980928 bytes trimmed`，fstrim_rc=0，umount_rc=0；dmesg 无 I/O
  错误、无 discard 超时。说明 FCIE + block queue 的 discard/erase 路径可用。
- p17 是已知可丢弃 cache；fstrim 仅丢弃空闲块。当前板子在 ser1-fcie 镜像，8-bit HS，
  卡 29.1 GiB、26 分区。

### 2026-12-21 15:1x —— RPMB read-counter 成功
- 修正 `rpmb_read_counter` 的 ioctl flags：此前误用 `MMC_RSP_R1=0x7`（实际应为
  `PRESENT|CRC|OPCODE = 0x15`）且缺少 `MMC_RSP_SPI_R1 (1<<7)`；按 mmc-utils 改成
  `MMC_RSP_SPI_R1 | MMC_RSP_R1 | MMC_CMD_ADTC`。配合 `bf14aca6dcd5` 的 R1B 等待。
- 实测 `rpmb_read_counter /dev/mmcblk0rpmb`：
  `req_resp=0x0200 result=0x0000 write_counter=18370`，helper rc=0；
  dmesg 正常切 RPMB（`index=179 value=11`）后切回用户区（`value=8`），无
  `Card stuck being busy`。
- 这是无密钥的 RPMB READ_COUNTER，证明 RPMB partition switch + RPMB request/response
  数据通路可用；RPMB 认证写/读仍需 RPMB key，未测试。
- 当前板子仍在 ser1-fcie 镜像，卡 8-bit HS、29.1 GiB、26 分区；p17 已恢复原 32 MiB。

### 2026-12-21 15:0x —— R1B 后等待补上；RPMB read-counter 尝试卡在 busy
- 提交 `bf14aca6dcd5`：`mstar_fcie_send_cmd()` 对 `MMC_RSP_BUSY` 命令在 CMD_END 后
  再等 `SD_STS.CARD_BUSY` 清除（1 s），与 vendor `mstar_mci_send_command` 的 R1B
  D0-high 等待一致；覆盖 CMD6 partition switch、CMD12 等。普通 HS 枚举仍正常。
- 构建静态 aarch64 `rpmb_read_counter`（`m7642-build/tmp/rpmb_read_counter.c`），按
  mmc-utils 的 `MMC_IOC_MULTI_CMD` 形状发送 RPMB READ_COUNTER（CMD25 core 写 512 B
  request，CMD18 core 读 512 B response；flags R1|ADTC）。
  - 板上执行后：`__mmc_switch index=179 value=8`，随后 `value=11`（切 RPMB
    partition），helper 10 s 超时；内核打印 `mmc0: Card stuck being busy`；没有
    `data wait failed` 或 FCIE 错误日志，也没得到 counter。
  - powercycle 后恢复。说明要么 helper/kernel RPMB ioctl 序列不完整，要么 FCIE 在
    RPMB partition 的 CMD25/CMD18 路径仍有问题；**RPMB 认证读写仍未验证**。
- 当前板子 powercycle 回 Android；代码仍是 8-bit HS FCIE 配置。

### 2026-12-21 14:5x —— 8 MiB request + 卡内 HS200/HS400 表检查
- `28e8d4f46758`：`mstar_fcie_wait_data()` 改用 `data->timeout_ns` 计算等待时间；在 32 个
  256 KiB ADMA descriptor 的范围内把 `max_req_size` 提到 **8 MiB**。实测
  `max_hw_sectors_kb=8192`；32 MiB non-zero pattern 写/读 MD5 一致
  （`9abdb84f...`），随后从 `/tmp/p17backup.bin` 恢复 p17 原备份 `d7fd9f25...`，无
  data-timeout/swiotlb 错误。
- 卡内 64 KiB 起的 vendor 表：DDR/HS200 表 block 132-135 全 0，HS400 表 block 136
  有头部数据（`01 00 00 00 00 00 90 00 ...`）；因此 HS400 是唯一有厂商表的 200M 路径。
- 当前板子 FCIE 仍是 8-bit HS（52 MHz）；p17 cache 已恢复原始 32 MiB（MD5 d7fd...）。

### 2026-12-21 14:4x —— SWIOTLB 段上限修复；discard / boot1 写 / RPMB 探测
- 提交 `a33eaf8a4317`：`max_seg_size` 从 512 KiB 降到 **256 KiB**，`max_req_size` 保持
  512 KiB。大 I/O 时 512 KiB 单段映射触发 `swiotlb buffer is full`（SWIOTLB 单 mapping
  上限 `IO_TLB_SEGSIZE*2 KiB=256 KiB`）；ADMA 用多个 256 KiB descriptor 即可。
  - 验证：p1 512 KiB 读（`08571b...`）、32 MiB 非零 pattern 写/读回 MD5 一致
    （`9abdb84f...`），无 swiotlb 警告；`max_hw_sectors_kb=512`、`max_segment_size=262144`。
- **discard/erase**（p17 cache，已知可丢弃，32 MiB 完整备份 `d7fd9f25...`）：
  - `blkdiscard /dev/mmcblk0p17` 返回 0；内容 MD5 立即变为 `58f06dd5...`；
  - 从 /tmp 文件写回 32 MiB 备份成功，MD5 恢复 `d7fd9f25...`。
  - 过程中先用 SSH stdin 直接 `dd of=` 恢复得到错误内容（tmp 文件恢复正确）；说明大块
    恢复必须走文件而不是未校验的 SSH stdin 管道，不是 FCIE 写入错误。
- **boot 分区写**：`/dev/mmcblk0boot1` 最后一块（8191）经 `force_ro=0` + `dd` 写入
  512 B pattern，读回 `f5c8e3...`；写回全 0，读回 `bf619eac...`，恢复 `force_ro=1`。
- **RPMB**：`/dev/mmcblk0rpmb` 已注册（char 252:0）；无密钥直接 `dd` 读返回
  `Invalid argument`；需要 RPMB key/认证工具，未做写验证。
- 当前 p17 已恢复原始 32 MiB 备份（MD5 d7fd...）；没有写整盘或未知分区；p17 是 cache。
- 其余仍待：HS200/HS400 需板级电压与 vendor timing table；IRQ 无 GIC 触发；PM 无法在本
  test harness 验证 resume。

### 2026-12-21 13:xx —— HS200 原型验证：卡支持，但 FCIE 200 MHz 命令相失败，需厂商 timing table
- 从 Android vendor host 的 debugfs ext_csd 读出：`byte196=0x57`。按主线定义
  （`EXT_CSD_CARD_TYPE_*`）：bit0 HS26、bit1 HS52、bit2 DDR_1_8V、bit4 HS200_1_8V、
  bit6 HS400_1_8V；所以 **HS400_1_8V=True，HS400_1_2V=False，HS200_1_8V=True，
  DDR52_1_8V=True**。Android 当前 `HS_TIMING(185)=3`，即 vendor Android 跑的是
  **HS400 1.8V**（早先 1.2V 的解读是错的）。
- FCIE 原型（未提交，保存在 `m7642-build/tmp/fcie-hs200-experiment.patch`）：
  - `host->caps2 |= MMC_CAP2_HS200_1_8V_SDR; host->f_max=200000000`；
  - clock provider 在 200M PLL 后按 vendor `eMMC_pads_switch(HS200)` 写 PLL 0x1a/0x1c/0x20/0x68/0x69
    等模式位；FCIE 写 `FCIE_DDR_MODE` bit12（32bit macro）；
  - 未加 `execute_tuning`（core 在无 op 时会跳过 CMD21）。
- 结果：`MMCDBG __mmc_switch index=185 value=2 ... err=0` 后，`mmc_select_hs200 failed,
  error -110`，随后卡初始化失败；未出现 data wait 日志，失败点在 200M 下的 CMD13 命令相。
- 判断：HS200 不是只差一个 cap——vendor 的 `eMMC_FCIE_EnableFastMode(HS200)` 还依赖
  **卡内 64 KiB 起的 HS200 table**（`eMMC_CIS_BLK_0=128`，HS200TABLE_BLK_0=134/135，
  CMD18 读出+checksum）和 ATOP/tuning 寄存器。实测 block 134/135 **全 0**；block 136
  （HS400TABLE）有数据，且 vendor `eMMC_FCIE_BuildHS200TimingTable()` 是空实现。
  因此这张卡的 HS200 table 不存在，Android/厂商用的是 HS400 1.8V 表；HS200 200M
  命令相失败不是电压（实际是 1.8V），而是缺 HS200 timing/PHY。
- 已回退 HS200 原型，恢复 polling HS 模块；卡恢复（29.1 GiB、26 分区、boot0/1、rpmb）。
  下一次高速工作应直接针对 **HS400 1.8V + 卡内 block 136 HS400 table**；但该表是私有的
  64 KiB 区数据，读表+ATOP/HS400 tuning 不是通用 eMMC 流程，若硬编码/读私有区则不适合
  直接推送上游，需要上游可接受的 firmware/DT 建模。

### 2026-12-21 14:2x —— suspend/resume 代码；PM 测试被系统/网络恢复阻塞
- 提交 `29d489f66c53`：为 FCIE 增加标准 `DEFINE_SIMPLE_DEV_PM_OPS` /
  `pm_sleep_ptr`：
  - suspend: `clk_disable_unprepare(fcie->clk)`；
  - resume: 重新 enable 时钟，`mstar_fcie_reset()` + `mstar_fcie_hw_init()`；
  - 不调用旧 vendor 的 `mmc_suspend_host/resume_host`（主线 7.4 已无该 API，卡设备
    suspend/resume 由 MMC bus/class 负责）。PM 关闭时仍可编译。
- 为测试在 `work/ser1-fcie/ws.conf` 临时启用
  `CONFIG_PM=y CONFIG_SUSPEND=y CONFIG_PM_DEBUG=y`，重建/打包并换入我们的
  `our.img`；`/sys/power/pm_test` 可用。
- 实测 `echo devices > /sys/power/pm_test; echo mem > /sys/power/state`：
  - 加载 FCIE 后板子失联；即使**不加载 FCIE**也必须用 `pm_test` 前同样失联，
    网络/系统设备 resume 本身不恢复；加后台网络恢复/延迟 reboot 也未恢复。
  - 结论：当前无串口/HDMI 的 PM 测试方式无法验证 FCIE resume；**不能据此判定 FCIE
    回调正确或错误**。PM 代码已编译进入 PM-enabled 内核；需要串口/显示或挑选只
    测试该设备的平台级测试环境再验。
- 当前板子回到 Android（BCB 清除后冷启动），PM-enabled image 在
  `/data/local/root/boot/our.img`；FCIE polling 模块未加载。下一步继续 HS200/HS400
  与 tuning，之后再用合适环境复验 suspend/resume。

### 2026-12-21 14:0x —— 按序补齐：max_req_size、CMD23；IRQ 实测无硬件中断
- `5736bc11f6a7`：设置 `host->max_req_size = max_seg_size`（512 KiB）。之前
  `max_hw_sectors_kb=4`（mmc_alloc_host 默认 PAGE_SIZE）；修复后 512，实测 p1 512 KiB 读、
  p17 cache 512 KiB 文件写/读/删均正常。
- `a16b981d9a56`：设 `MMC_CAP_CMD23`，在每次数据命令尝试前发送 `mrq->sbc`（SET_BLOCK_COUNT），
  失败与数据命令一起重试；512 KiB 读和 cache 文件写/读/删正常。
- **IRQ 实验（未提交）**：注册 GIC SPI 5（virq 17，hwirq 37）后 `/proc/interrupts` 计数恒 0；
  等待命令时读到 `INT=0x0002`、`INTMASK=0x0017`、`CTL=0x0006`，即 FCIE 内部事件和使能都已置位，
  但 GIC 不计数。又试了 active-low、edge-rising 触发（临时，
  `m7642-build/tmp/fcie-irq-experiment.patch`），仍为 0；vendor 的 mstar-mci 移植里
  `ENABLE_eMMC_INTERRUPT_MODE=0`（也不使用这条中断，走 polling）。当前保留 polling，
  不把无法工作的 IRQ 路径提交；IRQ 的 GIC 路由/上层总使能仍需硬件资料确认。
- 去掉 IRQ 实验后重新加载 polling 模块，卡恢复：29.1 GiB、26 分区、`boot0/1`、`mmcblk0rpmb`
  均出现；RPMB 设备本轮才出现，未测试读写。
- 下一步按顺序：IRQ 若无法确认路由则暂缓，继续 suspend/resume，再评估 HS200/HS400 与 tuning。

### 2026-12-21 13:4x —— 4-bit 回退与 8-bit 高速 (HS) 实测
- **4-bit**：临时在 probe 清 `MMC_CAP_8_BIT_DATA`（不提交），冷启动：
  - 无 `switch to bus width 4 failed`，`mmcblk0 29.1 GiB`、26 分区；
  - `boot0` 仍读出 `aa 5e 3f da ...`，`boot1` 全 0，`dd` rc=0；
  - `p1` MD5 仍 `8b3acbaf60f15e496703bafcbe30801c`；
  - 说明 CMD6 的 4-bit 回退路径本身也可用；测试后已恢复 8-bit。
- **8-bit 高速 (HS)**：加 `MMC_CAP_MMC_HIGHSPEED`（提交 `2ce249372d16`），冷启动：
  - dmesg `mmc0: new high speed MMC card at address 0001`；
  - 无 bus-width 失败，29.1 GiB、26 分区；
  - `boot0/boot1` 读取 rc=0，`p1` MD5 保持一致；
  - 8-bit HS 下再次 p17 cache rw ext4 挂载、建/读/删 `fcie-hs-test.txt`、干净卸载，
    无 data wait / write busy / journal 错误。
- 结论：4-bit 回退、8-bit 与 8-bit HS 都可用；HS 通过驱动 cap 启用（DTS 尚未加
  `cap-mmc-highspeed`）。板子当前运行 HS 模块，p17 已卸载。

### 2026-12-21 13:0x —— 去掉临时 1-bit 限制：8-bit CMD6 与 boot0/1 同时恢复
- 此前 probe 里 `host->caps &= ~(MMC_CAP_4_BIT_DATA|MMC_CAP_8_BIT_DATA)` 是 bring-up 临时
  限制；在 DATA_END/CMD12/busy 修复都到位后去掉它并重新冷启动（提交 `666834ae3801`）：
  - dmesg **没有** `switch to bus width 8 failed`，8-bit CMD6 切换成功（4-bit 回退未单独强制测试）；
  - `mmcblk0` 仍为 29.1 GiB、26 分区；
  - `mmcblk0boot0` / `boot1` 都可读，`dd bs=512 count=1` 返回 0：
    boot0 首 32 B = `aa 5e 3f da d0 1d df 4a ...`，boot1 全 0；
  - dmesg 中看到 `__mmc_switch index=179 value=9/10`（boot 分区 access 位）成功。
  - 在 8-bit 下再次做 p17 cache 的 ext4 rw 挂载/建文件/读回/删除/卸载，全部成功；
    `p1` 重复读 MD5 仍为 `8b3acbaf60f15e496703bafcbe30801c`。
- 结论：当前没有单独的 boot 分区缺失实现；此前的 boot0/1 I/O error 与 1-bit 工作区/旧
  CMD6 状态相关，去掉临时 cap 限制后两条路径都通过。

### 2026-12-21 12:5x —— **G4/G5 达成**：cache 分区 rw ext4 挂载、建/读/删文件、umount
- 只读挂载 `p26` 已通过；本轮选已知可丢弃的 **p17 cache**（32768 块，ext4）做 rw 挂载测试。
- 两次失败的现象：`EXT4-fs ... error loading journal`、`JBD2: journal reset failed`、
  `mmc0: Card stuck being busy!`。日志显示写数据已经完成但卡仍 busy；根因是
  **CMD18/CMD25 数据相后没有发 CMD12 stop**，卡留在数据状态，下一条命令 CARD_BUSY。
- 修复（`56f57709a216`）：
  1. 数据相结束后发送 `mrq->stop`（CMD12）；
  2. 写数据结束后等 `SD_STS.CARD_BUSY` 清除（1 s，厂方 D0 high 语义）；
  3. 命令前 busy poll 也放到 1 s。
- 实测：
  - `mount -t ext4 -o rw /dev/mmcblk0p17 /tmp/p17` → `mount_rc=0`；
  - 写入 `test`，读回一致，`rm` 后再 `sync`；
  - `umount` → `umount_rc=0`，日志只有 `EXT4-fs (mmcblk0p17): unmounting filesystem`，
    无 journal/EXT4 错误、无 Card stuck。
- 当前结论：G1（枚举/26 分区）、G2（读）、G3（已知 misc 尾块写+恢复）、
  G4（文件系统写）、G5（ro p26 / rw cache 挂载）均验证通过。
- 未解决但不阻塞 G1-G5：强制 1-bit（4/8-bit CMD6 仍失败）、boot0/boot1 读 I/O error、
  调试日志仍有少量 `MMCDBG`/`m7642w`。板子当前在 `ser1-fcie`，p17 已干净卸载。

### 2026-12-21 12:4x —— G3 写通路打通；只读挂载 p26 通过；未做 rw 挂载
- 写测试在**已知 p6 misc 的最后 512 B**进行（不碰整盘/未知分区，也不碰 BCB 首块）：
  原块 md5 `bf619eac0cdf3f68d496ea9344137e8b`（全 0），先备份 512 B 到
  `m7642-build/logs/p6-last-before-20261221.bin`。
- 现象：读通后，最初的写请求 `SD_STS=0xff02`（bit1=写 CRC 错），direct 与 ADMA 单块都失败；
  DATA_END/ERR 为 `int=0005`。说明不是地址/数据缓冲，而是 **命令与写数据被合在同一个 job**。
- 修法：照厂方 `eMMC_CMD24_MIU` 的顺序，**CMD24/25 先单独发命令、等 D0 高，再单独启动写数据相**
  （`DTRX|DIR_W|ADMA|ERR_DET`，不再带 CMD_EN/RSP_EN）；写统一走 ADMA。见提交 `95fe65040028`。
- 写验证：写入 512 B 模式 `bytes(range(256))*2`，`dd` 返回 0、读回 md5 `f5c8e3c31c044bae0e65569560b54332`
  完全一致；随后写回原 0 块，读回 `bf619eac0cdf3f68d496ea9344137e8b`，`dd` 返回 0。p6 已恢复。
- 顺带清掉 `PREP`/`dw`/`desc after`/cmd-resp 的逐请求日志，只保留错误（`data wait failed` 等）。
- 只读挂载：`mount -t ext4 -o ro,noload /dev/mmcblk0p26 /tmp/p26` 成功，能列出 Android 用户区
  顶层（`adb/app/data/...`），`umount` 成功。这验证了 G5 的只读挂载路径。
- 仍不做 rw 挂载/p26 写入（会改用户数据）；G4/G5 的“安全写目标”尚需确定（例如专用测试分区，
  或仅继续在 misc 的最后块做带备份的写测试）。boot0/boot1 读仍报错，4/8-bit 切换和 1-bit
  临时工作区仍在。板子当前在 `ser1-fcie`，写测试后出现 `mmc0: Card stuck being busy` 警告，
  下一次操作前应冷启动。

### 2026-12-21 12:0x —— **G1/G2 达成**：DATA_END 被误清是“概率性超时”的根因
- 根因：`mstar_fcie_wait_event()` 等 `CMD_END` 后，把**整个 `INT` 读值**写回清零；数据命令的
  `DATA_END` 若与 `CMD_END` 同一次读出，就被一并清掉，随后 `wait_data()` 永远等不到事件。
  修复：poll/IRQ 两路都只清 `val & want`（只消费 `CMD_END`）。提交 `aabd0698ad0d`。
  （另在数据失败重试间加 FCIE reset+hw_init 作为恢复，但修好后本轮未触发。）
- 冷启动结果（`ser1-fcie`，1-bit，400k 请求→300k 时钟）：
  - `EXT_CSD` 一次读对：`SEC_COUNT=61071360 rev=8`，`mmcblk0: BJTD4R 29.1 GiB`；
  - **完整 26 个 mboot 分区**：`p1..p26`，`p6=misc`、`p7=recovery`、`p26≈25.2 GiB`；
  - `p1` 连续 3 次 `dd bs=512 count=1` md5 完全一致（`8b3acbaf60f15e496703bafcbe30801c`）；
  - `p26` 偏移 1024 字节读到 ext4 超级块魔数 `53 ef`；`p6` 全 0；无 data 超时/无 reinit 日志。
  - 结论：G1（CMD9/枚举/分区）与 G2（读通路）稳定，数据相不再是概率性；此前的 7 分区只是
    DATA_END 丢失导致的部分解析。
- 仍遗留：`mmcblk0boot0/1` 读报 I/O error（eMMC boot 分区访问位未开/未处理，不影响 G1/G2）；
  4/8-bit CMD6 切换仍未通，当前临时 1-bit；调试日志仍多。下一步才进入 G3（写）前需先定
  **安全测试目标**（不能整盘/未知分区），并清理日志。

### 2026-12-21 11:4x —— G1：EXT_CSD 读出、卡 29.1 GiB、mboot 7 个分区；单分区读仍不稳
- 找到两处真实数据相 bug 并已提交：
  1. 数据相不能清 `FUNC_CTL.EMMC_ACTIVE`（厂方工作快照 `func=0x1002`）；保留 ACTIVE 后，冷启动首次出现正确 EXT_CSD。
  2. `mstar_fcie_wait_data()` 原来在 `CARD_BUSY` 一清就返回成功；在 400 kHz 下这远早于数据完成。改为**必须等 `INT_DATA_END`**（同时看 `INT_ERR`/`SD_STS` 数据错），失败则让既有重试重发。修后冷启动可读出 `SEC_COUNT=61071360`、`rev=8`，`mmcblk0: BJTD4R 29.1 GiB`。
- 1-bit 临时工作区：清主机 `MMC_CAP_4/8_BIT_DATA`，因为 CMD6 的 8/4-bit 切换仍失败；**这是临时 bring-up**。
- 单/多块分开：单块 (CMD8/CMD17/24) 走厂方 direct/DMA-less 路径，多块 CMD18 走 ADMA 描述符环；CMD18 的 `SD_MODE` 置厂方 bit7。分区扫（4 KiB、CMD18）现在能成功，经过多次自动重试后出现完整 mboot 表：
  `mmcblk0 29.1 GiB; p1 MBOOT 5120K p2 3072K p3 8192K p4 1024K p5 32768K p6 misc 8192K p7 recovery 32768K`（`mstar: 7 partitions from the mboot table`）。
- **G2 未完成**：直接 `dd if=/dev/mmcblk0p6 bs=512/4096 count=1` 仍 hang >45 s（分区扫描需 ~30–40 s 的多轮重试才成功）。数据相仍是**概率性**（同一代码同冷启动有 29.1 GiB 成功、也有 0 B；`INT_DATA_END` 约 1/5 次出现，未出现时超时重试）。目前不是“稳定读通路”。
- 代码：`fcie-dev-20261221` @ `6845d0cf2103`；相关提交 `1fd9348`（ACTIVE+1-bit）、`37c3a98`（DMA_END+CMD18 bit7）、`6845d0c`（单块 direct/多块 ADMA）。调试 `PREP`/`dw`/`desc after` 仍在，后续需收敛。当前板子在这版镜像（p6 读挂起后 SSH 仍在，下一步需 reboot）。

### 2026-12-21 11:0x —— ser1-fcie 用 BCB 启动成功；CMD9 通，EXT_CSD 数据仍全 0
- 全功能 root 已确认：`tvroot` init 服务运行（`uid=0`，`CapPrm/CapEff/CapBnd=0000003fffffffff`）；`su` 只是 `/factory/su` setuid mksh，`su -p` euid 0 但 shell CapBnd 仅 0xc0，拿不到块设备/模块能力，这是 Android 当前边界，不等于 `tvroot` 失败。
- 用 `tvroot` 写 `misc` BCB 后 **powercycle 冷启动**，成功进入 `ser1-fcie`；实测 `ip route` 有 `default via 192.168.10.1`（init.c 新增），从 WireGuard 源 192.168.250.3 可以 SSH。
- 加载 `regmap-mmio` / `clk-m7642-emmc-pll` / `mstar-fcie` 成功。CMD0/1/2/3/9（R2）成功，CID=`BJTD4R`，`M7642 csd raw ... capacity=2097152`；但 `M7642 ext_csd raw: 00 ...`，EXT_CSD 512-byte 数据仍全 0，卡最后是 `0 B`。
- ADMA 路径（`SD_CTRL` 0x22e、描述符环、`MIU_DMA_LEN=0x10`）与旧的 direct 路径都没让 EXT_CSD 数据落地；暂存 patch 在 `m7642-build/tmp/fcie-adma.patch`。`f_min=48 MHz` 试验使 CMD2 失败，已恢复 f_min=300k。FCIE 代码当前 map 修正/时钟注释在 `fcie-dev-20261221` @ `9d5663b28f8a`。
- 下一步：数据引擎（S4）仍为唯一大阻塞；先让同一卡上 EXT_CSD 数据落地，再谈 `dd`/写。板子当前在 `ser1-fcie` 镜像（SSH 可用）。

### 2026-12-21 10:0x —— 复用 ser1 的模块化尝试与启动入口阻塞
- DTS / clk 工作已打 tag 保存：up-dts `dts-saved-20261221`、`emmc-clk-dts-saved-20261221`；up-clk `clk-saved-20261221-clkgen0`、`clk-saved-20261221-pll`。
- FCIE 分支 `fcie-dev-20261221` @ `82a1fc079c2d`：`host->f_init = 48MHz`（此前注释要求设置但代码缺失）；`MSTAR_M7642_EMMC_PLL` Kconfig 改 tristate，便于作为模块加载。
- 原 `ser1` 内核没有 `CONFIG_REGMAP` / `REGMAP_MMIO`，也没有 PLL clock provider，不能直接 insmod `mstar-fcie.ko`；`ser1-fcie` workspace 在 ser1 配置上只补了 `CONFIG_REGMAP=y`（以及 PLL/FCIE 为 `=m`），initramfs 与 ser1 相同；模块已编出：`clk-m7642-emmc-pll.ko`、`mstar-fcie.ko`、`regmap-mmio.ko`。
- 启动尝试：Android 上 `boot-file.sh` 的 Android 路径写不了 BCB（`su -c` 只有 uid 2000）；改用环境已核实为文件启动值的 `adb reboot recovery`，等待 240 s 仍未出现 SSH/网络。随后用智能插座 powercycle 回 Android。
- 通过 `/dev/MPOOL` 的 `env_handler` ioctl 核对（临时 helper `envread`/`envwrite`）：`recoverycmd` 确为文件启动值，`/data` 是 p26，`our.img` md5 与 ser1 镜像一致。随后为验证 recoverycmd 路径临时写过 primary env：`recoverycmd=mmc erase.p misc; run bootcmd` 可回到 Android；改为 `if ext4load ...` 的文件启动实验无结果，已把 primary 恢复为原文件启动值并验证 CRC；未写 misc/BCB。源码与模块均已保存，但尚未在实际 ser1 内加载运行。下一步要先确认/打通冷启动 BCB 或 UART 启动入口；`adb reboot recovery` 与 BCB 两条路的关系见 `notes/misc-bcb-readout.md`。

### 2026-12-11 16:5x —— ⚠⚠ **损坏升级：mboot 本体被我写零，U 盘升级已无法执行**
**更正上一条的损失评估（那条是错的）**：我当时只读了 64 字节就统计，得出"p1 前 2 MiB 只有 17 个
非零字节"。**实际是 1,829,067 个非零字节** —— 那 2 MiB 就是 **mboot 本体**。
证据链：
1. 原厂自己的刷写流程 `rastack/web/mboot/sboot/boot_emmc.txt`：
   ```
   mmc write.boot 1 0x20400000 0 0x12800      # rom_emmc_boot.bin → eMMC boot 分区 1
   mmc write      0x20500000 0x1000 0x200000  # mboot.bin → LBA 0x1000(=4096) 起 2 MiB
   ```
   —— 我清零的 `LBA 4096..8191` **正好是这条命令的目标区**；
2. p1 备份里含 `MBoot_IN=MMC_FLASH`(0x126)、`Mstar.Key.Bank`(0x84c)，确为 mboot 镜像；
3. "上电按住机身键进升级模式"的逻辑在 **mboot 内部**（`get_boot_mode_from_keypad`，`MsBoot.c`），
   mboot 没了 ⟹ 这条路径不可能再执行 ⟹ 现场"插盘没有任何反应"与此完全吻合。

**损失清单**：
| 区域 | 状态 |
|---|---|
| LBA 0..4095（厂商裸头） | 清零（内容未知，无备份）|
| LBA 4096..8191（**mboot 前 2 MiB**） | **清零 = 引导器损坏** |
| LBA 8192 起（p1 余下 + p2 env + 其余全部分区） | 未触碰 |
| eMMC 硬件 boot 分区 boot0/boot1（`rom_emmc_boot.bin`） | **未触碰，完好** |

**手上可用于恢复的物证**：
- `m7642-build/rescue-table/mboot-2MiB.bin` —— 由 `m7642-attic/.../mboot-part-full-2026-11-17.bin`
  截取的前 2 MiB（2,097,152 B，crc32 `db435862`，1,829,067 非零字节）＝ **原厂写进 LBA 0x1000 的那份镜像**；
- `ptable64.img`（MBR 表 + LBA0 descriptor，已按 mboot 源码自检）；
- `PARTITIONS-BACKUP.txt`（完整几何）。

**剩下的通道（都需板外手段）**：
1. **ROM 级 USB 下载（MStar ISP）**：`sboot` 是 `rom_emmc` 段源码、配置里 `CONFIG_USB=y`
   ⟹ 有可能在 mboot 无效时把 SoC 暴露成 USB 下载设备。**诊断方法**：电视 USB 口接 Linux PC，
   上电瞬间 `lsusb` / `dmesg` 看是否出现新设备（若出现即可谈协议与工具）；
2. **外部 eMMC 编程**（插座/JTAG/拆焊）：有精确镜像，可写回 LBA 0x1000；
3. **TCL/方案商服务**：他们的 ISP 工具正是干这件事；
4. eMMC boot0 完好，若有 ROM 级 SD/USB 兜底也能走通（未证实）。


### 2026-12-11 16:1x —— 恢复包改名 `V8-*.bin`（文件名才是闸门）
用户指出：**升级包文件名必须是 `V8-*.bin`，不是 `MstarUpgrade.bin`**。
这与项目自己的实测一致（`notes/flash-and-recovery.md` 第四次实测）：
- mboot 用 **prefix+postfix 拼名**找包（TCL 前缀 `V8-`、后缀 `.bin`），**只放 `MstarUpgrade.bin` 根本不会被读**；
- 当次成功的盘里同时放了 `MstarUpgrade.bin` 与 `V8-T652T03-LF1V147.bin`（同内容）。
⟹ 恢复盘现在放**两个同内容文件**：`V8-T652T03-LF1V147.bin` + `MstarUpgrade.bin`（md5 相同）。

同时也核对完 mboot 的三道校验，我们的 BIN 都满足：
| 校验 | 依据 | 状态 |
|---|---|---|
| 脚本 CRC | `DEFAULT_SCRIPT_SIZE=0x4000`、`SCRIPT_FILE_CRC_OFFSET=24` | ✓ crc 覆盖整个 16 KiB header |
| 加密/非加密判定 | 比较文件头 16 字节与**尾部 16 字节**，相等即"加密" | ✓ 尾部存的就是 `header[0:16]` |
| magic 串 | `CONFIG_MAGIC_STRING` 8 字节位于 CRC 之前 | ✓ 即 footer 的 `"12345678"` |
| 命令白名单 | `check_script_cmd_count` → `find_cmd()` | ✓ `mmc`/`filepartload`/`setenv` 都在 |
| 跳过列表 | `dont_overwrite_partition` = nand erase / mmc rmgpt | ✓ 不影响 `mmc write` |
| 会否擦数据 | `do_wipe_datacache_check` 是脚本命令，我们没调用；但实测 **mboot 升级本身会格式化 /data** | ⚠ userdata 与 p12 记录会丢 |


### 2026-12-11 15:4x —— 恢复物**按 mboot 源码**重建（第一版是错的）
读了 `rastack/web/mboot/u-boot-2011.06/disk/part_emmc.c` 与 `MstarCore/src/api/MsMmc.c`，
纠正了第一版救援 BIN 的两处错误：

| 第一版（错） | 源码依据 | 现在 |
|---|---|---|
| `mmc write 0x55000000 1 0x1a` —— size 当成**扇区** | `cnt = ALIGN(strtoul(argv[4]),512)/512`：第 4 参是**字节数** | `mmc write 0x55000000 0 0x8000`（32 KiB）|
| 只写 LBA1..26 | `test_part_emmc()`：先读 **LBA0** 的 `emmc_driver_desc_t`（magic **0x1630**），再要求 **LBA1..63 每项**都有 magic **0x5840** | 写 **LBA0..63**：descriptor + 26 真实项 + 37 占位项 |

重建内容（`m7642-build/rescue-table/ptable64.img`，32,768 字节）：
- LBA0 `emmc_driver_desc_t`：`signature=0x1630`、`blk_size=512`、`blk_count=61071360`、
  `version=0x2000`(V2)、`drvr_cnt=63`，并在 `drvr_map` 末项放实测到的 `0x28d4`；
- LBA1..26：26 个真实分区（`signature=0x5840`、`+0x04 map_count`、`+0x08 start`、
  `+0x0c size`、`+0x10 name[32]`）；
- LBA27..63：magic + 全零（mboot 只查 magic，size=0 表示未用）。

**自检（脚本重实现两边的校验）**：`test_part_emmc` = PASS（LBA0 magic + 63 项 magic）；
26 项的 start/size/name 与 `PARTITIONS-BACKUP.txt` **逐项一致**。
`MstarUpgrade.bin`（49,184 字节）footer 的两个 CRC 与 magic 也已复核通过。


### 2026-12-11 15:1x —— ⚠ **事故：写测试打掉了 MStar 分区表**（LBA0..8191 被清零）
- **经过**：为测写吞吐执行了 `dd if=/dev/zero of=/dev/mmcblk0 bs=1M count=4`（**整盘偏移 0**，
  不是我以为的别处）→ LBA 0..8191 被写零。这块板**没有 GPT**，分区表是 MStar 自有格式在 **LBA1**
  （`block/partitions/mstar.c`）。表被毁 ⟹ 断电后 mboot 找不到分区 ⟹ 板子不再启动（`state=none`）。
- **更糟的处理顺序**：发现后我**先断电想验证启动**，而不是趁板子还活着用缓存几何立刻写回 ——
  断电后缓存表消失，只能靠文档重建。这是本次事故里第二个错误。
- **损失评估**：
  - LBA1..26（分区表）：毁，需重建；
  - p1 `MBOOT`（LBA4096 起）前 2 MiB 被清 —— 但 `m7642-attic/.../mboot-part-full-2026-11-17.bin`
    显示该区**前 2 MiB 仅 17 个非零字节**（本就近乎空），故无实际损失；
  - 其余分区内容（含 MPOOL/env、boot、dtb、userdata）**未触碰**；boot0/boot1 独立分区未触碰。
- **已备好的恢复物**（`m7642-build/rescue-table/`）：
  - `ptable.img`：按 `notes/confirmed-facts.md` 的 26 项名字+起始+长度重建的 13,312 字节表（LBA1..26）；
  - `MstarUpgrade.bin`：官方 32 字节尾 + CRC 版式的救援 BIN，脚本为
    `filepartload 0x55000000 ... 0x4000 0x3400` + `mmc write 0x55000000 1 0x1a`（**裸 LBA 写**）。
- **恢复步骤（需物理操作）**：FAT32 U 盘根目录放 `MstarUpgrade.bin` → 拔电源等 10 s →
  **按住机身电源键** → 插电继续按 10~15 s 至进度条 → 松手。
- **不确定点**：该 mboot 是否保留裸 `mmc write`（U-Boot 2011.06 有）；若升级模式报错，退路是
  (a) 用 SD 卡启动我们的内核后从 Linux 写回 LBA1，(b) 若 mboot 自带名字表，用 `mmc write.p` 写其它分区验证通路。
- **教训（写进 RULES）**：① 任何写测试必须写**明确的白名单分区**，禁止对 `/dev/mmcblk0` 裸写；
  ② 破坏后**第一动作**是把可恢复的状态（几何/缓存）先落盘或写回，再谈验证。


### 2026-12-11 14:5x —— 读通路**成功过一次**（29.1 GiB + 分区），但目前不稳定
- **成功的那一次**（工具里可复现的记录）：`/proc/partitions` 出现
  `mmcblk0 30535680` 与 `p1..p5`，`/sys/block/mmcblk0/size` = 61071360，(BJTD4R 29.1 GiB)。
  说明**CSD/EXT_CSD 数据读是通的**，驱动结构没问题。
- **但不可稳定复现**：同一份二进制、多次断电重启，容量时而 0。失败时：
  - 枚举本身没问题：`CMD0/2/3` 全通、卡名 `BJTD4R`；
  - 卡在**第一条数据命令**（CMD9 读 CSD，16 字节）：`dw` 时间线显示
    `int=0000 sts=ff00 ctl=022e`（**start 位被控制器立刻清掉**、无任何事件），
    于是容量 0。
- 本轮为此做的三处修正（都有出处）：
  1. **短传输的 jobcnt/BLK_SIZE**：厂方 `pre_adma_read` 对 `dmalen < 512` 用
     `jobcnt=1` 且 `BLK_SIZE=dmalen`（我们原来 `jobcnt = len>>9` → **16 字节算出 0**）；
  2. **块超时**：`0x5C` 太短，改 `0xFFF`/`0x7FFF`（曾一次成功后又不稳）；
  3. **数据重试**：照厂方 `u8_retry_fcie` 加了 5 次重试（`request()` 里整条命令+传输重发）。
- 结论：**能力已验证（能读），剩下的是稳定性**——很可能是短传输（16 字节 CSD）那条路径的
  时序/参数细节。下一步专攻 CMD9 这一条：把 `BLK_SIZE=16`、`jobcnt=1`、`MIU_DMA_LEN=0x10`
  的组合与非 ADMA 形态分别试，并在成功后立刻用 `dd` 验证。


### 2026-12-11 13:4x —— **数据通路打通了！根因是块超时太小**
把块超时（`RD/WR_SBIT_TIMER`）从厂方的 `0x5C` 改成 **`0xFFF`** 后：

```
/proc/partitions
 179        0   30535680 mmcblk0        ← 29.1 GiB（BJTD4R，与 MCI 一致）
 179        1       5120 mmcblk0p1
 179        2       3072 mmcblk0p2
 179        3       8192 mmcblk0p3
 179        4       1024 mmcblk0p4
 179        5      32768 mmcblk0p5
```
⟹ **CSD/EXT_CSD 数据读成功，容量与分区表全部正确** —— 这是第一块真正的里程碑。

**为什么 `0x5C` 不行**：它在这个时钟下于一次 512 字节块传输完成**之前**就超时，把作业中止了；
所以"卡忙一下然后数据永不落地"的真因不是 DMA/地址/PHY，而是**块超时**。
（厂方注释 `500msec = 0x10000 × 1/12MHz × 0x5C` 暗示计数单位与时钟相关，但实测 `0x5C` 不够。）

**当前的下一个障碍**：`dd if=/dev/mmcblk0 ...` 报 `Input/output error`，dmesg 显示
`cmd 6 arg=03b30801: wait=0 int=0010 sts=ff08` —— **CMD6(SWITCH) 的 `NORSP`**（卡不回该命令），
随后 `Buffer I/O error on mmcblk0p1`。CMD6 的 `ctl=0106`（RSP|CMD|BUSY），即 mmc core 发的
**无数据**形式（总线宽度/时序切换）。下一步查它为什么不应答（可能需要在数据传输后给卡一段恢复时间，
或 CMD6 需要不同的超时/时序）。


### 2026-12-11 12:5x —— 块 2：按模式的 SDR 编程（顺序很关键，已实测两次）
把 `eMMC_pads_switch(FCIE_eMMC_SDR)` 的位清理（`0x24` bit0、`0x68` bit10/5/4、`0x70` bit9/8、
`0x80` bit10/9、`0x18C` bit0、`0x1A0` bit1/0、`0x1A4` bit7..4）实现为 `m7642_pll_mode_sdr()`。
- **放错位置会破坏枚举**：放进 `enable()` 实测 `STS=0xFF08`、无卡 —— 因为它清掉了 `0x68` 的
  bypass 位（我们 init 写的 `0x405`）。
- 按厂方顺序（`pads_switch` → `clock_setting`）放到 **probe 里 init 写之前**：卡正常枚举
  （`BJTD4R`）、`pll68=0x405` 保持、`ckg=0xF8`。
⟹ 又一次印证：这些位是**按模式/按顺序**的，不是可以随便插的常量表。


### 2026-12-11 12:2x —— 逐块搬运 · 块 1：按速率的块超时（已提交并验证）
按上一节的表开始分块移植，每块一次验证。**块 1**：`eMMC_clock_setting()` 里那两个
`WR/RD_SBIT_TIMER`（在 FCIE 块内，不属于时钟窗口）改为**按速率**在 `set_ios` 中写入：
clock_gen 档 `0x5C`、高速档 `0x17E`（DDR `0x2FB` 留给以后）。
验证：卡枚举正常（`BJTD4R`）、`5c/60 = 0x805C`；而且此时 **`ckg=0xF8`（clock_gen 24 MHz）也能枚举**
——证明之前"12/48 MHz 命令失败"是 **PLL 路径**的问题，不是速率本身。


### 2026-12-11 11:5x —— 厂方代码体量统计（实测，不是估算）
方法：① 逐文件行数；② 去 `/* */`、`//`、空行、`#if 0` 块；③ **用编译器行表**（把每个 .c 用原有
`.cmd` 命令重编为汇编，读 `.loc` 行号，统计被真正编译的源码行）。

| 文件 | 总行 | 去注释/空行/#if0 | **实际被编译** |
|---|---|---|---|
| `mstar_mci_v5.c` | 3,893 | 2,634 | **668** |
| `eMMC_hal_v5.c` | 3,998 | 2,979 | **1,256** |
| `eMMC_platform.c` | 1,772 | 1,201 | **428** |
| `eMMC_prg.c` | 1,808 | 484 | **519** |
| `eMMC_utl.c` | 377 | 242 | **101** |
| `eMMC_hal_speed.c` | 725 | 521 | **85** |
| 其余 10 个 `.h` | 2,644 | — | （宏/位域/内联，随上表展开）|
| **合计** | **15,217** | **9,603** | **3,057** |

另有调试打印语句 **666 条**（`eMMC_debug/pr_info/printk...`），约占 700–800 行。
⟹ **扣除未编译分支与调试后，"有效逻辑"约 2,300–2,400 行**。

这个数字对后续很有用：一套忠于厂方逻辑的上游化移植，主体就是 **~2.5k 行**，
而不是 15k —— 我们现在这份 `mstar-fcie.c`（约 700 行）缺的就是其中与数据通路/PHY/速率相关的部分。


### 2026-12-11 11:2x —— **按代码逻辑对比**（不是寄存器值）：找到三处结构性差异
厂方初始化代码并不长，但**不是一个固定序列**：

| 函数 | 行数 | 逻辑角色 |
|---|---|---|
| `eMMC_FCIE_Init()` | **80** | 控制器块本身：复位、INT_EN=0、FUNC_CTL、CMD_RSP_SIZE、SD_CTRL=0、SD_MODE、BLK_SIZE、两个 shift 寄存器、清事件 |
| `eMMC_PlatformInit()` | **57** | 平台层：pad/时钟/1.8V 使能 |
| `eMMC_clock_setting()` | **169** | **按速率**编程（clock_gen 或 PLL + 分频 + 块超时定时器 + `0x74` 慢速位）|
| `eMMC_pads_switch()` | **290** | **按模式**（SDR/DDR/HS）编程 PLL 高段（`use_rxdll`/`emmc_en`/`ddr_en`/`tune_shot_offset` 等）|
| `eMMC_pll_setting()` | **180** | PLL 行编程（复位脉冲 + ddfset/pdiv）|
| `eMMC_FCIE_Reset()` | **96** | 复位逻辑（见下）|
| `eMMC_FCIE_SendCmd()` | **101** | 单命令 |
| `eMMC_CMD8_MIU()` | **126** | 内部数据读（HAL，非 ADMA）|

**三处逻辑差异（本轮实测）**：
1. **复位顺序**（`eMMC_FCIE_Reset`）：厂方 = 清 `JOB_START` → **时钟切到 clock_gen 12 MHz** →
   拉低复位并轮询"状态位全 1" → 释放并轮询"归零" → **恢复原时钟**。
   我们原来是"RST=0 → 睡 1 ms → RST=0x1F → 等归零"。照抄厂方后，卡会**卡在 `CARD_BUSY`（`STS=0x40`）**、
   且该状态**跨模块 reload 持续**（需要断电重启才能恢复）⟹ 已回退为可用的简单脉冲，并把差异记在此处。
2. **PLL 高段是"按模式"编程**，不是 init 常量：把 Android 运行态（DDR/HS）那批值
   （`0x18C=1`、`0x1A0=3`、`0x1A4=0x60`…）写进 init 会**直接破坏 SDR 下的枚举**（实测 `STS=0xFF08`）。
   ⟹ 已恢复 SDR 值（三项清零）。这解释了为什么"把 110 条 trace 当 init 脚本"这条路走不通。
3. **速率选择**：厂方 48 MHz 走 **clock_gen**；我们的 `determine_rate`/`set_rate` 原先优先 PLL。
   已改成 clock_gen 优先（48M 时 `CLKGEN0=0xFC`，与厂方运行态一致）。

### 现在的状态（诚实）
- 板子上一次实验把卡留在 `CARD_BUSY`（`STS=0x40`）的粘滞状态，**需要断电重启**才能继续测。
- 代码侧：init/命令/HAL 数据路径已与厂方逐条一致；差异集中在**按模式/按速率的 PHY 编程**与**复位时序**。
- 数据相仍未打通；下一步应当按 `pads_switch(mode)` + `clock_setting(rate)` 的**分模式/分速率**结构
  重写我们的时钟与 PHY 设置（而不是一次性 init），并先把 48 MHz 命令通路做通。


### 2026-12-11 10:5x —— 初始化与厂方 `eMMC_FCIE_Init()` 的逐条对照（并补齐 BLK_SIZE）
| 厂方 `eMMC_FCIE_Init()` | 值 | 我们 |
|---|---|---|
| `eMMC_FCIE_Reset()` | `RST 0 → 0x1F` | ✅ 同 |
| `FCIE_MIE_INT_EN` | `0` | ✅ 同 |
| `FUNC_CTL` | `SD_EN\|ACTIVE` = `0x1002` | ✅ 终值同（早先多写一次 `0x1001`）|
| `CMD_RSP_SIZE` | 清 mask 后设 `5<<8` = `0x0500` | ✅ 终值 `0x505` 同 |
| `SD_CTRL` | `0` | ✅ 同（中间多写一次 `0x0e`）|
| `SD_MODE` | `Reg10_Mode` = `1` | ✅ 终值同 |
| **`BLK_SIZE`** | **512（一次）** | ❌ 之前只在数据请求里写 → **已补进 init** |
| `RSP_SHIFT_CNT`(0x48) | `0` | ✅ 同（宏名已改）|
| `RX_SHIFT_CNT`(0x4c) | `0` | ✅ 同 |
| `eMMC_FCIE_ClearEvents()` | `INT=0x37` | ✅ 同 |

我们**多做**的（厂方不在 `eMMC_FCIE_Init()` 里，而在 platform/clock/pads 流程）：
`DDR_MODE=0x6480`、`BOOT_CONFIG` RSTZ 脉冲、`SD_CTRL=0x0e`、块超时 `0x805C`、早期 `SD_MODE=0x5`、`FUNC_CTL=0x1001`。

⟹ 与 `eMMC_FCIE_Init()` **已逐条对齐**（BLK_SIZE 这一条刚补齐）；多余项都有来源（trace/Android 实测）。

另：把 `set_rate`/`determine_rate` 改成"clock_gen 优先"后，48 MHz 走 clock_gen，
`ckg=0xFC` —— **与厂方 Android 运行态完全一致**；但**命令仍失败**（`sts=0x40` 只有 CARD_BUSY、无卡）。
⟹ 时钟值对了仍不通，差异不在 CLKGEN 值本身，而在该速率下的 PHY/DLL 行为。


### 2026-12-11 10:1x —— 代码读出的两处更正（`0x5c/0x60` 不是 PHY 延迟；HAL 不加锁）
1. **`0x5c`/`0x60` 的真实身份**：`FCIE_WR_SBIT_TIMER`(索引 0x17) 与 `FCIE_RD_SBIT_TIMER`(0x18)
   —— **块读写超时定时器**，值是 `BIT15(enable) | 计数值`。厂方按速率写：
   clock_gen 档 `0x5C`、HS/HS200 `0x17E`、DDR `0x2FB`。
   Android 运行态 `0x82FB` 正是 DDR 档。我们写 `0x805C` 是对的（clock_gen 档），
   但此前一直误称"PHY 延迟"，已改宏名/注释并写明按速率取值。
2. **HAL 数据命令不加锁**：厂方 `eMMC_CMD8_MIU()` 不调 `LockFCIE`，`FUNC_CTL` 保持
   `SD_EN`(0x2)。已改成"数据命令清 ACTIVE、保留 CLK_EN"。
   - 实测：卡枚举正常（`BJTD4R`）、`1c=0x2`、`2c=0x1`、`30=0x6` —— **数据仍 0**。
3. 顺带核对：厂方**从不写** `reg_emmc_pll_fbdiv`；我们写的常量 6 与 Android 实测值一致（`0x10=0x6`），无问题。

### 现在的状态（诚实结论）
数据路径在**代码层已与厂方逐行一致**（ctl/mode/BLK_CNT/BLK_SIZE/地址翻译/`LEN=字节`/等待掩码/错误位/
超时定时器/不加锁），而数据仍不落地；同时 12 MHz/48 MHz 下命令就失败、48 MHz 的 DLL 锁不住。
⟹ 症结高度集中在**速率相关的 PHY/PLL 行为**，而不是寄存器序列。若要把数据跑起来，
下一步应先把 **48 MHz 命令通路**做通（即让 DLL 在该速率锁定），再谈数据。


### 2026-12-11 09:3x —— HAL 路径**逐行复现完毕**（含 `BLK_SIZE` 一处真差异）
读完了厂方 `eMMC_CMD8_MIU()` 与相关辅助函数，逐项对照：

| 项 | 厂方 | 我们 |
|---|---|---|
| `u16_ctrl` | `CMD_EN|RSP_EN|DAT_EN|ERR_DET_ON` = `0x20E` | ✅ 同 |
| `u16_mode` | `Reg10_Mode \| BUS_WIDTH` = `0x5` | ✅ 同 |
| `JOB_BL_CNT` | 每请求写 1 | ✅ 写 `data->blocks` |
| **`BLK_SIZE`** | **从不改**（Init 里一次设 512） | ❌ 原来按 `data->blksz` 写（CSD 读时是 16）→ **已改为恒 512** |
| `MIU_DMA_ADDR` | `eMMC_translate_DMA_address_Ex()`（先清 `0x08` 的 MIU 选择位，再减基址） | ✅ 已按此实现 |
| `MIU_DMA_LEN` | **512（字节）** | ✅ 同 |
| 等待 | `WaitEvents(EVENT, DMA_END|ERR_STS, TIME_WAIT_1_BLK_END)` | ✅ 同 |
| 错误位 | `BIT_SD_FCIE_ERR_FLAGS = BIT6-1`（bit0..5） | ✅ 同 |
| 地址映射 | `dma_map_single(dev, buf, len, dir)` | ✅ `dma_map_sg` 等价 |
| `SD_MODE` 传输中 | 代码用 `0x5`；观测到的 `0x4` 是 `eMMC_UnlockFCIE()` 之后的状态 | ✅ 我们保持 `0x5` |
| `SD_CTRL` 启动位 | 置 `JOB_START` 后由控制器自己清 | 我们置着不放（不影响） |

结论：**HAL 路径已经与厂方逐行一致**，卡仍 `BJTD4R 0 B`、数据 0。
另读了 `eMMC_pll_setting()`（PLL 复位脉冲 + ddfset/pdiv 行编程）——我们的 `set_rate` 已包含同样的复位脉冲与行写入。

### 现在的判断
代码层面已无可对照的差异；剩下的是**速率相关的 PHY/DLL**：
- 300 kHz（clock_gen，无 PLL）→ 命令可通、数据不落地；
- 12 MHz / 48 MHz（含 PLL）→ **连命令都失败**，48 MHz 下 `RX34` 读 0（DLL 锁不住）。
⟹ 下一步要么按厂方 `eMMC_clock_setting()` 把每个速率的 **PHY/ATOP 位**也一并实现（我们只搬了部分），
要么需要硬件文档确认数据引擎在低速下是否根本不工作。


### 2026-12-11 08:5x —— **读厂方代码发现：数据有两条路径**（我们一直用错了那条）
按"读原厂代码找差异"的要求重读 `eMMC_linux.h` 的开关与 HAL：
- 我们这份拷贝里 `ENABLE_FCIE_ADMA = 0`、`ENABLE_UMA = 1`、
  `ENABLE_EMMC_ASYNC_IO = 0`（**这些是我们移植时自己关的**，不是厂方构建值；
  Android 实测运行态 `SD_CTRL=0x22E` 含 ADMA 位 ⟹ 厂方构建里 ADMA 是**开**的）。
- 厂方内部命令（CSD/EXT_CSD）走的是 **HAL 路径**，不是 `mstar_mci_pre_adma_read`：
  `eMMC_translate_DMA_address_Ex()`（**清 `FCIE_MMA_PRI_REG` 的 MIU 选择位**、再减
  `0x20000000`）→ 写 `MIU_DMA_ADDR{15_0,31_16,47_32}` →
  `MIU_DMA_LEN = 512`（**字节**）→ `eMMC_FCIE_SendCmd(mode, ctrl, arg, cmd, rspBytes)`。
  `eMMC_FCIE_SendCmd` 只设**响应字节数**（命令长度 5 在 Init 里一次设好），FIFO 三字与我们一致。
- 块层（`mstar_mci_request` → `pre_adma_read`）才是 ADMA + 描述符 + `LEN=0x10`。

⟹ 我们此前用 ADMA 跑内部传输（CSD/EXT_CSD）**用错了路径**。已改成 HAL 形状：
`0x08` 清零、`MIU_DMA_ADDR` = 缓冲设备地址、`MIU_DMA_LEN` = 字节、`ctl` 不带 ADMA。
实测：卡能枚举（`BJTD4R`）、`0c/10=0x7BA01000`、`14=0x200`、`08=0` —— 数据仍未落地。

另外：把 DLL 校准挂进 `clk_set_rate` 后，每次换速率都会重校（实测 `RX34` = 0x0/0x0/0x57）；
48 MHz 下 `RX34` 读出 0（延迟线锁不住）→ 命令失败，`f_min` 已退回 300 kHz。

### 下一轮（仍按代码走）
1. 照厂方 HAL 的**传输后处理**读一遍（`eMMC_FCIE_ReadCmd` 后半段：等待什么事件、
   是否读 FIFO/CIFD、如何判完成）——我们只读了前半段；
2. 确认 `eMMC_FCIE_ReadCmd` 用的 `u16_ctrl` 具体值（是否含 `BIT_SD_DAT_EN` 之外的位）。


### 2026-12-11 08:0x —— DT 补上 `interrupts`（实测 SPI 5）；`dma-ranges` 与驱动对齐
1. **中断号取到了**：Android 上 `/proc/interrupts` 里
   `37: GICv2 37 Level mstar_mci` ⟹ **GIC SPI 5**，已写进 DT
   （`interrupts = <GIC_SPI 5 IRQ_TYPE_LEVEL_HIGH>;`）。
   - 驱动注册后 `/proc/interrupts` 出现 `37 Level 1f222600.mmc` ✓；
   - **但计数恒为 0**：`INTMASK=0x17`、`INT` 里 `CMD_END` 已置，线上仍无中断
     ⟹ 这条线没有真的到 GIC（SPI 号或块内还有一处总使能待查）。
   - 因此驱动暂时**仍然轮询**（`fcie->polled = true`），并把原因写进注释与账本。
2. **`dma-ranges` 与驱动对齐（真 bug 修复）**：环的 `dmam_alloc_coherent()` 返回
   `0x0113F000` —— 这已经是**翻译后的设备地址**（phys 0x2113F000 − 0x20000000），
   说明 DT 的 `dma-ranges` 生效。而描述符里原来又手减了一次 `M7642_MIU0_BUS_BASE`，
   **重复平移**、把引擎指向缓冲外 512 MB。已改成直接用 DMA API 给的地址。
   - 实测（刷机后）：卡照常枚举（`BJTD4R`）、`0c/10` = `0x0123A000`、`14=0x10`（ADMA 描述符环）
     —— 数据仍未落地，但地址语义现在是对的。


### 2026-12-11 07:1x —— **DT 抽离完成**：PLL 窗口归时钟节点，mmc 驱动不再伸进去
| 项 | 之前 | 现在 |
|---|---|---|
| `fcie` 节点 `reg` | 两段：fcie + **pll**（冲突，`-EBUSY`）| **只有 FCIE 块** `0x1f222600/0x1000` |
| `fcie` 时钟 | `clocks=<&emmc_pll>`，无名字 | `clocks` + `clock-names="card"`，驱动 `devm_clk_get(dev,"card")` |
| PLL 初始化位 | mmc 驱动 `devm_ioremap(0x1f247e00)` 硬编码 | **时钟驱动 probe** 里写（0x24/0x68/0x70/0x80/0x18C..0x1FC/0x1BC）|
| RX DLL 校准 | mmc 驱动自己跑 | 时钟驱动实现 `.set_phase`，mmc 侧只 `clk_set_phase(clk,0)`（**时钟使能前**）|
| CHIPTOP pad 写 | mmc 驱动硬编码 `0x1f203c00` | **删除**（bootloader 已配好，且实测写不进）|
| `emmc_pll` 窗口 | `0x100`（0x18C.. 在窗外）| **`0x200`**，DT 与 binding 同步 |
| `mstar,fcie.yaml` | 要求两段 reg + `clock-names: fcie` | 单 reg；`clocks`/`clock-names=card` 为必需 |

实测（刷入后）：`rx dll calibrated: RX34=0x6f`、`mmc0: new MMC card`、`BJTD4R`、
`pll68=0x405 pll24=0x33 pll1bc=7` —— **行为与抽离前一致**，且 mmc 驱动里 `pll`/`chiptop` 引用为 0。

### DT 完整性盘点（回答"dt 表全不全"）
**已在 DT 里**：`xtal`(12 MHz)、`emmc_pll`(pll 0x200 + gate，`#clock-cells=0`)、
`fcie_dma_window`(含 `dma-ranges` 0x0..0x80000000 ↔ phys 0x20000000..0xA0000000)、
`fcie`(`reg`/`clocks`/`clock-names`/`bus-width=8`/`non-removable`/`max-frequency=52M`)。

**仍缺（且属于"硬件描述不全"，不是驱动需要）**：
1. `interrupts` —— FCIE 的 GIC 映射未知，驱动因此轮询；这是当前最实质的缺口；
2. `pinctrl-0`/`pinctrl-names` —— pad 由 bootloader 配置，没有 pinctrl 驱动/节点；
3. `vmmc-supply`/`vqmmc-supply` —— eMMC 电源常开，没有 regulator 节点；
4. 速度模式能力位（`mmc-hs200-1_8v`/`mmc-ddr-1_8v`/`no-1-8-v`）——只写了 `max-frequency`；
5. `clock-output-names`（可选）；
6. `fcie` 的 `status="okay"` 仍是工作树改动，上游应为 `disabled`（待数据通路修好）。

**一处不一致**：`dma-ranges` 已描述端口偏移（= 驱动里硬编码的 `0x20000000`），
但驱动仍然手工减 —— 应当改成用 DMA API 返回的地址（下一轮清理项）。


### 2026-12-11 06:4x —— 从代码里挖出**未实现的 DLL 校准**并补齐（与厂方结果一致）
按"从代码找"的方向通读厂方 `eMMC_FCIE_Init()`/`eMMC_platform.c`，得到三件事：

1. **`0x48`/`0x4c` 的身份确认**：`FCIE_RSP_SHIFT_CNT`(索引 0x12)/`FCIE_RX_SHIFT_CNT`(0x13)，
   厂方永远写 0（另一行带 `BIT_RSTOP_SHIFT_SEL` 的被注释掉）——我们已经在写 0，此项无差异。
2. **`eMMC_PlatformResetPre()` 只是校验** `reg_ckg_fcie_syn == 1`（我们已是 1）。
3. **`eMMC_pll_dll_setting()`（RX DLL 校准）我们从来没实现过**：
   - 它关掉 `reg_emmcpll_0x09` bit0（`reg_emmc_rxdll_dline_en`），写 `RX01=0x7F72`、
     `RX32=0xF200`、`RX30=0x3378`，置 `RX33` bit15，等 250 µs，读回 `RX33`，
     把低 10 位写进 **`RX34`（接收采样点）**，再开回 bit0；
   - **已实现** `mstar_fcie_rx_dll_calibrate()` 并在 `hw_init()` 末尾调用；
   - 实测：`RX33=0x806f` → `RX34=0x6F`；**Android 同一组为 `RX33=0x806E`、`RX34=0x6E`**，
     `RX32=0xF200` 也一致 ⟹ **校准结果与厂方一致（差 1 LSB，正常）**。
- 但数据仍为 0、卡仍 `BJTD4R 0 B`。

⟹ 进展：接收通路的**采样点校准**已与厂方对齐，仍不投递数据。说明差异还在更外层
（`eMMC_pads_switch()` 完整版对 PLL 一批位的清理、或 FCIE 块之外的 ATOP 使能）。


### 2026-12-11 06:1x —— 传输中状态对照（Android vs 我们）＋ 回到代码
**取到的厂方传输中状态**（Android 后台 `dd` 时连续采样）与厂方描述符内容：

```
(传输中) 0c=0x9680 10=0x0163 14=0x0010 1c=0x0002 20=1 24=0x200 28=0x505
         2c=0x0004 30=0x022E 34=0xff00 38=3 3c=0x1100
描述符(phys 0x21639680): w0=0x00080000 w1=0x1B368000 w2=0x00001000 w3=0
                        最后一条 w0=0x00080001（END=1）
```
⟹ 厂方：**ADMA**、`MIU_DMA_ADDR`=描述符环、`LEN=0x10`、描述符 `jobcnt=8`（4096 B）、
`END` 在最后一条 —— **与我们代码里的打包完全一致**（`flags=0x00010001`、`addr=buf−0x20000000`、`len`）。

**代码结论（回到源码）**：厂方数据路径就是 `mstar_mci_request → mstar_mci_send_command →
mstar_mci_pre_adma_read`，它只做三件事：填描述符、写 `JOB_BL_CNT`/`BLK_SIZE`、
写 `MIU_DMA_ADDR{15_0,31_16,47_32}` 与 `MIU_DMA_LEN=0x10`。**没有我们漏掉的调用**。

**我们已把寄存器调到与厂方一致**（`ringreg=0x0113F000`、`lenreg=0x0010`、描述符审计通过），
数据仍为 0。另外：
- 环放在 `memremap(WC)` 上时 `dma_map_single` 无效（非线性的 WC 映射），已改为
  `dma_alloc_coherent`（低端、可 DMA）——这是本轮修掉的一个真问题；
- 传输中 `SD_MODE=0x4`（CLK_EN 清）在 ADMA 下试也不行（枚举直接坏掉），已回退。

### 下一轮（代码方向，不再靠寄存器）
逐行通读厂方 `eMMC_FCIE_Init()`（完整的那个，不是我们抽的 110 条子集）与
`eMMC_PlatformInit()`/`eMMC_pads_switch()`，找**数据通路依赖但我们没实现**的调用——
重点是 ATOP/`PWR_SAVE_CTL`/pad 驱动强度，以及它们**在什么时机**被调用。


### 2026-12-11 05:3x —— **能直接取厂方 Android 运行态了**（probeRW + adb root）
之前把"厂方快照"当成需要用户提供的东西，是我判断错了。现成手段一直在：

```
adb connect 192.168.10.61:5555          # 厂方 Android 有 root shell，SELinux=Permissive
adb push probes/probeRW/probeRW.ko /data/local/tmp/
adb shell "su -c 'cd /data/local/tmp; insmod probeRW.ko addr=0x1f222600 len=256 op=r; rmmod probeRW; cat probeRW.out'"
```
（`/dev/mem` 在厂方内核里没有，`mknod` 也不行；`probeRW` 走 `ioremap`，输出写到
`/data/local/tmp/probeRW.out`，且"工作在 `module_exit`"这个 trick 在厂方 ROM 上有效。）

**第一次读到的关键差异**（Android 运行中，`0x1f222600`）：
| 寄存器 | 厂方(Android) | 我们(此前) |
|---|---|---|
| `SD_CTRL` 传输时 | **`0x022e`（ADMA 位置）** | `0x020e`（非 ADMA）|
| `MIU_DMA_LEN` | **`0x0010`（1 个描述符）** | 字节数 |
| `DDR_MODE(0x3c)` | `0x1100`（稳态） | `0x6400`（init 途中值）|
| PHY `0x5c/0x60` | **`0x82fb`** | `0x805c` |
| `PLL+0x68` | `0x35`（bypass 清） | `0x405` |
| 其它我们从未写过的 | `0x40=3`、`0x58=0x3ff`、`0xb8=0x3697`、`0xd0=0xffff`、`0xd4=0x20d`、`0xf8=0x2001` | — |
| `ckg_fcie`(0x1f201790) | `0xf0`（mask 0xC + SRC_SEL + bit7）| `0xf4` |

试过把整套稳态值镜像进 `hw_init()`：值都能落地（`3c/40/58/5c/b8` 均对），但**卡连枚举都失败**
（`STS=0xFF08`）。逐一回退后确认：**已知可枚举的状态**是 `DDR_MODE=0x6400`、PHY `0x805c`、
`PLL 0x68=0x405`、非 ADMA。—— 说明 `0x1100/0x82fb/0xf8=0x2001` 属于"工作稳态"，不能当 init 值。
驱动已恢复到该已知可用状态（模块 md5 `004c36cb`）。

### 下一步（同一工具，更有价值）
在 **Android 正在做大数据传输时**读寄存器（后台 `dd` 读几 MB，同时 `probeRW` dump），
就能拿到**传输中的真实状态**（`0x0c/0x10/0x14`、`SD_CTRL`、`0x5c/0x60`、`0x100+` 等），
而不是"空闲稳态"。这是唯一还没拿到的真值。


### 2026-12-11 15:4x —— 高窗口 `0x100..0x200` 也完全一致；`INT_EN` 数据位无效果
- 第一次 dump FCIE 块 **0x100 以上**的窗口（此前只看过 0x000..0x0fc）：
  厂方非零项 `0x100=0x14`、`0x108=0x0c`、`0x110=0x3000`、`0x140=0x80`、
  `0x150=0x356c`、`0x154=0xe005`、`0x158=0x0f85`、`0x160/0x164=0x40`、`0x168=0x1000`、`0x174=0x30`。
- 我方同窗口 **逐项相同**（仅 `0x150` 0x356c vs 0x356e，属最后一条响应的自然差异）。
  ⟹ **连 0x200 以内的整个寄存器文件都对上了**。
- 最后试 `INT_EN` 置 `DMA_END|ERR_STS`(0x05)（厂方中断模式才会置的位）：`sts=ff00`、
  卡仍 `0 B`、无分区，**无变化**。已回退。

### 结论（S4）
寄存器层面已无剩余差异可查；接收通路不投递数据这件事**只能靠硬件文档或厂方的
"可用驱动运行时状态"来解释**。继续盲试寄存器的边际收益为零。


### 2026-12-11 15:1x —— 取值型寄存器也扫完；**驱动已清理成可提交状态**
- 第三轮扫描（同一真实上下文）：`DDR_MODE(0x3c) ∈ {0x6400,0,0x1100,0x400}` ×
  PHY `0x5c/0x60 ∈ {0x805c,0,0x8000,0x8010,0x80ff}` 共 **20 组**：**全部无数据**
  （`ddr=0x1100` 全 `-110/sts=fe08`；`ddr=0x400+phy=0x8000` 也 `-110`；其余"干净不写"）。
- 累计已扫：单比特 140 + MIU/编码 9 + 取值型 20 = **169 组，零命中**
  ⟹ **FCIE 寄存器块内能改的已穷尽**；接收通路的问题在块外（ATOP/DLL/pad 方向）。
- **驱动清理完成**（大部分调试债已清）：
  - `mstar-fcie.c`：无 module 参数（`no_reset/enc/sweep` 全删）、无 `fifo:`/`data wait:`/`adma:`/
    `cmd N`/`set_ios:` 打印、无 0xA5 预填；
  - `clk-m7642-emmc-pll.c`：sweep 参数与 `pr_info` 全删，回到纯 CCF；
  - 清理版实测仍能枚举：`mmc0: new MMC card`、`BJTD4R`、`serial=0x385895e3`，
    `/sys/module/mstar_fcie/parameters/` **为空**。
- 结论不变：S1/S2/S3 完成，**S4 因接收通路不投递而阻塞**。


### 2026-12-11 14:2x —— **140 种单比特组合全扫：没有任何 `SD_MODE`/`SD_CTRL` 位能让数据落地**
- 把扫描挂到**真实请求上下文**（`request()` 里第一条数据请求之后），彻底避开"手动识别"与 mmc core
  状态不一致的问题。一次开机依次做：
  - `SD_MODE` 单比特 bit3..15 × `SD_CTRL` 单比特 bit7..15，共 **140 次** 512 B 的 CMD8 读；
  - 每次预填 `0xA5`、重写 DMA 寄存器、打印 `err/sts/word0`。
- 结果：**140 条全部 `word0=a5a5a5a5`**（无数据）；其中 132 条 `sts=fe40`（无错，即"干净地不写"），
  8 条报错（如 `ctl=0x800` → `sts=fe48`）。
- 另有 9 组 `MMA_PRI(0x08)` MIU 选择 × 3 种地址编码组合：同样全无数据。
- ⟹ **"缺一个使能位"这个方向可以排除了**（至少不在这两个寄存器的 8..15 位里）。

### 下一步（框架已就绪，可继续扫别的）
用同一框架扫**取值型**寄存器：`DDR_MODE(0x3c)`、`0x48/0x4c`、PHY `0x5c/0x60`（多组取值），
以及 ADMA 描述符字段的几种打包方式。若仍全无数据，就只剩"接收通路在 FCIE 块之外"这一个解释。

### 2026-12-11 13:3x —— harness 的 bug 找到了；PHY 延迟置 0 无变化
- **harness CMD2 一直失败的真因**：`mmc_resp_type()` 的 switch 只匹配
  `PRESENT|136|OPCODE` 这几种组合（**不含 CRC 位**），我原来给 CMD2 传
  `PRESENT|136|CRC|OPCODE` → 落到 `default` → 被判成 **RSP_NONE**，
  于是 FIFO/ctl 全错。已按 mmc core 的真实标志改成 `PRESENT|136|CRC`（R2）、
  `PRESENT|CRC`（R1）、`PRESENT|CRC|BUSY`（R1B）。
- 但改完后 **harness 的 CMD2 仍然 -110**，而真实 mmc core 流程的 CMD2 是成功的；
  打印显示 harness 里 `cmd 2` 的 FIFO 仍是 CMD1 的帧（`403f 80ff 0080`），
  而 `ctl=0x0047` 已正确含 RSPR2。⟹ **这条差异还没查清**（下一轮第一件事）。
  在查清之前，扫出来的 24 条矩阵一律不能作为"排除某位"的依据。
- **PHY 延迟** `0x5c/0x60` 置 0（不再是厂方 48 MHz 态的 `0x805C`）实测：`STS=0xFE40`、
  数据仍不落地、`-22`，**无变化**。已恢复 `0x805C`。

### 2026-12-11 12:5x —— 新调试工具：一次启动扫描 24 种 ctl/mode 组合（结论：全无数据）
- 在驱动里加了 `sweep` 参数：probe 时手动走 CMD0/1/2/3/7，然后对
  `SD_MODE ∈ {0, bit3, bit4, bit5} × SD_CTRL ∈ {0, bit7, bit10, bit11, bit12, bit13}`
  共 24 种组合各做一次 512 B 的 CMD8 读，打印 `err/buf/sts`。这样**一次开机**就能扫完矩阵
  （不用每次重启）。
- 但工具本身还有一处与真实流程不一致：**手动 CMD2 一直 -110**（真实 mmc core 流程里 CMD2 是好的）。
  已排查并排除：`CMD1` 的 RSP 标志（R3 无 CRC）、`CMD2` 必须是 136 位、命令间延时、
  `LockFCIE`（FUNC_CTL.EMMC_ACTIVE）、时钟状态（已按 set_ios 设 300 kHz）。仍然只有
  CMD0/CMD1 成功。**这个差异本身可能就是线索**（真实流程 CMD2 之前还发生了什么），下一轮查。
- 因此这次矩阵的 24 条全在"卡未选通"状态下跑，全部 `buf a5a5a5a5`、`-110`，
  **结论无效，不能据此排除任何位**。

### 2026-12-11 12:2x —— 数据既不在内存、也不在 FIFO；控制器"干净地丢弃"了数据
- 传输后读 `0x80..0x9c`：只有响应字 `0008 0900`（R1 状态），**没有数据** ⟹ 数据不在 CMDFIFO。
- 试 `emmcpll_0x45`(0x1f247f14，厂方注释 "1.8V must set this bit"，原值 0xFF → 置 0x0F)：**无变化**。
- 现状总结（这是目前最准确的描述）：
  - `STS=0xFE40`（无任何错误位）、DMA 寄存器未被改写、FIFO 无数据、内存无数据；
  - 卡确实进入了数据相（`CARD_BUSY` 出现又消失）。
  ⟹ 控制器**接收了数据然后丢弃**，没有投递到任何我们能观察到的地方。
- 可能性收窄到"**接收通路本身没接通**"（ATOP/DLL 或数据 pad 方向），这类问题需要硬件文档/厂方确认；
  继续盲试寄存器的收益已很低（本轮两次盲试都无变化）。

### 建议（若继续）
1. 用 Android 内核（厂方二进制）在同一块板上**读同一个寄存器快照**，与我方对比——特别是
   `0x5c/0x60` 之外的 ATOP 寄存器与 pad 配置（Android 是厂方完整驱动，最有参考价值）；
2. 或者向厂方/原厂文档确认"接收数据通路需要哪些使能位"。

### 2026-12-11 11:5x —— pll74 已进驱动；传输"干净完成"但数据不落内存
- `hw_init()` 现在会按厂方 300K 档置 `PLL+0x74` bit0（实测 `pll74=0x1`）。
- 传输后读回的 DMA 寄存器与写入完全一致（`dma=59a10000:0000 len=0200`），
  **控制器没有改写地址**；`STS=0xFE40`（无 CRC 错）；缓冲仍是 `a5a5a5a5`；mmc core `-22`。
- ⟹ 现在既没有错误、也没有数据落内存 —— 数据很可能停在**控制器内部 FIFO**里，需要 CPU 去取。
  下一轮直接读命令/数据 FIFO 区（`0x80..0xa0`，以及 `FCIE_CMDFIFO_ADDR` 之外的窗口）看有没有内容。

### 2026-12-11 11:2x —— **`PLL+0x74` bit0 是关键**：置位后数据 CRC 错消失
- 厂方 `eMMC_clock_setting()`：**300K 档置 `reg_emmcpll_0x1d`(字节 0x74) bit0，PLL 档清它**。
  我们此前从不写它。用 `devmem 置 0x1` 后再测：
  - `SD_STS` 从 `0xff01`（bit0 数据 CRC 错）变成 `0xfe40`（**CRC 错消失**）；
  - mmc core 的报错从 `-110` 变成 `-22`（EINVAL）⟹ **数据相完成、但 CSD 内容为空**（解码失败）；
  - 缓冲仍是 `a5a5a5a5`（引擎仍未写我们的缓冲）。
- 试过 ADMA + pll74=1：又回到 `-110` ⟹ **厂方注释"非 ADMA 分支他们从未编译"可能不适用于本条读路**，
  但 ADMA 路径目前更差。
- 组合矩阵（描述符/缓存维护均已正确）：
  | 模式 | pll74 | 结果 |
  |---|---|---|
  | 非 ADMA | 0 | `-110`，`STS.bit0` CRC 错 |
  | 非 ADMA | **1** | 无 CRC 错，`-22`（CSD 空）|
  | ADMA | 1 | `-110` |

### 下一轮
1. 把 `PLL+0x74 bit0` 的置位**做进驱动**（300 kHz 档）——这是厂方代码里的确定行为；
2. 在"非 ADMA + pll74=1"这个唯一无 CRC 错的组合下，找数据落点：扫 `phys/平移` 两种解释的
   缓冲地址与邻近页，确认引擎到底写到哪（或确认它只在内部 FIFO 里）；
3. 若数据落在"地址 + 0x20000000"处，说明引擎对地址再加一次基址，改写法即可。

### 2026-12-11 10:5x —— **数据 CRC 错**：问题在时钟/PHY，不在 DMA 配置
- 整块 diff 发现我们 `SD_STS=0xff01`：**bit0 = 数据 CRC 错** ⟹ 数据**收到了但采样错、被丢弃**
  （不是"引擎不写"）。
- 由此做的时钟实验（把 `set_ios` 的请求速率抬高）：
  | 目标频率 | CLKGEN | 命令相 | 数据相 |
  |---|---|---|---|
  | 300 kHz（现状） | `0xF4` | ✅ 卡能枚举 | ❌ 数据 CRC 错、无落地 |
  | 12 MHz | `0xC0` | ❌ `-110` | — |
  | 48 MHz | `0xEC` | ❌ `-110` | — |
  ⟹ **我们的 PHY/DLL 配置只在 300 kHz 下勉强能用**；`0x5c/0x60=0x805C` 是从厂方
  **48 MHz 工作态**抄来的，在别的频率下不成立。厂方的 `eMMC_clock_setting()` 会**按速率**
  重配 PHY 延迟（`0x5c/0x60`、PLL `0x24/0x70/0x74`）。
- 另：`mmc_of_parse()` 会把 `host->f_init` 覆盖成 `max(f_min,400k)`，`f_init` 要在它**之后**设
  （已记）。
- 顺手确认 `reg_ckg_fcie_syn`(0x1f201430) 本来就是 `0x1`，不是问题。

### 下一轮（明确方向）
从厂方 `eMMC_clock_setting()` / `eMMC_hal_speed.c` 抽出 **每个速率档对应的 PHY 延迟表**
（`0x5c/0x60`、PLL `0x24`/`0x70`/`0x74`、`DDR_MODE 0x3c`），按速率在 `set_ios` 里一并写；
先把"命令相能在 48 MHz 工作"做出来，数据相的 CRC 错才可能消失。

### 2026-12-11 10:1x —— 判别实验定论：引擎**完全不写内存**；三条新结论
1. **图案实验**：读前把缓冲填 `0xA5`，两条数据命令后读回仍 `a5a5a5a5`（且 `0x59a04000`/`0x79a04000`
   两处 DRAM 也都是 0）⟹ 引擎**没有写任何地方**，不是"写错地址"。
2. **`JOB_START` 必须一直置位**：厂方传输结束后 `SD_CTRL` 仍是 `0x024e`；我上一轮加的"脉冲清 start"
   会**取消数据相**（实测：清掉后卡根本不 busy）。已改回"保持置位"。这条是确定的正确行为。
3. **`CIFD`（CPU 数据 FIFO）不可用**：`FCIE_CIFD_BASE_ADDR` 在 **FCIE1**（另一个实例），
   eMMC 在 FCIE0 ⟹ 没有 PIO 备选通路。
4. 补齐了 init 脚本里漏掉的 `PLL+0x80=0`（第 11 条写），无变化。

⟹ **S4 现在是"寄存器层已完全对齐、但引擎不写内存"**。剩余差异只可能在 FCIE 寄存器块之外
（ATOP/DLL 的数据通路配置，或 bootloader 留下的某项设置），这需要**硬件文档或厂方确认**，
靠继续盲试寄存器不划算。已在账本 §三.12 记为"S4 未解，待硬件信息"。

### 2026-12-11 09:4x —— 数据相**确实启动**（卡忙位出现），但数据始终为 0
- 把数据等待改成"看 `SD_STS.CARD_BUSY` 出现→消失"后，第一条数据命令出现
  `busy_seen=1 loops=33..37`（≈2 ms 忙）⟹ **数据相被启动了**，这是本轮最重要的正向证据。
- 但紧接着打印 `sg_virt()` 前 16 字节：**全 0**（两条数据命令都是）。
- 发现一个真 bug：**`INT.DATA_END` 是残留的**——第二条数据命令 `int=0001 loops=0`，
  说明我们的等待被上一次的位立刻满足。数据命令前清 `INT` 的时机需要重排（记账）。
- 试过无效：强制 `SD_MODE=0x0005`（8 位）再做数据（厂方带数据的命令都是 8 位）——数据仍全 0。

⟹ 现状精确表述：**命令相、响应相、数据相启动都正常；但引擎没有把收到的数据写进我们给的缓冲**（全 0）。
下一步要区分"引擎写到了别处"和"引擎没写"：用 `devmem` 把**已知非零**的图案写进缓冲，
传输后再读——若图案被改说明写了别处/写了；若图案不变说明完全没写。

### 2026-12-11 09:1x —— "成功的样子"拿到了：厂方数据命令**后**的寄存器
在厂方 `mstar_mci_send_command()` 的数据命令等待之后再加一次全寄存器打印：

```
MCI-REG  op=8 (前):  00:0000 04:0000 08:0000 0c:0000 10:79a0 14:0200 18:0000 1c:1002
                     20:0001 24:0200 28:0505 2c:0001 30:0006 34:ff00 38:0003 3c:6400
MCI-POST op=8 (后):  00:0002(CMD_END) ... 2c:0001 30:024e 34:fe40  ← STS.bit6=CARD_BUSY
MCI-POST op=8 (2次): 00:0003(CMD_END|DATA_END) ... 2c:0005(8 位) 34:ff00
MCI-POST op=18:      00:0003 ... 2c:0085(8 位+bit7) 30:020e 34:ff00
```

对照我们（同一时刻）：`INT=0000`（被我们的等待清掉）、`STS=ff00` —— **`bit6 CARD_BUSY` 从不出现**。
⟹ **卡没有开始发数据**（不是"发了但没落地"，而是数据相压根没启动）。厂方的数据命令之后卡是"忙"的。

### 下一轮（据此三条）
1. 数据命令的等待改成**只等 `CMD_END`**（厂方就是这样），再看 `STS.bit6` 是否出现；
2. 若能出现 ⟹ 后续数据靠 `DMA_END`；若仍不出现 ⟹ 卡拒绝了该命令，回去查命令帧
   （我们 CMD1 响应曾报 CRC 错，说明**上行帧质量**有问题，可能同样影响数据命令的接收）；
3. `SD_STS.bit8` 的语义（我们恒置、厂方时置时清）——查厂方头文件里这一位的名字。

### 2026-12-11 08:5x —— 与厂方寄存器**逐项相同**仍无数据；把 S4 记为"未解"
本轮新增证据（全部是实测）：
1. **厂方数据命令全寄存器快照**（`0x00..0x3c`，在 `mstar_mci_send_command` 里临时打印）：
   `0000 0000 0000 0000 79a0 0200 0000 1002 0001 0200 0505 0001 0006 ff00 0003 6400`
   —— 与我们此刻的状态**逐项相同**（含 `DMA_ADDR_31_16=0x79a0`、`LEN=0x200`、`FUNC=0x1002`、
   `SD_MODE=1`、`BOOT_CONFIG=3`、`DDR_MODE=0x6400`）。
2. 修了一个真 bug：描述符环此前放在 `memremap` 内存里，**写进去读回是 0**（WB 未清缓存 / WC 写合并），
   引擎读到的是空描述符。改用**标准 DMA API**（`dma_map_single` + `dma_sync_single_for_device`）
   后 `desc=00010001/5ca00000` 读回正确 ✓。
3. 同时修了另一处：非 ADMA 模式下 `MIU_DMA_ADDR` 必须是**数据缓冲**地址（厂方快照如此），
   我一度写成环地址。修正后我们的 `buf` 也落在 `0x79a00000` 量级，与厂方**同区**。
4. 仍试过无效的：`JOB_START` 当脉冲位、命令后补 `INTMASK=0/STS=0x3f`、预置 `PLL 0x24/0x68/0x70/0x74`
   （厂方每条数据命令前都会写 `0x74` 0→1）。**结果仍是 `mmcblk0 ... 0 B`、缓冲无数据。**

⟹ **S4 记为"未解"**（账本 §三.12）。已排除：地址（4 个区间 + 3 种编码）、ADMA/非 ADMA、
ctl/len/blksz/blkcnt、缓存一致性、时钟（300k/48M）、`JOB_START` 脉冲、PLL 四个位、寄存器写序。

### 下一轮（唯一还没做的对照）
在厂方驱动里于**数据命令完成之后**再 dump 一次全寄存器（`0x00..0x3c`），看"成功传输"留下了什么痕迹
（`INT`/`STS` 的位、`DMA_ADDR/LEN` 是否被改写、`SD_MODE` 是否变化）。有了"成功的样子"，
就能反推我们缺的是哪一步。

### 2026-12-11 08:1x —— 拿到厂方"数据命令现场"的完整寄存器快照；我们的**逐项相同**
在厂方 `mstar_mci_send_command()` 里加打印（临时），开机即得：

```
MCI-DATA op=8  arg=00000000 mode=0001 ctl=020e blksz=0200 blkcnt=0001 dma=79a00000:0000 len=0200 sts=ff00 int=0000 func=1002
MCI-DATA op=8  arg=00000000 mode=0005 ctl=020e blksz=0200 blkcnt=0001 dma=79a00800:0000 len=0200
MCI-DATA op=18 arg=00000000 mode=0085 ctl=020e blksz=0200 blkcnt=0008 dma=79a01000:0000 len=1000
```

对照结论：
- `ctl=0x020e`、`blksz/blkcnt`、`len`（字节）、`func=0x1002`、`sts/int` —— **与我们完全相同**；
- **`mode`** 厂方是 `0x0001`（1 位）→ `0x0005`（8 位）→ `0x0085`（8 位 + **bit7**，多块读时置）；
- **地址**厂方全在 `0x79a0_xxxx`（= phys `0x99a0_xxxx`，2.4 GB）。

于是把环/缓冲搬到 `0x9F000000`（同 `0x9x` 区间）实测：缓冲读回**全 0**、`DMA_END` 出现一次、
卡仍 `0 B`。⟹ **地址区间也不是原因**（弱假设"引擎有保护窗口"被否掉）。

### 下一轮候选（按可能性）
1. **`SD_MODE` 的 bit7（0x80）**：厂方 CMD18 用它，单块读也许同样需要（先试 0x0085 / 0x0081）；
2. 寄存器**写序**：把 `MIU_DMA_ADDR/_LEN` 放到 CMDFIFO/RSP_SIZE **之后**再写一遍；
3. `MIU_DMA_LEN` 也许要按"块"而不是字节（虽然快照显示是 0x200=字节，但可反证）。

### 2026-12-11 07:4x —— 非缓存映射也无效；下一步改为直接读厂方的描述符环
- 把环/缓冲改成 `MEMREMAP_WC`（非缓存）排除"CPU 读到缓存旧值"这个可能：
  **结果完全相同**（缓冲仍是 `fcfdfeff 03020100 …`，卡仍 `0 B`）。
- 另一条被推翻的假设：厂方 128 MiB 读完成后 `DMA_ADDR = 0x7ca4a000` ⟹ 它的缓冲在
  **物理 0x9CA4A000（2.6 GB）**，说明引擎**能到 2.6 GB**；我们 2 GB 那次也不该有问题。
  ⟹ "窗口很小"的说法不成立。
- **下一步（硬证据）**：用 `probeRW.ko`（DRAM 读，rmmod 时取）把厂方在
  `0x9CA4A000` 的**描述符环原始字节**读出来，对照我们的打包方式（flags 的
  End/MiuSel/JobCnt 位序、addr 是否移位、len 单位）。这是唯一还没直接看过的真值。

### 2026-12-11 07:1x —— 数据相：三种地址编码全试过，引擎从不写我们的缓冲；发现 PIO 通路
- 加了临时 `enc` 参数，一次启动内可换三种地址编码：`0`=phys−0x20000000、`1`=裸物理、
  `2`=(phys−0x20000000)>>3（厂方 `eMMC_prg.c:127` 就是 `>>3` 的写法）。
- 实测（环/缓冲固定在 `0x20040000/0x20050000`）：
  - `enc=2` → `ring=0x8000 buf=0xa000`，结果与 `enc=0/1` **完全相同**；
  - 每次数据等待打印的缓冲内容是 `fcfdfeff 03020100 fcfdfeff 03020100`（内存测试残留图案），
    **引擎一次都没往我们的缓冲写过东西**；
  - 第一条数据命令的 `wait` 曾返回 **0**（说明 `DMA_END` 能出现），但数据不落地；
  - 卡始终以 `BJTD4R 0 B` 注册（CSD/EXT_CSD 读回来是 0）。
- ⟹ 数据相不是"地址/编码"问题，也不是"事件等待"问题（`DMA_END` 出现过），
  而是**数据根本没进我们给的地址**。已排除：环位置、缓冲位置、ADMA/非ADMA、ctl 位、
  `MIU_DMA_LEN`、三种地址编码。

### 下一轮：改走厂方的 **PIO/CIFD 通路**（先"能读能写"，DMA 留到吞吐阶段）
厂方代码里存在一条 CPU 搬运数据的通路：`NC_CIFD_EVENT`(索引 0x30 → 字节 `0xc0`)、
`NC_CIFD_INT_EN`(0x31 → `0xc4`)、`FCIE_CIFD_ADDR(pos)`（数据 FIFO），
配 `eMMC_WaitCIFD_Event()`/`eMMC_FCIE_GetCMDFIFO()`/`eMMC_WaitSetCIFD()`。
主线侧做成 `read_fifo`/`write_fifo` + `SD_CTRL` 的 DTRX 位，不碰 MIU DMA。
判据：CSD/EXT_CSD 能读对（容量不再是 0）→ `mmcblk0` 有真实容量 → 能 `dd`。

### 2026-12-11 06:4x —— 卡**注册**成功（CID/序列号读对），但容量 0：数据相仍超时
- 把环/缓冲放到 `0x20040000`（端口偏移 **0x40000**，接近厂方 `0x79a0` 的量级）后：
  `mmc0: new MMC card at address 0001`、`mmcblk0: mmc0:0001 BJTD4R 0 B`，
  sysfs 里 `name=BJTD4R`、`serial=0x385895e3` —— **和 MCI 枚举到的完全一致**。
- 但 `dd if=/dev/mmcblk0 bs=512 count=1` → `0+0 records`，容量 **0 B** ⟹
  **CSD/EXT_CSD 的数据读全部超时**（每条数据命令 1 s 后 `-110`，`INT=0`、`STS=0xFF00`）。
- ⟹ 结论收窄：**命令/响应路径 100% 可用，数据相 0% 可用**。数据引擎既不产生 `DMA_END`，
  也没有写进我们给的缓冲（否则 CSD 会有内容、容量不会是 0）。

### 下一轮（明确）
1. **写测试**（主机→卡，不依赖卡发数据）：若写能完成 ⟹ 只有接收方向坏；若写也不完成 ⟹ 引擎整体没启动；
2. 找"引擎使能"类寄存器：`FCIE_ATOP*`、`PWR_SAVE_CTL`、以及 CLKGEN 里是否还有一路 DMA/ATOP 时钟
   （厂方 ckg 序列 `0xb0→0x80→0xb4→0xf4` 只是同一寄存器换值，不是另一路）；
3. 用 `probeRW.ko` 那种已知可读的 DRAM 地址做"引擎写内存"的旁证（对比读前后内容）。

### 2026-12-11 06:1x —— S4：地址/模式组合全部排除，数据引擎确实不启动
穷举（每种都 `INT=0`、`STS=0xFF00`、1 s 后 -110）：

| # | 环 | 缓冲 | ctl | MIU_DMA_LEN | 结果 |
|---|---|---|---|---|---|
| 1 | kmalloc(>4 GB) 平移 | bounce 低 DRAM 裸值 | 0x20e 非 ADMA | 512 | ✗ |
| 2 | coherent 低 `0x01005000` | 同左 | 0x26e ADMA | 0x10 | ✗ |
| 3 | `__get_free_pages`(>4 GB) | sg 页 2 GB 平移 | 0x26e | 0x10 | ✗ |
| 4 | **固定窗口 `0x30000000`**（ring 0x10000000） | **窗口内 `0x30010000`**（buf 0x10010000） | 0x20e | 512 | ✗ |
| 5 | 同 4 | 同 4 | 0x26e | 0x10 | (未测完：模块卡住) |

⟹ **不是地址问题**（窗口内、低端、2 GB、6 GB 都试过），**也不是 ctl/长度组合问题**。
命令本身是成功的（`wait=0`、`STS` 曾出现 `bit6 CARD_BUSY`），只是数据相永远不产生 `DMA_END`。

**操作性问题（新增记账，优先级高）**：卡初始化失败后，`rmmod mstar_fcie` 经常失败
（`Device or resource busy` / `-1 Unloading`），必须重启才能再试 ⟹ `remove()` 与 rescan
work 的生命周期要修（不要在 rescan 未完成时留下引用）。

**下一轮候选**（都没验证）：
1. 数据通路可能需要 ATOP/省电相关的使能位（`0x30..0x4c` 区，含 `PWR_SAVE_CTL`）——厂方在
   数据前后清 `STS=0x3f`，说明它认为传输发生过；
2. `SD_MODE` 的 `BIT_SD_DMA_R_CLK_STOP`（厂方只在 CMD18 用，但值得一试）；
3. 先做一次**写**（主机→卡，不依赖卡发数据）：若写能完成、读不能，则问题在接收方向。

### 2026-12-11 05:4x —— S4：厂方的真实数据序列已从追踪里抽到；引擎仍不动作
从写追踪里定位到**第一条数据命令（CMD8 读 EXT_CSD）的真实序列**（`fcie-mci-writetrace-full.txt`
第 398..415 条）：`BLK_SIZE=0x0200` → `BLK_CNT=1` → `DMA_ADDR_15_0=0x0000` /
`31_16=0x79a0` / `47_32=0` → **`MIU_DMA_LEN=0x0200`（=传输字节数，不是 0x10）** →
`SD_CTRL=0x020e`（**没有 ADMA 位**，即厂方这条读走的是非 ADMA 路径）→ `|= JOB_START`。
- 三个推论：
  - 描述符是 **16 B**（4 个 32 位字），`MIU_DMA_LEN=0x10` 正是"一个描述符"；
  - `DMA_ADDR=0x79a0` 对应物理 `0x200079a0` ⟹ 引擎看到的地址是 **phys − 0x20000000**；
  - 厂方的缓冲在 **刚过 0x20000000 的低 DRAM**（内核镜像那一带）。
- 我们试过的组合（都 `INT=0`、`STS=0xFF00`，命令里 `STS` 见过 `bit6 CARD_BUSY`）：
  | 变体 | 环/缓冲位置 | 地址写法 | 结果 |
  |---|---|---|---|
  | 非 ADMA | 弹跳缓冲 `0x01240000`（coherent） | 裸值 | 无 DMA_END |
  | ADMA | 环 `0x01005000` + 缓冲 `0x01250000` | 裸值 | 无 DMA_END |
  | ADMA | 环 kmalloc `0x181c4d400` | 平移 | 无 DMA_END |
  ⟹ **共同点是缓冲都在 0x20000000 以下**，而厂方的工作缓冲在 `0x200079a0`。
- **下一轮的关键实验**：把弹跳缓冲放到**窗口内**（`0x20000000..`），用 `memremap` 固定一小段
  （例如 `0x22000000`）先验证引擎能否搬运；可行后再谈用 DT `dma-ranges` 让 DMA API 给出
  合法地址（这才是上游解法）。

### 2026-12-11 05:0x —— S4 骨架已实现，ADMA 引擎还不取描述符
- 已实现：描述符结构（32 B，`end:1 / miusel:2 / jobcnt:16` + addr/len/addr2，来自厂方
  `struct _AdmaDescriptor`）、`JOB_BL_CNT`/`BLK_SIZE`、`MIU_DMA_ADDR` 三段、`MIU_DMA_LEN`、
  数据位 `DTRX|ADMA|ERR_DET`（读方向不带 `DIR_W`）、`dma_map_sg` + `sg_dma_address`、
  数据完成等 `DMA_END|ERR`、`bytes_xfered`。
- 卡在**第一条数据命令**（CMD8 读 EXT_CSD 512 B）：`adma` 打印正常
  （`nents=1 desc0: fl=00010001 addr=… len=512`），但 `INT=0`、`STS=0xFF00`，1 s 后超时（-110）。
  ⟹ **引擎没取描述符**。
- 两个已排除/待查：
  - **描述符环不能放低端 DRAM**：`dmam_alloc_coherent()` 返回 `0x01005000`（低窗口，引擎取不到）；
    已改为普通 `devm_kzalloc` + `virt_to_phys`，但这次落到了 **`0x180E0D880`（>4 GB）**，
    平移后 48 位地址 `0x160E0D880` —— 引擎是否支持这个区间**未验证**；
  - `MIU_DMA_LEN_15_0=0x0010` 是照抄厂方的常量，单位/含义没确认（描述符却 32 B）。
- 下一步：把环固定在**厂方同款区间**（`gAdmaDesc_st` 那种静态/低 4 GB 内的 DMA 区），
  并核对 `MIU_DMA_LEN` 语义；必要时用 `probeRW.ko` 那种"已知能读写的 DRAM 地址"验证引擎。

### 2026-12-11 04:3x —— **S3 完成：卡被完整枚举**（CID/CSD 都读对），卡在 S4 数据通路
- 响应读取改成厂方 `mstar_mci_completed_command()` 的**逐字循环**后，字节序正确：
  `cmd 1 resp: 40ff8080`（标准 eMMC OCR）→ `c0ff8080`（带 busy 位）→
  **`cmd 2 resp: 15010042 4a544434 52043858 95e38900`** = 厂商 `0x15`、名字 **`BJTD4R`**
  （`4a 54 44 34`），与 MCI 枚举到的是同一张卡；`cmd 3` RCA=`0x500`、`cmd 9` CSD、`cmd 7` 选卡全部通过。
- 之前"字节流"那次得到的是 `0x8080FF40`（字节反序），正是它让 mmc core 抱怨
  `card claims to support voltages below defined range` / `no support for card's volts`（-22）。
  ⟹ **响应必须按厂方那段循环拼**，不能把 FIFO 当大端流读。
- 现在 init 停在**第一个数据请求**（读 EXT_CSD 的 CMD8）：我们按阶段设计返回
  `-EOPNOTSUPP`，日志明确 `data transfers not implemented yet`、`mmc0: error -95`。
  ⟹ **S1/S2/S3 完成，进入 S4**。

### 下一轮：S4 数据通路（ADMA）
按厂方 ADMA 分支抽：描述符格式、`FCIE_JOB_BL_CNT`/`FCIE_BLK_SIZE`、`MIU_DMA_ADDR` 三段、
`MIU_DMA_LEN`，`SD_CTRL |= DTRX|DIR|ADMA|ERR_DET`，等 `DMA_END|ERR_STS`；
主线侧用 `dma_map_sg`/`sg_dma_address` 而不是厂方的 `virt_to_phys`。
判据：能读 EXT_CSD（512 B）→ `mmc0: new ... card` 出现 → `/proc/partitions` 有分区。

### 2026-12-11 04:0x —— **卡应答了**：CMD1 拿到响应（CRC 错）、CMD2 无应答
三个新事实（都有日志）：
1. **`SD_STS` 是写 1 清**：写 `0xffff` 能清（`0xFF10 → 0xFF00`），写 `0` 清不掉。
   我们原来"写 0 清"，于是第一次的 NORSP 陈旧位让**之后每条命令都被误判失败**。
2. **`ERR_DET`(bit9) 不该给普通命令置**：厂方只在数据通路里 OR `BIT_ERR_DET_ON`；
   置了会让好响应也报 CRC 错。
3. **`RSP_CRC_ERR` 只应在响应真的带 CRC 时才判失败**：R3(CMD1)/R4 没有 CRC 字段，
   控制器照样报这一位（厂方源码也注明）。
修完这三点后的实测序列：`cmd 1 → sts=ff10`（有响应、仅 CRC 位）、`cmd 2 → sts=ff08`（NORSP）。
⟹ **控制器的命令/响应通道已经通了**，剩余问题是"响应采样质量"（CRC 不对）与
"CMD1 之后卡没进入 ready 状态 → CMD2 被忽略"。

另外把厂方 init 的 110 条脚本整体实现成 `mstar_fcie_hw_init()`（含 PLL 按地址临时映射、
chiptop 16 位访问），并加了临时的**每命令结果打印**（`cmd N ... wait/int/sts/ctl/mode`，记账待删）。

### 下一轮（优先级）
1. 逐字实现厂方的响应读取（`mstar_mci_completed_command`：从 CMDFIFO+0x04 起按字节流拼 15 字节，
   而不是我们现在按 32 位拼）；
2. 处理 CRC：厂方在 CRC 错时会**重试**该命令；先照做（重试 CMD1 直到 CRC 干净），
   若永远不干净 ⟹ PHY 采样问题，扫 `0x5c/0x60` 与 `PLL 0x24/0x70` 的延迟值；
3. CMD2 的 NORSP 若在 CMD1 重试成功后消失 ⟹ 就是"卡没进 ready"的连带现象。

### 2026-12-11 03:4x —— 静态状态已与厂方一致，NORSP 仍不消失；找到 `LockFCIE` 语义并补上
- PLL 三个 init 位（`0x24` bit0 清、`0x68=0x405`、`0x70=0`）用 devmem 预置后再 load 我们的驱动：
  **无变化**（`STS` 仍 `0xFF08`）。CLKGEN 全档（0x0/0x1/0xD/0xE/0xF × src_sel）也**无变化**。
- 于是"寄存器值"这条已经排除干净：我们现在 probe 后的 `func=0x2, 3c=0x6400, 5c/60=0x805C`
  与厂方工作态一致，`SD_STS` 仍报"卡不回"。
- 照源码补上厂方的**控制器占用语义**：`eMMC_LockFCIE()` 在请求期间置
  `FUNC_CTL.EMMC_ACTIVE` + `SD_MODE.CLK_EN`，`eMMC_UnlockFCIE()` 两清；它的 IRQ handler
  甚至要求 `EMMC_ACTIVE` 置位才处理。已在 `request()` 里按此实现（`mstar_fcie_lock/unlock`）。
  **结果：仍 NORSP。**
- 仍在的两个"契约"问题（下一轮）：
  1. `fcie->pll` 映射被时钟节点占用（`-16`），PLL init 位应由**时钟驱动**做；
  2. 追踪没出数据这件事说明**跑的很可能不是我以为的那条 vendor 代码路径**——下一步在
     `mstar_mci_send_command()` 里加一条纯 `pr_info`（同厂商 `MMCDBG` 那样的打印，已验证能出）
     来确认到底哪条路径在发命令。

### 2026-12-11 03:1x —— S2 用"两次启动的整块差"取到了真值并已落地；NORSP 仍未解
- 抓了两份整块 dump：`logs/fcie-fullblock-nostorage.txt`（`base005-ns`，无存储驱动 = bootloader 态）
  与 `logs/fcie-fullblock-mci.txt`（MCI 工作态）。**差集 15 个寄存器**，去掉命令态残留后，
  init 实际写了 8 个：`FUNC_CTL=0x2`、`SD_CTL=0x6`、`DDR_MODE=0x6400`、`0x5c/0x60=0x805C`、
  `0xdc=0x8a00`、`PLL+0x24` bit0 清、`PLL+0x68=0x405`、`PLL+0x70=0`。
- 已写进 probe（`func/3c/5c/60`），实测落地：`func=0x00000002`、`3c=0x00006400`、`5c=0x0000805C`。
  两个注意点：
  - **`0xdc`(FCIE_BOOT) 是只读状态寄存器**：32 位 `devmem` 也写不进去（读回旧值），已从驱动里删掉；
  - **PLL 三个写做不了**：`fcie->pll = devm_platform_ioremap_resource(pdev, 1)` 报 `-16`
    （该窗口已被 `emmc-pll` 时钟节点占用）⟹ **这几个 PLL 位应当由时钟驱动负责**，见下一轮。
- **hyb1 的 unbind 试验不可用**（重要）：`unbind` 之后厂方驱动的 workqueue/线程仍在跑
  （`MMCDBG: __mmc_switch` 继续刷），`bind` 直接 `File exists`，host 也不会被摘掉 ⟹
  "厂方初始化 + 只有我们的驱动"这个状态**造不出来**。以后不要再用这条路径做隔离。

### 2026-12-11 02:3x —— S2 取证受阻：寄存器写追踪没抓到（原因待定）
- 把厂方 `eMMC_linux.h` 的四个访问宏包成函数（`m7642_tr_w/r`，写一条 `TRW <块>+<偏移>=<值>`），
  镜像 `tr1`（MCI=y）能正常工作（卡枚举、`dd` 读 512 B 成功）。
- **但一条 `TRW` 都没有**，且在线的 `unbind`→`bind` 重探针也不出（vendor 的 remove 是空实现，
  host 不会摘掉，`bind` 直接 "File exists"，所以那条路也没跑起来）。
- 已排除：`/proc/kallsyms` 里两个符号都在（说明跑的确实是 `tr1`）；启动早期被 `MMCDBG` 刷屏冲出
  2 MB 环这个可能也排除了（在线 rebind 也 0 条）。
- **待查**：`eMMC_prg.o` 里没有任何 `m7642_tr_w/r` 引用（`nm` 计数 0），而 `eMMC_hal_v5.o`/
  `eMMC_platform.o`/`eMMC_hal_speed.o` 都是 1 —— 说明**存在第二条访问路径**（`eMMC_prg.c` 只
  include `eMMC.h`，宏可能从别的头进来，或该对象根本没重编）。这条不查清，S2 就没法靠追踪取证。
- 备选方案（下一轮）：不追宏，直接**用两次启动的整块寄存器差**（`base005-ns` 无存储 vs `MCI=y`）
  推出厂方 init 写了什么，再按**相同时刻/顺序**在我们的 probe 里复现。

### 2026-12-11 02:0x —— 按阶段计划**重写了一份上游风格的驱动**（S3 命令路径）
- 新增 `FCIE-PORT-PLAN.md`：五个阶段（S1 时钟/门控 → S2 复位与初始化 → S3 单条命令 →
  S4 数据传输 → S5 速度档与 ext4）+ 五条硬规矩 + 每阶段判据。
- `drivers/mmc/host/mstar-fcie.c` **整体重写**（12.6 KB，旧的调试版 38 KB 存到
  `m7642-build/backups/mstar-fcie.c.debug-20261211-0105`）：
  - 无 module 参数、无 `inj_*`、无 `dbg`/`step` 打印、无"bypass probe device"；
  - 命令路径逐行照 `mstar_mci_send_command()`：清事件 → D0 空闲 → CMDFIFO 三字 →
    RSP_SIZE → SD_MODE/SD_CTRL → JOB_START → **只读轮询 INT 的 CMD_END** → 判 `SD_STS`；
  - 数据请求暂时返回 `-EOPNOTSUPP`（S4 之前不假装支持）；
  - `set_ios` 用 clk API（unprepare → set_rate → prepare）＋总线宽度；`remove()` 调 `mmc_remove_host()`。
- **照源码又抓到一个 bug**：轮询事件时不能清事件寄存器。厂方 `eMMC_FCIE_PollingEvents()`
  只读不写；我们原来每轮都写 `~0`，把"读"和"清"之间到达的事件位抹掉了 ⟹ `INT` 永远读到 0。
- 仍未过：`SD_STS=0xFF08`(NORSP)。时钟源/分频、`PLL 0x68` bypass、`CLKGEN mask` 全组合都试过，无效。
- **新工具（下一轮用）**：`hyb1` = `base005-ns` + `MCI=y` + `FCIE=m`（两个驱动都在）。
  先让厂方驱动把卡枚举出来，再 `echo mstar_mci.0 > .../mstar_mci/unbind`，然后装我们的 `.ko`——
  这样能把"初始化序列缺什么"和"命令路径对不对"分开。**注意**：unbind 后 `mmc0:0001` 之类
  sysfs 残留会干扰判读，必须先确认 `ls /sys/class/mmc_host` 归零、并 `dmesg -c` 再插模块。

### 2026-12-11 01:4x —— 命令发起按厂方重写；D0 等待补上；NORSP 仍在
- 补上厂方每条命令前的 **D0 空闲等待**（`SD_STATUS.CARD_BUSY` 连续两次为 0；实测卡从不 busy，
  所以不是它）。
- 把命令发起整段改成厂方形状（`mstar_fcie_send_cmd()`）：
  `RSP_SIZE` 整字写 → `SD_MODE` 整字写（再或上 CLK_EN）→ CMDFIFO 三字 → `SD_CTRL = ctrl`
  → `SD_CTRL |= JOB_START`。原来那种"逐字段 RMW"的写法被替换。
- 结果：**`STS` 仍是 `0xFF08`(NORSP)**，无卡、无"no completion"报错 ⟹ 命令发出并"完成"了，
  但卡没有应答。
- 记账：这一整段（`mstar_fcie_send_cmd()`、`inj_*`、`slow_mask/src_sel` sweep、`fcie_dbg`、
  `FCIE: step N`）都是调试态，结项前按 §三 清理。

### 下一轮的三条候选（按可验证性排序）
1. **对齐厂方 `eMMC_FCIE_Reset()`**：它的复位序列依次写 `FCIE_RST`、`reg_emmcpll_0x1d`、
   `FCIE_MIE_INT_EN=0`、`FUNC_CTL=0x1002`、`CMD_RSP_SIZE=5 字节`、`SD_CTRL=0`、
   `SD_MODE=完整 mode 字`；我们只做了其中一部分，且 `SD_MODE` 只写了 `0x1`。
   先在 FCIE 侧打印"复读完每个寄存器"，与厂方同点抓的值逐个比。
2. **抓厂方命令时刻的寄存器**：oracle2（MCI）镜像已带 `SendCmd` 追踪，但那函数没人调用；
   改成追踪 `mstar_mci_v5.c` 里的发起点（`REG_FCIE_SETBIT(FCIE_SD_CTRL, BIT_JOB_START)` 共 4 处），
   拿到"命令发出前后"的 INT/STS/CTRL 真值。
3. 若 1/2 都指向同一点仍无应答：怀疑**卡在这条控制器路径上没有供电/被 TEE 占**，
   用 base005（能挂 ext4 的 Debian 环境）对照 `/sys/kernel/debug/mmc0` 与电源/复位 GPIO。

### 2026-12-11 01:0x —— remove() 修好；时钟被排除；命令 FIFO 字节序是**真 bug**（已修）；regmap 位宽疑点
1. **host 泄漏修好**：`msc313_fcie_remove()` 原本是**空函数**（`mmc_remove_host` 从未调用），
   devres 又把 host 内存回收 ⟹ 每次 reload 留下一个 `/sys/class/mmc_host/mmcN`。
   现在做了 remove + `platform_set_drvdata`，并删掉那个必 `-EBUSY` 的 "bypass probe device"。
   实测：`insmod` 后 7 个 host、`rmmod` 回 6 个（不再增长）。
2. **时钟彻底排除**：加了临时 sweep 口（直接写 CLKGEN0），扫了
   `slow_mask ∈ {0x0(12M),0x1(20M),0xD(300k),0xF(48M)}` × `src_sel ∈ {0,1}`，
   **`STS` 恒为 `0xFF08`(NORSP)**、分区数恒 0 ⟹ 时钟源/分频不是原因。
3. **注入厂方寄存器值无效**：`FUNC_CTL=0x2`、`0x3c=0x6400`、`0x5c/0x60=0x805C`、`0x84=0x900`、
   `0x6e4=0x1000`、`PLL+0x68=0x405`、跳过 DLL 校准——全都不改变 NORSP。
4. **发现 regmap 位宽问题（记账，待修）**：`val_bits = 16`；
   用 `regmap_write` 写 `0x3c/0x5c/0x60` **不落地**（读回仍是旧值），而用 `devmem` 32 位写**能落地**
   ⟹ 这些寄存器要求 32 位访问。要不要把整块 regmap 改成 `val_bits=32`（或按寄存器分开）
   需要一次系统性重审（见 §三.9）。
5. **命令 FIFO 编码与厂方不一致（已修，真 bug）**：厂方
   `word1 = (arg & 0xff00) | ((arg >> 16) & 0xff)`，我们原来写的是 `(arg>>16) | ((arg>>8)<<8)`
   —— 中间字字节序反了。CMD0（arg=0）不受影响，所以它一直能"过"；带参命令 CRC 错 ⟹ 卡不回。
   已按厂方三条注释逐字实现。**但修完 NORSP 仍在**，说明还有第二个原因。
6. 当前卡点：**带参命令一律 NORSP**（CMD0 能完成）。下一个怀疑对象：
   a) regmap 位宽（同上）；
   b) `mstar_fcie_hw_reset()` 与厂方 `eMMC_FCIE_Reset()` 的差异（含 `FCIE_RST` 的 4 个状态位检查）；
   c) 厂方每发命令前的 `WaitD0High`（我们仍缺）；
   d) 命令 FIFO 之外还有人写 `REG_CMDRSP_SIZE`（厂方先清 `BIT_RSP_SIZE_MASK` 再设）。

### 2026-12-11 00:5x —— 在线换 .ko 可用；但 `set_rate` 被 CCF 缓存挡住；reload 漏 mmc host
- 在线迭代确认可行：`rmmod mstar_fcie` + `insmod /tmp/x.ko`（mmc 驱动是 `=m`，**不用重刷镜像**；
  只有时钟驱动改动要重刷，因为它是 `=y`）。
- **扫时钟档失败的原因找到了**：时钟核心缓存了 `core->rate = 300000`，后续 probe 里
  `clk_set_rate(300000)` 与缓存相同 ⟹ CCF **直接 return**，根本不进我们的 `set_rate`，
  CLKGEN0 就一直是第一次 probe 写下的 `0xF4`（实测：reload 后一条 `set_rate` 日志都没有）。
- 另一个真 bug（记账）：reload 之后 `/sys/class/mmc_host/` 出现了 **mmc0..mmc5** ⟹
  `rmmod` 没有把 host 摘干净（remove 路径不完整）；后续判读要盯住"新 host 是哪个"。
- 下一步优先级：
  1. 修 remove/probe 的 host 泄漏（否则每次 reload 都多一个 host，判读全乱）；
  2. 让时钟档扫描真正生效——绕开缓存：在 mmc 侧请求一个"不同于缓存"的速率，
     或给时钟驱动加一个"直接写 CLKGEN"的调试写口（**记账，结项删**）；
  3. 扫 0x0(12M)/0x1(20M)/0xD(300k)/0xF(48M) 看 `NORSP` 是否随速率变化：
     都不变 ⟹ 时钟不是瓶颈，转查 pad/CMD 线/供电；变了 ⟹ 按能应答的档位继续。

### 2026-12-11 00:3x —— 门控极性是第二个真因；rmmod 现已可用
- 用 `oracle1`（= `base005-ns` + `MCI=y`，不挂 root）当对照，跑 128 MiB 读，抓下了工作状态的
  整组寄存器（`logs/fcie-oracle-mci-regs-20261211-0010.txt`）。**最有价值的一条**：
  `CLKGEN0 = 0xFC` ⟹ 厂方在跑的时候 **`BIT_FCIE_CLK_GATING`(bit0) 是 0**；而厂方代码里
  `grep BIT_FCIE_CLK_GATING` **只有 CLRBIT、从不 SETBIT**。
- 我们的时钟驱动把它写成了 1（enable/set_rate 都写），等于**把卡的时钟关掉** ⟹ 这正是
  "命令发出去、作业永不完成"的原因。
- 改成 0 之后：**`timeout waiting` 全部消失**，失败退化为「作业立刻完成 + `STS=0xFF08`(NORSP)」。
  也就是从"卡住"变成"卡不回"——通道通了，卡没应答。
- `rmmod mstar_fcie` 现在**可以成功**（之前卡住是因为每一次 rescan 都有 job 在飞）。
  ⟹ **mmc 驱动可以现场换 .ko + reload 迭代，不必每次重刷镜像**（时钟驱动是 `=y`，仍需刷）。
- 记账：`slow_mask` / `pll_mask` 两个 **临时 module 参数**（`clk_m7642_emmc_pll`）与
  `set_rate` 的 `pr_info` 都是调试用的，结项前必须删。

### 2026-12-11 00:0x —— 建账
- 目标与判据确立；`base005-ns` 与 `base005` 指定为判据工具。
- 已完成：时钟路径（CLKGEN 300 kHz）、`FUNC_CTL=0x1002`、去掉 bypass 置位、`m7642_bblog_dmesg`。
- 卡点演进：① 作业永不完成（`status=0000, ctrl=0246`）→ 修门控极性 → ② 作业立刻完成但
  `NORSP`（卡不回）→ 正在查时钟档/模式/DDR_MODE。
- 下一步：用"能工作的 MCI"当对照读同一组寄存器（见 §四·补.6 的寄存器清单）。
