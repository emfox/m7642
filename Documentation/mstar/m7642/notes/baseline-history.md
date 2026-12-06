# 基线：最后一个"确定能跑"的内核与环境（2026-11-26 11:23 实测确认）

> **⚠ 跑镜像的流程已于 2026-12-01 20:0x 变更。** 现在的唯一入口是
> `tools/host/boot-file.sh <tag>`（从 userdata 的 `/boot/our.img` 启动，见 [RULES.md](RULES.md) §1）。
> 本文里凡是"怎么把镜像弄上板"的步骤都属于**旧做法（刷 recovery 槽 + BCB）**，
> 已统一存档在 [OLD-recovery-slot.md](static/OLD-recovery-slot.md)；其余内容（原理、判据、历史记录）不受影响。


> 这份文件的作用：给所有后续工作一个**已经被实测证明能跑**的起点。
> 在此之前（11-26 全天）所有"挂住"的判定都是**假阴性**，因为它们没有对照、也没有验证过通道。
> 读这份文件 + [RULES.md](RULES.md) 就够开工了。

> ## 🔴 先读这一段（2026-12-04 更新）
>
> **本文描述的 11-26 `klog` 基线，它的三个"冻结物证"已经全部不存在了 ✗**：
> `m7642-klog.img` / `m7642-fbdbg.img` / `m7642-base0.img` 在 `output/` 里都找不到 ✓。
> 所以 §一～§四 现在只有**史料价值** ✓，不能当"现在就能跑"的依据 ✗。
>
> **当前真正能跑的镜像只剩两个** ✓，都已按新规则存档 ✓：
>
> | 镜像 | md5 | 能力 | 存档 |
> |---|---|---|---|
> | `wifi243` | `488ce9c4125ab1e5c3df241c3676ff7d` | eth0 ✓ + WiFi ✓（双通路） | `m7642-build/baselines/wifi243/` |
> | `wifi250` | `f7a89477e16dd8b98e214bc45247f365` | 能启动到 Debian ✓（WiFi 驱动报 `0x20001` 超时 ✗） | `m7642-build/baselines/wifi250/` |
>
> **基线存档规则见 §九**（只存 `.img`+`.config` 不算基线 ✗ —— 2026-12-04 因此丢掉了一个
> `init` 二进制 ✗，见 [RULES.md](RULES.md) 的"基线存档"一节 ✓）。
>
> 单一交接入口是 [../HANDOVER.md](../HANDOVER.md) ✓。


## 一、基线是什么（三个冻结的物证）

| 项 | 值 |
|---|---|
| 镜像 | `~/coding/m7642-build/out/m7642-klog.img`，大小 33 554 432 B，**md5 `1a26bcfeb43321a4812b0d7f192db2a9`** |
| 同一镜像的副本 | `m7642-fbdbg.img`（md5 相同，2026-11-25 05:25） |
| 内核 | `Linux 7.3.5+` **`#16 SMP PREEMPT Wed Nov 25 05:23:10 CST 2026`**，`linux-735-ir` 构建树 |
| 容器 | `ANDROID!`，kernel_addr `0x20280000`，ramdisk_size 0（initramfs 内建在内核里） |
| `/init` | 读 `syslog(READ_ALL)` → 写到 PA `0x23082000`（长度写进报告页 `0x23081000` 偏移 32）→ SysRq 崩溃 → panic 探针把控制权交给**厂内核**，厂内核继续正常启动 Android |

这就是用户说的"把 dmesg 从新内核交接给厂内核继续正常启动的那个版本"。

## 二、怎么跑（唯一的可靠路线）

**一条命令：`tools/host/run-image.sh <tag>`** —— 刷写（推送 md5 → busybox dd → 全槽 md5）
→ `adb reboot recovery` → 等返回 → 读回报告页与日志页 → 打印判定。
2026-11-26 11:29 用它跑 `klog`：**RETURNED +20 s，magic=M764，dmesg 6880 字节，判定 RAN**
（同一天 11:24 手工跑过一次，结果一致 ⟹ 可重复 2/2）。

```
flash: 推送 → md5 → busybox dd conv=notrunc → sync → 读回**全镜像** md5
boot : adb reboot recovery
等   : ~20–40 秒（实测 11:23:45 → 11:24:24；11:29:10 → 11:29:43）
```

- **不要用 toybox 的 `dd`**：`dd if=… of=/dev/block/by-name/recovery bs=4096 conv=notrunc`
  返回成功但**一个字节都没写**（槽 md5 仍是厂值 `7c2f467b…`），2026-11-26 11:28 实测。
  必须 `/vendor/bin/busybox dd` 并检查它打印的 `bytes`。
- **不要用 BCB 路线**（`run-bcb.sh`）：同一天同机器，`pctl` / `cbase` / `green` 三次走 BCB
  全部不回来（6 分钟无 adb、功率恒定 76 W）。原因未查清。
