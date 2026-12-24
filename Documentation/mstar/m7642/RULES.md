# RULES.md — 动手前必读（唯一规则文件）

> `discipline.md` 已并入本文，原文件只留历史指针。**每次执行都按本文**；
> 可机检的部分由 `tools/host/preflight.sh` 强制（跑任何镜像前必须 PASS）。
> 事实与结论在 `confirmed-facts.md`，台阶在 `BASELINES.md`。
>
> **2026-12-24 当前快照**：显示线已完成并保存为 `patches/display-series/`（见 `notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md`）；当前基线是 `base006-ns` / `base006`；当前显示内核树是 `m7642-build/kernel/display-phase1`；输入（遥控）和声音是独立移植线。

---

## ⛔ 第一要务（2026-12-11 事故之后）：绝不整盘裸写 eMMC

**任何写盘动作之前先确认：`of=` 的是分区（by-name），不是整盘。写测试只许写白名单分区。**

- **事故**：2026-12-11 为测写吞吐执行了
  `dd if=/dev/zero of=/dev/mmcblk0 bs=1M count=4`（**整盘、偏移 0**）。
  LBA 0..8191 被清零：MStar 分区表（LBA0..63）、厂商裸头（LBA64..4095）、
  **mboot 前 2 MiB（LBA4096..8191）**。电视黑屏/无背光/U 盘升级失效
  （升级模式在 mboot 内），**近 10 天**（12-11 → 12-20）才恢复。
  详见 [INCIDENT-2026-12-11-emmc.md](INCIDENT-2026-12-11-emmc.md) 与
  `m7642-build/20261220-分区表mboot复原-存证/`。
- **写介质只用 by-name 分区节点**（`/dev/block/by-name/<分区>` 或 `/dev/mmcblk0pN`）。
  **禁止对 `/dev/mmcblk0` / `/dev/block/mmcblk0` 做写测试**；也不要用 `seek=0` 的整盘 dd 去"测速度"。
  §5 旧笔记里的"整盘写静默无效"只在当时那条 Android 路径成立，**不能当安全保证**——
  这次在我们自己的 FCIE 内核里整盘写**完全生效**。
- **写测试白名单**：默认只用 `cache`（p17）或**事先在 `ws.conf`/实验单里写明**的 scratch 分区。
  先备份原内容并记 md5，写完回读比对，再原样恢复；测试前 `cat /proc/partitions` / `lsblk`
  核对设备名、大小、偏移，算清"写坏它会丢什么"。
  **只看到部分分区节点（如 `p1..p5`）时不许"退而求其次"写整盘**。
- **整盘裸偏移只有两处是文档化的**：env（MPOOL，`seek=736/752` 4 KiB 块，即
  `+0x2E0000/+0x2F0000`）与恢复流程中的 LBA0..63 分区表。两者都必须**先备份、先记 md5**；
  其它偏移一律禁止。
- **真写坏了，第一动作不是断电**：趁系统还在跑，先把分区表/几何/缓存内容落盘
  （能写回就先写回），再谈验证。这次先断电，缓存几何丢了，只能重建（第二个错误）。
- **恢复物只读**：`m7642-build/20261220-分区表mboot复原-存证/data/`（原版 ptable、mboot）
  与 `m7642-build/logs/boot-file/*.bin`（env 备份）是救生舱，只读不写。
  原版分区表 32 KiB md5 `b132d82209bd6da813e68e3c9377b009`。

---

## 0 结论与赌注

1. 结论分三档：**实测 / 有对照的推论 / 推测**；拿不到证据写"待确认"，不写推测当结论。
2. 一次试验 = 一次赌注：先算代价（断电、`/data` 风险、可能要人插盘），能静态分析的先静态分析。
3. 只改被要求的那几行；"技术上行得通" ≠ "应该做"。
4. 每批实验带**对照**；对照没回来，本批结论全部作废。
5. 与"已验证档"比，一次只改一处，且新镜像与已验证档同一组补丁。

## 1 跑镜像（唯一路径）

- **镜像用 `tools/host/ws.sh build/image <ws>` 产出**（§4，唯一构建路径；2026-12-04 起不再手工拼），
  **上机用 `tools/host/boot-file.sh <img>`**：它把镜像放到 userdata 的 `/boot/our.img`（mboot 视角
  `/local/root/boot/our.img`，Android 视角 `/data/local/root/boot/our.img`）→ 打 BCB → 切插座 →
  等 Debian 起来，**约 2–3 min**。两个脚本 Debian / Android 两种状态都能跑（`--state` 自己判断）。
  电源只有 `tools/host/powercycle`（智能插座 + IR）这一条路。
- **另一条启动路（boot 槽）**：`tools/host/mk-bootslot.py <ws>` + `tools/host/flash-bootslot.sh <img>`
  把镜像写进 **p8**（= Android 平时那条 `bootcmd`），**不碰 env**；要测"Android 那条路"才用它，
  有风险，先 `preflight.sh`。测完要回到 recovery 路。
- **recovery 槽永远是原厂的**，不再往里写镜像。启动靠 mboot 自己的 `ext4load`
  （mboot 是 U-Boot 同族，`setenv`/`saveenv`/`itest`/`bootm` 都有）：
  `recoverycmd = mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000`
  —— **`bootcmd` 不许动**。
- **动过 env / 启动链之后必须** `tools/host/test-file-boot.sh all` 全绿
  （preflight + 好镜像起得来 + 坏镜像回落 + 恢复现场）。
- 判据：ssh 进 Debian（`head -1 /etc/debian_version` 出 `13.x`）**且** debugfs 里有 `m7642_wtbl_poke`
  （后者证明起来的是我们这张镜像，而不是"某个能起来的系统"）。
- 失败：坏镜像**同一次上电就回 Android**（实测），不需要额外上电；**只有 env 写坏才需要救砖**。
- **只改驱动（`.ko`）不要重编镜像**：`tools/host/push-kmods.sh` 把新模块装进
  `/data/local/kmods`（`load-wifi.sh` 优先加载它，并且两条路径现在共用同一份模块参数），随后重启，
  **约 2 min，不碰镜像也不写槽**。实测：起来后关联 5 s、MAC 是 efuse 真值 ✓
  * **不要指望在线 `rmmod`/`insmod`**（`push-kmods.sh --live`）：模块能重新装、`wlan0` 也会出现，
    但 `txpower 0.00 dBm`、`wpa_supplicant` 报 `Failed to initialize driver interface` ⟹ **起不了站**
    （2026-12-01 21:1x 实测）。
  * `USB unbind/bind`（`echo -n 1-1:1.2 > .../mt7663u/unbind` 再 `bind`）能重新 probe 不挂死，
    但同样只重跑**已加载**的代码，换不了 `.ko`。
