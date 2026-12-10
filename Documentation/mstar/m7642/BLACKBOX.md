# BLACKBOX.md —— eMMC 黑匣子：原理、方法、实现、读回与判读

> 写这份文档的原因：这套东西是分好几轮试出来的，散在 `RULES.md` §13.2、`CURRENT.md`、
> `notes/06-ethernet.md`、`CURRENT-NEXT-STEPS.md` §3 和三个源码文件里。下一个人（或下一个对话）
> 为了重新搞清"记录到底怎么写进 p12、怎么读回来"翻了很多历史记录。**以后只看这一份就够。**

---

## 一、为什么需要它

这台电视**没有串口**（拆机才能引，不拆）。而需要观测的故障几乎都是"硬挂"：

| 失效的候选通道 | 为什么不成立 |
|---|---|
| `printk` / dmesg | 在 DRAM 里；Android 启动会把它清零，硬挂后拿不到 |
| DRAM 报告页 `0x23081000` / 日志页 `0x23082000` | 同上，而且被内核信标自己每 200 ms 重写 |
| panic / pstore | 硬挂不 panic；`hung_task_panic` 对"CPU 在自旋"也无效 |
| 复位后重读 DRAM | 只有 **warm reset** 能留；`powercycle`（断电）一定丢 |

⟹ 唯一"复位后仍然在"的地方是**介质**（eMMC 分区），而写它有前提：控制器得活着。
这就是为什么观测通道本身经常是被测对象的一部分——这件事的正确处理办法见 §六。

---

## 二、两条通道（都在内核侧，各有各的用途）

| | **p12 介质环** | **DRAM 信标拷贝** |
|---|---|---|
| 落点 | `mmcblk0p12`（dtb 分区）尾部 | 物理页 `0x23090000` |
| 谁写 | 内核 `arch/arm64/kernel/m7642-bblog.c` | 内核 `arch/arm64/kernel/m7642-logdump.c`（timer） |
| 记录单位 | 512 B 结构化记录（带 boot/seq/毫秒） | 64 B 头 + 最多 8 KiB 的**原始 dmesg 尾巴**（文本） |
| 容量 | 512 条 × 2 个环（用户态半边 + 内核半边） | 一次快照，覆盖写 |
| 跨复位 | ✅ 断电也在 | ⚠ 只保证 warm reset；**实测会被 Android 启动覆盖** |
| 适合 | "走到第几步"，多次上电的历史 | "最后几行 dmesg 原文"（含别的子系统的报错） |
| 读法 | `tools/host/bb-read.sh` | Android 里 `probeRW.ko` 读物理内存 |

**用户态一行代码都不用碰介质**：它只写 `/dev/kmsg`，内核负责落盘。这条分工是硬规定，
理由见 §七.3。

---

## 三、p12 介质通道

### 3.1 为什么是 p12

`p12` = `dtb` 分区，1 MiB。真 DTB 实测 **23,283 B（`totalsize=0x5af3`，块 0..45）**，
尾部是死区；mboot 整块读入 RAM 时只解析 `totalsize` 以内的内容，所以尾部可以写。
（早期文档写"前 10 块是真 DTB"是**错的**；按块算是 0..45。）

### 3.2 分区内布局（**这是唯一权威表**）

| 块 | 用途 |
|---|---|
| 0..45 | 真 DTB（**绝不能写 offset 0**） |
| 112..119 | `/init` 自己的 I/O 阶梯 scratch |
| 128..135 | `m7642_emmc_wtest` scratch |
| **504** | **用户态黑匣子头**：`magic "6BB4" / ver / boot / next` |
| **505** | **内核黑匣子头**：同格式，**独立计数器** |
| 512..519 | `m7642_emmc_rdladder` "最后一步"标记 |
| **520..1031** | **用户态环**：512 条 × 512 B = 256 KiB |
| **1032..1543** | **内核环**：512 条 × 512 B = 256 KiB |

⚠ 见 §7.6：旧方案把环放在 `129..1152`（129 + 1024），会把 504/505 两个头和两个环全盖掉。

### 3.3 记录格式（512 B，小端）

```
+0x00 u32 magic   0x3436374d  "M764"
+0x04 u32 ver     1
+0x08 u32 tag     1=step 2=result 3=text
+0x0c u32 boot    上电计数（每一发 +1）
+0x10 u32 seq     本发内递增
+0x14 u32 ms      开机毫秒
+0x18 u32 len     文本长度
+0x1c u32 rsv
+0x20 char text[480]   不要求 NUL
```

### 3.4 谁写：只有内核

`m7642-bblog.c` 的 `late_initcall(m7642_bblog_init)`：