- Android 在**它自己启动之后**会把 recovery 槽还原成厂内镜像 `7c2f467b…`（本次再次确认）。
  这发生在我们的内核跑完之后，**不影响本次启动**（§36.27 + 今天实测）。

## 三、怎么把数据读回来（这条链有三个坑）

```bash
# 报告页
insmod /data/local/tmp/probeRW.ko addr=0x23081000 len=0x40 op=r
rmmod probeRW                      # ← 必须是 toybox 的 rmmod
cat /data/local/tmp/probeRW.out
# 日志页（长度取报告页偏移 0x20）
insmod /data/local/tmp/probeRW.ko addr=0x23082000 len=0x1ae0 op=r
rmmod probeRW ; cat /data/local/tmp/probeRW.out
```

1. **`busybox rmmod` 是坏的**：报 `rmmod: chdir(/lib/modules): No such file or directory`，
   而 `probeRW` 的工作全在 `module_exit` 里 ⟹ rmmod 失败 = 什么都不写、`probeRW.out` 不存在。
   **必须用 `/system/bin/rmmod`（toybox）**。今天这条让第一轮读回整个落空。
2. `probeRW.ko` 用 `insmod` 加载后若没成功卸载，下次 `insmod` 会报 `File exists`；
   先 `rmmod` 一次再插。
3. 地址在线的线性映射区（`pfn_valid` 为真），模块会打印 `linear alias`，属正常。

工具：`~/.work/rw.sh <addr> <len> <out>`（本会话里写的封装，随时可搬进 `tools/host/`）。

## 四、实测证据（2026-11-26 11:24）

报告页 `0x23081000`：

```
0000000023081000: 34 36 37 4d 03 00 00 00 ...   magic="M764" ver=3
0000000023081020: e0 1a 00 00 ...               len=0x1ae0=6878 字节
```

日志页 `0x23082000`（6878 字节，98 行）开头与结尾：

```
<5> Linux version 7.3.5+ ... #16 SMP PREEMPT Wed Nov 25 05:23:10 CST 2026
<6> Machine model: TCL 65S535D Pro
<5> Kernel command line: console=tty0 console=ttyS0,115200n8 earlycon ignore_loglevel
    fbcon=nodefer maxcpus=1 ramoops.mem_address=0x42300000 ...
<3> eMMC: no SD 1006
<6> Freeing unused kernel memory: 1280K
<6> Run /init as init process
```

**这三行只可能来自我们的内核**，厂内核不会打印 `#16 ... 05:23:10`（那是我们的构建号），
也不会打印 `eMMC: no SD 1006`（厂 4.9 的 mstar_mci 没有这句）。⟹ 用户态到达、交接成立。

## 五、设备与环境事实（今天量的）

| 事实 | 值 |
|---|---|
| Android | 9，`sys.boot_completed=1`，adb over WiFi `192.168.10.60:5555` |
| recovery 分区 | `mmcblk0p7`，65536 扇区 = **33 554 432 B**（正好等于镜像大小） |
| boot / misc | p8 65536 扇区 / p6 16384 扇区（misc = 8 MiB） |
| 冷启恢复 | `socket.sh recover` = 断电 10 s → 上电 → 3 s → 红外 POWER ✓（今天 3 次都成功，约 30–40 s 到 adb） |
| 插座 | did `2188570626`「电视插座」；功率读数会间歇读到空/0，不能当唯一判据 |
| Android 启动耗时 | ~35–40 s 到 `boot_completed`（不是 100 s） |
| `/data/local/tmp` | 已堆积 ~3.7 GB 旧镜像，推送失败时先怀疑空间 |

## 六、还没解决的（不要当成已经知道）

1. **BCB 路线为什么挂** —— 三次全部不回来，且 `cbase` 是干净配置。未查。
2. **11-26 全天的"挂住"结论全部作废**：都用的 `adb reboot recovery`，但每次都是
   判据窗口/并发 adb/读回失败叠加出来的假阴性。要重测。
3. `ramoops` 通道（`0x42300000` vs Android 的 `0x41900000`）未打通；但**现在有 dmesg 通道了**，
   优先级下降。

## 七、怎么从源码重建一个同样能跑的内核（2026-11-26 11:48 验证）

```bash
tools/host/build-image.sh linux-735-base <tag>   # 编内核 + 打交接 tramp + 出镜像
tools/host/run-image.sh <tag>                    # 刷写 + 启动 + 读回 dmesg
```

实测：`linux-735-base`（基于 `linux-735-ir` 的 config）→ `Image` `aae3128a` →
`m7642-base0.img` `c5ecaa0f` → 刷写后 **RETURNED +20 s、magic M764、dmesg 11971 字节、
判定 RAN**（内核 `#1 Thu Nov 26 11:47:24`）。klog 基线是 3/3，新构建 1/1。

