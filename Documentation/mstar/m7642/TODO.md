# TODO —— 当前任务与下一步

> 历史记录（2026-12-03 及以前）已移到 [`TODO-history.md`](TODO-history.md)。
> 本文只讲**现在**。规范见 [`WORKFLOW.md`](WORKFLOW.md)，基线见 [`baseline.md`](baseline.md)。

---

> ⚠️ `linux-git` 的历史在 2026-12-05 16:1x **被拆分过**（每个提交只动一个子系统），
> 所以本文里早些时候写下的 commit 哈希已不是原值；原历史保留在 tag `presplit-2026-12-05` ✓

## 0. 一句话状态（2026-12-06 22:0x）

**eMMC 高速化完成** ✓（见 [`notes/emmc-speed.md`](notes/emmc-speed.md) §33、补丁包
[`patches/emmc-speed/`](../../../patches/emmc-speed/)）：写 16 MiB `conv=fsync` 从
**~96 s 降到 0.459 s（36.5 MB/s）**，与厂方 Android 的 37 MB/s 持平；读 12.7 MB/s；
完整性与断电持久性都验证过；总线上确实跑在 **52 MHz / 8-bit / mmc high-speed**
（`/sys/kernel/debug/mmc0/ios`）。四条改动全部通用、无私有开关。

**显示线已经归档（用户决定），但归档结论有两处前提在当晚被推翻** ⟹ **读显示相关的内容请按这个顺序**：

| 顺序 | 文件 | 作用 |
|---|---|---|
| 1 | [`notes/SESSION-HANDOVER.md`](notes/SESSION-HANDOVER.md) | 显示线交接：现状 / 已确立 / 不要重试 / 缺口 |
| 2 | [`notes/DISPLAY-OPTIONS.md`](notes/DISPLAY-OPTIONS.md) | **归档之后还剩什么可能**：四条硬矛盾 + 五条未试项 + 最小实验序 |
| 3 | [`notes/display-android-report.md`](notes/display-android-report.md) | 结题报告（结论仍成立，但其中"RPC 抽不出写序列""`0x1F205xxx` 地址不存在"两条已被更正）|
| 4 | [`HANDOVER.md`](HANDOVER.md) | 总体交接：板子访问、两条启动路、U 盘救援、寄存器地图 |

板子当前状态（按交接文档，**本会话未核验**）：**Android 运行中**（`boot_completed=1`），
`p8` 是厂方镜像，BCB 干净。旧版显示交接 [`HANDOFF-DISPLAY.md`](HANDOFF-DISPLAY.md)
（2026-12-05）部分结论已被推翻，只作考古。

**2026-12-06 23:2x 收尾状态**（细节见 [`notes/DISPLAY-OPTIONS.md`](notes/DISPLAY-OPTIONS.md) §15 与
[`notes/gop-enable-protocol.md`](notes/gop-enable-protocol.md) §10–§14）：

* 板子：**Android 9，`boot_completed=1`，电视可用**（BCB 空，冷启动走 `bootcmd`）。
* 显示线：**7 条假设已被实测排除**（厂方使能三件套、pnl 干扰、换实例、两个源选择字节的四个字段、
  透明色位、`mik.ko` 当写者、Android `dmesg` 取真值）。
* 剩下三条都**需要新能力**：复刻 `MDrv_MMIO_Init` 的映射纪律（Android 侧读寄存器）、
  修 LD_PRELOAD 注入通道、或拿厂方 `mhal_sc.c`。
* 工具链已补：`ws.sh` 记内核 git 状态并警告脏树；`preflight.sh` 接受 `Debian 13.x + BCB 空`；
  `tools/host/ko-writes-all.py`（含字节写）与两个 Android 读取器。

## 0.1 上一版状态（2026-12-05 15:4x，留档）

**基线 = `base003`** ✓：Debian 13.8 以 **sysvinit** 起来、`/` **可读写**、eth0 `LOWER_UP`、
**在线 > 4 min 不再自复位**、可 ssh 可写 ✓ —— 迭代条件比之前任何一版都好 ✓
**macb 仍卡在 RX**：开 `RE` 就死；厂方的使能尾部已逐条照抄仍死 ⟹ 差异在 probe 阶段 ✓

## 1. 现在能用的（都已实测 ✓）

