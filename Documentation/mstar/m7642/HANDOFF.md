# ★ 新会话从这里开始（2026-11-27 16:3x 静态复核后重写）

> 这是**总入口**。动手前先读 [RULES.md](RULES.md)（90 行，唯一规则文件，§0 是血账摘要）。
> 本文 = 现在的状态 + 下一步的确切命令 + 今天踩的坑。文末是 2026-11-26 及更早的历史，只作考古。

## 〇、一句话现状

> 🟡 **2026-11-27 21:3x：eMMC 写没测成，但抓到我自己的仪器回归。**
> 我改了 `probes/initramfs-init.c`（`/init` 的 hold-dog + eMMC stage gate），此后**每张新构建都
> "起不来"**；换回**原版 `/init`** 后 `good2`（`85b6b4462`）与 `tip1`（分支 tip）都立刻
> `+20 s / magic ✓ / dmesg 27–28 KB / RAN`。⟹ **AEON 复位、dump、交接三条路本身都是好的**，
> 21:0x 那几发关于 eMMC 的"硬挂"结论**全部作废**（没测到）。教训已写进 `RULES.md` §7：
> **改 `/init` 之后必须先用已知能跑的镜像验证它还能跑到，再拿它做实验**。
> 同时修掉一个真隐患：内建 DTB 的 `m7642_*` 开关原来是 dts 的**未提交修改**，13:42 后丢了，
> 新构建于是既不 dump 也不复位——现在已提交进 git。详见
> [static/F-run-2026-11-27.md](static/F-run-2026-11-27.md) §十五。
>
> 🟢🟢 **2026-11-27 20:4x：已定位并修复，三级基线全部复活。**
> **根因**：`recoverycmd` 里的 `mmc read.p 0x23000000 dtb 0x00100000` 把厂方 DTB 搬进 0x23000000，
> 而 `early_map_kernel()` **先**解析 x0 的 FDT、之后才轮到内建树 ⟹ 内核拿到**厂方 bootargs**
> （没有任何 `m7642_*` 开关）⟹ `/init` 不 dump、不复位 ⟹ 静默挂住，与"镜像坏了"同形。
> 14:0x 起"所有镜像都起不来"就是这个，不是镜像问题。
> **修法**：`mmc erase.p misc; mmc read.p 0x45000000 recovery 0x02000000; run stagecmd; bootm 0x45000000`
> （去 dtb 读；装载用 `0x45000000`，`0x25000000` 会踩 mboot 的 logo/LDM 缓冲 ⟹ 面板花屏）。
> **验证**：`rp6` +20 s / `bl1` +27 s / **`up7` +27 s 且 `idVendor=0e8d, idProduct=7663` 枚举**
> —— `up7` 重新是可用基线。详见 [BASELINES §一·补七](BASELINES.md) 与
> [static/F-run-2026-11-27.md](static/F-run-2026-11-27.md) §十三。
> ⚠ 另有仪器 bug 已修：`run-image.sh` 曾吞掉 `adb reboot recovery` 的失败，且**现在每发都记录 `recoverycmd`**
> ——它曾经是未记录的变量，是当天所有"数据矛盾"的根源。
>
> 🔴🔴 **2026-11-27 20:2x 终局结论**（全文 [static/F-run-2026-11-27.md](static/F-run-2026-11-27.md)
> + 反汇编 [static/G-mboot-bootm.md](static/G-mboot-bootm.md)）：
> **加载器是清白的。** mboot 的 `bootm` = `memmove(kernel_addr, image+page_size, kernel_size)`
> → `flush_cache` → `smc #0` 交 ATF，**入口 = `kernel_addr+0`，零校验**（无 `bl` 检查、无 `MZ`、无 magic）。
> **它确实会进我们的容器**：`ep4`（裸机桩）布 20 s 硬件狗，盒子 +20 s **精确**自回。
> **故障已夹定为一条可复现的单变量事实**：同一入口、同一桩、同一 `kernel_size`，
> 容器内核区**全零** → 入口被执行；填**真 Image** 或填**纯 0xA5** → 入口不被执行。
> ⟹ 既不是 env、不是 mboot 校验、也不是我们内核的代码；是"容器内容非零 ⟹ 入口没拿到控制权"。
> 下一次只需按 `0x808..0x1000` → 4 KiB → 64 KiB → 1 MiB 二分，找出触发非零区的最小范围。
> 本次同时修好两个真 bug：`recoverycmd` 的装载地址（`0x25000000` 踩 logo/LDM 缓冲 ⟹ 面板花屏，
> 改 `0x45000000`）与 `run-image.sh` 吞掉 `adb reboot recovery` 失败（让当天早些时候全部
> NO RETURN 失去证据价值）。
>
> 🔴 **2026-11-27 19:2x 更新**：当天 18:1x–19:2x 的实机记录在
> [static/F-run-2026-11-27.md](static/F-run-2026-11-27.md)，**先读它**。三条结论改写了下文：
> ① `run-image.sh` 原来把 `adb reboot recovery` 的失败吞掉 ⟹ 当天所有 "NO RETURN" 一度无证据（已修）；
> ② `recoverycmd` 把 32 MiB 读到 **`0x25000000`**，踩了 mboot 的 logo/LDM 缓冲（现场=logo+下半屏花屏）
>    ⟹ **装载地址必须是 `0x45000000`**（mboot 自己编译进去的默认值）；
> ③ 用 `0x45000000` 后 `ep4` **RETURNED +20 s**（= 我们布的 20 s 狗）⟹ **mboot 确实进我们的容器**，
>    §2.2 那个"进没进"的问题**已经答完了**；现在是"内核跑到哪一步死"。