- 旧做法（`run-image.sh` 刷 recovery 槽 + BCB 反复写镜像）**已存档**：[static/OLD-recovery-slot.md](static/OLD-recovery-slot.md)。
  只有在 env 被恢复成出厂写法（例如救砖之后）才可能用到它。

## 2 电源与恢复

- 断电 **10 s** → 上电 → **3 s** → 红外 `POWER`，**一次**（`tvpower.sh` 默认拒绝按电源，需 `--force`）。
  **IR 是 toggle**：连按会把自己刚起来的机器关掉（2026-12-01 19:1x 代价）。判断卡在哪一步用
  **插座功率**（logo ≈ 11.5 W）和 ping，不要用 IR 试错。
- **BCB 只用来选"这一次从 recovery 路径启动"**，而且 `recoverycmd` 的**第一条**就是
  `mmc erase.p misc;` ⟹ 它永远是单次的：本次进我们的镜像，下一次冷启动自动回 Android。
  不要手工往 `misc` 里写别的东西。
- 任何救援/整机刷写之后 env 会被重写回原厂写法 ⟹ **必须重做**：
  `tools/host/boot-file.sh --env`（先存回滚块），然后 `test-file-boot.sh preflight` 确认。
- **禁止用 sysrq 软复位**：不 umount、不等写缓存，三次把设备送进「logo → 3 秒 → 待机」。
- 不要反复"按一下看看"：回待机 = PM51 切电 = 硬断电，会伤 `/data`。
- 等待窗口：交接 + `boot_completed` 约 55–60 s；**120 s 没起来判 ❌**，不要长等。

## 3 判读

- **只认明确标记**（`M764`、`Run /init as init process`、`idVendor=0e8d`）。
- **显示判读用相机帧 + `read_image` 看文字/图形**：不能只根据亮度或平均颜色判断；
  黑屏在相机里常呈灰色。当前显示线已用相机帧验证 fbcon、Weston 和 Flex Launcher。
- **adb 有反应 ≠ 内核活着**：adb 走 WiFi，只等于 Android 完整起来了。
- 判"没起来"必须另有**不依赖 Android** 的读数。
- 关键结论重复两次一致才算。

## 4 构建（2026-12-04 起：只走 ws.sh）

**不要再用 `build-image.sh` 手工拼**。它会把模块直接拷进 `CONFIG_INITRAMFS_SOURCE` 指向的目录，
如果那目录是基线（`baseline/<tag>/initramfs`），就会**静默弄脏基线**（已发生过一次：9 个 `.ko`
落进 `baseline/exact1`）。脚本现在会拒绝这种用法，但正确做法是从一开始就用 `ws.sh`。

```sh
tools/host/ws.sh init  exact1 <ws>                 # 从基线派生工作区（复制 initramfs + config）
tools/host/ws.sh set   <ws> CONFIG_MODULES=y ...   # 声明变更，只写 ws.conf
tools/host/ws.sh build <ws>                        # config→dtbs→vmlinux→modules→initramfs→Image→meta
tools/host/ws.sh image <ws>                        # 打包
tools/host/ws.sh verify <ws>                       # 上机 + 记录到 runs/
```

四条硬约束（脚本保证，别绕）：

| | |
|---|---|
| 基线存档**只读** | `ws.sh` 每次先查 `git status baseline/<tag>`，非空即中止 |
| `CONFIG_INITRAMFS_SOURCE` **只能**是 `m7642-work/<ws>/initramfs` | 构建前写入并回读校验 |
| 模块**由脚本**编出并拷进工作区 initramfs | 顺序固定：vmlinux → modules → 拷贝 → 删 `usr/initramfs_data.o` → Image |
| 产物**只**出现在 `m7642-work/<ws>/out/` | 每次构建写 `.meta` |

细则见 [`WORKFLOW.md`](WORKFLOW.md)。

## 5 主机环境

- 要碰块设备 / 挂载 / U 盘 / 系统目录：`ssh emfox@localhost` 出沙箱。
- 沙箱 `/tmp` 是 10 MB tmpfs 且**每条命令开始清空** ⟹ 不当备份、不放产物。
  **实测代价**：编译产物写在 `/tmp`、下一条命令再 `cp` 必然 `No such file`（2026-11-28 因此白等两次构建）；下载/解包/编译一律在 `~/coding/m7642-build/` 下做。
- 产物一律落 `~/coding/m7642-build/`。
- **`make` 只能用 `-C <src> O=<out>`**（即 `tools/host/build-image.sh` 的调用方式）。
  在 O= 目录里直接 `make ...`、或给 `make` 灌空行，会让 kbuild 取默认值：`CONFIG_ARCH_MSTAR` 被关掉、
  `CONFIG_ARM64_VA_BITS` 从 39 变 52，编出一个通用 arm64 内核 —— 症状是"镜像静默挂住"，
  2026-11-27 晚因此白烧四发。**要改配置就改 `tools/host/mk-config.sh`，不要手改 `.config`。**
- 改 `mk-config.sh` 时，新加的 `--enable` 必须落在**对应的分支**里（`--with-fs` / `--with-wifi` 各一段），并写进 `verify()` 的断言列表：2026-11-28 把 `INET/PACKET/UNIX` 塞进了 `--with-fs` 分支，`--with-wifi` 编出来的内核**根本没有网络栈**（`socket(AF_INET)` 直接 `EAFNOSUPPORT`），而当时没人发现，因为没有任何断言。
- `preflight.sh` 里记着每个构建树的「effective config」哈希；**只要配置变了就要同步那个值**，否则 preflight 直接 FAIL（正确行为，别绕过）。
- 基线配置里还有两个**不可改**的项：`CONFIG_MSTAR_M7642_PARTITION=y`（没有它就没有任何分区节点）
  与 `CONFIG_MMC_BLOCK_MINORS=32`（=8 时 `p8` 以上全部 `ENXIO`；我们的解析器仍会打印 26 个，别被骗）。
- **写 eMMC 只走 `by-name` 分区设备**（**2026-12-11 事故后升级为文首第一要务；整盘写
  `/dev/mmcblk0` 绝不允许**。此处"整盘写静默无效"是 2026-11 那条 Android 路径的观测，
  只说明那次没写进去，**不是安全保证**；env 在 `MPOOL`：`seek=736` / `752`，
  即 `+0x2E0000` / `+0x2F0000`，属于文档化的例外且必须先备份）。
- 偏移算错前先查 `~/coding/m7642-build/ref/emmcboot/e64.bin`（eMMC 前 64 MB 归档）：
  2026-11-27 那次把 `MPOOL+0x2E000` 当成 env 写了两块 64 KiB，事后用它证明那片**本来就是全零**，
  没有损伤。**归档 e64 是"我到底写坏了什么"的判据**。

