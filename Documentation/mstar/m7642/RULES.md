# RULES.md — 动手前必读（唯一规则文件）

> `discipline.md` 已并入本文，原文件只留历史指针。**每次执行都按本文**；
> 可机检的部分由 `tools/host/preflight.sh` 强制（跑任何镜像前必须 PASS）。
> 事实与结论在 `confirmed-facts.md`，台阶在 `BASELINES.md`。

## 0 结论与赌注

1. 结论分三档：**实测 / 有对照的推论 / 推测**；拿不到证据写"待确认"，不写推测当结论。
2. 一次试验 = 一次赌注：先算代价（断电、`/data` 风险、可能要人插盘），能静态分析的先静态分析。
3. 只改被要求的那几行；"技术上行得通" ≠ "应该做"。
4. 每批实验带**对照**；对照没回来，本批结论全部作废。
5. 与"已验证档"比，一次只改一处，且新镜像与已验证档同一组补丁。

## 1 跑镜像（唯一路径）

- `tools/host/run-image.sh <tag>`：push → **busybox dd**（toybox dd 会静默不写）→ 槽校验 →
  `adb reboot recovery` → 交接收回 → `probeRW` 读回。
- 迭代用 `FAST=1 WAIT_S=150`；**结论性的一跑关掉 FAST**（整槽校验）。
- 判据只有两条：报告页 `M764` 魔数 + 日志页长度；**`Run /init as init process`** 才算到用户态。
- 每发收尾会自动 `clear-bcb.sh`；若中途失败（没读回），手动补一次。

## 2 电源与恢复

- 断电 **10 s** → 上电 → **3 s** → 红外 `POWER`（`tvpower.sh` 默认拒绝按电源，需 `--force`）。
- **`boot` / `recovery` 都是单向车道**：刷坏了按电源键只是重播同一段。
- **BCB 是非消费式的**：`boot-recovery` 写进 `misc` 后每次开机都进 recovery ⟹ 镜像挂了 = 锁死。
- 解药是 env 里的**自愈前缀** `mmc erase.p misc;`（`mboot-env.md` §7）：本次仍进 recovery，
  下一次上电自动回 Android。**任何救援/整机刷写之后必须重做**（`tools/host/set-env-rec.sh`）。
- **禁止用 sysrq 软复位**：不 umount、不等写缓存，三次把设备送进「logo → 3 秒 → 待机」。
- 不要反复"按一下看看"：回待机 = PM51 切电 = 硬断电，会伤 `/data`。
- 等待窗口：交接 + `boot_completed` 约 55–60 s；**120 s 没起来判 ❌**，不要长等。

## 3 判读

- **只认明确标记**（`M764`、`Run /init as init process`、`idVendor=0e8d`）。
  **颜色通道在本机不可用**：面板不扫我们那块 buffer（`calib3`/`fb1`/`paint1` 标定过），
  洋红来源不明，土黄/暗紫也不可判 rung。
- **adb 有反应 ≠ 内核活着**：adb 走 WiFi，只等于 Android 完整起来了。
- 判"没起来"必须另有**不依赖 Android** 的读数。
- 关键结论重复两次一致才算。

## 4 构建

- 只用 `tools/host/build-image.sh <out-tree> <tag>`（删 `.dtb`/`m7642-dtb.o`，dtbs 失败即中止）。
- 配置事实从 `autoconf.h` / `System.map` **复算**，不信文档里的"当前配置"。
- 每张镜像旁边留 `.meta`（image md5 / kernel md5 / sysmap / config / 参数）。
- patch 落点硬断言（`readelf -SW vmlinux`，落点 < `_edata`）。
- 动手前查有没有残留后台任务在改这棵树。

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
- **写 eMMC 只走 `by-name` 分区设备**；整盘 `/dev/block/mmcblk0` 的写是**静默无效**的
  （env 在 `MPOOL`：`seek=736` / `752`，即 `+0x2E0000` / `+0x2F0000`）。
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
| 屏幕颜色当判据 | 不可用（本机无视觉通道） |
| XIU 总线超时 | 当前配置下救不了 bulk 硬挂，`vendor-wdt-xiu.md` §二 |
| 整盘 `/dev/block/mmcblk0` 写 | 静默无效；改走 `by-name` 分区 |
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
| **串口取证** | **本机没有串口口子，要拆机才能引出；这是新电视，不拆。** 任何"接串口看 ATF/uboot 打印"的建议都是**无效方案**，不要再提、不要再写进任何"下一步"。`uart.md` 讲的是内核驱动侧 console，不是可用的物理通道 |

## 8 每次执行前的检查

```sh
tools/host/preflight.sh        # 主机工具链 / 设备 / env / BCB / 镜像 md5；FAIL 就不许刷
```

`run-image.sh`、`ladder-down.sh`、`wifi-round.sh` 开头都会调用它；手工上机动作前也先跑一次。
主机侧依赖清单见 `BASELINES.md` 的「基线依赖的主机环境」一节。
