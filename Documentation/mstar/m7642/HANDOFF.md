# ★ 新会话从这里开始（2026-11-27 05:3x 定稿）

> 这份是**总入口**。两条任务线的最终状态、可复现产物、以及"下次能接着干什么"都在这里；
> 细节按链接跳。历史记录在本文后半段（2026-11-26 的旧交接）保持原样，只作考古。

## 〇、一句话现状

- **任务①（USB 栈上游化）✅ 完成**：分支 `m7642-usb-upstream`，5 个上游候选提交 + 4 个
  bring-up 提交，18 文件 **+818/−623**；`up7` 镜像累计 **6 次**真机验证 **MT7663 枚举成功**
  （中断驱动，2 ms 轮询已删）。验收 grep 全 0 命中。
- **任务②（WiFi 出 `wlanX`）❌ 卡住并已标记 blocked**：这颗 UHC 在这套 EHCI 驱动下，
  **bulk 通路只要有真实流量就整机硬挂**（无 printk、无 panic），而**所有观测通道都不可用**。
  详见 [USB-WIFI-HANDOFF.md §8·补·八](USB-WIFI-HANDOFF.md) 的"收口"一节。
- **任务③（对外信息通道）🚧 2026-11-27 打通一半**：见 **[CHANNEL.md](CHANNEL.md)**。
  已实测：用户态写 RIU 两个寄存器**能真的复位**（2/2，约 20 s 回 Android）、
  **DRAM 跨复位保留**、**`0x23090000` 等 5 个页跨复位存活**。
  缺的只有"硬挂时谁来按复位键"：`maxcpus=2` 的两条已知协议都试过、都不灵
  （`smp.md` §八，厂内核另有第三种机制未查明）；WDT 也没挖出来。
  **第二轮（同日 09:xx）又补上一半**：反汇编厂方模块 `utpa2k.ko` 把**看门狗**找出来了，
  `/init` 装狗不喂 ⟹ **硬挂自己复位回 Android（2/2，+44 s / +53 s）**，
  于是"挂死一轮"从 ~10 分钟降到 ~1 分钟；代价是 WDT 复位**丢 DRAM**（数据还是拿不到）。
  同时把 **XIU 总线超时**也实现了并实测：**救不了这次的 bulk 硬挂**（2/2 NO RETURN）。
  细节与寄存器图见 **[vendor-wdt-xiu.md](vendor-wdt-xiu.md)**。
  ⟹ 现在：要**数据**用 AEON 复位（需活着的 CPU）；要**自动恢复**用 WDT（不要数据）。

## 一、先读这几份

0. **[discipline.md](discipline.md)** —— **权威血账（684 行，"本文件是必读"）**。
   `RULES.md §0` 是它的一页摘要；两份冲突以它为准。**动手前先读它 §1/§2。**
1. **[CHANNEL.md](CHANNEL.md)** —— 观测通道：哪条复位路径真的复位、哪些页跨复位存活、
   还缺什么（2026-11-27 新增，接"硬挂拿不到现场"这条线就先读它）。
2. **[BASELINES.md](BASELINES.md)** —— 当前基线 `up7` + 实验镜像索引（含 md5）、
   怎么跑 / 怎么读 dmesg / **`/init` 的全部命令行开关** / 怎么回退。
3. **[RULES.md](RULES.md)** —— 用失败换来的硬约束（含 2026-11-27 新增的八条）。
4. **[USB-UPSTREAM.md](USB-UPSTREAM.md)** —— 上游化结果：5 个提交、实测事实表、
   验收判据、这一轮做掉的 A/B、还剩什么。
5. **[USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md)** —— WiFi 全过程（§8 按轮次记到收口）。
6. **[smp.md](smp.md)** —— 多核：两条已知协议都试过、都不灵（§八）。
7. **[vendor-wdt-xiu.md](vendor-wdt-xiu.md)** —— 厂方模块里挖出来的 WDT 与 XIU 超时寄存器图。

## 二、任务①的产物（可直接拿去评审/提交）

```sh
cd ~/coding/m7642-build/kernel/linux-git
git log --oneline m7642-7.3.5..HEAD          # 9 个提交，前 5 个是上游候选
git diff --stat m7642-7.3.5..HEAD            # 18 文件 +818/−623
```

| 提交 | 内容 |
|---|---|
| `usb: ehci: support the MStar UHC operational register map` | `ehci.h` 访问器 + `mstar_uhc` 标志 + bmcs 速度解码 |
| `usb: ehci: use 128-byte descriptor alignment on the MStar UHC` | `ehci-mem.c` 一行 |
| `phy: mstar: add the m7642 USB2 UTMI PHY driver` | `phy_ops` + 厂方时序（去噪）+ binding |
| `usb: host: add the MStar m7642 EHCI glue` | ~215 行 glue（`ehci-brcm.c` 形态） |
| `arm64: dts: mstar: describe the USB port the WiFi module sits on` | `usb-dma-window` + ehci3/phy3 + DT `memory-region` 池 |
| 另 4 个 `arm64: m7642: ...` | beacon / watchdog / 参数解析，**明确标注不上游** |

复现一次基线（约 5 分钟）：
```sh
cd ~/coding/m7642 && tools/host/build-baseline.sh bl2   # 或按 BASELINES §六 手工
cp probes/configs/m7642-735-up1.config ~/coding/m7642-build/kernel/linux-735-base/.config
tools/host/build-image.sh linux-735-base upX && FAST=1 tools/host/run-image.sh upX
```

## 三、任务②的卡点（下次要接的话，先确认外部条件）