1. bootargs 里没有 `m7642_bblog` → 整个通道不启动；
2. `bb_open_wait(125)`（最多 25 s）等 `179:12` 出现；**等不到就放弃**（默认行为）；
3. 打开后读头：头无效则初始化（boot=0），有效则 `boot++`；`next=0`；
4. 第一条记录永远是 `kernel <linux_banner>`（带 kbuild 计数，用来区分构建）；
5. 有 `=NNN` 时排一个 `delayed_work`（tick），每 NNN ms 一次。

tick 干三件事：把 kmsg 里带标记的行抄进环（§3.5）、写一条 `tick N ms: boot/next`、
第 12 次（≈60 s，5 s 周期）时打一次 `HANG?` 现场：`init`/`swapper/0`/`kthreadd` 的
`state/on_cpu/pc`，外加 `sched_show_task(init)`（**栈打到 dmesg，再由信标带走**）、
`system_state`、`eth0` 的 `tx_pkts/rx_pkts/...`。

### 3.5 用户态 → 内核的协议（`/dev/kmsg` 标记）

用户态每条记录写一行：

```
m7642: bb[<boot>/<next>]S: init up, pid=1
m7642: bb[<boot>/<next>]R: if_up rc=0 after 55 ms, IFF_UP=1 (retries=0)
m7642: bb[<boot>/<next>]T: <整行 dmesg，仅调试用>
```

内核的 `bb_dumper_dump()` 只收满足这些条件的行（**顺序写死，改格式就收不到**）：

1. **必须含子串** `m7642: bb[`（不是前缀匹配——`kmsg_dump_get_line()` 会在前面加
   `[  72.635981] ` 时间戳）；
2. `]` 后第 1 个字符是 `S` 或 `R`；**`T` 一律丢弃**（整行 dmesg 会在几秒内把叙事挤出环）；
3. 以 `t: ` 开头的（dmesg 镜像）丢弃；
4. 抄进 RAM 队列（64 × 200 B），**在 workqueue 里**再写介质——拷贝步里**不许 I/O、不许睡眠**。

### 3.6 开关

| bootargs | 效果 |
|---|---|
| 无 `m7642_bblog` | 整个通道不启动 |
| `m7642_bblog` | 只写一条 `kernel <banner>`，不排 tick |
| `m7642_bblog=5000` | 每 5 s 一次 tick（≈60 s 出 `HANG?`）|
| `m7642_bblog_dmesg` | **没有介质也跑 tick/HANG**：所有记录改用 `pr_info` 打到 dmesg（信标会把尾巴带走）。默认关闭；没有周期时自动取 5 s。**没有存储驱动的镜像（如 `base005-ns`）要看栈就靠它** |

`/etc/m7642-kmsg-only`（initramfs 里的空文件）：让 `/init` **不**打开 p12，只发 kmsg
（一个分区两个写者的老方案就是在这里被关掉的）。

### 3.7 读回

```sh
tools/host/bb-read.sh                    # Android 里拉 p12 的 blk 496..1560，解两个头 + 两个环
tools/host/bb-read.sh --raw <img>        # 解已经拉下来的镜像
tools/host/bb-read.sh --clear            # 只清 ring 游标，保留 boot 计数
```

- 拉取窗口是 **blk 496..1560**；`--raw` **只认这个基址**。整盘 `dd` 出来的 1 MiB 要先
  `dd bs=512 skip=496 count=1065` 切一下，否则两个头都显示 `MISSING/blank`（踩过）。
- 输出形如：
  ```
  == userspace header: magic=ok ver=1 boot=335 next=10253
  == kernel   header: magic=ok ver=1 boot=343 next=84
  == 1024 records, boots 276..343
    boot 343 seq  0   text  ...  kernel Linux version 7.4.0-rc6+ ...
    boot 343 seq  1   text  ...  ini: [    0.386722] m7642: bb[0/0]S: init up, pid=1
  ```
- `ms` 字段是开机毫秒（`bb-read.sh` 打印时会再乘/除，看到 `4294xxxxx.000ms` 是它自己的
  换算 bug，不是记录错了）。

### 3.8 怎么判

| 看到什么 | 含义 |
|---|---|
| 内核头 `boot=` **比上一发 +1** | 这一发**到过** `late_initcall`（即内核活着跑完了 initcall） |
| 内核头不变 | 内核没到 `late_initcall`，或 `m7642_bblog` 没开，或介质没出现 |
| 环里有 `ini: … S: init up` | 用户态跑起来了，且 kmsg 抄写链通了 |
| 只有 `tick`、没有 `ini:` | 内核活着，但用户态那半边没进环（kmsg 没写成 / 被过滤） |
| 出现 `HANG? …` | 到 60 s 时有任务卡住（或只是心跳，看 `state/on_cpu`） |