- **设备整机断电**（插座 `siid=2 piid=1 = False`，16:0x 实测）。上次刷写后 Android 没起来，
  **救砖尚未执行**。能离线确定的都在下面；剩下的要靠**两次**上电，
  计划见 [static/D-conclusion.md](static/D-conclusion.md)（§六 有可直接复制的命令）。
- **★ 上一版 §2.2 让你先跑的 `ep2` 起不来 —— 不是 mboot 的问题，是镜像本身错的**：
  `code0 = 0x00000000`（= `udf #0`，mboot 的第一条指令就异常）+ 桩错位**一个 `page_size`**
  + 桩里 `M764` 字节序错。`hov3`/`hov2`/`hov1` 同病。工具已修、`ep3` 已重出并静态 PASS。
  全库 668 张扫过：只有 `ep2 hov1 hov2 hov3 fac1 rst1` 入口有缺陷，**其余 662 张入口都正常**。
- **"mboot 没进我们的镜像"从未被证实**，而且现在有一个不花上电成本的判据：`bl1/base1/chan1/up7`
  的 `code1` 早就指向 tramp 的 `_start_fdt`，它在 `primary_entry` 之前就把 `M764`/`FDT ` +
  `x0..x5`/`x30` 写进 `0x23090000`。**入口这一层不需要新镜像去测**。
- **`0x23090000` 可当记录页**（实测 2/2）。旧版说"它在 mboot 的 dtb 装载区、记录会被覆盖、
  要换页"—— **那条是错的**，已删（见 §2.2 的注释）。
- **`wb-*` 22 张不是阶梯**：它们是"记录+交接厂内核"，tramp 压在 `_raw_spin_trylock*` /
  `queued_spin_lock_slowpath` 的正文上，无 `.meta`，`TRAMP_AT` 是陈旧值。**不许当台阶用**。
