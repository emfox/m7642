# CURRENT — 下一步计划（换对话交接）

> **⚠️ 2026-12-24：本文是 2026-12-10 的历史计划，大部分已过时。**
> 当前入口是 [`CURRENT.md`](CURRENT.md)；当前基线是 `base006-ns` / `base006`，
> 当前补丁在根 `patches/`；显示线已完成（见 `CURRENT.md`）。

> 写给下一个对话：这里只写**计划与已知事实**，不要照此直接操作。
> 用户会先把板子重刷回来；在他确认板子可用之前，**不要刷任何镜像**。
>
> **2026-12-10 修订**：上一版 §3 的打点方案（自己 `pwrite` p12、blk 129、1024 块环、
> `M764 ts …` 文本记录）**是错的**，已经按 `RULES.md` §13.2 + `base005` 的现役仪器重写。
> 错在哪见 §3.4，`ts` 那几处硬伤见 §3.6。

---

## 一、要做的事（用户原话整理 + 总目标）

**总目标（2026-12-10 用户澄清，这是本文档的主线）**：

> 要测的是 **FCIE** 驱动，手段是**早期最小网络 + dropbear**（ssh 进去 `insmod`、看 dmesg）。
> 但最小网络现在**起不来也调不了**（没有可用观测通道）⟹ 所以：
> **先用 MCI + 介质黑匣子把最小网络调通**，**然后撤掉 MCI**，再在最小网络里 `insmod` 正式测 FCIE。

⟹ **本阶段（第一步）的被测物是「最小网络」，不是 eMMC**；介质通道跑在 **MCI** 上，
而 MCI 是 `base005` 一直在用的**已知可用**驱动（`baseline/base005/kernel/config.used:1993`），
所以它**不是**"用被测物记录被测物"（§3.7 一度写错，已改）。

| 阶段 | eMMC | 观测通道 | 被测物 |
|---|---|---|---|
| **A（本阶段）** | `MCI=y`（基准，未改） | 内核 bblog → p12（经 MCI）+ 内核信标 DRAM | **最小网络**（`eth0` + dropbear）|
| **B（网络通了之后）** | `MCI=n`、`FCIE=m` | **ssh + dmesg**（网络），崩了才用信标 + 看门狗 | **FCIE** |

1. **从 `base005` 基线起一个新 workspace**（不要复用 `ts`，那个镜像把系统刷坏了）。
2. **第一步只验黑盒打点**：从「`/dev/mmcblk0p12` 可用」开始，一路打点到「挂载 root 之前」，
   验证成功后再往下走。
3. **第二步再做「最小网络」**（`eth0` + sshd），不要和第一步混在一起。
4. 顺序不能跳：**黑盒先通，网络后加**；网络通了才敢撤 MCI、上 FCIE（§四·补）。

---

## 二、为什么之前的 `ts` 失败了

- `ts` = `base005` + `MCI=y` + `FCIE=n` + 精简 `init`（`eth0` + dropbear + p12 打点）。
- **现象**：刷进去之后板子不再回 Debian，也不回 Android，ssh 不通。
- **未查明**：到底卡在内核、`/init`、还是打点代码。**没有拿到任何 p12 记录**（板子回不到
  Android，读不了 p12）。
- **但读代码就能确定一件事**：`ts` 的打点**根本不可能被读出**——格式和位置都不在现役
  解码器里（§3.4、§3.6）。所以"没有记录"这个观测**不构成任何结论**。
- **⟹ 第一步只做打点、不做网络**，就是为了把变量降到最少：
  **一个只写 kmsg 的 init**，不做网络、不挂 root、不做别的。板子若还起不来，
  说明问题在更早的地方（内核/DT），而不是打点逻辑。

---

## 三、第一步：黑盒打点（本次目标）

> **2026-12-10 构建的实际形态**：`ts2` = `base005` + 全新 `/init`（kmsg 黑匣子 → 起 eth0 →
> 起 dropbear → idle）+ dropbear 负载。也就是说**第一步和第二步合到一个镜像**里了，
> 因为用户的原话是「第一阶段先通过 p12 记录看最小 eth0 加 dropbear 为什么起不来」——
> 黑匣子本来就是为它服务的。§3.3 的阶梯就是最终编进去的那 13 条，§四 从这里读。

### 3.0 先读这一段：正确的黑匣子**已经存在**，不要自己再造一套

上一版 `ts` 的错就是**另造了一套 p12 写法和记录格式**（§3.4 / §3.6）。现役黑匣子是
**用户态只发 `/dev/kmsg`、内核负责落介质**（`RULES.md` §13.2），并且已经在这块板子上
出过数据：`~/coding/m7642-build/logs/bb-20261209-191134.img` 解出
`kernel header: magic=ok ver=1 boot=304 next=106`，内核环里有 **44 条 `ini: …`**
（就是用户态那半边被内核抄进介质的记录）。

| 项 | 正确值 | 出处 |
|---|---|---|
| 介质 | `mmcblk0p12` = `dtb`，1 MiB；**真 DTB 实测 23,283 B（≈ 块 0..45）** | 本机实测 + `bb-read.sh` |
| p12 布局 | blk 112..119 `/init` I/O 阶梯；128..135 `m7642_emmc_wtest`；**504 用户态头、505 内核头**；512..519 rdladder 标记；**520..1031 用户态环、1032..1543 内核环**（各 512 条 × 512 B） | `arch/arm64/kernel/m7642-bblog.c` 头注释、`tools/host/bb-read.sh` |
| 记录格式 | 512 B 小端：`+0x00 magic 0x3436374d`、`+0x04 ver 1`、`+0x08 tag(1=step 2=result 3=text)`、`+0x0c boot`、`+0x10 seq`、`+0x14 ms`、`+0x18 len`、`+0x20 text[480]` | 同上 |
| **谁写介质** | **只有内核**：`late_initcall(m7642_bblog_init)`；bootargs 里带 `m7642_bblog` 才开（`m7642_bblog=NNN` 另加每 NNN ms 的 tick）。落到 p12 的 I/O 走的是 **MCI**（`base005` 的 eMMC 驱动，已知可用） | `m7642-bblog.c:381-441` |
| 用户态做什么 | **只写 `/dev/kmsg`**，每行 `m7642: bb[boot/next]<S\|R\|T>: 文本`；`bb_log()` 里这段必须保留 | `baseline/base005/initramfs/init.c:667-794` |
| 怎么关掉用户态直写 | **编译期**：在本 workspace 的 `init.c` 里让 `bb_kmsg_only` 恒为 1（`bb_open()` 直接 `return`、`bb_fd=-1`，`bb_log()` 退化成纯 kmsg）。`base005` 另有一条**运行时**开关 `/etc/m7642-kmsg-only`，但那是文件依赖，本阶段**不用**它（§3.3.1） | 同上 `init.c:677-697` |
| 怎么读回 | `tools/host/bb-read.sh`（Android 里拉 p12 的 blk 496..1560，解两个头 + 两个环，按 `(boot,seq)` 排序） | 现役工具，已验证 |
| 判"这一发到没到内核" | **内核头 `boot=` 比上一发 +1**（不是看用户态头） | `bb-read.sh` 输出 |

`base005` 的 DTB 里 bootargs **已经带 `m7642_bblog=5000`**（`baseline/base005/dts/m7642-tcl-65s535d.dts:46`），
所以内核侧**不用改代码、不用加参数**，默认就是开的。

### 3.1 建 workspace

```sh
tools/host/ws.sh init base005 ts2
# base005 原样就够了 —— 实测它的 config 里已经是：
#   CONFIG_MMC_MSTAR_MCI=y        （:1993，介质通道就靠它）
#   没有 FCIE、没有 CONFIG_MODULES（:655）
#   CONFIG_MSTAR_EMAC=y           （留着无害，瘦身 init 根本不碰 eth0）
# 所以本阶段**不改任何 CONFIG**，只改 /init（§3.2）和一条 bootargs（下面）。
```

- **`MCI=y`**：`base005` 本来就是它；介质通道的可信度来自"这是基线一直在用的驱动"。
- **不需要 `FCIE=n`**：基线里根本没开 FCIE，写 `=n` 只是噪音，还会让"单变量"变成两处改动。
- **`EMAC` 不用关**：瘦身后的 `/init` 不碰网络；关了反而等于多改一处。
- **不要开** `CONFIG_WATCHDOG*`（会改变启动行为，见「六、坑」）。
- 本阶段**没有** `ws.sh set`；到阶段 B 要 `FCIE=m` 时才需要，那时必须回头 `grep` 一遍 `.config`（`=m` 会被 `olddefconfig` 提成 `=y`，见 §六.4）。

**不需要改 bootargs，也不需要碰 kernel 树。** 看门狗由 `/init` 自己装（`wdt_set(70000)`，
`WDT_PA 0x1f006000`，`/dev/mem` 直写 RIU，不经过任何驱动）。代价是 **0→0.72 s** 那段没被覆盖，
但本阶段会挂的东西都在它之后：MCI ~1.8 s、emac probe ~20 s（见下）、dropbear 更晚。

> 之所以不用 `m7642_kwdt_ms=`：那要改板级 DTS 的 bootargs，而 kernel 树现在带着上游 v2 系列的
> 未提交改动（`ws.sh` 会打 `DIRTY(14 files)`），再往里塞一个开关等于把"单变量"搞乱。
> `/init` 装狗 + `disarm-on-listener` 全在一个文件里，回退就是删一行。