| 项 | 状态 |
|---|---|
| 基线 | `base003`（`baseline/base003/`，判断依据见其 `fingerprints.txt`）✓ |
| 上机 | Debian 13.8；`/` = `ext4 (rw,relatime,resgid=1065)`；PID 1 = `init [2]`（sysvinit）✓ |
| 网络 | eth0 `<BROADCAST,MULTICAST,UP,LOWER_UP>` + `192.168.10.61/24` + `default via 192.168.10.1` ✓ |
| 稳定性 | 连续在线 > 4 min，`sw_reset` 计数 **0** ✓ |
| 观测 | `/init` 的叙事经 `printk` → 内核落 eMMC；dmesg 也能直接 ssh 读 ✓ |
| 工作流 | `ws.sh init base003 <ws>` + `build/image/verify`；`base003` 归档只读 ✓ |

## 2. 现在卡在哪

**显示 —— 已归档（12-06 晚），但归档依据的两处前提当晚被推翻。**
现状与"还剩什么可能"见 [`notes/SESSION-HANDOVER.md`](notes/SESSION-HANDOVER.md) 与
[`notes/DISPLAY-OPTIONS.md`](notes/DISPLAY-OPTIONS.md)。**本节以下是 12-05 的过程记录，只作考古**
（它描述的"下一步：反 mboot.bin 找扫描地址"已被后续 18 轮取代）：

**macb 的 RX（冻结，不再投入）** ✓（详见 `notes/06-ethernet.md` 与 `notes/vendor-emac-regtrace.md`）：

* 不开 `RE`：活 360 s、`tx_pkts=9` ✓；开 `RE`：几秒内整机停 ✗ ⟹ 死在"**第一帧被 DMA 进缓冲区**" ✓
* 描述符、地址、几何、`0x1c/0x15e/0x166`、cache 清理、`NCFGR=0x843`、**整个使能尾部**都已对齐 ✗
* **⟹ 差异在 probe 阶段**（`MDev_EMAC_init` 的 `HW_Reg_init`+`MemInit`，含 probe 期 `CTL=0x1c` 自检）

## 3. 下一步（按顺序）

### 3.1 抓 probe 阶段的厂方寄存器序列（最有信息量 ✓）

同一个 `WritReg32` 钩子，把上限放到 2000，窗口从 `MDev_EMAC_init` 开始 —— 现在只覆盖了
`open` 之后的那一段（见 `notes/vendor-emac-regtrace.md`）。

### 3.2 或：把 macb 的 ring 换成厂方 `MemInit` 的布局

厂方 `RBQP=0x01700000`，我们 `0x0169xxxx`；厂方的 1 MiB carve-out 里描述符/缓冲区/ring 的相对
位置是固定的。macb 用自己的布局，且它是唯一没对齐的东西之一。

### 3.3 收敛之后

* 把 macb 的 WIP（`linux-git` ``4c0f2edb3`+`272a60b8e`+`b9b53139e`（拆分后三段）`）squash 成正式提交 ✓（HANDOFF §10.1）
* 再回头做 WiFi 5G / 显示 / HDMI

## 4. 已知的坑（别再踩）

| 坑 | 后果 |
|---|---|
| `INITRAMFS_SOURCE` 指向构建目录 | 结论全部不可信；用 `ws.sh` 强制指向工作区副本 |
| 手工 `cp` `.ko` 进 initramfs | 输入变了没登记，无法复现；交给 `ws.sh build` |
| `make` 不察觉 initramfs 变化 | 加了模块但 Image md5 不变；必须删 `usr/initramfs_data.o` |
| `modules` 在 `vmlinux` 之前编 | `modpost` 报未解析符号；顺序：vmlinux → modules → 拷进 initramfs → Image |
| 空目录丢失 | git 不存空目录，`/dev` 没了 → `/init` 第一步就失败 |
| 整块替换 `drivers/mmc/` | 曾删掉 839 行，把 12-01 的 eMMC 修复一起回退，两天白干 |
| 一次改多个开关 | 2026-12-04 多次因此得出错误结论；一次一个变量 |
| 用 `ping` 判断启动 | Android 可能占同一 IP；只认 ssh / adb |


## 6. 待处理的雷（记着，别忘）