- **今天确认的根因链**（仍然成立）：`rescue-fast.bin` 的脚本把 `recoverycmd` 覆盖成不含
  `mmc erase.p misc`（自愈）与 `run stagecmd`（staging）的版本 ⟹ ①所有镜像静默死在 logo
  ②挂一次就永久锁死。**env 已按 `mboot-env.md` §4/§7 写回并验证**，自愈已生效。
  ⚠ 但归档里那份 env（11-19 快照）**既无自愈前缀、`stagecmd` 键也不存在** ⟹ 任何一次能碰到
  Android 的上机都先 `set-env-rec.sh` + `tvstate.sh` 复核，别信历史。
- **WiFi**：USB 栈上游化 ✅、`0e8d:7663` 枚举 ✅（6 次验证，中断驱动）；**bulk 一有真实流量整机硬挂 ❌**（未解）。
- **eMMC**：读 ✅（`mmcblk0` + 分区都能枚举）；**写路径从未实现 ❌**（`emmc.md`:418 CMD24/25）。
  Android 侧写入已证明介质正常 ⟹ 问题在我们内核。

## 〇·补、★ 当前基线 = `emmc1`（2026-11-27 23:1x 起）

| 项 | 值 |
|---|---|
| 镜像 | `out/m7642-emmc1.img` md5 `1069b170a784cc6543eceb6b94f75a64` |
| 代码 | git tag **`m7642-emmc1`** → `1c777fb35`（分支 `m7642-usb-upstream`） |
| 配置 | `probes/configs/m7642-735-emmc.config` md5 `9c5325f8ea48e9aa7634d5d94ac9c1ab` |
| 一键校验/重建 | `tools/host/build-baseline.sh emmc1 [--check]` |
| 能力 | eMMC **读写完整**（26 分区 + 4 KiB 写/fsync/读回，介质侧由厂内核验证）；USB EHCI + `0e8d:7663` 枚举照旧 |
| 判据 | `Run /init as init process`；`mstar: 26 partitions`；`wtest RESULT … diff=1`；厂内核读到写入模式 |

两个坑（已在 `mk-config.sh` 里固定，别再手改）：`CONFIG_MSTAR_M7642_PARTITION=y`（否则没有分区节点）、
`CONFIG_MMC_BLOCK_MINORS=32`（=8 时 `p8` 以上全部 `ENXIO`）。

## 一、先读这几份（按顺序）

1. **[RULES.md](RULES.md)** —— 90 行，唯一规则文件；`discipline.md` 已并入（只剩指针）。
2. **[static/D-conclusion.md](static/D-conclusion.md)** —— **这次复核的行动单**（三处致命缺陷 +
   两次上电的计划 + 对 B 设计的两处修正）。
3. **[BASELINES.md](BASELINES.md)** —— §〇·补（电视侧基线状态：分区指纹/BCB/env/分区表）、
   §五（回退阶梯）、§一·补四~六（今天的记账）、§〇·补 4（可复用检查 `tvstate.sh`）。
4. **[CHANNEL.md](CHANNEL.md)** —— 观测通道：哪条复位真能用、哪些页跨复位存活。
5. **[vendor-wdt-xiu.md](vendor-wdt-xiu.md)** —— WDT / XIU 寄存器图（从厂方模块反汇编）。
6. **[smp.md](smp.md) §八**（`maxcpus=2` 全封）、**[USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md) §8**（WiFi 收口）。
7. **[emmc.md](emmc.md)** —— eMMC 读写现状与 P4 写计划。
8. 明细在 `static/`：[A 容器审计](static/A-container-audit.md)（668 张逐张）·
   [B 阶梯设计](static/B-ladder-design.md)（R2/R3/R4 落点与桩规格）·
   [C 恢复路径](static/C-recovery.md)（env/BCB/死因排序/决策树）。

## 二、下一步（按顺序，命令都在这里）

### 2.0 零风险观测（不刷任何东西，1 次上电）

先判"盒子到底停在哪"，**不要**一上来就刷镜像：

```sh
cd ~/coding/m7642
tools/host/tvpower.sh status      # 待机 / 挂住 / 正在起
# 断 U 盘 → 插座上电 → 只按红外 POWER（tvpower.sh on）
```