**另一个必须记住的时序**：`base005` 的 bootargs 带 **`m7642_emac_late`**，它把 emac probe
**推迟 20 s**（`drivers/net/ethernet/mstar/emac/mdrv_emac_v3.c:5166-5171`）⟹ **`eth0` 在 ~20 s 才出现**，
不是 ~2 s。所以 `/init` 等 `eth0` 的预算是 **40 s**，而且"appeared after 20000 ms"**是正常值，不是故障**。

### 3.2 initramfs 内容

从 `base005/initramfs` **整目录拷过来**，按下表改（代码只动两处，其余是删文件）：

| 项 | 处理 |
|---|---|
| `init.c` | **整个重写**（`base005` 的 3875 行里只留需要的）：kmsg 黑匣子 + 起网络 + 起 dropbear + 装狗/撤狗（§3.3）。不挂 root、不 `switch_root`、不读任何文件开关 |
| ~~`/etc/m7642-kmsg-only`~~ | **不用**（运行时文件开关，`base005` 里有，但没必要引入文件依赖）|
| `bin/`、`lib/`、网络脚本 | 第一步用不到，可以删；`dev`/`proc`/`sys`/`run`/`tmp` 这些空目录**不要删**（§六.9） |

`ws.sh build` 会用自己的 `init.c` 编 `/init`，并检查 `init` 比 `init.c` 新（`ws.sh:211-218`），
所以**只改 `init.c`，不要手放预编译的 `init`**。

**对照 workspace `ts2c`**：同样 `ws.sh init base005 ts2c` + 同一组 `set`，但 `init.c`
**一个字都不改**（= base005 原样）。它多花一次刷机（≈3 min），换来"配置无辜"这一条结论（§3.5）。

### 3.3 `/init` 打点顺序（**这是核心**）

**不要自己 `pwrite` `/dev/mmcblk0p12`。** 用 `base005` 原样的 `init.c`，只把 `main()` 剪短到
"挂根之前"，并让它**编译期**就退化成纯 kmsg（`bb_kmsg_only = 1`）。

#### 3.3.1 早期 `/init` 到底碰哪些文件系统（逐项审计）

用户问过"还有没有别的地方依赖文件系统"——有，**只有一处**真的依赖 eMMC：
内核 bblog 落盘那条（本阶段它走 **MCI**，不是被测物）。逐项如下：

| 触点 | 后端 | 依赖 eMMC？走哪条驱动 |
|---|---|---|
| `/`（`/init`、`/lib`、`/etc`…） | **rootfs = initramfs（ramfs）**，内核在跑 `/init` 之前就解包好了 | **否** |
| `/dev`、`/proc`、`/sys` | `ensure_pseudo_fs()` 挂的 devtmpfs / proc / sysfs | 否 |
| `/dev/kmsg` | devtmpfs 里的字符设备 → printk 环（内存） | 否 |
| `/dev/mem`（报告页 `0x23081000`、看门狗 `0x1f006000`）| 字符设备 + 物理页 | 否（DRAM 那条通道更省事：内核信标自己写，见 §3.7） |
| `/lib/modules/*.ko`（`load_mod()`） | initramfs 里的文件 | 否，但**本阶段删掉**（多 1 MB 还会碰 initramfs 尺寸悬崖） |
| `/etc/m7642-kmsg-only` | initramfs 里的文件 ⟹ **其实也不依赖 eMMC**，但它是"运行时文件开关"，**没必要** | 否 |
| `stat("/dev/mmcblk0p12")`（第 4 条，等节点出现） | devtmpfs 的**目录项** | **否**（只读元数据，不 open、不读扇区）——所以它能当"驱动枚举成功"的证据 |
| `/dev/mmcblk0p12` 直写（用户态那半边） | 真·eMMC | **是** ⟹ 本阶段用 `bb_kmsg_only=1` 关掉 |
| **内核 `m7642_bblog` 的介质写**<br>`bdev_file_open_by_dev(179:12)` + `kernel_write` + `vfs_fsync` | 真·eMMC（**不经过挂载**，直接开块设备，所以在挂 root 之前就能用）| **是，但走的是 `MCI`**——`base005` 一直在用的**已知可用**驱动 ⟹ **本阶段这是可信仪器，不是被测物** |

**结论**：瘦身之后的用户态**一个 eMMC 触点都没有**（`initramfs`/`devtmpfs`/`proc`/`sysfs`/`/dev/mem`
全在 RAM 里）。真正依赖 eMMC 的只剩**内核把 kmsg 抄进 p12** 这一处，而它落在 **MCI** 上。

**所以本阶段没有"用被测物记录被测物"的问题**（被测物是最小网络，MCI 是基准的已知可用驱动）。
循环依赖出现在**阶段 B**：撤掉 MCI 之后，p12 这条通道**本身就不存在了**——那时的通道是网络
（ssh + dmesg）；网络也挂的时候，才靠 `0x23090000` 的信标 + 看门狗（§3.7）。
⟹ 本阶段必须先证明介质可用，因为**它是调最小网络的唯一调试手段**。

打点位置（按时间顺序，**实际构建的这一版**）：

| 编号 | 打点时机 | 记录文本 | 判什么 |
|---|---|---|---|
| 1 | 挂上 devtmpfs、能写 `/dev/kmsg` 之后 | `S: init up, pid=1` | 内核到了用户态 |
| 2 | 同一处 | `R: watchdog armed 70 s` | 没人按复位键时自恢复 |
| 3 | proc/sys/tmp/devpts 都挂好 | `R: mounts ok: devtmpfs proc sys tmp devpts` | 伪文件系统齐了 |
| 4 | `stat("/dev/mmcblk0p12")` 出现（≤25 s）| `R: p12 node appeared after N ms` | **MCI 枚举成功**（只 stat，不 open） |
| 5 | `stat("/sys/class/net/eth0")` 出现（≤40 s）| `R: eth0 netdev appeared after N ms` | **emac probe 完成**（`m7642_emac_late` ⟹ 预期 ≈20000）|
| 6 | `if_up()` 之前 | `S: before if_up eth0 192.168.10.61/24` | 开始配地址 |
| 7 | `if_up()` 返回（最多重试 3 次）| `R: if_up rc=0 after N ms` + `SIOCSIFADDR/SIOCSIFNETMASK/SIOCSIFFLAGS errno=` | **哪一步 ioctl 挂了** |
| 8 | carrier 轮询 ≤15 s | `R: carrier after N ms: 0/1` | PHY/链路 |
| 9 | fork dropbear 前/后 | `S: before sshd` / `R: sshd forked pid=N` | dropbear 起来了 |
| 10 | fork 后 1 s 查 `/proc/net/tcp{,6}` | `R: sshd listening=1` | **:22 真的绑上了** |
| 11 | 有监听 ⟹ 撤狗；没监听 ⟹ 留着 | `R: watchdog disarmed (ssh is reachable)` / `R: no listener: expect a reset in ~60 s` | 能 ssh 就让机器活着；不能就让狗把机器带回来 |
| 12 | 收尾 | `R: ladder complete: p12=1 eth0=1 carrier=N listen=N` | 一行总账 |
| 13 | 最后 | `S: idle, waiting for ssh` | 之后不再打任何东西（保住 8 KiB DRAM 尾巴）|

`sshd.sh` 自己也会往同一条通道写：`S: sshd.sh: start`、`R: sshd.sh: /sbin/dropbear MISSING`、
`S: sshd.sh: exec dropbear`（`etc/m7642/sshd.sh` 里那个 `bb()` 函数就是往 `/dev/kmsg` 打同一前缀）。

**⟹ 不要带网络那几条（`if_up`/`sshd`），也不要抄 `probes/ts-init.c`。**

> **「p12 可用」现在分两层证据，两层都要**：
> ① 用户态 `stat("/dev/mmcblk0p12")` 出现（第 4 条）⟹ 驱动**枚举**成功，且这一步零 eMMC I/O；
> ② 内核头 `boot` 号 +1（`bb-read.sh`）⟹ 内核**真的打开了这张卡并且写进去了**（内核侧
> `bb_open_wait(125)` 最多等 25 s）。
> 只到 ① 不到 ②，就是"枚举出来了但读写不通"——正是要找的那种故障。

（`main()` 里其余东西——`load_mod` 一串 `.ko`、dmesg 转储、`fs_probe`、`switch_root_if_armed`、
USB 节点、`wdt_arm_ms()`、`m7642_wdt_ms=` 那条老路——第一步全部去掉；这一步的变量只剩
"内核 + 这个 init" + 一个 bootargs。复位的责任在 bootargs 那条，不在 init 里：**瘦身时把所有 `wdt_disarm()` 一起删掉**，否则狗不会咬（`base005` 在 `give_up()`/`switch_root` 前都会 disarm，`:2835` 等 6 处）；
它写的是 RIU 寄存器，和 `CONFIG_WATCHDOG*` 无关（`base005` 里 `# CONFIG_WATCHDOG is not set`，
所以不会和内核自带的喂狗逻辑配对错，`RULES.md` 的坑 3 不适用）。）

### 3.4 为什么不能像 `ts` 那样直接写 p12（每条都有实测代价）