## 6 U 盘与救援

- 根目录**只放一个 `.bin`**，名字必须 `V8-T652T03-LF1V147.bin`（前缀 `V8-` + 后缀 `.bin`）。
- **按 md5 认包**：`rescue-fast.bin` = `7e8ef7a7…`（47,263,776 B，含 recovery 段）；
  同尺寸的 `rescue-norecovery.bin` = `326132c7…`（不含，救不了槽）。
- 触发必须**关机状态按住机身电源键**插电，按 10–15 s 到进度条（不是"插电进待机再按一下"）。
- 救完 `MstarUpgrade_complete` 会回到 0：补 1（一次性），并**重做 env**（`set-env-rec.sh`）。
- **不擅自改用户的 U 盘**；必须改时先说明、改完给一条回退命令。

## 7 已排雷（别再走一遍）

| 试过的 | 结论 |
|---|---|
| `maxcpus=2` + 邮箱路线（RISU 邮箱 / 主线 spin-table / 无栈桩 / 晚期重试） | 全不灵：厂方走 **PSCI**（`psci` 节点 + `enable-method="psci"`），**并且 bootargs 里的 `maxcpus=1` 必须去掉**。见 [static/M-smp-psci.md](static/M-smp-psci.md) §5 |
| 用亮度/平均颜色或旧 rung 颜色当判据 | 不可靠；必须用相机帧视觉确认文字/图形（黑屏常像灰） |
| XIU 总线超时 | 当前配置下救不了 bulk 硬挂，`vendor-wdt-xiu.md` §二 |
| 整盘 `/dev/block/mmcblk0` 写 | 静默无效；改走 `by-name` 分区。**这条只在当时 Android 路径成立，不是安全保证——见 12-11 事故与文首第一要务** |
| **整盘写测试** `dd if=/dev/zero of=/dev/mmcblk0 bs=1M count=4` | **2026-12-11 事故**：MStar 分区表 + mboot 前 2 MiB 清零，近 10 天恢复（[INCIDENT-2026-12-11-emmc.md](INCIDENT-2026-12-11-emmc.md)）。**写测试只许 by-name 白名单分区** |
| `wdt-beacon.md` 的"WDT 不咬" | 寄存器找错；真寄存器与用法见 `vendor-wdt-xiu.md` |
| `recoverycmd` 少 `run stagecmd` | 所有镜像交接失败（今天锁死三次的根因） |
| 自制小体积升级包 | 命令数太少被判 `Empty Script` 拒收 |
| **改了 `/init` 就直接上机做实验** | `/init` 是仪器本身。改完先用一张"已知能跑"的镜像验证它还能跑到（dmesg+magic+复位），再拿它做实验。2026-11-27 晚我改了 `/init`（hold-dog + stage gate），之后**每张新构建都"起不来"**，查了 8 发才回到原点 —— 一个晚上全消耗在仪器回归上 |
| **内建 DTB 的开关靠未提交的 dts 修改** | 2026-11-27 那些 `m7642_*` 开关丢过一次，新构建于是既不 dump 也不复位。现在它们已提交（`arm64: dts: m7642: keep the m7642_* bring-up switches in git`） |
| **先怀疑被测物、不做对照** | 任何"它挂了"的结论前先跑对照：`tmpfs` 挂载、已知良好镜像、或同一条命令换一个目标。11-27 晚的 `mount()` 挂死，就是靠 `tmpfs` 对照才判定"不是 ext4" |
| **硬挂前没想好数据怎么带出来** | 硬挂 = DRAM 全丢、没有扳机。要留证据就**先写到介质**（eMMC 已在基线里可写）：读尺寸阶梯就是每步先把进度写到 `dtb+256 KiB` 再读，挂死后由厂内核读回最后一步 |
| **cmdline 数字开关不校验下标** | `p[strlen(KEY)]` 才是值；`p[16]` 让 `m7642_fs_probe=1` 静默变成"全部档"，五发实验白跑（2026-11-28 才发现）。**开关解析出来的值必须打进 dmesg 和介质记录** |
| **"NO RETURN" 当证据** | 硬挂不 panic ⟹ trampoline 不跑 ⟹ 什么都读不回。**没有介质/DRAM 记录的"没回来"不构成任何结论**；先证明仪器能出数据 |
| **以为 `/init` 时设备已就绪** | `/init` 在 **0.72 s** 跑，eMMC **1.83 s** 才探测完（`bbl2` 实测）。`emmc1` 只是被 `m7642_emmc_wtest` 的 `msleep` 顺手拖到 3 s。**碰分区之前必须自己等** |
| **DRAM 页读到全零 = "内核没跑"** | `0x23081000` 一带在厂方 DT 里不是 reserved，Android 起来会清零。要么在 Android 之前读，要么用介质 |
| **以为 `linux-735-wifi` 的配置还带分区解析器** | 2026-11-28 实测它的 `.config` **没有** `CONFIG_MSTAR_M7642_PARTITION` ⟹ 一个分区节点都没有 ⟹ 介质黑匣子和所有 `/init` 分区访问全落空（`wf1` 因此零数据）。`preflight.sh` 不查这一项 |
| **读介质读得太早** | `run-image.sh` 一结束就立刻 `bb-read.sh`，读到的是**上一发**的数据（2026-11-28 因此误判两次：一次说"wf49 没进 /init"，其实进了；一次说"镜像起不来"，其实是没换 boot 号） |
| **上一发挂死，下一发白跑** | 每发之前 `tvpower.sh status` 必须是 `android: up`；`wf46/56/57` 都是在箱子还挂着的状态下白跑 |
| **为跑通工具把 userspace 塞进 initramfs** | userspace（wpa_supplicant 等）放 `/data`，内核保持小。2026-11-28 塞了 13 MB 二进制，随后四、五发全用在"镜像起不来"上，方向完全跑偏 |
| **用 `__builtin_return_address(1)` 找调用者** | 在 mt76 的 MCU 路径上试过：`(0)` 只给到包装函数，`(1)` 直接把整机挂死（`wf39` 连 `/init` 都没进）。**要调用链就用 `dump_stack()`** |
| **在 probe/驱动上下文里用介质日志** | `m7642_bb_log()` 会自己做 eMMC 写 + `fsync`；在 mt76 probe 里用它，把固件下载从 3.6 s 拖成 12.9 s（`wf32`），等于自己制造了"挂住"的假象。驱动侧用 `pr_info`，让 dmesg 通道落介质 |
| **把配置问题和镜像问题混在一起查** | 症状一样（不进 `/init`），但判据可以分开：`/init` 开头写 DRAM `ver=9` 标记 ⟹ 有标记=内核活着（查仪器/介质），无标记=内核死在前面（查配置）。**先分这一刀再二分** |
| **"没读回"当"没结果"** | `run-image.sh` 在 `NO RETURN` 时 `exit 4`，**读回和清 BCB 一起被跳过** ⟹ `wf63/wf64` 五六次运行零字节读数，全被当成"起不来"的证据。收尾失败必须手工补读（介质 + 报告页）并补 `clear-bcb.sh` |
| **`M764` 有两种字节序** | 内核/`/init` 写 u32 `0x4d373634`（转储成 `34 36 37 4d`），旧仪器写字符串（`4d 37 36 34`）。旧 `run-image.sh` 只认一种，把**完整跑通的 `bbl6`** 报成 "kernel did not reach /init"。现已两种都认，且**不再从 DRAM 单方面下结论** |
| **只改 `.config` 就以为"单变量"** | `emmc1`（11-27）与 `wf62/63/64` 之间还差：`m7642.dtsi` 的 PSCI/4 核、板级 DTS 的 5 项 bootargs（去掉 `maxcpus=1`、`sleep 6000→45000`、新增 `wdg/xiu/no_has_tt/no_miu_wait`）、以及 15 个未提交的驱动文件。**镜像层面的单变量要靠 `git status` 干净来保证**，`.config` 干净不够 |
| **仪器没开就判"内核没跑"** | 内核侧黑匣子 `m7642_bblog` 不依赖 `/init`（`late_initcall` 等 p12，写带 boot 计数的记录）。**不开它，"介质没记录"分不清是内核没跑还是 `/init` 没跑**。判据：`bb-read.sh` 的 `kernel header: boot=` 变了才算这一发到了 `late_initcall` |
| **拿配置项解释一切早期猝死** | 2026-11-28 下午：两个坏配置（+`NET`、+`EXT4`）与基线的 diff 交集**为空**，却都以同样方式无声猝死（0.14–2.4 s，无 panic，4 核时硬挂到要断电）。**这类"漂移的早期猝死"先按硬件/装载/时序查，不要按 Kconfig 二分** |
| **源文件没入库** | `m7642-bblog.c` 被 Makefile 引用却从未 `git add` ⟹ 干净检出编译失败、仪器消失。新增仪器要连源文件一起提交 |
| **写死"镜像内地址"** | `build-postmmu.sh` 曾把 stub 的保存区写死成 `0xffffffc08061a000`（原意 `.bss`）。内核一变长就落进 **`.init.data`＝内置 initramfs**，开机第一个检查点把 24 字节保存记录写进 gzip 存档 ⟹ 解包失败 ⟹ **async work 里 panic，交接不成立，整机在 1 ms 内无声停住**（无 `/init`、无介质记录、boot 计数不动）。**镜像内地址一律从 System.map 取符号，并断言类型/范围/不压 initramfs**。详见 [static/N-wifi-miu.md](static/N-wifi-miu.md) §19 |
| **"改了配置就死"当成配置问题** | 上面那条踩坏的区域**只取决于镜像大小**：基线不受影响，"基线＋任何子系统"都被推过那个地址 ⟹ 连续两轮的"`CONFIG_NET` 是触发点""ext4 编进来就死""树脏"全是假象。**这类"随体积出现、点位漂移、无 panic"的猝死先查镜像装载/固定地址，不要按 Kconfig 二分** |
| **`show_mem()` 后面才是 panic** | `init/initramfs.c` 的 `panic_show_mem` 是"先 `show_mem()` 再 `panic(fmt)`"，所以**错误串永远排在那一大串 Mem-Info 之后**，读回永远看不到；要定位就把宏改成先打错误。想找 `show_mem` 的调用者：入口插 `dump_stack()` |
| **串口取证** | **2026-11 旧结论**：本机没有串口口子，要拆机才能引出（因此当时不要按"接串口"出方案）。**2026-12-20 更新：入口已找到并实测可用**——HDMI2 的 **2/14/17 针**（17 = 地）接 FT2232 调试板，串口在**通道 B（`/dev/ttyUSB1`）**，**115200 8N1**；冷启动能收到 **ATF BL3-1 → U-Boot(mboot) → 内核** 全段日志，还能拿到 `console:/ $` 提示符。**"接串口看 ATF/uboot 打印"不再是无效建议**；但它是**观测**通道：mboot 本身写坏时救不了砖（最终仍靠烧录器/ISP）。完整接法、命令与注意事项见 [notes/uart.md](notes/uart.md) §八 |
| **把 `dma_alloc_coherent()` 的 handle 当物理地址** | 2026-11-29 有线网：该 handle 在本 SoC 上**不是** CPU 物理地址（DT 里有 DMA 地址平移）。判据是 canary：`/init` 经 `/dev/mem` 往 PA `0x21100F00` 写 `0x4D373634`，驱动经那个 VA 读回 **0**。⟹ 要给设备"物理地址"的驱动必须用**线性映射页**（`__get_free_pages` + `virt_to_phys`）+ 显式 cache 维护，不能图省事用 coherent 分配的 handle |
| **把厂商的 cache 冲刷写成空桩** | `Chip_Flush_Memory_Range()` 在 shim 里曾是 `{(void)start;(void)size;}`。后果：**TX 计数在涨、线上一个帧都没有**（MAC 从 DRAM 读到旧数据）。同类还有 `Chip_Inv_Cache_Range_VA_PA()`（RX 描述符/帧数据前必须 inval）。外部判据最硬：**从主机看邻居表**能不能学到我们的 MAC |
| **自己手搓 ICMP 校验和** | 2026-11-29 用 `SOCK_RAW, IPPROTO_ICMP` 自算校验和，对端一律丢（主机侧实测 `Icmp InCsumErrors +3`）。更坑的是：改 `SOCK_DGRAM, IPPROTO_ICMP`（内核算校验和）会**静默回退**到 raw —— 因为 `/proc/sys/net/ipv4/ping_group_range` 不含我们。**先用内核 ping socket 并显式打开 `ping_group_range`**，不要在 userspace 重算校验和 |
| **`mmap("/dev/mem")` 偏移不对齐** | 偏移必须是**页对齐**，否则 `EINVAL`。曾把 `0x21100100` 直接 mmap 失败当成"映射不可用"，其实应当先映射 `0x21100000` 再按偏移取 |
| **仪器自污染** | `m7642_bb_log()` 每条也进 dmesg；一次 /init 会写几十条，几秒就把 ring 冲掉，**要看的驱动行反而消失**（很多"打印没出现"是这么来的）。驱动侧要留证据就写**自己的缓冲**（如 canary 页），由 `/init` 经 `/dev/mem` 读出，别跟 printk 抢 ring |
| **以为厂商 HAL 的寄存器表处处适用** | 我们手上的厂方代码是 **m7322/t22 SDK**（见 §9）。有线网的实测反例：`RBQP`(0x18) 在这颗芯片上**读回 0、写不进去**，真正的 RX 环指针在 **XIU32 窗口 `0x1F3A4200+0x30`**（值形如 `0x0110006x`）。**每个厂商常量都要在本芯片上找判据验证**，包括偏移、位宽、内部/外部 PHY |
| **`NO RETURN` 之后用"最新 mtime 的镜像"** | `run-image.sh` 收尾失败时不读介质，`logs/bb-*.img` 里最新那个往往是**上一发**的；直接拿它分析会得出反向结论（本轮误判过一次"UDP 发不出去"，其实 `sendto` 排在配 IP 之前就失败了）。**先 `bb-read.sh` 看 boot 号，再按 boot 号挑记录** |
| **把 MStar 寄存器号当字节偏移** | 这类块是**按号寻址**：`address = base + (reg << 1) - (reg & 1)`，**寄存器 N 在字节 2N**。我按裸偏移读 `0x24/0x28/0x30` 得到的 "ISR/IER/IMR" 全是**隔壁寄存器**，由此推出"IER 写不进去""RBQP=0"等一串错误结论。正确：`RBQP(0x18)@0x30`、`ISR(0x24)@0x48`、`IER(0x28)@0x50`、`IMR(0x30)@0x60`（N 文 §45） |
| **从代码推断"现在用的是哪条路径"** | 我一直以为 RX 靠 5 ms 轮询（代码里有），实测把定时器**彻底关掉**后 ping 仍通、`rx_bytes` 仍涨 ⟹ **一直是中断驱动**。而且 `/dev/mem` 只读有效、**写寄存器一律被丢弃**（16/32 位都一样），所以"写 IER 打开 RX 位"这条路本就不成立。**路径归属要靠计数器/开关 A/B 验证，不要靠读代码**（N 文 §45） |
| **逐条 `fsync` 的介质转储会把机器写死** | 每条记录 = pread 头 + 写 `/dev/kmsg` + pwrite + `fsync`（≈30 ms）；65 KB 的 dmesg 切成 164 条 ≈ **5 s 不间断 eMMC 写**。2026-11-29 连续 8 发（boots 168–175）**都停在转储开始处**，看起来像"内核偶发挂死"。修法：转储走**批量模式**（不镜像 kmsg、末尾一次 fsync、每 32 块留进度标记），并且**先把日志放进 DRAM 报告页再碰介质**（0.06 s，两发连续正常返回，N 文 §44） |
| **把"发不出去"和"发出去没人回"混为一谈** | 有线网排查里两者差一步：`sendto` 的返回值 + 对端是否收到（在主机上开一个 UDP 监听）能直接分开。2026-11-29 就是先证明 **TV→主机的 UDP 单播能到**，才把范围收窄到 ICMP 帧本身 |