- 红线：`MsBoot.c:407-424` 的红外键能触发 **wipe data / USB 升级** ⟹ **只按 POWER**，别试别的键；
  也别连着按（那是硬断电，会自我强化地伤 `/data`）。缺省 `tvpower.sh` 会拒绝在 Android 运行时按键。
- 一次上电同时回答：待机与否 / 3 s 回待机（~10 W）/ 卡 mboot logo / 走到文字或原厂 recovery UI /
  Android 起来但 adb 不通（**"adb 有反应 ≠ 内核活着"，反过来"没 ping"也不等于死**）。
- 只要 adb 通了，**立刻** `tools/host/tvstate.sh --record` 把 `boot`/`dtb` 指纹落下来
  （这两个值至今没有实测基线，见 §五）。

### 2.1 先把盒子弄回来（Android 不在时）

```sh
tools/host/tvstate.sh            # 电视侧状态：分区指纹 / BCB / env / 在线
```
- Android 不在时：断电 10 s → 上电 → 3 s → 红外 `POWER`（`run-image.sh` 的 `recover()` 同款）；
- 仍不行：U 盘已在机上，**按住机身电源键**再插电 10–15 s（根目录 `V8-T652T03-LF1V147.bin`
  = `backups/fix/rescue-fast.bin`，md5 `7e8ef7a7…`）；
- ⚠ 如果目的是救 **env**，优先用 `rescue-envfix.bin`（md5 `4e99d8c7…`，脚本自带自愈 +
  `run stagecmd`）；`rescue-fast.bin` 的 `setenv recoverycmd` 原文**不含自愈**；
- 救完记得：`tools/host/clear-bcb.sh` + **`tools/host/set-env-rec.sh`**（救援包会重写 env）。
  **不要用 `mboot-env.sh --fix`**：它走整盘 `mmcblk0`（静默无效），且写回的 `recoverycmd` 不带自愈。
- 五分支决策树见 [static/C-recovery.md](static/C-recovery.md) §6。

### 2.2 判"mboot 到底进没进我们的镜像"（一次上电，不需要 U 盘）

```sh
tools/host/check-image.sh ~/coding/m7642-build/out/m7642-ep3.img   # 必须 PASS（会 exit 1）
tools/host/preflight.sh                                            # 必须 PASS
FAST=1 WAIT_S=150 tools/host/run-image.sh ep3 --no-readback
tools/host/tvsh.sh 'insmod /data/local/tmp/probeRW.ko addr=0x23090000 len=0x40 op=r; rmmod probeRW; cat /data/local/tmp/probeRW.out'
```

`ep3` 的入口是 `b`/`bl` 双双指向 PA `0x21680000` → 112 字节桩：写 `M764`(0x4d373634)/`BOOT` +
x0/x30/x1（另加一份 ASCII 序 `4d 37 36 34` 的冗余）→ 脉冲 AEON 复位（温复位保留 DRAM）
→ 自愈让下一次上电回 Android。`ep1` 是同一件事的历史镜像，可当对照 —— **`ep2`/`hov3` 是废的**（见 §三）。

| 记录页内容 | 结论 |
|---|---|
| 有 `34 36 37 4d`（或 `4d 37 36 34`）+ `42 4f 4f 54` + 非零 x0，且盒子 ~2 s 自复位、~20 s 回 Android | **mboot 进了容器** ⟹ 故障在内核 `primary_entry` 之后 → 走 2.3 |
| 有记录但盒子自己回 Android（没有 2 s 复位） | 记录是**内核侧 tramp 的 `_start_fdt`** 写的（基线镜像都这么写）⟹ 同样证明"进了"，结论同上 |
| 没有/旧内容，且盒子自己回 Android | 进了但记录被覆盖 ⟹ 换 `0x41700000` / `0x54400000`（都是实测 2/2 存活页）再读一次 |
| 盒子挂住（要人拔电） | 加载/`bootm`/staging 这条路有问题 ⟹ 回 2.1，**一行内核代码都不要改** |

