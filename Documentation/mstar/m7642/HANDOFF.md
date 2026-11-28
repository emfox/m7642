# ★ 新会话从这里开始（2026-11-28 00:1x 定稿）

> 总入口。动手前先读 [RULES.md](RULES.md)（102 行，唯一规则文件，§5/§7 是血账）。
> 本文 = 现状 + 下一步的确切命令 + 踩过的坑。文末是 11-26 及更早的历史，**只作考古**。
> 11-27 一天的**逐发实测记录**（每发的 env、命令、读数）在
> [static/F-run-2026-11-27.md](static/F-run-2026-11-27.md) —— 出现"和文档不一致"时先去那里比。

## ★ 2026-11-28 交接（先读这一节，下面全是历史）

### 一句话

**`emmc1` 基线仍然是好的（13:10 复验 RAN）。** 这一晚解决了两个目标、把第三个推到只剩一条
内核配置问题：

| 目标 | 状态 | 证据 |
|---|---|---|
| ext4 / 文件系统（目标 5） | ✅ **完成** | `bbf11`：`mount p26 rw` → 写 4 KiB → `fsync` → 读回 **diff=0** → unlink → 卸载 → 重挂；`static/L-ext4-path.md` §12 |
| SMP 4 核（目标 3 的延伸） | ✅ **完成** | `smp2`：`PSCIv1.0 detected` + `CPU1/2/3 Booted` + `SMP: Total of 4 processors activated`；`static/M-smp-psci.md` §5 |
| WiFi（目标 4） | 🟡 **驱动通了、关联没通** | `wf43`：`wlan0` 注册，MAC `b8:ab:62:09:23:7c`；`static/N-wifi-miu.md` |

### WiFi 现在到底卡在哪（一句话）

固件下载/启动、芯片初始化、`wlan0` 都好了；**但从"基线 + 只打开 `CONFIG_NET=y`"起，
内核就进不了 `/init`**（8.2 MB，`wf62/63`；对照：同一时段基线 `emmc1` RAN）。配置 diff 只有
92 项、全是网络栈自己的。**在继续二分 `CONFIG_NET` 之前，必须先跑 `wf64` 判定下面这条**——
否则会把"仪器失效"误判成"内核挂了"。

### 下一步就三发（顺序固定）

1. **`wf64`（已构建好）**：基线 + `CONFIG_NET` + 新版 `/init`（开头往 **DRAM 报告页**写
   `M764`/`ver=9`）。判据：

   | 报告页 | 介质 | 结论 | 之后 |
   |---|---|---|---|
   | 有 `M764` | 无记录 | 内核活着、`/init` 跑了 ⟹ **eMMC 仪器通道坏了**（`bb_open`） | 修仪器，别再改内核 |
   | 无 | 无记录 | 内核死在 `/init` 之前 ⟹ 才轮到 `CONFIG_NET` | 走第 2 步 |

2. **二分 `CONFIG_NET`**：每次只加一项，判据仍只有一条（`/init` 有没有写第一条介质记录 /
   报告页有没有 `M764`）：`NET` → `+NETDEVICES` → `+PACKET,UNIX` → `+WLAN,CFG80211,MAC80211`
   → `+MT7663U` → `+INET`（要 IP 时才需要）。
3. **关联**：内核能进 `/init` 后，`/init` 已经会 `mount p26`（`ext4,MS_RDONLY,"noload"`，**实测可挂**）
   并执行 **`/mnt/local/tmp/wifi/wpa_supplicant`**（真 wpa_supplicant 2.11，静态；已推到
   `/data/local/tmp/wifi/`，配置 `zzz_5G` / `zcbm2576`）。它的 `-dd` 输出接在 `/dev/kmsg` 上。

### 这一晚新增的工具/事实（别重复造）

* **介质黑匣子**：`/init` 逐步写 eMMC（`p12` blk 504/505/520..1543），`tools/host/bb-read.sh` 解码，
  会直接指出"哪一步没有结果"。**读之前不要 `--clear`**（会重置 boot 号），并且**要在
  `run-image.sh` 之后另开一条命令读**（读早了会看到上一发的数据 —— 这一晚误判过两次）。
* **DRAM 启动标记**（`ver=9`）：`/init` 第一件事写报告页，用来区分"没进 `/init`"与"介质写失败"。
* **`give_up()`**：可疑调用放子进程 + 超时，父进程把 dmesg 写介质再复位；配合 `m7642_wdg=60` 兜底。
* **`tools/host/build-wpa.sh`**：交叉编译 libnl 3.9 + hostap 2.11（静态、`-Dnl80211`、只留 WPA2-PSK），
  产物进 `/data`，内核保持最小。