### 2026-12-04 新排的雷

| 雷 | 现象 | 根因 |
|---|---|---|
| `INITRAMFS_SOURCE` 指向构建目录 | 同 config、同 `tramp_at`，有时启动有时不启动 | 那个目录被反复改，输入没登记 |
| git 不存空目录 | `/init` 第一步 `mount devtmpfs /dev` 失败，整机看起来"挂住" | `dev proc run sys tmp` 丢了；必须 `.gitkeep` |
| 仓库根 `.gitignore` 的 `*.bin` | 归档里没有固件，编不出同一镜像 | 它把 4 个 MT7663 固件静默排除 |
| `make` 不察觉 initramfs 变化 | 加 19 个 `.ko` 后 Image md5 **完全不变** | 必须显式 `rm usr/initramfs_data.o` |
| `modules` 先于 `vmlinux` | `modpost: symbol ... undefined` | 新 O= 目录里还没有 vmlinux |
| DT 里属性写在子节点之后 | `dtc: Properties must precede subnodes` | DTS 语法要求 |
| macb 的 `pclk`/`hclk` | probe 失败 | `devm_clk_get`（非 optional）；本 DTS 无 clock provider，要用 `fixed-clock` |

**关于 `MACB=m`**：它**能启动** ✓。2026-12-04 一度认为"`=m` 起不来"，那批实验全部作废 ——
原因是 `INITRAMFS_SOURCE` 指向了当时正在被我改的目录。**任何"某个配置开关导致起不来"的结论，
必须先确认输入（initramfs、config）与上一次完全相同。**