> ⚠ 旧版本这里写"没有记录也可能是被 mboot 的 dtb 装载区覆盖，需换页"—— **那条判断是错的**，
> 已删除。`0x23090000` 实测跨复位完好 2/2（`rp6`/`rp6b`，同一 dump 里 `0x23081000`/`0x23082000` 也活着）。
> dtb 分区读取确实是 1 MiB（`mmc read.p 0x23000000 dtb 0x00100000`），所以**别再拿"23 KB 只覆盖到
> 0x23005AF3"去推理**；要钉死就补读 `0x23006000`/`0x2300A000` 两页看是不是擦除填充。

### 2.3 检查点阶梯（**一次上电拿全档**，不再每档一发）

原来的计划（`R2`/`R3`/`R4` 各一次上电）已被静态分析改掉，前提与规格见
[static/B-ladder-design.md](static/B-ladder-design.md)，修正与风险见
[static/D-conclusion.md](static/D-conclusion.md) §四：

- `R2 = Image+0x455048`（`primary_entry+0x10`，EL2、MMU 关、无栈）、
  `R3 = Image+0x463844`（`setup_arch+0xc`）、`R4 = Image+0x460928`（`start_kernel+0xc`）——
  都挂在序言里的 `mov x29,…` 上（**重放不需要地址**；绝不能挂函数入口）。
- 记录写镜像尾部 linker padding（`PA 0x208ee000`，`memblock_reserve` 永久保留），
  `R2` 另可直接写 `0x23090000`（MMU 关，Device 直写）；`/init` 再拷到
  `0x23090000`/`0x28000000`/`0x54400000` 三页后做 AEON 复位。
- 死在中途时的扳机：`/init`（实测 2/2，保 DRAM）优先；WDT（`RIU+0x6000`）兜底
  （能自回 Android，但**它到底丢不丢 DRAM 两份文档互相矛盾**，见 D §四.4）。
- `/init` 之前就死 ⟹ 这一发拿不到数据，靠 WDT 自回 + 下一发收窄。

**要做的工装**（还没做）：给 `mk-multi.sh` 增加 `rec0/rec1/rec2/wdt` 入口，桩形态照
`probes/resetstub/entryprobe.S`，把档号写进记录头；同时把零区校验 `0x880` 改成按 blob 实际长度
（实测 blob 已 `0xa04` 字节，比校验长度大 —— 现存 bug）。

### 2.4 之后再谈 WiFi / eMMC

- **WiFi**：`bt1r`（1 条 URB）/`bt2r`（2 条连发），usbfs 直打 MT7663 bulk 端点（不依赖 mt76），
  挂死会自愈；场景 3/4/5/6（隔 1 s / 跨页 / 8 KiB / 3 条）的源在 `initramfs/bulk-test.c`。
- **eMMC**：按 `emmc.md` P4 —— CMD24/25 单块写空白扇区 + 读回比对；安全落点候选
  `dtb` 分区内偏移 ≥ 64 KiB（真 DTB 只 23 KB）。

## 三、今天踩的坑（别再踩）