### 两个必须踩住的点（都会造成"看起来挂了"的假阴性）

1. **`CONFIG_DEVMEM` / `CONFIG_MAGIC_SYSRQ` 会在配置漂移里被关掉。**
   2026-11-26 的 `linux-735-ir/.config` 里 `# CONFIG_DEVMEM is not set` —— 用它重编，
   `/init` 连 `/dev/mem` 都打不开，报告页永远是空的，而现象和"内核挂住"一模一样。
   `build-image.sh` 现在会硬检查这三项，缺一即拒绝构建。
2. **panic 入口偏移每次构建都会变**（这次 `panic` = `0x2a324`，fix3 那次是 `0x2a22c`）。
   必须从当次 `System.map` 现算，并核对该偏移上是函数序言（`stp x29,x30,[sp,#-N]!`）。
   脚本已自动做这件事并打印该字，方便人工复核。

### 当前构建树

| 树 | 用途 | config md5 |
|---|---|---|
| `linux-735-ir` | 05:2x 基线的原始树（**config 已漂移**，DEVMEM 被关） | e5e8d222 |
| `linux-735-base` | **新的开发基线**：ir config + 强制 DEVMEM/MAGIC_SYSRQ/DEVTMPFS + 内建 initramfs（`~/coding/m7642-build/initramfs`，`/init` 源码 `init.c`，静态） | db926dff |
| `linux-git` | 源码（分支 `m7642-7.3.5`） | — |

> 目录已从 `~/Debian/` 移到 `~/coding/`；为兼容 370 处硬编码路径与
> `$O/Makefile` 里记录的绝对路径，保留 `~/coding/m7642*` → `~/coding/m7642*` 的符号链接。
> 新脚本请用 `$HOME/coding/...`。

## 八、目录约定（2026-11-26 11:5x 定稿）

- 项目与构建树**全部在 `~/coding/`**：`~/coding/m7642`（仓库）、`~/coding/m7642-build`（构建树/镜像/工具链）、`~/coding/m7642-attic`。
- **`~/Debian/m7642*` 已彻底删除**（曾经为了 370 处硬编码路径与 `$O/Makefile` 里的绝对路径建过临时软链接，已全部改到 `~/coding` 并移除）。
- 唯一还在 `~/Debian` 下的是 **adb**：`~/coding/m7642/tools/tv/adb/platform-tools/adb`（没有搬，脚本里保持原样）。
- 仓库里 223 个文件的 `Debian/m7642` 路径已批量改为 `coding/m7642`；各 out-of-tree 构建树的
  `$O/Makefile`、`include/config/auto.conf.cmd` 也已同步改掉，所以 `make O=...` 不再依赖旧路径。
- 新写脚本一律用 `$HOME/coding/...`。

## 九、基线存档规则（2026-12-04 定，血泪）

**只存 `.img` + `.config` 不叫基线 ✗。** 2026-12-04 我在改 macb 时把
`initramfs-mt76/init`（943032 字节的 12-01 二进制）覆盖了 ✗，备份是覆盖后才拷的 ✗ ——
结果同一个提交、同一份 config，再也编不出能启动的镜像 ✗（`tramp_at` 从 `0x68cc00`
变成 `0x687c00` ✗），而且 `.meta` 里没记提交 ✗，连"是不是提交的问题"都判断不了 ✓。

**做法**：每次验收通过立刻

```bash
tools/host/archive-baseline.sh <tag> boots
```

它把下面这些冻进 `m7642-build/baselines/<tag>/` ✓：

| 文件 | 内容 |
|---|---|
| `image.img` + `image.meta` | 镜像本体 + `tramp_at`/`kimage`/`align`/`nop` **指纹** |
| `kernel.config` | 构建时真正用的 config |
| `initramfs-mt76.tar.gz` | **整个 initramfs 目录**（含编译好的 `init`、`.ko`、firmware） |
| `kernel.git` | 提交 + 分支（detached 会注明）+ 工作区状态 |
| `toolchain.txt` | gcc 版本与路径 |
| `scripts.md5` | `tools/host/*` **和 `probes/handoff/*`**（后者决定 `tramp_at`/`align` ✗ 以前漏了）|
| `board-prereq.md` | `/data/local/root` 里必须存在什么（`.m7642-switch-root` 等）|
| `MANIFEST.md` | boot status + 验收判据 + **可直接复制的重建与校验命令** |

**判据是"指纹相等"，不是"看起来一样"** ✓：`tramp_at` / `kimage` / `align` / `nop` 四项全等 ✓。

**扩展名与状态**：`boots`（实测进 Debian ✓）/ `broken`（实测不启动 ✗）/ `unverified` ✓ ——
把 `broken` 的目录当"基线"引用是错的 ✗（我干过一次 ✓）。