* **`m7642_no_miu_wait` / `m7642_no_has_tt` / `m7642_ehci_dbg` / `m7642_skip_del_wtbl`**：
  四个已落地的开关（前三者都已 A/B 排除，最后一个是 WiFi 能起来的关键修复）。

### 构建树怎么选（重要）

| 树 | 用途 | 状态 |
|---|---|---|
| `kernel/linux-735-base` | **基线**（`emmc1`），`mk-config.sh --check` 必须过 | 好 |
| `kernel/linux-735-fs` | 文件系统实验（`mk-config.sh --with-fs`：ext4+tmpfs+quota+关写缓存） | 好 |
| `kernel/linux-735-wifi2` | **新的 WiFi 树**：`mk-config.sh --with-wifi` 现在从**基线**起 + 网络/无线链 | 用它，别再用 `linux-735-wifi` |
| `kernel/linux-735-wifi` | 旧 wifi 树，反复改配置后不可靠 | 弃用 |

`preflight.sh` 里 `linux-735-wifi` 的"effective config"哈希已经跟不上了 —— 用 `wifi2` 时
要么把它加进 preflight 的对照表，要么临时用 `SKIP` 的等价手段（**不要盲刷**）。

### 三条新的血账（都已写进 RULES §7）

1. **读介质要晚一步**：`run-image.sh` 结束后再单独读；否则读到上一发的数据（两次误判由此而来）。
2. **上一发的挂死会让下一发白跑**：每发之前 `tvpower.sh status` 必须是 `android: up`。
3. **别为了"跑通工具"把 userspace 塞进 initramfs**：userspace 放 `/data`，内核保持小；
   这一晚因为塞了 13 MB 二进制，浪费了四、五发在"镜像起不来"上。

## 〇、一句话现状

**当前基线 = `emmc1`（eMMC 读写完整）。** 设备上 Android 正常；实验失败**一次断电即回 Android**（env 自愈）。

### ✅ 已解决（都有实测，别再怀疑）

1. **"所有镜像都起不来"的真根因（env）**：`recoverycmd` 里的 `mmc read.p 0x23000000 dtb …`
   把**厂方 DTB** 搬到 `0x23000000`，而内核的 `early_map_kernel()` **先**解析那个指针、之后才轮到内建树
   ⟹ 内核拿到**厂方 bootargs**（一个 `m7642_*` 开关都没有）⟹ `/init` 不 dump、不复位、不交接 ⟹ **静默挂住**，
   与"镜像坏了"完全同形。装载地址 `0x25000000` 还盖住 mboot 的 `MI_BOOTLOGO_BUF`/`MI_DISP_AUTO_DOWNLOAD`
   （= 面板"logo + 下半屏花屏"）。**正确 env 只写 `tools/host/set-env-rec.sh`。**
2. **仪器 bug**：`run-image.sh` 曾把 `adb reboot recovery` 的失败吞掉（盒子根本没重启却报 NO RETURN）。
   现在三重验证（命令成功 / 真的掉线 / 才开始等），并且**每发把当时的 `recoverycmd` 打进日志**。
3. **eMMC 读写**：这块盘**既无 MBR 也无 GPT**，MStar/mboot 的分区表在 **LBA1**、512 B/项
   ⟹ 新写 `block/partitions/mstar.c`（`CONFIG_MSTAR_M7642_PARTITION`）+ `CONFIG_MMC_BLOCK_MINORS=32`
   ⟹ **26 个分区全部可见**；4 KiB 写 + `fsync` + 读回一致，并由**厂内核**在介质上交叉验证（`emmc.md` 末节）。

### ❌ 未解决（按优先级，2026-11-28 00:5x 重写）