**"没有记录"永远不等于"没跑"**——先确认这一发 boot 号有没有动，再谈别的。

---

## 四、DRAM 通道

### 4.1 报告页 + 日志页（不能当跨复位载体）

`0x23081000`（`M764` + `ver=4`，`+0x20` = dmesg 长度）和 `0x23082000`（≤64 KiB 正文）
由内核信标每 200 ms（`m7642_beacon_ms=200`）重写。

### 4.2 跨复位拷贝 `0x23090000`（**要读就看这一页**）

```
+0x00 u32 magic 0x4d373634 "M764"
+0x04 u32 ver   6        （4=报告页，6=这个跨复位拷贝）
+0x20 u32 len            正文长度（≤ 0x1f00）
+0x24 u32 jiffies        新鲜度
+0x40 正文：**dmesg 的最后 8 KiB 原文**
```

它落在 mboot 的 dtb 保留窗口内（`0x23000000..0x230fffff`），CHANNEL.md 实测跨复位
**SURVIVED 2/2**（`0x28000000`/`0x41700000` 也活过，但属于 Android 的 System RAM，可能被踩）。

读法（Android 侧，**厂方模块**，不经过我们的驱动）：

```sh
adb push probes/probeRW/probeRW.ko /data/local/tmp/
adb shell 'su -c "insmod /data/local/tmp/probeRW.ko addr=0x23090000 len=0x2000 op=r"'
adb shell 'su -c "cat /data/local/tmp/probeRW.out"'
```

> `probeRW` 的**读发生在 `rmmod` 时**（`proberw_exit`）；只 `insmod` 不会产出 `.out`。

### 4.3 两个实测边界

1. **Android 启动会覆盖它**：2026-12-10 一次 `powercycle` 之后读回来的是
   `0af30100 …`（无任何文本），不是我们的记录 ⟹ 想读 DRAM 就**只能 warm reset**，
   且最好尽快读；
2. 只有 **8 KiB 尾巴**：任何在你要看的那几行**之后**的 dmesg（例如 `m7642w:` 的
   emac 逐寄存器打印）都会把它们挤掉。对策：把结论性的一行放在最后，或者过滤。

---

## 五、谁按复位键（否则记录写好了也没人去读）

| 手段 | 覆盖范围 | 说明 |
|---|---|---|
| `/init` 里 `wdt_set(120000)` | `/init` 起来之后的一切 | `WDT_PA 0x1f006000`，RIU 写；`:22` 监听成功即撤（`wdt_set(0)` 只清超时，**不许**再 load 计数，否则立刻复位）|
| bootargs `m7642_kwdt_ms=N` | `early_initcall` 起，**连 `/init` 之前**都覆盖 | `arch/arm64/kernel/m7642-wdt.c`；`m7642_kwdt_keep` 仅自测用 |

⚠ tick 值是 **ms × 12000**：120 s = `0x55D4A800`（low `0xA800` / high `0x55D4`）。
手算错过一次（写成 `0x0004_4E20` ≈ 23 ms），板子当场就复位了——**也算验证了狗真的咬**。

---

## 六、用被测物记录被测物：这条循环依赖怎么破

介质通道要经过 eMMC 驱动。**测 eMMC 的时候，"它不写"和"内核没跑"长得一模一样**，
所以：

1. 通道要么建在**已知可用**的驱动上（例：调网络时用 `MCI` 记录，被测物是网络）；
2. 要么另开**不依赖块层**的通道：`0x23090000` 的信标（内核 timer，不碰块设备）+ 看门狗；
3. 阶段切换时请显式说明"从现在起介质通道不存在了"，否则下一个人会把"静默"读成"挂了"。

---

## 七、坑（每条都有代价）

1. **`O_APPEND` 对块设备无效**；必须 `lseek`/`pwrite` 到明确偏移。
2. **每条都 `fsync` ≈ 30 ms**：65 KiB dmesg 切成 164 条 ≈ 5 s 不间断 eMMC 写，
   2026-11-29 boots 168..175 **连续 8 发都停在转储开始处**。修法：批量模式（不镜像 kmsg、
   末尾一次 `fsync`、每 32 块留进度）。
3. **两个写者一个分区**：用户态直写 + 内核 bblog 同时写，块层报
   `BUG: scheduling while atomic: kworker/1:1 Workqueue: events bb_tick`；
   而且用户态那半边从 boot 588 起就再没写进去过（记录全在 dmesg、一个字节没上介质）。
   ⟹ 规定：**只有内核写介质**，用户态只发 kmsg。