**硬事实**：控制传输/枚举/读芯片 ID（`rev=76630010`）/power-on/MCU 全正常；
**bulk 一有真实流量整机硬挂**（CPU 死在不可中断的访问里，既无 printk 也无 panic）。
不是本次上游化引入的回归 —— 旧的整体厂方栈在 WiFi 配置下同样从未到 `wlanX`。

**已排除**（都是真机证据，见 BASELINES 的实验索引与 HANDOFF §8）：设备 probe、驱动注册、
本移植的 USB 驱动（`wu9`）、local-mem 池（`wu5`/`mod18`）、内核体积/数据体积（`bloat1`/`os1`）、
固件提供方式（`wu1`/`wu3`）、`PAGE_POOL` 连带项（编不过）、32/128 字节对齐（`a32full`）、
厂方 MIU 冲刷（`flush1`）、队深 1（`qd3`）。

**为什么停**：观测手段全用尽 ——
- 电视**没有串口**且用户不愿拆机；屏幕只有 bootloader logo（fbcon 活但面板不扫我们那块 buffer，
  `calib3`/`fb1`/`paint1` 标定过）；GICv2 无 pseudo-NMI；SoC WDT 不咬（`wdt-beacon.md` 实测四轮）；
- **内核态 panic 换不来 tramp 交接**（`wdg4` vs `wdg5` 对照），只有 `/init` 用户态 panic 可以；
- QEMU 起不了这份内核（`virt`/`zcu102` 都无任何输出）。

**要继续需要外部条件之一**：可接串口的机器/旧电视或把主板拿到台面；独立 arm64 平台
（另一块板 / PCIe USB 卡 / 该 IP 的 QEMU 模型）；或明确接受"盲改 + 功能性判据"的低效试错。

**已经搭好、下次可直接用的脚手架**（别重复劳动）：
- **模块化 WiFi 启动路径**：`CONFIG_MODULES=y` + mt76 全模块，`/init` 逐个 `init_module`，
  支持"只加载前 N 个"和"最后一个 fork 出去"（`mod17` 已跑通）；
  .ko 放在 `~/coding/m7642-build/modules-staging/`（**不要放回 initramfs**，会污染基线），
  用法见那里的 `README.txt`。
- **bisect 挂点的标准手法**：在 `mt7615/usb.c` 的 `mt7663u_probe` 里插 `pr_info` + 提前 `return`，
  重编**单个模块**（~30 s）→ 换 .ko → 重打镜像 → 上一发；每一发都能从 dmesg 读到"走到哪一步"。

## 四、可复现性清单（离开前都归档了）

| 东西 | 在哪 |
|---|---|
| 内核代码 | `~/coding/m7642-build/kernel/linux-git`，分支 `m7642-usb-upstream`，tag `m7642-up7` |
| 旧厂方栈（参照/回退） | 同仓 tag `vstack-20261126`，分支 `m7642-usb-mstar` |
| 基线镜像 | `~/coding/m7642-build/out/m7642-*.img`（md5 见 BASELINES） |
| 配置 | `probes/configs/`（up1 / wifi-up / wifi-up-nodrv / wifi-up-nofw / wifi-mod / wifi-os / odd / up-odd…） |
| `/init` 源码（参数化版） | 设备：`~/coding/m7642-build/initramfs/init.c`；本仓备份：`probes/initramfs-init.c` |
| 模块 .ko 与用法 | `~/coding/m7642-build/modules-staging/`（含 README.txt） |
| 中断控制器 / 寄存器事实 | `USB-UPSTREAM.md §三`、`artifacts/usb/factory-*.txt` |

---

> ⚠ **以下是 2026-11-26 23:4x 的历史交接，仅作考古。** 其中"中断不通、靠 2 ms 轮询"、
> "CONFIG_NET 一开就挂"等结论都已被 2026-11-27 的工作取代：中断已修（MStar legacy INTC
> 源屏蔽位）、2 ms 轮询已删、WiFi 挂死点是 bulk 流量硬挂。**现状看本文顶部。**

# 交接：当前状态与下一步（2026-11-26 23:4x 重写）

> 本文件**取代**此前所有交接版本。旧的 `HANDOFF.md`/`NEXT-SESSION.md`
> 里关于"内核活不长"、"卡在 /init 之前"、"CONFIG_NET 一开就挂"的结论**是错的**，
> 已删除，不要再用。

## 一、五项成绩

| # | 目标 | 状态 | 证据 |
|---|---|---|---|
| 1 | 零风险扫描 | ✅ **完成** | 11 个分区全 ext4；DTS 原无网络节点；厂 DTB 的 emac 节点/IRQ/寄存器窗口已提取 |
| 3 | reboot | ✅ **完成并验证** | `arch/arm64/kernel/m7642-restart.c`：整块 RIU 映射 + `mdelay(1)` + AEON_SW_RESET，实测自行复位回 Android，全程无插座/红外 |
| 4 | 网络 | ✅ **驱动完全工作** | MT7663U（USB `0e8d:7663`）。1-bit 通道两次测量均 TRUE：网卡存在 ✓、**有非零 MAC** ✓ ⟹ USB 枚举 + 固件加载 + 芯片初始化 + EEPROM 读取全部成功。只差 userspace 关联/IP |
| 2 | 长时运行 | ⬜ 未完成 | 见第三节 —— **障碍是可观测性，不是内核本身** |
| 5 | ext4 / 根文件系统 | ⬜ 未完成 | 见第四节 —— eMMC 写不落盘，根因未定 |

**五项完成三项。**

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