1. ~~文件系统层~~ ✅ **2026-11-28 01:5x 完成**（`bbf11`）：`mount userdata rw` → 目录列表 →
   4 KiB 写 → `fsync` → 读回**逐字节一致**（`diff=0`）→ `unlink` → 卸载 → **重挂仍成功**。
   路上的四个"假障碍"（差一错误 / 没编 `EXT4_FS` / `noload`+脏日志 / **没编 `CONFIG_QUOTA`**）
   与 `MMCDBG` printk 把回放拖成"看起来挂了"，都记在 [static/L-ext4-path.md](static/L-ext4-path.md) §12。
   **基线变更**：文件系统实验请用 `linux-735-fs` 树（`mk-config.sh --with-fs`），
   `emmc1` 基线保持不含 ext4/tmpfs/quota。
   下面这条是历史（已被推翻）：
   `bbf5`（基线 + `EXT4_FS` + `TMPFS`）的介质记录：I/O 阶梯 15 档**全过**（含 1024 B@1024 的超级块读，
   magic `53ef`）、`mount tmpfs` **rc=0**、**`mount p22(system) ext4 ro noload` rc=0**、`umount` rc=0。
   剩下的只是两个具体错误码：`open /mnt/build.prop` → `ENOENT`、`mount p26(userdata) ext4 rw` → `EINVAL`
   （userdata 实测也是 ext4 `53ef`，与 system 的唯一差别是没加 `noload` ⟹ journal 相关）。
   详见 [static/L-ext4-path.md](static/L-ext4-path.md) §10。
   下面这条是**历史**（"`mount()` 挂死"已被推翻）：
   * `m7642_fs_probe=1` 因为 **`p[16]` 差一错误**实际跑的是 stage 9（全档）；五发的 `bootargs` 都是 `=1`；
   * 那批镜像的内核**没有 `CONFIG_TMPFS`**（`ememc1` 基线也没有 `CONFIG_EXT4_FS`），
     `mount tmpfs` 返回 `EINVAL`、`mount ext4` 返回 `ENODEV`，**都是立即返回**（`bbl2` 实测）；
   * `/init` 在 **0.72 s** 跑，而 eMMC **1.83 s** 才探测完 ⟹ 那批实验里所有 `mount()` 都对着**不存在的设备**失败。
   * 真正的候选：厂方生产配置是 **ADMA + 中断 + 异步 IO**，我们三个开关全关（`#else` 分支厂方**从未编译过**），
     且驱动里有**四行没有出口的 `while(1)`**（`eMMC_hal_v5.c:715/731/546/559`）。
2. **WiFi bulk**（**唯一还没解决的一项**）：`0e8d:7663` 枚举 OK，**一有真实流量整机硬挂**。
   已落地的三行（未上机）：`hcd->has_tt = 1`（厂方有，我们没有 ⟹ "high-speed" 一直是常量）、
   两处 `ehci_mstar_drain_writes()`（非 posted 读 + `dma_wmb`，厂方 MIU 冲刷的替代）、
   `m7642_xiu` 已进 bootargs。下一步：把新仪器装进 `initramfs-mt76` 再跑一发 bulk，
   判据与命令见 [static/N-wifi-miu.md](static/N-wifi-miu.md) §5。
   **静态审计结论**见 [static/N-wifi-miu.md](static/N-wifi-miu.md)：我们的 EHCI split-register 补丁是对的，
   缺的是厂方**每次 DMA map 都做的 "MIU 写管道冲刷"**（厂方 4 处 + EHCI bulk 3 处，我们**一处都没有**）。
   另：`has_tt` 是**死代码** ⟹ `high-speed` 是硬编码常量，`m7642_has_tt` 从来没生效过。
3. ~~SMP~~ ✅ **2026-11-28 02:0x 完成**（`smp2`）：DTS 加 `psci` 节点 + `enable-method="psci"`
   并**去掉 bootargs 里的 `maxcpus=1`**（它一直是个临时限制）⟹ `PSCIv1.0 detected`、
   `CPU1/2/3: Booted secondary processor`、**`SMP: Total of 4 processors activated`**。
   顺带 eMMC 探测从 1.83 s 提前到 0.69 s。详见 [static/M-smp-psci.md](static/M-smp-psci.md) §5。
   机制说明：
   厂方在 `tee_mode=optee` 时**在运行时把 `enable-method` 覆盖成 PSCI（`smc` → ATF）**，
   而本机 cmdline 正好有 `tee_mode=optee` ⟹ 我们一直在一个**固件没启用的协议**上做实验（邮箱三连败由此解释）。
   ATF **确定存在**（armfw 分区 + mboot 的 `smc` 交接 + `Security=OPTEE`），不必再花一发去验证。
   **第一步（零风险）**：只在 DTS 里加 `psci { compatible="arm,psci-1.0"; method="smc"; }`、**不动** `enable-method`，
   一次正常启动就能从 dmesg 读出 PSCI 版本。

## 〇·补、当前基线 `emmc1`

| 项 | 值 |
|---|---|
| 镜像 | `out/m7642-emmc1.img` md5 **`1069b170a784cc6543eceb6b94f75a64`** |
| 代码 | git tag **`m7642-emmc1`** → `1c777fb35`（分支 `m7642-usb-upstream`）|
| 配置 | `probes/configs/m7642-735-emmc.config` md5 **`9c5325f8ea48e9aa7634d5d94ac9c1ab`** |
| 一键校验 | `tools/host/build-baseline.sh emmc1 --check` |
| 能力 | 26 个 eMMC 分区可读写（写已介质验证）；USB EHCI + `0e8d:7663` 枚举 |
| 判据 | `Run /init as init process`；`mstar: 26 partitions`；`wtest RESULT … diff=1` |
| 重建注意 | `tools/host/mk-config.sh probes/configs/m7642-735-emmc.config` **必须得回 `9c5325f8…`**；<br>`mk-config.sh --with-ext4` 才是带 ext4 的实验配置（ext4 目前会挂，**不属于基线**）|