| 做法 | 后果 |
|---|---|
| 用户态 `pwrite` p12，同时内核 `m7642_bblog` 也写 | **两个写者一个分区**；内核侧实测过 `BUG: scheduling while atomic: kworker/1:1 Workqueue: events bb_tick`（`m7642-bblog.c:190-215`）⟹ 现在规定**只有内核写介质** |
| 把用户态直写当唯一通道 | **不可靠**：`bb-read.sh` 里用户态头停在 boot 297/335，而内核头已到 304/343 ⟹ 有一段时间用户态记录只在 dmesg、不在介质（`notes/06-ethernet.md:2240`）|
| 每条记录都 `fsync`（≈30 ms） | 密集写入会把机器写死：boots 168–175 连续 8 发都停在转储开始处；修法是批量模式（末尾一次 `fsync`，每 32 块留进度），`RULES.md` §7 |
| 自造 `M764 ts …` 文本格式 | `bb-read.sh` **解不出来**（它只认 512 B 二进制记录）⟹ "读不到" 与 "没启动" 分不开，等于没有仪器 |
| 环从 blk 129 起、长 1024 块 | 129..1152 会盖掉 **504/505 两个黑匣子头**、520..1031 用户态环、1032..1152 内核环 ⟹ **把仪器本身擦掉** |

**另外**：`p12` 前 10 块并不是"真 DTB 的全部"——实测 DTB `totalsize = 0x5af3 = 23,283 B`
≈ **块 0..45**。所以"前 10 块别碰、第 11 块起就安全"是错的；真正能写的是上面那些
**已经分配掉的固定块**（112..119、128..135、504..505、512..519、520..1543）。

### 3.5 判据

**先跑对照，再跑被测**（`RULES.md` §0.4：每批实验带对照，对照没回来本批结论作废）：

- **对照 `ts2c`**：同一个 `ts2` 配置，但 `init.c` **原样不动**（= base005 的完整 `/init`，
  会挂 root、`switch_root` 进 Debian）。判据：ssh 能进 Debian、`head -1 /etc/debian_version`
  出 `13.x` ⟹ **配置（`MCI=y`/`FCIE=n`/`EMAC=n`/`log_buf`）是无辜的**，
  后面 `ts2` 起不来就只可能是那个瘦身过的 `/init`。
- 对照若也起不来 ⟹ 先查配置/DT/`/init` 与基线的 diff，**不要**去查打点。

被测 `ts2`：

1. `tools/host/boot-file.sh --env-check` PASS，再 `boot-file.sh <ts2 的 image>` 刷入、上电；
2. **等它自己复位**：瘦身后的 `/init` 不挂 root、不 `sw_reset`，第 6 条之后 `pause()`，
   **看门狗 70 s 到点把机器复位回 Android**（§3.7）。⟹ **不要用 `powercycle` 断电**，
   一断电 DRAM 那条通道就没了（只剩 p12）；
3. 复位后 **Android 里读两条通道，两个都要看**：
   ```sh
   tools/host/bb-read.sh          # ① p12：kernel header 的 boot 号 + 内核环里的 ini: 行
   # ② DRAM：内核信标留在 0x23090000 的 dmesg 尾巴（64 B 头 + 正文）
   adb push probes/probeRW/probeRW.ko /data/local/tmp/
   adb shell 'su -c "insmod /data/local/tmp/probeRW.ko addr=0x23090000 len=0x2000 op=r"'
   adb shell 'su -c "cat /data/local/tmp/probeRW.out"' | grep "m7642: bb\["
   ```
   头里 `w[1]` 应为 `6`（`0x23090000` 那个"跨复位拷贝"的版本号），`w[9]` 是它的 jiffies；
   正文是**纯文本 dmesg 尾巴**，所以直接 `grep`。
4. 判读：**按 §3.7 那张二维表**（p12 有没有新 `boot` × DRAM 尾巴里有没有我们的记录），
   先把"没到内核 / 到了内核但没到 `/init` / 到了 `/init` 但介质写不动"三态分开，再谈别的。
   只在 p12 上看到"前几条 `ini:` 后面缺"时，才按编号定位。
5. **`bb-read.sh --raw <file>` 只吃"从 blk 496 开始"的窗口**（`bb-read.sh` 自己拉的就是这个）。
   若你用整盘 `dd` 拉了 1 MiB 的 `p12.bin`，先
   `dd if=p12.bin of=win.bin bs=512 skip=496 count=1065` 再喂 `--raw`，
   否则两个头都会显示 `MISSING/blank`。

### 3.5.1 `ts2` 第一发实测（2026-12-10 22:03，镜像 md5 `1776c4fc…`）——通道成立，网络两处真因

p12 一次读全，35 条记录、`kernel header boot=1`（重刷后第一发）。逐条结论：

| 记录 | 事实 |
|---|---|
| `p12 node appeared after 0 ms` | **MCI 在 `/init` 之前就枚举完了**；eMMC 侧没有问题 |
| `eth0 netdev after 20400 ms` | **`m7642_emac_late` 的 20 s 推迟被实测证实**（以前只是文档里一句话）|
| `if_up rc=0` | 地址/掩码/IFF_UP 三个 ioctl 都成（当时的"after 500 ms"是我计数 bug，见下）|
| `carrier after 15000 ms: 0` | **真因一**：网卡在 netdev 出现后 **0.2 s 就被 up**。`baseline/base005/rootfs-overlay/etc/init.d/m7642-net` 的注释早就写着这个代价（"boot 660：立刻 up ⟹ NO-CARRIER 30 s 且再也没恢复"）。内核 60 s 自检也印证：`net: eth0 flags=0x1003`（UP\|BROADCAST\|MULTICAST，**没有 IFF_RUNNING**）、`tx_pkts=0 rx_pkts=404` |
| `sshd forked pid=73` → `sshd listening=0` | **真因二**：dropbear 根本没起来（见下）|
| `HANG? … system_state=3` | 狗按设计把机器带回来了（`system_state=3` 是已经在复位途中）|