## 8 每次执行前的检查

```sh
tools/host/preflight.sh        # 主机工具链 / 设备 / env / BCB / 镜像 md5；FAIL 就不许刷
```

> 2026-12-06：`preflight.sh` 原先只认 Android 可达，而迭代我们自己的内核时板子停在 Debian，
> 于是**同一会话的第二次上机永远过不了门**。现在多了一条等价分支：
> `Debian 13.x + misc 前 16 字节全零` 也算 PASS（tvstate 在 Debian 模式下跳过并标注）。
> `ws.sh build` 现在把内核树的 `git rev-parse/status` 写进 `.meta`，脏树时打警告
> —— 起因是 12-06 曾用脏树构建出一块"有产物、无提交"的二进制并上了机。

`run-image.sh`、`ladder-down.sh`、`wifi-round.sh` 开头都会调用它；手工上机动作前也先跑一次。
主机侧依赖清单见 `BASELINES.md` 的「基线依赖的主机环境」一节。

**任何写介质的动作（`dd of=`、`mmc write`、`flash-*`）之前，先过一遍文首「第一要务」**：
`of=` 必须是 by-name 分区或文档化的 env 偏移；写测试必须是白名单分区且有备份、有回读。
凡是 `of=/dev/mmcblk0` 且 `seek=0` 的命令，**不执行**。

## 9 厂商代码怎么用（provenance）与"平台胶水"判据

> 2026-11-29 有线网移植的总结：**这套厂方代码不是 m7642 的实现，而是同门 SDK 的一份参考**。
> 照抄它的常量必然踩坑；照抄它的**结构**（描述符布局、收发流程）通常是对的。

### 9.1 来源

| 项 | 事实 |
|---|---|
| 归属 | MTK/MStar **mstar2 SDK**，`Copyright(C) 2019 MediaTek Inc.`；`arch/arm64/configs/t22_defconfig`、`drivers/mstar2/hal/m7322/…` ⟹ **t22 / m7322 世代** |
| 与我们芯片的关系 | 同一 IP 家族（EMAC v3 / EHCI-MStar 等），**平台胶水不同** |
| TCL GPL 侧 | 公开的是 mt9653/mt9618/mt9655/mt9221，**没有 mt9652**（本机） |
| 上游 | `mtk_star_emac` 是**另一个 IP**（MT8xxx 路由器），不能拿来替换 |