> tag 之后的 HEAD 还多两个提交（读尺寸阶梯 `m7642_emmc_rdladder` + 文档），它们只在带对应
> cmdline 开关时生效，**不影响基线镜像**。

## 一、先读这几份（按顺序）

1. **[RULES.md](RULES.md)** —— 唯一规则文件（§0 结论分档、§5 主机与 make、§7 已排雷）。
2. **本文 §〇 / §二** —— 现状与下一步。
3. **[BASELINES.md](BASELINES.md)** —— §〇·补（电视侧基线）、§一（基线表，含 `emmc1`）、
   §一·补七（11-27 晚的修复与三级基线复活）。
4. **[emmc.md](emmc.md)** —— 末两节：P4（写）已完成、文件系统层为什么挂。
5. **[CHANNEL.md](CHANNEL.md)** —— 哪条复位真能用、哪些页跨复位存活（AEON 保 DRAM / WDT 保不住）。
6. **[static/F-run-2026-11-27.md](static/F-run-2026-11-27.md)** —— 逐发记录（含"数据为什么自相矛盾"）。
7. **[static/I-emmc-4.9-vs-7.3.md](static/I-emmc-4.9-vs-7.3.md)** —— 4.9 与 7.3 的注册路径对照 +
   "块设备注册其实是好的"这一实测结论。
8. **[static/J-next-feature.md](static/J-next-feature.md)** —— 下一步选型（**emac 已排除**）。
   **2026-11-28 新增（先读这三份 + 仪器）**：
   * [static/L-ext4-path.md](static/L-ext4-path.md) —— `mount()` 结论被推翻的三条证据 + 三个开关 + 四行 `while(1)`
   * [static/M-smp-psci.md](static/M-smp-psci.md) —— 副核走 PSCI（不是邮箱），零风险第一步
   * [static/N-wifi-miu.md](static/N-wifi-miu.md) —— 缺 MIU 写管道冲刷；`has_tt` 是死代码
   * [static/O-instrument.md](static/O-instrument.md) —— 介质黑匣子、四次上机的实测账、已知缺陷
9. [vendor-wdt-xiu.md](vendor-wdt-xiu.md)、[smp.md](smp.md) §八、[USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md) §8。

其余：`static/` 下 A–K 是 11-27 晚的专项分析（容器审计 / 阶梯设计 / 恢复路径 / 4.9↔7.3 / 选型）。

## 二、下一步（按顺序，命令都在这里）

### 2.0 每发之前

```sh
cd ~/coding/m7642
tools/host/tvstate.sh          # 必须 "TV-side state matches the baseline"
tools/host/preflight.sh        # 必须 OK（FAIL 不许刷）
```

### 2.0·补 ★ 2026-11-28 的仪器（先读 [static/O-instrument.md](static/O-instrument.md)）

四条通道 + 一个兜底，**每次上机前先读它**：介质黑匣子（`tools/host/bb-read.sh`）+ DRAM 信标 +
panic 页（`0x230a0000`）+ 硬件看门狗兜底，外加 `/init` 的 `run_step()` 超时包装
（可疑调用在子进程里跑，父进程超时后自己 dump + reset）。
**已知缺陷**：第一次介质写落在 mmc 探测窗口里（~1.9 s），会把机器挂住（`bbl3`/`bbf3` 两发为证）；
下一发先把第一次介质写推迟到 3 s 之后（见该文 §5）。

### 2.1 ★ 第一优先：文件系统层（不是"`mount()` 为什么挂死"）

**现状**：`m7642_fs_probe=1`（只 mount tmpfs）就 NO RETURN；`ext4 ro + noload` 同样。
**已排除**：大块读、ext4 本身、hung task（详见 `emmc.md` 末节）。

> ★ 2026-11-28 更正：下面这三条**全部不成立**（`JOB_BL_CNT`=2 自洽、等待**有** 10 s/1 s 超时、
> 两条路**没有**分叉）。真正的问题是三个开关 + 四行 `while(1)`，见
> [static/L-ext4-path.md](static/L-ext4-path.md) §5–§7。以下保留原文只作对照。

**下一步（按 4.9 代码逐行对，不要再盲试）**：`mount` 的第一次 I/O 走 **buffer_head（`sb_bread`，块大小 1024）**，
而已验证成功的是**页缓存路径（`kernel_read`，4 KiB 对齐）**。要对比 4.9 的
`eMMC_FCIE_WaitEvents()` 与 `eMMC_CMD17/18()`：
- 1024 B 时 `JOB_BL_CNT = dmalen>>9` 算成几块、`FCIE_BLK_SIZE` 怎么填；
- **轮询等待有没有超时**（现在很可能没有 ⟹ 死等，这正是"不 panic 也不返回"的原因）；
- buffer_head 与页缓存两条路在驱动里是否落到不同分支。