**dropbear 起不来的原因（已定位并修掉）**：上一版那个 `sbin/dropbear` 是"半静态" PIE ——
`readelf -d` **没有 `DT_NEEDED``、却有未定义的 libc 符号**，外加 `PT_INTERP /lib/ld-linux-aarch64.so.1`；
我们只带了 `ld-linux`，于是 ld.so 把它映进去、跳到入口，**第一次走 PLT 就打到未映射地址**。
证据链：`file` 说是 "dynamically linked, interpreter …"；qemu-user 上直接 SIGSEGV（桌面上那 4 个
`qemu-aarch64-static` 崩溃弹窗就是这几次测试）；而**真正 `-static` 链接**的那份跑得起来、`-V` 正常。
⟹ 改成 `./configure --host=… --enable-static --disable-harden --disable-zlib --disable-pam` 重编，
`file` 现在是 "statically linked"，`lib/ld-linux-aarch64.so.1` **删掉**（不再需要）。
顺带验证了静态 glibc 的 `getpwnam` 在本工具链下是真的会读 `/etc/passwd`（用一个 `/weirdhome`
的假 root 测的，不是碰巧命中 host 的 passwd）。

**两处仪器 bug（本轮修掉）**：

1. `if_up` 那圈"重试到 3 s"里 `waited += 500` 无条件执行 ⟹ 报告"after 500 ms"是**假时间**（第一次就成功了）。
   现在用 `clock_gettime(CLOCK_MONOTONIC)` 记实耗。
2. `dropbear` 的 stderr 只接到 `/dev/kmsg`，而内核黑匣子**只抄 `m7642: bb[` 开头的行** ⟹ 它的报错
   既不在 p12、又赶上 Android 把 DRAM 覆盖掉，等于丢了。现在 `sshd.sh` 把 dropbear 的输出**逐行加
   `bb[0/0]R: sshd: ` 前缀**（上限 20 行，防冲环），并且先跑一次 `dropbear -V` 自检。

### 3.5.2 第二发（镜像 md5 `dfa83ee8…`）：网络通了，卡在 authorized_keys 的**属主**

改完上面的两处之后再上机（`boot 2`，82 条记录），逐条：

| 记录 | 事实 |
|---|---|
| `settle 10 s before touching eth0` → `if_up rc=0 after 51 ms, IFF_UP=1 (retries=0)` | 推迟 10 s 之后 **一次就成了**，`retries=0` |
| `carrier=1 after 0 ms (carrier file=1)` | **真因一确认**：carrier 立刻就上来了。同一份硬件、同一个驱动，差别只有"趁 netdev 刚出现就 up" vs "等 10 s" |
| `sshd.sh: dropbear self-test: Dropbear v2026.94` | **静态 binary 真的能跑**（不再有 loader 问题）|
| `sshd: [82] Not backgrounding` + `sshd listening=1` | 绑上 :22，狗被撤（`watchdog disarmed`）⟹ 机器保持可登录状态 |
| `sshd: [84] /root/.ssh must be owned by user or root, and not writable by group or others` | **真因三**：initramfs 是**普通用户打的包**，里面的文件属主是 **uid 1000**；dropbear 的 strict mode 直接拒绝认证（`Exit before auth`）|

⟹ 第三处修复：`sshd.sh` 里 `chown 0:0 /root /root/.ssh /root/.ssh/authorized_keys /etc/dropbear/*`
（并把 `ls -ln` 的 before/after 打进 p12，省得下次再查）。

**这一轮同时证明了两件工具层面的事**：
1. **`bb[0/0]` 前缀的"逐行转发"是有效的观测手段**——dropbear 的原话能一字不差地出现在 p12 环里；
2. `if_up` 报的 `after N ms` 现在是真的（`CLOCK_MONOTONIC`），上一版那个"500 ms"是计数器 bug。

### 3.5.3 第三发（镜像 md5 `08a685b6…`）：**阶段 A 达成** —— 最小网络可用

`ssh ... root@192.168.10.61` 回 `Pubkey auth succeeded for 'root' with ssh-ed25519 key …
SHA256:oKDxu18…`，板子内的实测：

| 项 | 值 |
|---|---|
| `uname -r` | `7.4.0-rc6+`（我们的内核，不是 Android）|
| `eth0` | `carrier=1`、MAC `2c:e0:32:54:eb:a8`（与 `base005/fingerprints.txt` 一致）|
| `/dev/mmcblk0p1..p19+` | 都在（MCI 枚举完整，`mmcblk0p12` 可用）|
| 看门狗 | 已在 `sshd listening=1` 之后撤掉 ⟹ 机器一直活着，可以随便 ssh |

**留给阶段 B 的三个坑（实测，不是猜）**：

1. `cat /sys/class/net/eth0/speed` → `EINVAL`，`operstate` 是 `unknown` ⟹ vendor emac 没实现
   get_link_ksettings / operstate，**判链路只能看 `carrier`**；
2. busybox 的 `ip` **没有 `-br`**（`ip -br addr` 直接打 usage）⟹ 脚本里别用；
3. dmesg 被 vendor emac 的 **`m7642w: 00c=01312900` 逐寄存器打印**刷屏（`RULES.md` §13.7 那个
   诊断钩子，有 400 行上限）⟹ 它会把 8 KiB 的 DRAM 尾巴快速顶掉；阶段 B 想看 dmesg 就 `grep -v m7642w`。

### 3.6 `ts` 与上一版文档的硬伤（可逐条核对）

| # | 事实 | 证据 |
|---|---|---|
| 1 | `BB_BLK 129` + `BB_RING 1024` = 129..1152；从第 375 条起就写进 **504/505 两个头**，并覆盖 520..1031 用户态环、1032..1152 内核环 | `m7642/probes/ts-init.c:49-52`（定义）与 `:93`（落点）vs `bb-read.sh` 的布局表 |
| 2 | 记录是 `M764 ts <秒>.<毫秒> <短语>\n` 文本，**不在解码器格式里** ⟹ 写成功也读不出来 | `probes/ts-init.c:90` |
| 3 | 没有 `boot` 计数、没有 header ⟹ 即使读到也分不清是哪一次上电 | 同上 |
| 4 | 上一版写"**已验证** p12 里能被 `strings` 找到 `M764 ts …`"、还列了 8 条"已实测短语"——实测**一条都没有**，项目里只有 `probes/ts-init.c` 自己那一处产生这种串 | `strings -n 4 ~/coding/m7642-build/p12/p12.bin \| grep -c "M764 ts"` → **0** |

### 3.7 旁观通道：**内核信标**在 `0x23090000` 的"跨复位拷贝" + 看门狗复位

本阶段 p12 落在 **MCI** 上（可信），但 p12 只回答"内核写到哪了"，**不回答"内核还活着吗"**：
一个挂死在 `eMMC`/网络/中断里的机器同样不再写 p12。而且 §3.3 第 2 条那条看门狗要在**没人按复位键**
时把机器带回来。（`RULES.md` §7："`NO RETURN` 当证据"；§3："判'没起来'必须另有**不依赖 Android** 的读数"。）
好消息：这条旁路**现成的，不用写一行代码**——内核信标已经在做：

| 项 | 事实 | 依据 |
|---|---|---|
| 谁在写 | 内核 `timer`（`postcore_initcall` 起，**不依赖 `/init`、不依赖块设备**），bootargs 的 `m7642_beacon_ms=200` ⟹ 每 200 ms 刷一次 | `arch/arm64/kernel/m7642-logdump.c:44-105`；`baseline/base005/kernel/patches/0114-arm64-dts-m7642-200-ms-beacon-by-default-while-the-e.patch` |
| 写到哪 | `0x23081000`（报告页，`ver=4`，`+0x20` 是 dmesg 长度）+ `0x23082000`（64 KiB 正文）+ **`0x23090000`：64 B 头 + 最多 `0x1f00` B 的 dmesg 尾巴**（`ver=6`） | 同上 `:38-88` |
| 为什么认 `0x23090000` | 它在**我们自己的保留窗口**（mboot dtb 区 `0x23000000..0x230fffff`）里，实测跨复位 **SURVIVED 2/2**；`0x23081000/0x23082000` 被信标自己重写，不能当载体（`0x28000000`/`0x41700000` 也活过，但在 Android 的 System RAM 里，可能被踩） | `notes/CHANNEL.md` §二（"SURVIVED 2/2"那张表）|
| 头格式 | `w[0]="M764"(0x4d373634)`、`w[1]=6`、`w[8]=正文长度`、`w[9]=jiffies`；正文自 `+0x40` 起，是**纯 dmesg 文本尾巴** | `m7642-logdump.c:75-88` |
| 我们的记录怎么进去 | `/init` 的 `BB_STEP/BB_DONE` 本来就同时打 `m7642: bb[..]S/R: …` 到 dmesg ⟹ **信标自动把最后 8 KiB 抄进这一页** | `base005/initramfs/init.c:751-767` |
| 谁来复位 | **`/init` 里 `wdt_set(70000)`**（`WDT_PA 0x1f006000`，RIU 写、`/dev/mem`，不碰 eMMC；见 `work/ts2/initramfs/init.c`）。覆盖 0.72 s 之后的全部挂点（MCI ~1.8 s、emac ~20 s、dropbear）；0→0.72 s 没覆盖，代价是那一段挂了要手动断电。**另一条路**是 bootargs `m7642_kwdt_ms=70000`（`early_initcall` 装，覆盖更全），但那要改板级 DTS，本阶段为了"单变量"没用它 | `base005/initramfs/init.c:212-238`（`wdt_arm_ms`/`wdt_disarm`）；`arch/arm64/kernel/m7642-wdt.c:10-89`；`CHANNEL.md` §二·补 |
| 为什么必须 warm reset | 断电就丢 DRAM（`tools/host/read-dmesg.sh:6`：**"do not power-cycle between our boot and this read"**）| 所以本阶段**不要**用 `tools/host/powercycle` |
| 怎么读回 | Android 里 `probeRW.ko addr=0x23090000 len=0x2000 op=r`，看 `ver=6` + 正文里有没有 `m7642: bb[` | `tools/host/read-cands.sh` 就是这么读的 |
| 局限 | 只有 **8 KiB 尾巴**，而且 eMMC probe 的 `MMCDBG` 噪声（1.8 s 之后）可能把第 1..4 条挤出尾巴。对策：第 6 条末尾补一句 `ladder 1..6 complete`，**它一定在尾巴里**；完整的 1..6 以 p12 为准 | 本表 |

**⟹ 判读变成二维**（p12 × DRAM 尾巴），三态才分得开：

| p12（`bb-read.sh`）| DRAM `0x23090000`（`ver=6` 正文）| 结论 |
|---|---|---|
| 有新 `boot`、有 `ini: …S: init up` | 有 `bb[..]S: init up` … `R: ladder 1..6 complete` | **两条通道全通** ⟹ 仪器成立，可以进第二步调网络 |
| 有新 `boot`、只有 `tick`、无 `ini:` | 有我们的记录 | 内核**落盘正常**，是**用户态那半边**没进环（kmsg/过滤/环满）⟹ 查 `bb_drain_kmsg` |
| header 停在旧的 `boot` | 有我们的记录 | 内核跑到了 `/init`，但**落盘这条路停了**（bblog 写不动 / MCI 挂住）⟹ 这是**仪器**故障，不是网络问题；先用 DRAM 那条继续，并把它记成一条待查 |
| header 停在旧的 | 尾巴里**一条 `bb[` 都没有**，`jiffies` 也旧 | `/init` 没跑 ⟹ 内核死在更早（DT/env/内核）|
| 两个都旧 | 旧 | 连信标都没跑起来 ⟹ 内核死得极早 |

---

## 四、第二步：最小网络（黑盒通了之后再做）

> ⚠ `ts2` 这一版**已经把它并进去了**（见 §三 顶部）：目的不是「先证明黑盒再碰网络」，
> 而是「用黑盒看网络卡在哪」。等这一版读完，若 §3.5 判据过了，本节就只剩记录作用。

**这一步才是本阶段的被测物**：介质通道就是用来"看见"它卡在哪的——网络起不来时，
每条打点都会落进 p12。短语可以直接沿用 `probes/ts-init.c:327-338` 里那几条
（`before if_up` / `eth carrier` / `eth NO carrier` / `eth up done` / `before sshd` /
`sshd forked` / `idle, waiting for ssh`）：**短语本身没错，错的是它当时自己写介质、自己造格式**；
现在同样这几句话只作为 `BB_STEP`/`BB_DONE` 的文本，走 kmsg → 内核 → p12。

只在第一步的基础上加：

- **busybox**（`/bin/busybox` + `/bin/sh` 软链）
- **dropbear**（静态，交叉编译的那份，1.5 MB）+ `/lib/ld-linux-aarch64.so.1`
- **三把 host key** + `/root/.ssh/authorized_keys`
- **`/etc/passwd` + `/etc/shadow` + `/etc/group`**
- **`/etc/m7642/sshd.sh`**
- `init` 里加：`if_up("eth0", ...)` → `bb_log(...)` → `start_sshd()` → `pause()`

**注意**：`eth0` 用的是**内建的 vendor emac**（`CONFIG_MSTAR_EMAC=y`），
**不是 `macb`**——`macb` 在这块板子上只能收不能发。

打点继续用同一套 `bb_log`（还是只发 kmsg），加网络那几条短语。

**网络通了之后**：ssh 能进、`dmesg -w` 能看、`insmod/rmmod` 能用 ⟹ 才允许做 §四·补（撤 MCI、上 FCIE）。

---

## 四·补、阶段 B：撤 MCI、正式测 FCIE（**网络通了才做**）

阶段 A 的介质通道是**借** MCI 的。一旦网络可用，就把这条"借来的"通道换掉：

| 项 | 怎么改 | 为什么 |
|---|---|---|
| eMMC | `CONFIG_MMC_MSTAR_MCI=n` + `CONFIG_MMC_MSTAR_FCIE=m` | 两者抢同一个控制器，MCI 必须在场外（`CURRENT-NEXT-STEPS` 旧话："FCIE 会抢同一个控制器"）|
| 模块 | **`CONFIG_MODULES=y`**（先改这个） | 否则 `FCIE=m` 会被 `olddefconfig` **静默提成 `=y`**，`insmod` 无从谈起（`RULES.md` 坑 4）|
| bootargs | **去掉 `m7642_bblog`** | MCI 没了，`bblog_init` 会在 `late_initcall` 里 `bb_open_wait(125)`（25 s）空等，把 `/init` 整体推迟 25 s，还反复试写 p12；最后只留一句 `never appeared`。留着它等于给自己加 25 s 噪声 |
| 观测 | **ssh + `dmesg -w`** 为主；崩了才用 `0x23090000` 信标 + `m7642_kwdt_ms` 看门狗 warm reset + `probeRW` | 网络本身就是阶段 B 的通道；DRAM 旁路只在"网络也一起死了"时用 |
| 看门狗 | 仍然带 `m7642_kwdt_ms=70000`（覆盖"sshd 起不来"这类早期挂死），但 **`/init` 在 sshd 起来之后立刻 `wdt_disarm()`**；之后**按实验装狗**：`insmod` 之前装 120 s、`insmod` 返回就 disarm | 否则狗会在 70 s 把正在用的 ssh 会话打断；而 `insmod` 正是最容易挂的一刻。现成写法可参照 `tools/host/wdtbite.sh`（把 `/dev/mem` 换成 Debian 里的同一段寄存器写）|

**阶段 B 的判据**（一条都不能少）：

1. `insmod mstar_fcie.ko` 后 dmesg 里八步 probe 齐全、无 `-ENODEV`/`-EIO`；
2. `cat /proc/partitions`（或 `ls /dev/mmcblk*`）出现新的块设备；
3. `dd if=<新设备> of=/dev/null bs=512 count=N` 能读出来（**这正是 FCIE 现在读卡失败的那一步**）；
4. `rmmod` 干净，且 `dmesg` 里没有 use-after-free / BUG；
5. 全程 ssh 没断——断了就是内核挂了，回到信标 + 看门狗那条路。

### 四·补.1 阶段 B 第一发实测（2026-12-10 22:3x，在线 insmod）

镜像 `ts3`（md5 `a08a7a5e…`，`Image` = `0xd40000`），相对 `base005` 只有这些变化：

| 项 | 值 | 备注 |
|---|---|---|
| 配置 | `CONFIG_MODULES=y`、`CONFIG_MODULE_UNLOAD=y`、`CONFIG_MMC_MSTAR_FCIE=m`、`CONFIG_MMC_MSTAR_MCI=n`、`CONFIG_MSTAR_M7642_EMMC_PLL=y` | 已回读 `.config` 确认 **`FCIE=m` 没被提成 `=y`**（坑 4）|
| DTS | `m7642.dtsi` 的 **`fcie` 节点 `disabled` → `okay`** | 这是**工作树里的改动**（备份：`~/coding/m7642-build/backups/m7642.dtsi.before-fcie-okay`）；上游系列仍保留 `disabled` |
| 模块 | `mstar-fcie.ko`（23,400 B，`depends=regmap-mmio`）+ `regmap-mmio.ko`（15,240 B） | 两个都进了 initramfs `lib/modules/7.4.0-rc6+/`，`insmod` 顺序必须先 `regmap-mmio` |

**实测（全部在 ssh 里做，没刷机换驱动）**：

1. `devmem` 先把狗装到 120 s（`0x1f006010=0xA800`、`0x1f006014=0x55D4`、`0x1f006000=1`）；
2. `insmod regmap-mmio.ko` → **rc=0**；`insmod mstar-fcie.ko` → **rc=0，没有挂死**；
3. probe 八步全过：`step 1 probe entered` … `step 8 mmc_add_host rc=0`；
4. `ls /sys/class/mmc_host/` → **`mmc0`**；`cat /proc/modules` → `mstar_fcie … Live`；
5. **但卡初始化失败**，而且每 10 s 重试一次：

```
[76.5] mstar-fcie 1f222600.mmc: timeout waiting for interrupt, int: 0000, status: 0008, ctrl: 0206
[86.5] … int: 0000, status: 0008, ctrl: 0206
[96.5] … int: 0000, status: 0000, ctrl: 0004
```

⟹ `/proc/partitions` 是空的（没有 `mmcblk0`）——**这就是"probe 全通、读卡失败"的现场**。

两个附带的观察（都不是这次要修的主线，但会影响判读）：

- **第二个 probe 失败是驱动自己干的**：``mstar-fcie mstar-fcie: error -16: can't request region … [mem 0x1f222600-0x1f2226ff]``
  —— 驱动在 `mstar-fcie.c:912` 又注册了一个叫 `mstar-fcie` 的"bypass probe device"，它去抢同一段寄存器，
  必然 `-EBUSY`。看到 `error -16` 不要当成 FCIE 挂了，**真正干活的是 `1f222600.mmc`**。
- **`/init` 被推迟到 ~28.7 s**：MCI=n 之后内核黑匣子 `bb_open_wait(125)` 会空等 25 s（已经在 §四·补 里预告）。
  下一步如果嫌它碍事，就把 bootargs 的 `m7642_bblog` 去掉。

日志留档：`~/coding/m7642-build/logs/ts3-fcie-insmod-20261210-2235.txt`。

**下一步（FCIE 命令路径）**，都在这份日志指的地方：

1. `mstar_fcie_request` 的等待循环在 `drivers/mmc/host/mstar-fcie.c:402-407`，超时会把 `REG_INT/status/REG_SD_CTL` 打出来 —— 现在有这三组值，可以逐个登记位定义（`status 0x0008`、`ctrl 0x0206`）对照 `REG_*` 宏；
2. 注意 DT 里**没有中断**，驱动走 `no interrupt described, polling the status register` 轮询分支 ⟹ 先证明"命令到底有没有发出去、时钟有没有真的到卡上"，而不是先怀疑响应；
3. `emmc_pll` 这次是新开的（`CONFIG_MSTAR_M7642_EMMC_PLL=y`），`clk_round_rate/set_rate` 的实际值要打出来（现在的日志里没有），那是"卡没时钟"最直接的反证。

### 四·补.2 时钟/DT 到底接上没有（2026-12-10 22:4x，实测）

用户问：「最新的 dts 和 emmc-pll 加载了吗，mstar-fcie 接到它上面了吗」。答案是**接上了，但接得没用**：

| 问题 | 答案 | 证据 |
|---|---|---|
| 新 DTS 生效了吗 | ✅ | 编进镜像的 `m7642-tcl-65s535d.dtb` 里 `mmc@1f222600` 是 `status = "okay"`（`dtc -I dtb -O dts` 解的）；**运行中的内核** `/proc/device-tree/fcie-dma-window/mmc@1f222600/status` = `okay` |
| 节点指向 pll 吗 | ✅ | 同一份 DTB 里 `clocks = <0x03>`，而 `phandle = <0x03>` 就是 `compatible = "mstar,m7642-emmc-pll"` 那个节点 |
| emmc-pll 驱动加载了吗 | ✅ | `.config` 里 `CONFIG_MSTAR_M7642_EMMC_PLL=y`；`/sys/bus/platform/devices/1f247e00.emmc-pll` 存在；PLL 寄存器 `+0x60=0x3D8`、`+0x64=0x24` 正好是表里 **200 MHz** 那一行 |
| fcie 拿到这个 clk 了吗 | ✅ | `of_clk_get()` 成功（`fcie->clk` 非空，否则 dbg 会打 `clk=-1`）；`clk_get_rate()` 返回 200 MHz，是**通过这个 clk 读到 PLL 的行** |
| **这个 clk 起作用了吗** | ❌ | 见下 **两条独立的死路** |

**死路一（时钟永远不动）**：`set_ios` 实测打印 `req=400000 round=200000000 set_ret=0 rate_now=200000000`。
请求 400 kHz，`clk_round_rate()` 却回 **200 MHz**，`clk_set_rate()` 回 **0**（"成功"）而速率不变。
根因是 `clk-m7642-emmc-pll.c` 的 `determine_rate` **只认表里那 16 行、最慢 20 MHz**（返回 `-EINVAL`），
而这个 clk 带 `CLK_SET_RATE_GATE`、又被 `clk_prepare_enable()` 一直持着（`mstar-fcie.c:840`，从不 unprepare），
CCF 于是回落到"保持当前速率"。**换言之：探头看起来一切正常，卡始终被 200 MHz 对着。**

**死路二（bypass 挂在原地）**：驱动在 probe 里把 PLL 置 bypass（`PLL_0x1A` bit10 = 1），
但**全文件再没有任何一处清它**（`grep PLL_BYPASS_BIT` 只有一处写 1）。探测注释自己写着
"identification 必须走晶体旁路"，可代码里既没在 init 之后清 bypass、也没有在 bypass 下过 400 kHz 的分频。

**厂方参照：厂方就是走 FCIE，而且就是这一段地址**（2026-12-10 22:5x 更正，先前一版写反了）。

先前我只看 `mmc0 -> drivers/mstar_mci` 就下结论"厂方不用 FCIE"，**是错的**：那个驱动**名字**叫 MCI，
里面的寄存器宏全叫 FCIE。用 `drivers/mmc/host/mstar-mci/eMMC_linux.h` 里的定义算一遍就一目了然：

```
RIU_BASE      = 0x1F200000            (eMMC_linux.h:62)
GET_REG_ADDR  = base + (bank << 2)    (shift 2, :47/:50)
FCIE0_BASE    = 0x1F200000 + 0x8980<<2 = 0x1F222600   ← 就是我们 DT 里的 mmc@1f222600
FCIE1_BASE    = 0x1F200000 + 0x8A00<<2 = 0x1F222800
EMMC_PLL_BASE = 0x1F200000 + 0x11F80<<2 = 0x1F247E00  ← 就是我们 DT 里的 emmc-pll
```

⟹ **厂方的 eMMC 栈（Android 的 `mstar_mci`，以及我们 `drivers/mmc/host/mstar-mci/` 那份移植）
驱动的正是 FCIE0 + eMMC PLL 这两个块**；`mstar-fcie.c` 是新写的第二个驱动，落在同一段寄存器上
——这就是文档里"FCIE 会抢同一个控制器"的真正含义。

**所以"厂方 FCIE 正常工作"的状态是有的、也抄得到**：22:4x 那次 Android 侧的 dump 就是
工作状态（`PLL+0x68 = 0x35`，bypass **清**；`SD_MODE=0x4`，即 8-bit 总线、空闲时 `clk_en=0`；
`SD_STS=0xff`；`FUNC_CTL=0x2`）。

**其它差异（供下一步用）**：`PLL+0x68` Android `0x35`（bypass 清）vs 我们 `0x435`；
FCIE `+0x5c/+0x60` Android `0x82FB` vs 我们 `0x0`（PHY/DLL 调校值，我们没写过）；
`+0x84` Android `0x9` vs `0x0`；`+0x6e4` Android `0x1000` vs `0x3000`。
完整两份 dump 在 `~/coding/m7642-build/logs/fcie-regs-android-vs-ts3.txt`。

**下一步（按这个顺序，一次只改一处，改完 .ko 直接 push 上机，不用重刷）**：

1. **给 `set_ios` 加"识别时钟"分支**：`ios->clock < 20000000` 时不碰 PLL、保持 bypass、只发 `clk_en`；
   `>= 20000000` 时清 `PLL_BYPASS_BIT` 再 `clk_set_rate` 表里的行。判据：`stat sts` 的
   `NORSP(0x8)` 是否消失——那会同时回答"命令有没有被卡听见"。
   （要改的是 `drivers/mmc/host/mstar-fcie.c` 的 `set_ios`；`prepare_enable` 之后必须 `unprepare`
   一次，否则 `CLK_SET_RATE_GATE` 永远挡住 `set_rate`。）
2. 若 NORSP 还在，再查 **pad/mux**：Android 的 `+0x5c/+0x60 = 0x82FB` 是我们完全没写过的 PHY/DLL 调校值，
   而我们的 `mstar_fcie_dll_calibrate()` 写的是别的寄存器；下一步把这两处对照厂方 m7322/t22 的 FCIE HAL 逐位核对。
3. 每一步都用同一套判据：`dmesg | grep -a "1f222600.mmc"`、`/proc/partitions`、`/sys/class/mmc_host/mmc0`。

### 四·补.3 时钟路径：识别时钟走的是 CLKGEN 的 300 kHz，不是 PLL（2026-12-10 23:0x）

厂方 `drivers/mmc/host/mstar-mci/` 里把这件事写得很清楚（**这份移植就是我们手里唯一的"能读卡"实现**）：

```
eMMC_linux.h:102  reg_ckg_fcie      = CLKGEN0 索引 0x64  (= 0x1f201790)
eMMC_linux.h:103  BIT_FCIE_CLK_GATING   BIT0
eMMC_linux.h:104  BIT_FCIE_CLK_INVERSE  BIT1
eMMC_linux.h:105  BIT_CLKGEN_FCIE_MASK  BIT5..BIT2      ← 时钟源分频档
eMMC_linux.h:106  BIT_FCIE_CLK_SRC_SEL  BIT6           ← 1 = eMMC PLL
eMMC_linux.h:214  BIT_FCIE_CLK_300K     = 0xD          ← 识别档
eMMC_linux.h:589  FCIE_SLOWEST_CLK      = BIT_FCIE_CLK_300K
eMMC_platform.c   eMMC_clock_setting(): 清 SRC_SEL、写 MASK=0xD 走 clock_gen；
                                        走 PLL 时才置 SRC_SEL 并清 MASK
```

⟹ 识别（400 kHz 级别）**必须**用 `SRC_SEL=0 + MASK=0xD` 的 clock_gen 档；PLL 最低只有 20 MHz。
我们的 `mstar-fcie.c` 从来没有写过 `0x1f201790`，所以卡一直在 bootloader 留下的
`SRC_SEL=1`（PLL 200 MHz）状态下被寻址——`NORSP` 就是这么来的。

**本轮两次修改（都是改 `.ko`、push 上机，没有重刷）**：

| 改动 | 依据 | 结果 |
|---|---|---|
| `FUNC_CTL` 写 `0x1002`（bit1 `SD_EN`）而不是 `0x1001`（bit0 `EMMC_EN`）| 厂方 `eMMC_hal_v5.c:700` 写的是 `BIT_SD_EN\|BIT_EMMC_ACTIVE` | `func=1002` 生效，**`NORSP` 不变** ⟹ 不是主因，但和厂方一致了 |
| `set_ios` 里 `clock < 20 MHz` 走 CLKGEN：`0x1f201790 = 0xB5`（`GATING\|0xD<<2`，`SRC_SEL=0`）| 见上表 | **`NORSP` 消失**：`status` 从 `0x0008` 变 `0x0000`；`ctrl` 里 `job_start`(bit6) **一直挂着**、`INT` 始终 0 ⟹ 作业**不再报错，但也永不完成** |

**新的卡点（下一轮从这里接着打）**：

1. `job_start` 一直是 1、`INT` 恒 0 ⟹ 控制器在等一个永远不来的应答/完成信号。要么卡没收到时钟/命令
   （那就是 **pad 路由**：厂方有 `eMMC_pads_switch(FCIE_eMMC_BYPASS)`，我们从没做过），
   要么命令根本没被发出（厂方先写 `FCIE_CMDFIFO_BASE_ADDR` 再触发，我们写的是 `REG_SD_CTL` 的位）。
2. 下一步两个候选，按信息量排序：
   - **`eMMC_pads_switch` 等价物**：在 Android 上把 eMMC 正在读写时的 `0x1f201790` 与 pad 相关寄存器抓下来对比；
   - **`reg_ckg_fcie_syn`（CLKGEN2 索引 0x0C）**：厂方 `clock_setting()` 里要求 `(BIT0|BIT1) == BIT0`，否则重写。

日志：`~/coding/m7642-build/logs/fcie-clock-fix-20261210-2300.txt`。

### 四·补.4 「pad switch 会锁死控制器」这条要降级为**未验证**（2026-12-10 23:1x）

用户指出：`eMMC_platform.c` 里那句"m7642 上跑 chiptop/emmcpll 写会锁死控制器"**是我们自己移植时写的**，
在没有文档的条件下可能是写错位或方法用错，然后被当成硬件事实。查了一遍，他说的对：

| 证据 | 事实 |
|---|---|
| 出处 | 那条注释来自提交 `a60cecea7a8d`（2026-12-05），依据是 `confirmed-facts.md` §34.47 |
| §34.47 原文 | "**两次上机都是 120/150 s 内 Android 没起来、无 stash 记录** ⟹ 内核挂死… 这一版**不可用**，且**没有产出任何数据**" —— 而且它是**一次性改了 3 处**（pads_switch 直接返回、PlatformInit 跳过 1.8V/PLL、clock_setting 强制 syn），**不是单点** |
| 同一份文档 §34.48 | 已经撤回过一个相邻结论（"`reg_ckg_fcie=0x6400` 不符合位定义" ⟹ 其实那是 LEGACY 慢时钟的**正常**配置）。**这正说明当时的判断不可靠** |
| 寄存器实测（本轮） | 三个 chiptop 位在**厂方 eMMC 正常工作的 Android 上也是 0**（`0x1f203db8/0x1f203dbc/0x1f203d40` 全 0），我们板上同样全 0 ⟹ 那条路径的写**要么是空操作、要么根本不需要**；"锁死"不能归因于它 |

⟹ **结论**：把"pad switch 会锁死"标记为**未验证**，不再把它当成不能碰的硬件事实；
但**本轮也不去写它**——因为工作正常的厂方板子上这些位就是 0，没有证据表明需要写。
真正该比对的是**命令发起路径**（厂方先写 `FCIE_CMDFIFO_BASE_ADDR` = `FCIE0+0x20<<2` = `0x1F222680`，
再触发），以及 `FCIE_DDR_MODE`/`SD_CTRL` 这些配置位。

同一轮还顺手确认了一件好事：**去掉 probe 里对 `PLL_0x1A bit10` 的置位之后，我们的 PLL 状态
从 `0x435` 变成 `0x35`，和厂方 Android 完全一致**（厂方那段置 bypass 的代码在 m7322 的 pad-switch 分支里，
m7642 上根本不会执行）。

日志：`~/coding/m7642-build/logs/fcie-pad-regs-compare-20261210-2318.txt`。

### 四·补.5 新基线 `base005-ns`（no storage）：早期网络 + dropbear，无存储驱动

固化在 `baseline/base005-ns/`（`META` / `apply-delta.md` / `fingerprints.txt` / `initramfs/` /
`kernel/config.used` / `dts/` / `artifacts/m7642-base005-ns.img`）。**用途**：调试存储相关、
或依赖存储的早期模块——从一个网络 shell 里 `insmod`，而不是从一次崩溃里猜。

| 项 | 值 |
|---|---|
| 配置 | `CONFIG_MMC_MSTAR_MCI=n`、不编 FCIE、`CONFIG_MODULES=y`、`CONFIG_MODULE_UNLOAD=y`；没有任何 `=m` |
| 启动链 | devtmpfs → kmsg → proc/sys/tmp/devpts → eth0 → carrier → dropbear(:22) → idle；**不挂 root、不 switch_root** |
| 自包含 | busybox（静态）+ dropbear（**静态**）+ 三把 host key + `authorized_keys` + `sshd.sh` 全在 initramfs 里，4.4 MB |
| 一键 | `ws.sh init base005-ns <ws>` → `ws.sh build <ws>` → `ws.sh image <ws>` → `boot-file.sh <ws>` |
| 产物 | 镜像 **不进 git**（33 MB 太大，仓库 .git 已 248 MB）；只记指纹：image md5 `e8a46897…`、`Image` = `0xd30000`（13.1 MB），用 `ws.sh image` 重出后对照 |
| 归档内容 | `META`（含**判据变更**）、`apply-delta.md`、`fingerprints.txt`、`kernel/config.used`（已去掉 `CONFIG_INITRAMFS_SOURCE`）、`initramfs/`（含 init.c + 编译好的 init + 静态 dropbear + host key + authorized_keys + sshd.sh）、`dts/` 对照拷贝；**没有 .img** |

**判据变了（这是本基线与 base005 最重要的差异，已写进 `META`）**：

1. ssh 进的是 **initramfs**，不是 Debian（`base005` 那条"`/etc/debian_version` = 13.x + debugfs
   里有 `m7642_wtbl_poke`"在这里**不适用**，本镜像没有 root 文件系统也没有 WiFi）；
2. **`/dev/mmcblk*` 不存在、`/proc/partitions` 为空**——存储缺席是判据的一部分，出现了才算出错；
3. `carrier=1` 且 `:22` 在 `/proc/net/tcp` 里是 `0A`；MAC `2c:e0:32:54:eb:a8`。

实测（2026-12-10 23:33）：ssh 通、`uname -r` = `7.4.0-rc6+`、`ls /dev/mmcblk*` = 无、
`/proc/partitions` 空、carrier=1，打点齐全（`no-storage baseline: /dev/mmcblk* absent by design`）。
`ws.sh init base005-ns <ws> && ws.sh build <ws>` 已从归档本身跑通（`ns-verify`，image_size 与 `ns1` 一致）。
提交：`7872cb1 baseline: add base005-ns (no storage: early emac + static dropbear)`。

**想看栈就把 `m7642_bblog_dmesg` 加到 bootargs**（默认不加）：实测 tick 每 5 s 一条、
61 s 时 `HANG?` + `sched_show_task` 栈 + `system_state` + `eth0` 统计全部进 dmesg，
`/init` 也从 ~25.6 s 提前到 ~0.14 s（不再等 p12）。做法、实测输出与代价写在 META 的
`want_the_stack` 段；原理见 **[BLACKBOX.md](BLACKBOX.md)**。

**两个已知噪声/坑（也在 META 里）**：

- `m7642: bblog: 179:12 never appeared`：bootargs 里的 `m7642_bblog` 在没有存储时白等 25 s，
  把 `/init` 推迟到 ~25.6 s；想省掉就把它从 bootargs 去掉；
- 本镜像**也答 ssh**，所以 `boot-file.sh --state` 会把它判成 `debian`、走 scp 路径失败；
  刷之前先 `powercycle` 回 Android。

### 四·补.6 FCIE 逐项对照厂方 `SendCmd`（2026-12-11 00:0x，静态）

把厂方 `eMMC_hal_v5.c` 的 `eMMC_FCIE_SendCmd()` 与我们 `mstar_fcie_request_setupcmd()` 逐行对了一遍：

| 项 | 厂方 | 我们 | 判断 |
|---|---|---|---|
| `SD_MODE` | `BIT_SD_DEFAULT_MODE_REG` = `BIT_CLK_EN` = **0x1** | `mode=0x0001`（clk_en + buswidth 0）| ✅ 一致 |
| CMD0（无响应）`SD_CTRL` | `BIT_SD_CMD_EN` = **0x4** | cmden → **0x4** | ✅ |
| CMD1（R3）`SD_CTRL` | `CMD_EN|RSP_EN` = **0x6** | 0x6（但见下） | ⚠ 我们多置了 bit9 |
| 错误检测位 | 厂方这条路径**不置** `BIT_ERR_DET_ON`(bit9) | 我们按 `MMC_RSP_CRC` 置 bit9 ⟹ 0x206 | ⚠ 差异 |
| 发命令前 | `eMMC_FCIE_ClearEvents()` | 我们写 `SD_STS=~0` + 读后清 `INT` | 近似 |
| 启动前等总线空闲 | `eMMC_FCIE_WaitD0High()`：轮询 `FCIE_SD_STATUS(0x34)` 的 `BIT_SD_CARD_BUSY`，要求**连续两次为 0**，且先 `SD_MODE |= BIT_CLK_EN` | **完全没有** | ⚠ 差异（实测卡这边 CARD_BUSY=0，但代码缺失）|
| 置 job start | `SD_CTRL = ctrl; SD_CTRL |= BIT_JOB_START` | `job_start` 字段 **force write** | 近似 |
| 命令 FIFO | `CMDFIFO(0..2)` = `0x1F222680/+4/+8`，word0 = `(arg>>24)<<8 \| (0x40\|idx)` | `REG_FIFO(0x80..)` 同样三字，`0x40\|opcode` + be32(arg) | ✅ 地址与编码一致 |
| 响应读取 | 同样从 CMDFIFO 读 | 同 | ✅ |

结论：**命令字的编码和 FIFO 地址是对的**，剩下的差异集中在"启动前/启动时"的三处：
`BIT_ERR_DET_ON`、`WaitD0High`、`ClearEvents` 的确切寄存器。

**下一步（用"能工作的 MCI 路径"当对照，而不是继续猜）**：

1. 建一个 `MCI=y` 的无 root 镜像（= `base005-ns` 的 config 加回 MCI，仍不挂 root），这样
   卡能被真正的厂方 HAL 驱动，而 `/proc/partitions` 会列出分区；
2. 从 ssh 里读这几组寄存器做 **before/after `dd` 一个块** 的对照：
   `0x1f22261c`(FUNC_CTL)、`0x1f22262c`(SD_MODE)、`0x1f222630`(SD_CTRL)、`0x1f222634`(SD_STS)、
   `0x1f203db8/0x1f203dbc/0x1f203d40`(chiptop 0x6E/6F/50)、`0x1f247e24/0x68/0x70/0x74`(PLL 0x09/1a/1c/1d)、
   `0x1f201790`(CLKGEN0)；
3. 把差异项逐一搬进 `mstar-fcie.c`（**一次一处**），每处都用"`job_start` 是否落下 + `INT` 是否置位"
   当判据——这就是现在这条卡点的直接指标。

---

## 五、必须遵守的既有事实

| 项 | 值 |
|---|---|
| **内核树** | `~/coding/m7642-build/kernel/linux-full`，分支 `rebased` |
| **当前 HEAD** | `7011308fcdf0`（含 watchdog 节点提交）|
| **base commit** | `36727e33dc6a7655d52370afb22696a0b418d70c`（v7.4-rc6-3）|
| **板子 IP** | `192.168.10.61`，adb `:5555` |
| **SSH key** | `~/coding/m7642-build/keys/id_m7642` |
| **p12 设备** | Android 里 `/dev/block/by-name/dtb`（=`mmcblk0p12`），Linux 里 `/dev/mmcblk0p12` |
| **p12 布局** | 真 DTB = 块 0..45（23,283 B）；黑匣子头 504/505、用户态环 520..1031、内核环 1032..1543（详见 §3.0）|
| **黑匣子读回** | `tools/host/bb-read.sh`（只认 512 B 二进制记录；`--raw` 需 blk 496 起的窗口）|
| **内核侧看门狗** | bootargs `m7642_kwdt_ms=N`（`early_initcall` 装、`m7642-wdt.c`）；`m7642_kwdt_keep` 只是自测用 |
| **内核信标** | bootargs `m7642_beacon_ms=200`（`base005` 默认）：`0x23081000` 报告页(ver=4) / `0x23082000` 64 KiB 正文 / **`0x23090000` 跨复位拷贝(ver=6，64 B 头 + 8 KiB 尾巴)** |
| **内核黑匣子** | bootargs `m7642_bblog=5000`（`base005` 默认）：5 s 一次 tick，第 12 次（≈60 s）打 `HANG?` + `sched_show_task` 栈 |
| **emac probe 时序** | bootargs `m7642_emac_late`（`base005` 默认）把 emac probe **推迟 20 s** ⟹ `eth0` 约在 **20 s** 出现（`mdrv_emac_v3.c:5166-5171`）|
| **刷机脚本** | `tools/host/boot-file.sh <tag>`（scp → p26 → 校验 → 打 BCB → 切插座）|
| **切插座** | `tools/host/powercycle`（断电 12 s → 通电 → 红外 POWER）|
| **环境检查** | **刷之前务必** `tools/host/boot-file.sh --env-check` |
| **正确的 recoverycmd** | `mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000` |
| **修 env** | `tools/host/boot-file.sh --env`（**不要**用 `clear-bcb.sh`）|
| **env 回滚块** | `~/coding/m7642-build/logs/boot-file/rollback-185404.bin` |

---

## 六、坑（都是真踩过的）

1. **开发树不能剪节点** ✗
   `linux-full` 的 `m7642.dtsi` 里有**私有节点**（`fcie`、`ehci1..3`、`usb_phy1..4`、
   `usb_dma_window`、`xiu_timeout`），**私有驱动全靠它们**。上游化用的干净版放在
   **worktree** 里，两棵树不要互相污染。

2. **刷不进去的经典原因：`recoverycmd` 被重置** ✗
   板子重刷后 mboot env 会回到原厂值，`boot-file.sh` 刷的镜像**从未被加载**，
   表现是「进原厂 recovery，显示没有指令」。**每次都先 `--env-check`**。

3. **`CONFIG_WATCHDOG_HANDLE_BOOT_ENABLED`**
   如果开了 `CONFIG_MSC313E_WATCHDOG=y` 且启用了 `WATCHDOG_HANDLE_BOOT_ENABLED=y`，
   内核会在 boot 阶段喂狗；两者配对不当会让板子 30 s 后复位、永远到不了用户态。
   **第一步不要开 `CONFIG_WATCHDOG*`。**
   ⚠ 但这**不等于**不用狗：§3.7 用的是 bootargs `m7642_kwdt_ms=70000`——走 **RIU 寄存器**
   （`m7642-wdt.c` 的 `early_initcall`），`CONFIG_WATCHDOG` 是 `n`，两者不是一回事。

4. **`FCIE=m` 会被静默提成 `=y`**
   如果 `CONFIG_MODULES` 没开，`=m` 会被 `olddefconfig` 改成 `=y`。
   **`ws.sh set` 之后一定要回头 `grep` `.config` 确认。**

5. **`/tmp` 每个 shell 都被清空**
   临时文件一律放 `~/coding/m7642-build/`，不要放 `/tmp`。

6. **`git add` + `--amend` 会提交到 HEAD**
   改**中间**某个提交的文件内容时，`--amend` 会把改动并进**最后一个**提交。
   补丁切分错了就**从头重建 worktree**，别试图 amend 修补。

7. **`format-patch` 出来后检查 `Subject:`**
   必须确认是 `[PATCH vN n/M]`。上一版 v2 SoC 就是这样发出去的（少了 `v2`）。

8. **手改补丁文件时 hunk 头计数要同步**
   改完必须 `git apply --check` 验。

9. **黑匣子的位置和格式不能自造** ✗（`ts` 就栽在这里）
   现役解码器只认 `bb-read.sh` 那套（§3.0）。**换格式 = 失去读数**，
   而且"没记录"会被误读成"没启动"（`RULES.md` §3：判"没起来"必须有**不依赖 Android** 的读数）。
   同理：**空目录不能丢**（`git` 不存空目录，丢了 `/dev` 后 `mount devtmpfs` 失败，
   整机看起来像"挂住"，`RULES.md` §7）。

10. **整机重刷（U 盘救砖 / 升级包）会把 p12 尾部清掉**
    实测 2026-12-10：重刷后 `bb-read.sh` 两个头都是 `MISSING/blank`、两个环全零，
    而块 0 的真 DTB 完好（`d00dfeed`，23,283 B）。⟹ **重刷后的第一发 boot 号从 1 开始**，
    别拿它跟历史 boot 号比大小。

11. **把被测物当唯一观测通道** ✗
    通道一旦建在被测代码上，"它不写"就只是"没变化"，和"内核没启动"是一个样子。
    **本阶段没事**：p12 走的是 **MCI**（`base005` 的已知可用驱动），被测物是最小网络。
    **阶段 B 就有事**：撤掉 MCI 之后 p12 通道消失、FCIE 又是被测物，所以那时必须走
    ssh + `dmesg`，崩了再用 `0x23090000` 信标 + 看门狗（§3.7、§四·补，`RULES.md` §7）。

12. **用断电取回证据** ✗
    `tools/host/powercycle` 会清掉 DRAM（`read-dmesg.sh:6`）；DRAM 通道只认 **warm reset**
    （看门狗 / panic）。本阶段由 `/init` 的 `wdt_set(70000)` 让狗自己复位（判据里有明确一行）；
    **只有 p12 已经读到手、或者彻底不指望 DRAM 时**才断电。

---

## 七、当前完成度（截至交接时）

| 内容 | 状态 |
|---|---|
| **clk**（eMMC PLL，binding + driver）| **已发出** ✓ `<20261210082710.7-1..3>` |
| **wdt v1**（独立驱动）| 已发出、**已被 v2 取代** |
| **wdt v2**（合并进 `msc313e_wdt.c`）| **已发出并上机验证** ✓ `<20261210115236.7-1..3>` |
| **v2 SoC**（4 补丁）| 已发出 ✓ 但 subject 缺 `v2` `<20261210125000.7-1..5>` |
| **FCIE 驱动** | probe 八步全通，**读卡仍失败**，未上游 |
| **黑匣子（内核→介质）** | ✅ 长期在用，`bb-read.sh` 可解（12-09 实测 boot 304、44 条 `ini:`）|
| **黑匣子（用户态只发 kmsg）** | ⚠️ 代码在 `base005` 里，但运行时开关 `/etc/m7642-kmsg-only` **从未在任何基线里启用过** ⟹ 本次第一步改用**编译期**开关把它验掉（§3.3.1）|
| **阶段 A：MCI + 介质 → 调最小网络** | ✅ **已达成**（第三发，ssh 可用；三轮记录见 §3.5.1–3.5.3）|
| **ts2 产物** | `~/coding/m7642-build/out/m7642-ts2.img`；当前可用的一发 md5 **`08a685b6…`**（`Image` = `0xd00000`，远低于 `0x1010000` 已知可用线）；initramfs 4.5 MB / 20 项；config 未改（`base005` 原样，MCI=y）|
| **ts2 改了什么** | 只有 `initramfs/init.c`（整个重写）+ 删 WiFi 负载 + 加 dropbear/登录件；**bootargs 与 config 都是 `base005` 原样** |
| **阶段 B：撤 MCI、`FCIE=m` + ssh `insmod`** | ✅ 在线 insmod 成立（probe 八步过、`mmc0` 出现）；**卡初始化仍超时**（`status 0008 ctrl 0206`），见 §四·补.1 |

**已上机验证过的**：watchdog（`wdctl` → `MStar watchdog`，30 s 超时，不喂会复位）。
**未验证**：`ts2` 的黑盒打点、最小网络。

---

## 八、板子当前状态（2026-12-10 21:2x 实测）

- `tools/host/boot-file.sh --state` → **`android`**；`ping 192.168.10.61` 通。
- `tools/host/bb-read.sh` → **两个头都是 `MISSING/blank`，两个环全零** ⟹
  重刷已经把 p12 尾部清空（§六.10）；块 0 的真 DTB 完好。
- ⟹ **黑匣子现在是"干净起点"**：`ts2` 那一发的内核头 `boot` 会是 **1**。
- **`preflight.sh` 现在 STOP**：`recoverycmd` 四条全 MISMATCH（没有 `mmc erase.p misc`、
  没有 `run stagecmd`、load 地址还是 `0x25000000`、dtb 读到 `0x23000000`）⟹ 重刷确实把 env
  打回原厂了（§六.2）。**刷 `ts2` 之前必须先 `tools/host/boot-file.sh --env`**（会先存回滚块）。
- `tvstate` 也因同一原因 MISMATCH；`recovery slot == factory`、`BCB clear`、`p2/p7/p8` 都 PASS，
  说明板子本身是好的。