### 9.2 已知"胶水差异"清单（每条都有实测判据）

| 差异 | 厂方代码假设 | 本机实测 | 判据 |
|---|---|---|---|
| 描述符区 | 预留内存 + `ioremap_wc`，`get_boot_mem_info(EMAC_MEM)` | 主线上没有预留区 ⟹ 自己分配 | `BUG_ON(!ioremap_wc(...))` at probe |
| 中断号 | `MAC_IRQ` = 201 | GIC SPI 9（virq 15） | `request_irq(201) -> -22` |
| INTC 屏蔽 | 已解除 | SPI 9 被 INTC 屏蔽 | 计数 0 → 13（解除后） |
| PHY | 外置 MDIO | **SoC 内部 PHY（Albany）** | `carrier=0` ⟹ 加 `-DCONFIG_ETHERNET_ALBANY` 后 `carrier=1` |
| 环指针寄存器 | `RBQP`(0x18) | **XIU32 `0x1F3A4200+0x30`**（0x18 读回 0） | 扫描窗口找 `0x0110_xxxx` |
| cache 维护 | `Chip_Flush/Inv_*` 真做 | 我们的 shim 曾是空桩 ⟹ **TX 静默丢弃** | 主机邻居表能否学到我们 |
| TX 校验和 | 广播 `NETIF_F_IP_CSUM` | 硬件不做 ⟹ 每个 IP 帧被对端丢 | ARP 通、IP 不通 |
| EHCI 偏移 | m7322 的 | 本机不同（见 `USB-WIFI-HANDOFF.md:76`） | 枚举失败 |

**规矩**：新增任何厂商常量（偏移/尺寸/位定义）时，**同一条提交里必须写下本机的判据**——一条
寄存器读数、一次外部观察、或一个 canary。没有判据的常量视为未验证。

### 9.3 有线网的"开关—配置"对应（改之前先看这里）