**仪器已就位**：`m7642_emmc_rdladder`（`arch/arm64/kernel/m7642-emmc-wtest.c`）——
**每一步先把进度写到 `dtb+256 KiB` 再读**，挂死后用厂内核读回最后一步。把同样的手法接到
"块大小 1024 / 非 4 KiB 对齐"的读上即可定位。读数方法：

```sh
# 挂死 → 断电重启 → Android 上读最后一步（magic|step|size|ok）
adb -s 192.168.10.60:5555 shell "su -c '/vendor/bin/busybox dd if=/dev/block/by-name/dtb bs=512 skip=512 count=1 | /vendor/bin/busybox hexdump -C | head -2'"
```

### 2.2 让"硬挂"能带出数据：**黑匣子**（做 2.1 之前先做这个更省时间）

硬挂 = DRAM 全丢、没有扳机。eMMC 写已经通，所以：
把里程碑/最后 N 行 dmesg 周期性写到介质（`dtb+256 KiB` 环形缓冲，或 mount 通了之后写文件）。
落点、触发、判据写在 [static/J-next-feature.md](static/J-next-feature.md)；
`kmsg_dumper` 可在 panic/oops 时把整段日志写下去。

### 2.2·补 ★ 零风险先做：把 PSCI 问出来（SMP）

只在 `arch/arm64/boot/dts/mstar/m7642.dtsi` 根下加一个节点，**不动** `enable-method`：

```dts
psci { compatible = "arm,psci-1.0"; method = "smc"; };
```

`psci_dt_init()` 在 `setup_arch()` 里**无条件**执行（`arch/arm64/kernel/setup.c:363`），失败只是 `-ENODEV`。
判读表与后续两步（`enable-method="psci"`、必要时用 0.1 风格节点复刻厂商的 `0x84000003`）
见 [static/M-smp-psci.md](static/M-smp-psci.md) §3。**注意**：`cpu_psci_cpu_prepare()` 有判空保护，
所以即使没有 PSCI，最坏也只是保持单核。

### 2.3 WiFi bulk（目标 4 的唯一路径）

> ★ 2026-11-28 静态审计（[static/N-wifi-miu.md](static/N-wifi-miu.md)）：
> 先做 **D1**（cmdline 打开 `m7642_xiu`，命中时会打印出错地址并 panic → 交接 → 能读回）和
> **D2**（在厂方那三处补"非 posted 读 + `dma_wmb()`"）。**在这两步之前不要再做挂点二分**——
> `USB-WIFI-HANDOFF.md` §八·补·七 已经证明挂点会漂移。

有黑匣子之后才有意义：`bt1r`（1 条 URB）/`bt2r`（2 条连发），usbfs 直打 MT7663 bulk 端点
（不依赖 mt76）。要抓的是"挂死瞬间 EHCI 与 UHC 窗口的寄存器值"。

### 2.4 回退与恢复

```sh
tools/host/tvstate.sh            # 三件事：BCB / env / 分区指纹
tools/host/set-env-rec.sh        # 救援或整机刷写之后**必须**补
tools/host/tvstate.sh            # 必须回到 "matches the baseline"
tools/host/ladder-down.sh        # bl1 → up7 逐级验文档标记
```

## 三、踩过的坑（别再踩）

| 坑 | 教训 |
|---|---|
| **`recoverycmd` 里带 `mmc read.p 0x23000000 dtb …`** | 内核会先吃它 ⟹ 拿到厂方 bootargs ⟹ `/init` 不动 ⟹ 静默挂死。**只用 `set-env-rec.sh`** |
| **装载地址 `0x25000000`** | 盖住 mboot 的 logo/LDM 缓冲 ⟹ 面板花屏 + 挂死。用 `0x45000000` |
| **在 O= 目录里 `make`** / 给 `make` 灌空行 | kbuild 取默认值：`ARCH_MSTAR` 被关、`VA_BITS` 39→52 ⟹ 通用内核 ⟹ "静默挂住"。**只走 `build-image.sh` / `mk-config.sh`** |
| **`MMC_BLOCK_MINORS=8`** | 只有 `p1..p7` 存在；解析器仍打印 26 个 ⟹ `p8+` 全 `ENXIO` |
| **没有 MStar 分区解析器** | 这块盘无 MBR 无 GPT，主线永远没有分区节点 ⟹ 一切 eMMC 操作都"打不开" |
| **探针比赛道快** | `late_initcall` 在 0.88 s 跑，卡 2.02 s 才探测完 ⟹ 必须等设备出现（最多 15 s）|
| **改 `/init` 后不先验仪器** | 改完先用已知能跑的镜像确认它还 `Run /init`，再拿它做实验（11-27 晚因此白烧 8 发）|
| **先怀疑被测物、不做对照** | 先跑对照（tmpfs / 已知良好镜像 / 换个目标），再下结论 |
| **面板颜色当判据** | 本机无视觉通道（面板不扫我们的 buffer）；"logo + 半屏花屏"是 mboot 被踩坏的迹象 |
| **`sysrq` 软复位 / 反复按电源** | 禁止（三次把 `/data` 拖进"logo→3 秒→待机"）|
| **串口取证** | **本机没有串口**，要拆机；这是新电视，不拆。别再提 |
| **整盘 `/dev/block/mmcblk0` 写** | 静默无效；env 走 `by-name/MPOOL` 的 `seek=736/752` |
| **emac** | 板上没有可用网口（fixed-link、无 PHY、DT 无资源），**不要再考虑** |