| 坑 | 教训 |
|---|---|
| **`code0 = 0x00000000`** | mboot 跳到 `kernel_addr`，**第一条执行的是 code0**；全零 = `udf #0` = 立刻异常。真 Image 的 code0 是无害的 `ccmp`（`0xfa405a4d`），故意让"顺落"到 code1。裸机桩容器必须自己填 code0 |
| **文件偏移 ≠ 容器偏移** | Image 体从文件 `page_size` 开始 ⟹ 文件偏移 `f` 对应 PA `kernel_addr + f - page_size`。`ep2`/`hov3` 的桩就差这一个 `0x800`，`bl` 目标处全零。`check-image.sh` 旧版也少加 `page_size`，**刚好把这个错掩盖掉** |
| **`M764` 有两套字节序** | 读回脚本比较的是**字** `0x4d373634`（`read-cands.sh`），而 tramp 的 `_start_fdt` 写的是 ASCII 序 `0x3436374d`。`entryprobe.S` 曾写成第三种 `0x4d343736`。写桩时**两套都写一份**，否则"跑到了"会读成"没跑到" |
| **`wb-*` 那张"阶梯"** | 不是阶梯：是"记录+交接"，且 tramp 压在 `_raw_spin_trylock*`/`queued_spin_lock_slowpath` 正文上、无 `.meta`、`TRAMP_AT` 陈旧。**别当台阶** |
| 救援包把 `recoverycmd` 覆盖 | 救援后**必须** `set-env-rec.sh`；`tvstate.sh` 会查。`mboot-env.sh --fix` 走整盘写（静默无效）且不带自愈，**别用** |
| env 里 `WDT_ENABLE` | mboot 全树**没有读者**（真正生效的是 `WDT_TIMEOUT`）⟹ 拿它当开关是空转 |
| 归档路径 | `backups/fix/rescue-*.bin`、`ref/emmcboot/e64.bin` 都在 **`~/coding/m7642-build/`**，不在本仓库根 |
| 整盘 `/dev/block/mmcblk0` 写 | **静默无效**；env 走 `by-name/MPOOL` 的 `seek=736/752` |
| 我把 env 写到 `MPOOL+0x2E000` | 用 `ref/emmcboot/e64.bin` 证明那片本来是零（无害），**偏移必须按文档** |
| 改了你 U 盘上的包名 | 不擅自改用户 U 盘；要改先说明并给回退命令 |
| `hov1`/`hov2`/`ep2`/`hov3` 入口 | 容器审计（`check-image.sh`）**先跑并且要 FAIL 得出来**（旧版永远 `exit 0`，等于没审） |
| 屏幕颜色当判据 | 本机无视觉通道（面板不扫我们那块 buffer） |
| `sysrq` 软复位 | 禁止（三次把 `/data` 拖进"logo→3 秒→待机"） |
| 在 RULES 上加条目而不读 discipline | 已合并成一页并由 `preflight.sh` 每发打印 |
| **建议接串口** | **本机没有串口，要拆机；这是新电视，不拆。** 已在 `RULES.md` §7 立为硬约束：任何"接串口看打印"的方案都不许再提 |

## 四、工件清单

| 工具 | 用途 |
|---|---|
| `tools/host/preflight.sh` | 总闸（构建机 + 电视侧 + 归档镜像 md5），FAIL 拒绝刷写 |
| `tools/host/tvstate.sh` | 电视侧：分区指纹 / BCB / env / 在线（`--full` 整槽，`--record` 打印待回填值） |
| `tools/host/run-image.sh` | 唯一上机循环（push→busybox dd→槽校验→reboot recovery→读回→清 BCB） |
| `tools/host/ladder-down.sh` | 基线阶梯 `bl1`→`up7`，先跑 preflight |
| `tools/host/check-image.sh` | **离线**镜像审计（头部/code0/code1/入口落点/桩字节/拷贝区）；**FAIL 时 exit 1**，桩字节与 `probes/resetstub/*.bin` 自动比对 |
| `tools/host/mk-reset-container.py` | 把裸机桩打成 boot 容器（`code0=b` + `code1=bl` 双保险，写盘前自检目标==桩 PA） |
| `tools/host/set-env-rec.sh` | 按文档写回自愈 `recoverycmd`（`MPOOL` seek 736/752）——**唯一**该用的 env 写入工具 |
| `tools/host/mboot-env.sh` | 读 env（`--fix` **别用**：整盘写 + 不带自愈） |
| `tools/host/env-map-check.sh` | 复核 env 两份与 mboot 读的是同一块 |
| `tools/host/clear-bcb.sh` | 清 BCB（每发收尾已自动） |
| `tools/host/check-medium.sh` | 判"写有没有落到 eMMC"（写→drop_caches→读回） |
| `tools/host/tvpower.sh` | 红外 POWER（Android 在跑时拒绝按；`--force` 才是故意待机） |
| `probes/resetstub/*.S` | 裸机桩：`minimal`（只复位）、`handover`（记录+交接）、`entryprobe`（记录+复位，112 B） |