| 开关 / 宏 | 位置 | 作用 |
|---|---|---|
| `--with-net` | `tools/host/mk-config.sh` | NET/INET/PACKET/UNIX/MII/**MSTAR_EMAC**，并把 `INITRAMFS_SOURCE` 指到 `initramfs-mt76` |
| `-DCONFIG_ETHERNET_ALBANY=1` | `drivers/net/ethernet/mstar/emac/Makefile` | 用 SoC 内部 PHY；缺了就 `carrier=0` |
| `m7642_emac_late` | bootargs | probe 推迟 20 s（早期 bring-up 用；正常不需要） |
| `m7642_bblog=5000` | bootargs | 内核侧黑匣子，不依赖 `/init` |
| `ping_group_range` | `/init` 运行时 | 打开后才能用内核 ICMP（见 §7 对应行） |

> 基线 = `--with-net` + `initramfs-mt76`；**不要**在这个 profile 上再叠加 `--with-wifi`，两者目前没做过联合验证。

---

## 10 WiFi（MT7663 USB）专项 —— 2026-12-01 一天换来的规矩

> 这一段是当天 WiFi 工作的沉淀。**结论性事实**在 [confirmed-facts.md](confirmed-facts.md)，
> 现状与下一步在 [CURRENT.md](CURRENT.md) §10。

### 10.1 判据（先看这里，别再用间接指标）

| 想判的事 | **唯一可信的判据** | 不要用 |
|---|---|---|
| 帧到底有没有发上 air | `tools/host/wifi-airtest.sh`：AP 是桥，广播帧会被泛洪到板子自己的 eth0 ⟹ 抓到来自 wlan0 MAC 的 ARP = 发出了 ✓ | `tx_packets`（含"交给驱动但没发"）、`xmit-queues` 的 `tail`（固件从不发 `tx_free`，tail 冻结是**假象**）、`ip -s link` 的 TX 计数 |
| 关联是否真的完成 | `wpa_cli status` = `COMPLETED` **且** `iw dev wlan0 station dump` 里 `authorized: yes` | 只看 wpa_supplicant 的日志 |
| 密钥是否进了硬件 | 用 `mt76_rr_copy()` 回读 WTBL 表项（**不要用 `mt76_rr`**，两者读同一地址会给出不同值） | 只看 `set_key` 的返回值 |
| 固件是否收到 TX 帧 | USB URB 的完成状态（`tx done status 0` = 设备收下了）+ MCU 命令的 `send ret` | 包计数、队列 head/tail |
| 厂方在同一颗芯片上表现如何 | Android 侧：`/vendor/bin/iwpriv wlan0 driver "get_wtbl N"`、`/proc/net/wlan/efuse_dump`、`dmesg`（开 `/proc/net/wlan/dbgLevel`） | 猜 |

### 10.2 迭代手法

* **免刷机重启**（只改树里的配置/脚本时）：`tools/host/wifi-reboot.sh`
  （在 Debian 里 `printf boot-recovery | dd of=/dev/mmcblk0p6 bs=1 conv=notrunc` 再切插座，约 90 s 回同一内核）。
  只有改**内核代码**才需要 `run-image.sh wifiNNN`（要先回 Android）。
* **同一次 boot 内重新关联几乎必失败**（此后常年 `SCANNING`/`INTERFACE_DISABLED`）⟹ 任何 A/B 先 reboot。
* **在线换 `.ko` 会把机器打死**（`rmmod` 整栈后 `insmod mt7663u.ko`，芯片重新 probe 就挂）⟹ 驱动改动只能换镜像。
* 一条命令抓全诊断：`tools/host/wifi-diag.sh`。

### 10.3 已排雷

| 试过的 | 结论 |
|---|---|
| 以为"设备能收 kmsg 就随时能换模块" | USB WiFi 芯片**重新 probe 会挂死**，必须重启（切插座） |
| `sw_crypto=1` 当"软件加密" | 它让 `set_key` 返回 `-EOPNOTSUPP`，mac80211 **干脆不装密钥** ⟹ 帧是**明文**出去 ⟹ 这个实验只能证明"明文也不通"，**不能**用来排除硬件加密 |
| `no_qos=1`（清 `sta->wme`）想让 mac80211 发非 QoS 帧 | 能生效（`tx.c: wme_sta = sta->sta.wme`），但**明文也不行** ⟹ QoS 不是门 |
| 以为 `basic->qos` 没设 | 其实 `mt76_connac_mcu.c:494` 有 `basic->qos = link_sta->sta->wme` ✓ |
| `MT_TXD0_TX_BYTES` 怀疑被截断 | 对得上：`MT_USB_TXD_SIZE=64`，110 字节帧 ⟹ `TX_BYTES=174=0xae` ✓ |
| 以为 mt7615 会收到 mac80211 的 ASSOC/AUTHORIZED 通知 | **不会**：`mt7615_ops` 用的是**旧** `.sta_add/.sta_remove`，`mt76_sta_state()` 的 `AUTHORIZE` 分支是死代码。改成 `.sta_state` 后钩子才被调用（见下条） |
| 同时注册 `.sta_state` 和 `.sta_add/.sta_remove` | mac80211 有 `WARN_ON(ops->sta_state && (ops->sta_add \|\| ops->sta_remove))` ⟹ `ieee80211_alloc_hw()` 返回 NULL ⟹ 探针报 **`-ENOMEM`**（`mt7663u probe failed with error -12`）⟹ 二者只能留一个 |
| 用 `EEPROM_MT7663.bin` 里的 MAC | 那是**占位值** `00:0c:43:26:60:00`；真 MAC 在 **efuse 偏移 0x004**（Android 的 `/proc/net/wlan/efuse_dump` 可读）⟹ 删掉该文件让驱动读 efuse，MAC 才是 `b8:ab:62:09:23:7c` |
| 把 WiFi 固件放进 `/data` 的 Debian 树 | **无效**：驱动在 **initramfs 阶段**加载，固件必须在 `initramfs-mt76/lib/firmware/mediatek/` |
| `mt7615_mcu_set_eeprom()`（`EFUSE_BUFFER_MODE` 整块 1536 字节下发） | 本固件**当场不响应**（`0x46ed`/`0x47ed` timeout）。厂方的 eeprom 访问是 `EXT_CMD_ID_EEPROM_ACCESS {u2Offset,u2Data}` 4 字节读，文件只给驱动做校准 ⟹ **保持 skip** |
| 缺 `regulatory.db` 也能上 5 GHz | 不行：cfg80211 会用 **world** 域 ⟹ 5 GHz 全信道 `no IR` ⟹ 不能主动扫描/关联。且 Debian 签名的那份内核不认，要用 **`regulatory.db-upstream` + `.p7s-upstream`** |
| 固件版本随便换 | 厂方真正用的是 `/vendor/firmware/WIFI_RAM_CODE_MT7663.bin`（**445800** B，md5 `4fdb777b…`）+ `mt7663_patch_e2_hdr.bin`（md5 `05756a5a…`）；源码包 `FW/` 里那份（448440）**不是**它 |
| 以为"厂方用 CAM，我们用 WTBL" | 厂方也是 WTBL（dmesg 有 `Always install gtk in same wtbl`）✓ |
| 以为 `iwpriv get_wtbl` 之类只在厂方源码里有 | 二进制里就有，Android `/vendor/bin/iwpriv wlan0 driver "get_wtbl N"` 可用，字段名齐全（见 [refs/vendor-wtbl-2g.txt](refs/vendor-wtbl-2g.txt)） |

### 10.4 当前卡点（一句话）

里程碑 1–3 全达成（`wlan0 up` / 扫描 / 关联+4 次握手）；
**第 4 步：固件把数据帧交给 MAC 后，空口上没有出现可接收的帧**（管理帧正常）。
驱动↔固件交接面已逐项核对且与上游 v6.12 / 厂方一致；下一步见 [CURRENT.md](CURRENT.md) §10。

---

## 11 写完之后、上机之前：先静态自查一遍（2026-12-04 新增）

> 起因：2026-12-03/04 一夜里连续踩了四个**纯静态就能发现**的错 ——
> `dev_get_drvdata(s->private)` 把 `struct mt7615_dev *` 当成 `struct device *`（`cat` 直接 segfault）；
> 校准的开关写成 `is_mt7615()`（对 MT7663 恒为假，等于永远不执行）；
> 补丁用字符串替换打到了**别的函数**里（编译报 `txwi undeclared`）；
> 调用了**在文件后面才定义**的函数（`implicit declaration`）。
> 每一个都让一次上机（≈2–10 min）白跑。**所以：代码写完，先自查，再上机。**

### 11.1 必须做的五步（顺序固定）

1. **编译干净**：`make -C <src> O=<out> ... modules` 必须 **0 error**；
   我们自己文件里的 **warning 也要清掉**（`grep -E "error:|warning:"`，别只看 error）。
2. **看 diff**：`git diff` 只看自己要改的那几行；确认**没有落到其它函数**里
   （字符串替换尤其容易打偏 —— 用 `grep -n -A/-B` 把落点前后 3 行打出来看）。
3. **对 API 用法**：新写的代码里每个"取对象/取字段"的写法，去**同一棵树里已经能工作的代码**找反例对照一次
   （例：`mt76` 的 debugfs show 用 `m->private` 直接当 `dev`，**不是** `dev_get_drvdata()`）。
4. **查上下文**：会不会在原子/软中断上下文里调用会睡眠的函数（MCU 发送、`*_set_channel`、`regulator_*`）；
   会不会在 `probe` 里等一个永远不来的完成量。
5. **跑 `tools/host/push-kmods.sh --dry`**：它只编译 + 列出每个 `.ko` 的 mtime 和 md5，不上机。
   **md5 变了、且只有你想要的那个模块变了**，才允许下一步。

### 11.2 上机前的一句话自查

> "如果这条代码是错的，它会在**哪里**先炸？我有没有在**不上机**的情况下先看过那个地方？"

答不上来就别上机；答上来了就先去看那个地方。

### 11.3 允许"先上机"的例外

只有**必须靠硬件才能判定**的事（寄存器读回值、空口是否辐射、AP 是否回应）才允许上机；
其余（编译、落点、API 用法、上下文、边界条件）一律先静态解决。

## 基线存档：必须连源文件一起存（2026-12-04 血泪）

**只存 `.img` + `.config` 不叫基线。** 2026-12-04 我在改 macb 的过程中把
`initramfs-mt76/init`（12-01 编出的 943032 字节二进制）覆盖了 ✗，而"备份"是在覆盖**之后**
才拷的 ✗ —— 结果：同一个 git 提交、同一份 `.config`，我再也编不出能在板上启动的镜像 ✗，
`tramp_at` 从基线的 `0x68cc00` 变成 `0x687c00` ✗，而 `.meta` 里**没有记录用的是哪个提交** ✗，
连"是不是提交的问题"都判断不了 ✓。

**规则**：

1. 每个"验收通过"的镜像，**立刻**用 `tools/host/archive-baseline.sh <tag>` 存档 ✓。
   它会把这些一起冻进 `m7642-build/baselines/<tag>/`：
   - `image.img` + `image.meta`（含 `tramp_at`/`kimage`/`align` 这些**指纹**）
   - `kernel.config`（构建时真正用的那份）
   - `initramfs-mt76.tar.gz`（**整个 initramfs 目录**，含编译好的 `init` 和各种 `.ko`）
   - `kernel.git`（提交 + 分支）、`kernel.worktree.diffstat`、`scripts.md5`
   - `MANIFEST.md`（含**验收判据**和重建步骤）
2. `init.c` 这类"仪器"改之前先 `cp init init.<日期>.bak`，**并在改之前**确认备份存在 ✓
   （RULES 早已写"`/init` 就是仪器"✓，这次证明了后半句：仪器本身也要存档 ✓）
3. 复现一个基线，判据是**指纹相等**，不是"看起来一样"：`.meta` 里的
   `tramp_at` / `kimage` / `align` / `nop` 四项全等 ✓。
4. **一次只改一个变量**：配置 ✗、DT ✗、`init` ✗、内核提交 ✗ —— 这四样我 2026-12-04 一次性
   全改了 ✓，于是每次失败都不可归因 ✓，白烧了二十几张镜像 ✓。

`init` 源码的真身在 `m7642/initramfs/init.c`（12-01 10:26）✓，能编出 943032 字节的同一份 ✓ ——
`probes/initramfs-init.c`（11-29）编出的 938608 字节**不能替代** ✗（实测不启动 ✓）。

## 12 工作区与文档索引（2026-12-04）

| 文档 | 作用 |
|---|---|
| [`INCIDENT-2026-12-11-emmc.md`](INCIDENT-2026-12-11-emmc.md) | **2026-12-11 整盘写事故**：经过、损失、根因、恢复路径、写盘纪律（与文首第一要务配套）|
| [`RESUME-2026-12-20.md`](RESUME-2026-12-20.md) | **事故恢复后的接力点**：事故前进度停在哪、现在板子/资产什么状态、怎么接回去 |
| [`WORKFLOW.md`](WORKFLOW.md) | **工作区与工作流规范**：四个区域、`ws.sh` 命令、硬约束 |
| [`BASELINE-STANDARD.md`](BASELINE-STANDARD.md) | 基线标准：配方构成、G0–G6 闸门、16 条禁止事项 |
| [`baseline.md`](baseline.md) | 当前基线 `base006-ns`（no-storage）/ `base006`（Debian）；`base003` 等为历史 |
| [`CURRENT.md`](CURRENT.md) | **唯一交接入口**：状态 / 下一步 / 待办的雷 / 归档索引 |
| [`CURRENT.md`](CURRENT.md) | 总体交接：板子访问、两条启动路、U 盘救援、寄存器地图 |
| [`notes/DISPLAY-OPTIONS.md`](notes/DISPLAY-OPTIONS.md) | **显示线归档后还剩什么可能**：硬矛盾清单 + 未试项 + 最小实验序 |
| `TODO-history.md` / `baseline-history.md` | 已被取代的历史记录，仅作考古 |

**旧的"基线存档"一节已并入 `BASELINE-STANDARD.md`**；本文件只保留与"动手前必读"有关的部分。

## 13 2026-12-05 新增：Debian 启动、观测通道、以及"标准件不抄"

### 13.1 `/init` 的顺序是铁律

**挂根分区 → `switch_root` → 其余全部交给 Debian** ✓。绝不能在挂根**之前**做任何"决定要不要复位"
的判断：`sw_reset()` 在 `/data` 还没挂载时被调用，异步生效后会把一个健康的 Debian 收掉
（连测两次都是 ~2 分钟失联）。`base003` 已把顺序改对，`sw_reset` 计数恒 0 ✓。

### 13.2 黑匣子：用户态只发 `/dev/kmsg`，内核负责落盘

> 完整说明（布局/格式/开关/读回/判读/坑）见 **[BLACKBOX.md](BLACKBOX.md)**。

* 用户态每条记录同时镜像成 `m7642: bb[boot/next]<S|R|T>: …`（S=step, R=result, T=text）
* 内核侧（`m7642-bblog.c`）**直接**迭代 printk 环把这些行抄进 eMMC —— **不要**用
  `kmsg_dump_desc()`（它会调用所有 dumper，包括 pstore ⟹ 每 5 s 重写 ramoops，真崩机时记录就没了）
* **拷贝步里不许 I/O/睡眠**：环写会 sleep（`kernel_write → iomap → __block_write_begin_int`），
  在 RCU/原子上下文里做就是 `BUG: scheduling while atomic`
* `T` 类（整行 dmesg）必须丢掉，否则 WiFi 固件下载会把叙事挤出环 ✓

### 13.3 Debian 标准件一律 apt，不许手抄进仓

`sysvinit-core` / `sysv-rc` / `initscripts` / `ifupdown` 这些是发行版的一部分；抄进我们的仓库
既会漂移、又会让"我们的修复"里混进别人的东西。仓里只留**本板特有**的：
`boot-sysvinit/m7642-net`（等设备/等 carrier）、`boot-sysvinit/init.m7642`（switch_root 薄壳）。

### 13.4 装 rc 脚本必须 `update-rc.d`，不能 `ln -s`

`/usr/lib/init/rc` 用 `CONCURRENCY=makefile` ⟹ startpar 只跑 `/etc/init.d/.depend.start` 里
`TARGETS` 列的脚本。手工 `ln -sf ../init.d/x /etc/rc2.d/S05x` **不进依赖图**，`rc 2` 连名字都不提
（实测：同目录 `S05ssh` 正常跑，手工的 `S05m7642-net` 静默不执行）。

### 13.5 网卡的三个时序（都实测过）

1. **netdev 出现后等 ~10 s 再 up**：厂方 emac 的链路建立和我们是竞态，立刻 up 会 `NO-CARRIER` 且 30 s 不恢复
2. up 之后**轮询 `/sys/class/net/<if>/carrier`** 直到 1，再配默认路由
3. `ip link set up` 有时不置位（老 `/init` 用 `SIOCSIFFLAGS`+`IFF_RUNNING`），要重试到 `,UP` 出现

### 13.6 `adb` 三连（本机必用）

推送/读取前：`adb kill-server && adb start-server && adb connect <ip>:5555 && sleep 2`，
并且**在同一条命令里**紧接着做 push/pull —— 否则十次九次是 `no devices/emulators found`。

### 13.7 想拿厂方"真实序列"时，直接给它的写函数加钩子

`MHal_EMAC_WritReg32()` 里加 400 条上限的 `pr_info("m7642w: %03x=%08x")`，dmesg 从 ssh 直接读 ——
比用 eMMC 黑匣子省事得多，而且厂方驱动是**唯一已知可用**的参照 ✓（见
`notes/vendor-emac-regtrace.md`）。