## 四、工件清单

| 工具 | 用途 |
|---|---|
| `tools/host/preflight.sh` | 总闸（主机 + 电视侧 + 归档镜像 md5），FAIL 不许刷 |
| `tools/host/tvstate.sh` | 电视侧：分区指纹 / BCB / env（含"装载地址"和"不许偷 dtb"两条断言）|
| `tools/host/run-image.sh` | 唯一上机循环；**三重验证重启**、每发记录 `recoverycmd` |
| `tools/host/build-baseline.sh` | `bl1/bl2/emmc1` 的 `--check` 与重建 |
| `tools/host/mk-config.sh` | 生成/校验构建配置（基线默认；`--with-ext4` 实验）|
| `tools/host/set-env-rec.sh` | **唯一**该用的 env 写入工具（`mboot-env.sh --fix` 别用：整盘写 + 不带自愈）|
| `tools/host/bb-read.sh` | **读回介质黑匣子**（`--clear` 清头，`--raw FILE` 解已拉下的镜像）：解码两个环并指出"哪一步没有结果" |
| `tools/host/check-image.sh` | 离线镜像审计（code0/code1/目标/桩字节；FAIL 时 exit 1）|
| `tools/host/mk-reset-container.py` | 把裸机桩打成 boot 容器（`code0=b` + `code1=bl`，写盘前自检）|
| `tools/host/try-recoverycmd.sh` | 换一条 `recoverycmd` 做一次已验证的 recovery 启动（找 env bug 的利器）|
| `tools/host/ladder-down.sh` / `clear-bcb.sh` / `check-medium.sh` / `tvpower.sh` / `tvsh.sh` | 回退阶梯 / 清 BCB / 判写落盘 / 红外 / 单条 adb |
| `arch/arm64/kernel/m7642-emmc-wtest.c` | 内核侧 eMMC 写自测（`m7642_emmc_wtest`）与读尺寸阶梯（`m7642_emmc_rdladder`，进度写介质）|
| `arch/arm64/kernel/m7642-bblog.c` | **内核侧介质黑匣子**（`m7642_bblog[=ms]`），导出 `m7642_bb_log()` 给驱动用 |
| `tools/host/mk-config.sh --with-fs` | 基线配置 + `EXT4_FS` + `TMPFS`，用于 `linux-735-fs` 这棵实验树 |
| `block/partitions/mstar.c` | MStar/mboot 分区表解析器（`CONFIG_MSTAR_M7642_PARTITION`，默认 N）|

镜像：基线 `out/m7642-emmc1.img`；历史台阶 `bl1`、`up7`、`rp6`、`base1`、`cap4`、`dbg4`（都 RAN 过）。
归档（都在 `~/coding/m7642-build/`）：`backups/fix/rescue-fast.bin`（救砖）、`rescue-envfix.bin`（救砖 + 自愈 env）、
`backups/partitions/boot-stock-backup.bin`、`rec/recovery_full.bin`（厂 recovery 整片）、
`backups/dtb.img`、`backups/partitions/env-good-20261127.bin`、`ref/emmcboot/e64.bin`（eMMC 前 64 MB）。

## 五、设备恢复速查

1. `tools/host/tvstate.sh` 看状态；不在 Android → 断电 **10 s** / 上电 / **3 s** / 红外 `POWER`
   （`tvpower.sh on`；插座开关要用 `action --siid 2 --aiid 1` 切换，`prop-set` 会返回 `code:1` 不生效）。
2. 仍不行 → 插 U 盘 + **按住机身电源键**再插电 10–15 s；**只想救 env 就用 `rescue-envfix.bin`**。
3. 救完 `clear-bcb.sh` + `set-env-rec.sh` + `tvstate.sh` 复核。
4. 每发之前 `preflight.sh`；每发结束确认 BCB 已清。

---

# 历史（2026-11-26 及更早，只作考古）

## 一、五项成绩