镜像：`out/m7642-{bl1,up7,base1,base2,chan1,ep1,ep3,mt76wdt,rp6,...}.img`。
**`ep2`/`hov3`/`hov2`/`hov1`/`fac1`/`rst1` 是废的**（`check-image.sh` 会 FAIL，别刷）。
归档（都在 `~/coding/m7642-build/`）：`backups/fix/rescue-fast.bin`（救砖首选）、
`rescue-envfix.bin`（救砖 + 写回正确 env，md5 `4e99d8c7…`）、
`backups/partitions/boot-stock-backup.bin`（厂值 boot `6272b10d…`）、`ref/emmcboot/e64.bin`（eMMC 前 64 MB）。

## 五、设备恢复速查

1. `tools/host/tvstate.sh` 看状态；不在 Android → 断电 10 s / 上电 / 3 s / 红外 POWER；
2. 仍不就插 U 盘 + 按住机身电源键（**只想救 env 就用 `rescue-envfix.bin`**）；
   救完 `clear-bcb.sh` + `set-env-rec.sh`；
3. 每次上机前 `preflight.sh`；每发结束确认 BCB 已清。
4. **`tvstate.sh` 的 `boot`/`dtb` 指纹还是空的**（`:36-37` 是 32 个 0，遇零只打印 `TBD -- record this`，
   既不 PASS 也不 MISMATCH ⟹ "boot 内容不对"这条**永远不会报警**）。归档算出的候选值（不是实测）：
   `md5(boot[0:16MiB]) = 6734c79f52cb6c82f3c5d490729dc6da`、
   `md5(dtb[0:32KiB]) = d47f1ef1315b9215d0b6f6972b9d9a27`。
   **下一次只要 adb 通了就跑 `tvstate.sh --record`**，把实测值写进 `tvstate.sh` 与
   `BASELINES.md` §〇·补 1 的表，并标清"归档算 ≠ 实测"。

---

# 历史（2026-11-26 及更早，只作考古）

## 一、五项成绩

| # | 目标 | 状态 | 证据 |
|---|---|---|---|
| 1 | 零风险扫描 | ✅ **完成** | 11 个分区全 ext4；DTS 原无网络节点；厂 DTB 的 emac 节点/IRQ/寄存器窗口已提取 |
| 3 | reboot | ✅ **完成并验证** | `arch/arm64/kernel/m7642-restart.c`：整块 RIU 映射 + `mdelay(1)` + AEON_SW_RESET，实测自行复位回 Android，全程无插座/红外 |
| 4 | 网络 | ✅ **驱动完全工作** | MT7663U（USB `0e8d:7663`）。1-bit 通道两次测量均 TRUE：网卡存在 ✓、**有非零 MAC** ✓ ⟹ USB 枚举 + 固件加载 + 芯片初始化 + EEPROM 读取全部成功。只差 userspace 关联/IP |
| 2 | 长时运行 | ⬜ 未完成 | 见第三节 —— **障碍是可观测性，不是内核本身** |
| 5 | ext4 / 根文件系统 | ✅ **写路径完成（2026-11-27 23:0x）** | 内核侧 4 KiB 写 → fsync → 读回逐字节相同，并由**厂内核**在介质上验证（`40 41 42 … 7f`）。根因是四个假象：无分区解析器（无 MBR/无 GPT，MStar 表在 LBA1）、探针比赛道快（0.88 s vs 2.02 s）、initramfs 无 `/dev` 节点、构建配置被打乱。详见 `emmc.md` 末节 |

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