4. **`kmsg_dump_desc()` 不能用来抄**：它会调用**所有** dumper，包括 pstore ⟹ 每 5 s 重写
   ramoops，真 panic 时记录就没了。只用我们自己的拷贝步。
5. **拷贝步里不许 I/O/睡眠**：环写会 sleep（`kernel_write → … __block_write_begin_int`）。
6. **自己造格式 = 失去读数**（`ts` 就栽在这）：`bb-read.sh` 只认 512 B 结构；
   自造文本格式读不出来，于是"读不到"和"没启动"分不开。**连带**：环的位置也不能自己挑，
   129 起、长 1024 会盖掉 504/505 两个头与两个环。
7. **`bb-read.sh --raw` 只吃 blk 496 起的窗口**（见 §3.7）。
8. **DRAM 页会被 Android 覆盖**（见 §4.3）。
9. **没有介质时 bblog 默认放弃**：`bblog: 179:12 never appeared`，同时**连 tick 和
   `HANG?` 栈都没有**。要栈就加 `m7642_bblog_dmesg`（§3.6）。

---

## 八、现役代码地图

| 文件 | 作用 |
|---|---|
| `arch/arm64/kernel/m7642-bblog.c` | 介质通道：头/环/记录、kmsg 拷贝、tick、HANG dump、`m7642_bblog_dmesg` |
| `arch/arm64/kernel/m7642-logdump.c` | DRAM 信标：`0x23081000/0x23082000` + `0x23090000` 跨复位拷贝（ver=6） |
| `arch/arm64/kernel/m7642-wdt.c` | `m7642_kwdt_ms` / `m7642_kwdt_keep` |
| `initramfs/init.c` 的 `kmsg()/bb_log()` | 用户态写 kmsg（`m7642: bb[...]S/R:`） |
| `etc/m7642/sshd.sh` 的 `bb()` | 让 shell 脚本也能进同一个环 |
| `tools/host/bb-read.sh` | 解码两个头 + 两个环 |
| `probes/probeRW/` | Android 侧读物理内存（信标） |

行号别硬记：`grep -n "BB_HDR_BLK\|KEEP_PA\|early_param(\"m7642_bblog" 一下就有。

---

## 九、加一条新打点（recipe）

```c
/* C（/init） */
BB_STEP("settle 10 s before touching %s", ifname);
rc = if_up(ifname, ip, prefix);
BB_DONE("if_up rc=%d after %d ms", rc, elapsed);
```

```sh
# shell
printf 'm7642: bb[0/0]R: my step: %s\n' "$x" > /dev/kmsg
```

```c
/* 驱动内部：不要用 m7642_bb_log()（它会自己 fsync，把 probe 从 3.6 s 拖到 12.9 s），
   用 pr_info；要看的话由信标带走，或在 /init 里读出来再 BB_DONE。 */
pr_info("mstar-fcie: step 8 mmc_add_host rc=%d\n", ret);
```

验证：`bb-read.sh` 里出现 `boot <新号>` 与你的文本；`dmesg | grep "m7642: bb"` 也能看到同一行。

---

## 十、快速上手（三条命令）

```sh
tools/host/boot-file.sh <ws>     # 从 Android 状态刷入并上电
# 板子不回来时：先 powercycle 回 Android（warm reset 才能读 DRAM）
tools/host/bb-read.sh            # 介质：两个头 + 两个环
tools/host/readback.sh           # 或 probeRW 读 0x23090000：dmesg 尾巴
```

---

## 十一、证据索引（想核对时看这些）

| 事实 | 出处 |
|---|---|
| 通道能出数：`boot=304`、44 条 `ini:` | `~/coding/m7642-build/logs/bb-20261209-191134.img` |
| 用户态半边失效（boot 588 之后） | `notes/06-ethernet.md:2240`、`baseline/base005/initramfs/init.c` 的 bb 段注释 |
| 密集 `fsync` 卡死（boots 168..175） | `RULES.md` §7 对应行 |
| 只允许内核写介质（`scheduling while atomic`） | `m7642-bblog.c` 里 `bb_drain_kmsg()` 上方的注释 |
| `0x23090000` 跨复位存活 2/2 | `notes/CHANNEL.md` §二 |
| Android 会覆盖 `0x23090000` | `CURRENT-NEXT-STEPS.md` §3.7（12-10 实测） |
| 自造格式读不出来（`M764 ts`） | `CURRENT-NEXT-STEPS.md` §3.6（`strings | grep -c` = 0） |
| 端点实测：三轮 ladder / dropbear 属主 / 时钟 | `CURRENT-NEXT-STEPS.md` §3.5.1–3.5.3、§四·补.1–.5 |