| # | 目标 | 状态 | 证据 |
|---|---|---|---|
| 1 | 零风险扫描 | ✅ **完成** | 11 个分区全 ext4；DTS 原无网络节点；厂 DTB 的 emac 节点/IRQ/寄存器窗口已提取 |
| 3 | reboot | ✅ **完成并验证** | `arch/arm64/kernel/m7642-restart.c`：整块 RIU 映射 + `mdelay(1)` + AEON_SW_RESET，实测自行复位回 Android，全程无插座/红外 |
| 4 | 网络 | ✅ **驱动完全工作** | MT7663U（USB `0e8d:7663`）。1-bit 通道两次测量均 TRUE：网卡存在 ✓、**有非零 MAC** ✓ ⟹ USB 枚举 + 固件加载 + 芯片初始化 + EEPROM 读取全部成功。只差 userspace 关联/IP |
| 2 | 长时运行 | ⬜ 未完成 | 见第三节 —— **障碍是可观测性，不是内核本身** |
| 5 | ext4 / 根文件系统 | 🟡 **块设备层完成 / 文件系统层未通（2026-11-27 23:0x）** | 内核侧 4 KiB 写 → fsync → 读回逐字节相同，并由**厂内核**在介质上验证（`40 41 42 … 7f`）。根因是四个假象：无分区解析器（无 MBR/无 GPT，MStar 表在 LBA1）、探针比赛道快（0.88 s vs 2.02 s）、initramfs 无 `/dev` 节点、构建配置被打乱。详见 `emmc.md` 末节 |

**准确的账（2026-11-28 更新）**：完全达成 **1、3** 两项；**4** 完成驱动面（USB 栈 + `0e8d:7663` 枚举，
缺 userspace 关联/IP）、**5** 完成块设备面（4 KiB 写 / fsync / 读回 + 介质验证，缺文件系统）；
**2** 的观测通道已通（dmesg + 记录页 + 介质进度标记），但「长时运行」本身还没正式测。
**⟹ 2 项完成，2 项各完成一半，1 项通道就绪。**

## 二、★ 最重要的更正：内核一直是正常的

用 1-bit 通道做的自证实验（`memtest`，见 `confirmed-facts.md` §36.16）：

```
/init: mmap("/dev/mem", 0x23081000) → 写 8 个已知值 → msync → 同启动内读回比对
       一致 → reboot()；不一致 → 挂住（panic=0 让 panic 挂住而非重启）
```

结果 **盒子自己回来了** ⟹ 判定 TRUE ⟹ 三条同时成立：

1. **`/init` 确实执行了** ✓
2. **`/dev/mem` 写 RAM 成功** ✓
3. 内核**没有**"卡在 initcall"、**没有**"15–20 秒必死"

⟹ **唯一的失败环节是"数据跨交接存活"** ✗ —— 厂内核（Android）启动时会把
`0x23081000` 这块普通 System RAM 分配并清零。
当年那条"写到 `0x23081000` 再交接读回"的通道能work，是因为**那时的 Android 恰好没碰那页**，
它从来不是可靠通道。

## 三、可观测性：三条路，只有一条可靠

| 方案 | 状态 |
|---|---|
| 普通 DRAM 页（`0x23081000`/`0x23082000`） | ❌ 被 Android 清零（复刻文档做法验证过，§36.17） |
| DRAM 空洞（`0x43000000`） | ❌ 背后没有内存，写不进去（§36.06） |
| **ramoops 注入**（让 Android 的 pstore 读我们） | 🚧 **接近成功**，见第五节 |
| **1-bit 通道** | ✅ **唯一已验证可靠、可立即使用** |

### 1-bit 通道（务必先读这段）

```
echo 0 > /proc/sys/kernel/panic   ← 关键：panic 后挂住而非重启
sleep N
条件真 → reboot()  → 盒子自己回来 ✓
条件假 → 挂住      → 盒子卡死 ✗
```

前提由 `kernel/panic.c:727` 的 `if (panic_timeout > 0)` 保证。
内核提前死亡也只会挂住，不会被误判为"真"。
**每次上机回答一个是非问题** —— 慢，但确定。

## 四、第 5 项：eMMC 写

### 已确认的两个根因层

1. **页缓存**：`pwrite()` 到块设备只进页缓存，不 `sync`/`fsync` 就等于没写
   （早期所有"写不落盘"的测试因此**什么都没发出去**）
2. **写缓存**：`mmc_init_card()` 会开 `EXT_CSD_CACHE_CTRL`，数据只进卡的易失缓存，
   唯一落盘路径 `FLUSH_CACHE` 由 R1b 忙等驱动、在这里会挂死
   ⟹ 修法 `CONFIG_M7642_DISABLE_CACHE`（在 `->init_card()` 里清 `cache_size`）