| # | 雷 | 状态 | 怎么处理 |
|---|---|---|---|
| **L1** | **两个大日志的归属未定**：`notes/confirmed-facts.md`（930 KB，408 节）与 `notes/UPSTREAM.md`（396 KB，141 节）是不可再生的原始记录，但没有任何人会在日常里读它们 | ⚠️ **未处理** | 决策：**留档到 `notes/logs/`**（不读但保命）✓ 还是**删掉** ✗。倾向留档 ✓ —— 它们是"某天到底测出了什么"的唯一出处 |
| **L2** | `0x23090000` 被 **4 处共用**：交接桩 FDT 记录、`M7642_KEEP_PA`、`WTEST_PA`、`MSTAR_STUB_PA`（SMP spin table）| ⚠️ 未修 | 给 SMP spin table 单独一页 ✓（覆盖它会让次核起不来 ✓）|
| **L3** | `HANDOVER_PA` 的硬编码默认值（`0x21680200`）与桩实际落点 `max(len(kern), 0x1400000)` 分歧 | ⚠️ 未修 | 镜像 >20.97 MB 时桩入口变野地址 ✓；改成从 `_end` 算 ✓ |
| **L4** | **initramfs 大 1 MB 就起不来**（`0x1010000` 起 ✓ / `0x1110000` 不起 ✗），机制未明 | ⚠️ 未解 | 已排除：对齐/边界 ✗、PA 冲突 ✗、`free_initmem` 的 `vunmap_range` ✗、异步解包 ✗。**死在 `late_initcall` 之前** ⟹ 只能靠 **UART/earlycon** ✓。当前用 `ws.sh` 的 `0x1080000` 守卫兜住 ✓ |
| **L7** | **`adb` 极不稳**：连续两次命令之间经常掉设备（"no devices/emulators found"）| ⚠️ **每次都要绕** | push/cat 前先 `adb kill-server && start-server && connect && sleep 2`，并在**同一条命令里**紧接着做操作 ✓（2026-12-05 实测：不加这一套，push 十次九败）|
| **L8** | **`/init` 里"先探测后挂根"会自毁**：`sw_reset()` 在 `/data` 挂载前就被调用，异步生效后把健康的 Debian 收掉（约 2 min）| ✅ **已修（base003）** | 挂根 + `switch_root` 提到一切探测之前 ⟹ `sw_reset` 计数恒 0 ✓；改回去会复发 |
| **L9** | **Debian 标准件不许手抄进仓**：`.depend.start`、`rc/rcS`、`.ko` 之类会被当成"我们的修复"存档，然后随发行版漂移 | ✅ 规矩已立 | 标准件走 **apt**（`sysvinit-core`/`sysv-rc`/`initscripts`）；仓里只留 `m7642-net` + `init.m7642` ✓ |
| **L5** | 文档归并（`notes/` → 9 个主题文件）| ✅ **已停在这里** | 9 个 `0X-*.md` 已生成；**原件不删**（它们仍是"某天到底测出了什么"的唯一出处，见 L1）。当时的子代理会话已不存在，状态行不再更新 |
| **L6 ✅ 已闭** | `init.c` 的挂载修复（devtmpfs 只挂一次 / devpts / `/run` tmpfs 0755 / `/tmp` 1777 / `ensure_pseudo_fs()`）**已并入 base003** ✓ | ✅ | 无（`base003/initramfs/init.c` 就是它，`probes/initramfs-init.c` 是同源）|

## 5. 常用命令

```sh
cd ~/coding/m7642

tools/host/ws.sh init exact1 <ws>              # 新工作区（复制归档 initramfs + config）
tools/host/ws.sh set  <ws> CONFIG_X=y ...      # 声明变更
tools/host/ws.sh build <ws>                    # 配置→dtbs→vmlinux→modules→initramfs→Image→meta
tools/host/ws.sh image <ws>                    # 打包成 .img
tools/host/ws.sh verify <ws>                   # 装机+上电+等 Debian+记录到 runs/
tools/host/ws.sh status <ws>                   # 相对基线改了什么
tools/host/ws.sh rm <ws>                       # 删工作区（基线不动）
```

## 7. 下一份基线（`base004`）的硬性要求

1. **补丁序列要用"拆分后"的新树导出** ✓ —— `linux-git` 现在的 `m7642-dev`（原 `5g-attempts`）已经是**每个提交只动一个子系统**
   （243 条，tag `presplit-2026-12-05` 保存着拆分前的 200 条原历史）。
   `base004/kernel/patches/` 应来自
   ```sh
   git format-patch --no-signature -o baseline/base004/kernel/patches 988117cc1..HEAD
   ```
   （= **243** 条），**不要**再沿用 `base003` 那份 198 条 —— 它是历史拆分**之前**导出的，
   只作为"base003 当时上机验过的树"的复现凭据保留 ✓
2. **按驱动的送审包**继续用 `patches/base003/`（8 个桶，每桶都能独立 `git am` 到 `988117cc1`）；
   新基线的 README 里要点明它与 `kernel/patches/`（时序序列）的分工 ✓
3. `base004` 的 `META` / `source.md` 里写清：内核树 tip 是 `6d8520bcc`、序列 243 条、
   以及"原 200 条历史在 tag `presplit-2026-12-05`" ✓
4. 判据照 `base003` 那一套（Debian 13.8 / `/` rw / PID 1 = sysvinit / eth0 `LOWER_UP` /
   在线 > 4 min 不自复位），另外**重新跑一遍 8 个桶的独立 `git am` 验证** ✓