### 但排除了两层之后仍然不落盘

`emmcbit` 探针（`DISABLE_CACHE=y` + `pwrite` + `sync` + 同启动内 `pread` 比对）：
**判定 FALSE**，而且事后读 LBA 61000000 是**全零**。

⟹ 写数据通路本身还有问题（DMA / 描述符 / 块大小），需要读寄存器才能定位 ——
而这又回到"没有观测通道"的问题。**所以先解决观调通道，再回来查 eMMC。**

## 五、ramoops 注入：当前最有希望的一条路

### 关键事实（全部实测得到）

Android 的 ramoops 参数：

```
mem_address  = 0x41900000      mem_size     = 1 MiB
record_size  = 0x40000         console_size = 0x40000
pmsg_size    = 0x40000         ftrace_size  = 0
ecc          = 0               dump_oops    = 0
```

`pstore` **已经挂载**在 `/sys/fs/pstore`（现在为空）。

### 真实 zone 布局（由厂内核 `fs/pstore/ram.c` 推导，不是猜的）

```c
dump_mem_sz  = size - console_size - ftrace_size - pmsg_size;   /* = 0x80000 */
max_dump_cnt = dump_mem_sz / record_size;                        /* = 2 */
```

| 地址 | zone |
|---|---|
| `0x41900000` | record #0 |
| `0x41940000` | record #1 |
| **`0x41980000`** | **console** ← 应该写这里 |
| `0x419C0000` | pmsg |

**ramoops 只覆盖 `0x41900000..0x41A00000`，越界会落进"没有内存的空洞"并挂死**
（我试过写四个 zone，越界了，结果挂死）。

### 之前的失败原因

一直往 `0x41940000` 写"console 格式"记录 —— 那实际是 **record #1（dmesg 区）**，
**必须带 `====` 的 kmsg 头**，没带就被 `post_init` 判无效并 zap
（读回时 sig=`DBGC` 保留、size 归零，正是 `persistent_ram_zap` 的行为）。

### 下一步（两条，二选一）

**A. 直接写 `0x41980000`**（真正的 console zone），格式同 `psinj5.c`：
`sig=0x43474244 | start=n | size=n | 文本`，然后 `reboot()`，Android 一起来立刻看
`/sys/fs/pstore`。

**B. 让内核代劳**（更稳）：把 cmdline 改成
```
ramoops.mem_address=0x41980000 ramoops.mem_size=0x40000 ramoops.console_size=0x3fff4
```
让我们内核的 `persistent_ram` 代码自己记账，格式和边界一定合法。

## 六、方法学：三条硬纪律

### 1. 烧写必须四项校验

```
本地 md5 → 推送 md5 → dd 输出字节数 → 槽前 4K md5
```

任一步失败即**中止，不产生任何结论**。已固化到 `tools/host/run-tag.sh`。

- **`adb push` 会静默失败** ⟹ 必须用**唯一文件名**（固定的 `t.img` 会让旧文件掩盖失败）
- **`su -c '<命令>'` 内层必须单引号**，双引号静默失败（这条曾让几十轮实验全白做）
- **`dd` 要加 `conv=notrunc`**

### 2. Android 会把 recovery 分区还原

测试后槽里又出现原厂镜像 `8575bff3…`。
⟹ **每次测试必须"刷完立刻重启"**，不能刷完再等。

### 3. 先静态分析，别急着上机

今天两个最大的坑（eMMC 写缓存、`CONFIG_NETDEVICES`）都是子代理**只读代码**找到的，
而我做了几十次硬件实验才走到同一步。ramoops 的 zone 布局也是读代码一行推出来的。

## 七、仓库与工具

| 工具 | 用途 |
|---|---|
| `tools/host/run-tag.sh` | **四校验的上机循环，首选** |
| `tools/host/probe-cycle.sh` | 旧版循环（校验不如上面严） |
| `probes/handoff/mk-multi.sh` | 生成探针镜像 |
| `probes/configs/m7642-735-wifi.config` | 带 WiFi 的完整配置 |
| `~/coding/m7642-build/fw-mt7663/` | MT7663 固件（从设备取出，未入库） |
| `~/coding/m7642-build/kernel/mstar-4.9` | 厂内核源码（静态分析用） |

设备当前状态：**Android 正常；recovery 槽为 `base15`（`609d72b5…` 校验通过）**。

## 八、下次接手的第一步

1. 读本文件 + `discipline.md` 的 §0/§1/§2
2. 确认设备状态：`adb connect 192.168.10.60:5555` → `getprop sys.boot_completed`
3. 按第五节 **A 或 B** 做 ramoops 注入 —— 通了就有完整 dmesg 通道
4. 通道通了之后，第 2 项和 eMMC 写都会变得可查
