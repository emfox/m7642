# M7642 交接通路 —— 逐步静态确认记录（2026-12-09 11:00）

> 每一步都标了**依据**（文件:行号 / 实测 / 先前记录）。没依据的写"待确认"，不写推测当结论。

## 0. 关键常量（本次从 `build-postmmu.sh` 实测打印，7.4-rc6 镜像）

```
_text            = 0xffffffc080000000      KADDR(内核 PA)   = 0x20280000
primary_entry    = _text + 0x83a038        PRIMARY_ENTRY_PA = 0x20aba038
tramp 落点       = Image + 0x6b6c00        TRAMP_AT         = 0x6b6c00
  入口 _start     = +0x00 (world A)          TRAMP_PA_ENTRY  = 0x6b6c00
  _start_kva      = +0x10 (world B)          TRAMP_KVA_ENTRY = 0x6b6c10
  _start_fdt      = +0xc0                    TRAMP_FDT_ENTRY = 0x6b6cc0
  公共路径 1:     = +0x110
  save            = +0x400   restore = +0x500   save1/2/3 = +0x900/0x960/0x9c0
  _start_fdt_tail = +0xa40 (br PRIMARY_ENTRY_PA)
abort 桩          = Image + 0x1400000  → PA 0x21680000
  handover_phys   = +0x200             → HANDOVER_PA = 0x21680200
BOOT_ARGS_PA = 0x20c64000   IMAGE_START_PA = 0x20290000   IMAGE_END_PA = 0x20dc0000
SAVE_PA      = 0x20d35000   TABLE_PA       = 0x20d34000   KIMAGE_OFFSET = 0xffffffc05fd80000
容器：ANDROID!  kernel_size=0x1400800  kernel_addr=0x20280000  ramdisk_size=0  page=2048
```

依据：`build-postmmu.sh` 输出的 `defs:` 行、`tramp-entries.env`、`tramp-postmmu.S` 的 `.org`、
`mk-multi.sh:6-10` 的入口表、`abort-postmmu.S:4-12,15-16`、实测容器头。

## 1. 逐步流程

| # | 步骤 | 具体动作与地址 | 依据 |
|---|---|---|---|
| 0 | 门禁 | `tools/host/preflight.sh` 必须 `OK -- safe to flash` | RULES §8:189、:198 |
| 1 | 放镜像 | `boot-file.sh <img>` 把镜像 push 到 Android `/data/local/root/boot/our.img`（= mboot `/local/root/boot/our.img` = Debian `/boot/our.img`），双向 md5 校验 | RULES §1:18-20；`boot-file.sh:35-37,107-111` |
| 2 | 打 BCB | `printf boot-recovery \| dd of=/dev/block/by-name/misc bs=1 conv=notrunc`（p6 偏移 0）| `boot-file.sh:72` |
| 3 | 复位 | `tools/host/powercycle`：插座断 10 s → 通 → 3 s → IR `POWER` **一次**（IR 是 toggle）| RULES §2:47 |
| 4 | mboot 选路 | 见 `misc`=`boot-recovery` ⟹ 走 recovery 路径，执行 env 的 `recoverycmd`（env 在 `MPOOL` +0x2E0000 / 备用 +0x2F0000）| RULES §5:108、§2:50-52 |
| 5 | ext4load | `ext4load mmc 0:26 0x45000000 /local/root/boot/our.img` —— 32 MB 容器读进 **PA 0x45000000**（`mmc 0:26` = p26 = userdata，其 ext4 根 = Android `/data`）| env 实测；`RULES §1:27` |
| 6 | stagecmd | `mmc read.p 0x30000000 boot 0x2000000` —— **boot 槽** 32 MB 读进 **PA 0x30000000**，供交接桩拷回 | `RULES §7:131`（缺它交接必失败）|
| 7 | bootm | `bootm 0x45000000` —— mboot 解析 `ANDROID!` 头，把 payload 搬到 **`kernel_addr = 0x20280000`**；payload 在容器内从偏移 `0x800` 起 | 容器头实测；`04-boot-mboot.md:177` |
| 8 | 首条指令 | 跳 `_text = 0x20280000`：`code0`（`0x91005a4d`，非分支）→ **`code1`（容器偏移 4）已被 patch 成 `bl KADDR+0x6b6cc0`**（`_start_fdt`）| `mk-mainline-abort.py:88`；`07-display-gop.md:356` |
| 9 | `_start_fdt` | 把 x0..x5 / x30 记到 **0x23090000**；设 `x0 = 0x23000000`（厂 DTB，实测 `d00dfeed`）；`b 9f` | `tramp-postmmu.S:117-151` |
| 10 | `_start_fdt_tail` | `.org 0xa40`：`WDT_MS=0` 时跳过看门狗 → `br PRIMARY_ENTRY_PA = 0x20ABA038` | `tramp-postmmu.S` 尾部 |
| 11 | 我们内核 | 从 `primary_entry` 正常进入 head.S | System.map |
| 12 | 插桩点 | 站点被 patch 成 `bl KADDR + <entry 偏移>`。**站点必须"被替换指令可重放"**：`save` 槽只重放 `movz x0,#0xc0` ⟹ 实际只有 `d0 = setup_arch+0x128`（Image+0x843a30，原指令 `0xd2801800`）| `confirmed-facts.md:4715`,`:4704-4713` |
| 13 | `_start`（`=pa`）| `mov x5, xzr`（=0，声明 MMU 关）→ `b 1f` | `tramp-postmmu.S:78-80` |
| 14 | 公共路径 `1:` | 存 x21..x26；从 `BOOT_ARGS_PA=0x20C64000` 取 x0/x1/x2；`dc civac` 刷 `IMAGE_START_PA..IMAGE_END_PA`；`mov sp,#0`；`cbz x5, 8f` | `tramp-postmmu.S:154-190` |
| 15 | `8:`（MMU 已关分支）| 读 `sctlr_el1`，清 M/C/I，`isb`，`br HANDOVER_PA = 0x21680200`（**物理地址**）| `tramp-postmmu.S:246-256` |
| 16 | abort 桩写记录 | `handover_phys`（桩基 PA `0x21680000` + 0x200）：再按硬件位确认 M=0 → 写 **0x23080000**：`"M764"`(+0x00)、`"MMMU"`(+0x04)、长度(+0x08)、**x30**(+0x10)、x0..x4、x21..x27、MIDR/CTR/REVIDR/TCR/MAIR/ID_AA64MMFR0/MPIDR | `abort-postmmu.S:15-73` |
| 17 | 拷厂内核 | `0x30000800 → 0x20280000`，`0x12d4a00` B（**覆盖我们自己的内核**，因为不再返回），`dsb sy` | `abort-postmmu.S:94-106` |
| 18 | 进厂内核 | `x3 = x4 = 0`（不让厂内核拿 ramdisk）→ `br 0x21220000`（**PA**，MMU 关 —— 这正是 mboot 交给厂内核的状态）| `abort-postmmu.S:108-112` |
| 19 | Android | 厂内核正常启动 → Android 起来（**同一次上电**，全程无复位）| — |
| 20 | 读记录 | Android 里 `insmod probeRW.ko addr=0x23080000 len=0xF0 op=r` → 读回前 8 字节应为 `34 36 37 4d` + `4d 4d 4d 55` | `confirmed-facts.md:310`（Android 无 `/dev/mem`，只有 probeRW 可读）|

**VA 还是 PA**：第 8~10 步在 MMU 关的情况下按 **PA** 跑（mboot 交给我们时 MMU 关）；
第 12 步插桩点在**内核 VA** 空间（`setup_arch` 已在 VA 下运行）；第 15 步清 M 之后**一切回到 PA**，
所以 `HANDOVER_PA` 是 **PA** ✓。world B（`=kva`）用于"恒等映射已被拆掉"的站点，`d0` 用不到。

## 2. 判据（必须写清楚，否则一定误判）

| 事实 | 含义 |
|---|---|
| **探针镜像不会进 Debian** | 它们在插桩点就交接走了。`boot-file.sh` 打印的 "did not reach Debian" **对探针无意义** ✗ |
| **成功判据** | `0x23080000` 处 `"M764"`+`"MMMU"`，且 `x30 == 站点+4`（`probe-run.sh` 的写法）|
| **冷启动清 DRAM** | 记录只能在**同一次上电**里读 ⟹ Android 一起来就读，别等 |
| **`0x23081000` 一带会被 Android 清零** | 所以读得越早越好；11-27 的成功记录是 +20 s 读到的 |
| `adb 有反应 ≠ 我们的内核活着` | adb 走 WiFi，只说明 Android 起来了 |

## 3. 脚本要实现的动作序列（下一步）

```
preflight.sh                     → 必须 OK
boot-file.sh <img>               → 忽略它的 Debian 判决，只取"BCB 已打 + 已复位"
轮询 adb 直到 Android 可连（≤120 s）
insmod probeRW.ko addr=0x23080000 len=0xF0 op=r  → 抓 hexdump
判定：前 4 字节 == 34 36 37 4d 且 +4 == 4d 4d 4d 55，可选校验 x30
失败时：打印 hexdump 原文 + 明确写"INCONCLUSIVE"（不写"失败"）
```

## 4. 静态逐条核对结果（2026-12-09 11:0x，从实际 blob 解码）

`tramp-postmmu.bin` 2636 B / `abort-postmmu.bin` 812 B，与源文件同一时间戳（10:53 vs 10:06 源 ⟹ 由源编出 ✓）。

| 步骤 | 偏移 | 期望 | 实测编码 | |
|---|---|---|---|---|
| 13 | tramp +0x000 | `mov x5,xzr` | `0xaa1f03e5` | ✓ |
| 13 | tramp +0x004 | `b 1f`(→0x110) | `0x14000043` | ✓ |
| 9 | tramp +0x0c0 | `movz x6,#0` | `0xd2800006` | ✓ |
| 9 | tramp +0x0c4 | `movk x6,#0x2309,lsl16` → **0x23090000** | `0xf2a46126` | ✓ |
| 14 | tramp +0x110 | `mov x21,x8` | `0xaa0803f5` | ✓ |
| 14 | tramp +0x184 | `cbz x5, 8f` → 目标 **+0x204** | imm19 解析一致 | ✓ |
| 15 | tramp +0x204 | `mrs x16,sctlr_el1` | `0xd5381010` | ✓ |
| 15 | +0x208/20c/210 | 清 M / C / I | `0x927ffa10` / `0x927dfa10` / `0x9273fa10` | ✓ |
| 10 | tramp +0xa40 | `br PRIMARY_ENTRY_PA` | `movz #0xa038`+`movk #0x20ab`+`br x6` → **0x20ABA038** | ✓ |
| 16 | abort +0x200 | `mrs x16,sctlr_el1` | `0xd5381010` | ✓ |
| 16 | abort +0x224 | `movz x6,#0x2308` → **0x23080000** | `0xd2846106` | ✓ |
| 16 | abort +0x22c/230 | `"M764"` | `movz w7,#0x374d` + `movk w7,#0x3436` | ✓ |
| 17 | abort +0x2e8 | 拷贝源 **0x30000000** | `movz x6,#0x3000` | ✓ |
| 17 | abort +0x2f4 | 拷贝目标 **0x20280000** | `movz x7,#0x2028` | ✓ |
| 17 | abort +0x2fc | 长度 0x12d4a00 | `movz x8,#0x4a00`+`movk x8,#0x12d` | ✓ |
| 18 | abort +0x320/324/328 | `br 0x21220000` | `movz x9,#0x2122`+`lsl x9,#16`+`br x9` | ✓ |
| 12 | `d0` 站点 | 原指令可重放 | Image+0x843a30 = `0xd2801800` = `movz x0,#0xc0` ✓（save 槽 +0x43c 也是 `movz x0,#0xc0`）| ✓ |

**⟹ 机制层全部成立。** 剩下唯一的运行时未知是"7.4-rc6 有没有跑到 `d0`"——那是被测物本身。

## 5. 仍然待确认

- `bootm` 搬迁行为：由 `bootcmd` 把厂内核装到 `0x25000000`、而厂内核实际在 `0x20280000` 执行推出 **`bootm` 按 `kernel_addr` 搬迁**（强推论，非直接实验）。若这条反了，`KADDR=0x20280000` 一族常量全错。
- `0x23080000` 那 8 页在 Android 起来后被清理的时间窗：11-27 的成功记录是 +20 s 读到，所以要**尽早读**。


---

## 6. 2026-12-09 下午：审计结论与已做的改动

### 独立审计（子代理）的核心结论
- **H1**：tramp 的公共路径 `1:` 会用 `boot_args` 重装 `x0/x1/x2`，而 `boot_args` 由
  `preserve_boot_args()` 填 —— 在 `code1`/`primary_entry` 这些 **MMU 关**的入口上它**还没跑**，
  image 里是全零 ⟹ 厂内核被以 `x0=x1=x2=0` 进入 ⟹ 起 Android 前静默死。
  代码里的铁证：`probes/handoff/abort1.S:11`「**x0/x1/x2/x5 are left untouched: they are mboot's handoff values**」。
- **H2**：`save` 类检查点只写 **`SAVE_PA`（`0x20d35000`）**，**从不写** `0x23080000`/`0x28000000`
  ⟹ `d0=save`/`net75` 那两发"板子回来了但没 M764"**什么也没证明**（读错页）。
- **H3**：`d0=pa` 是**错的世界**（`d0` 在 MMU 开的状态执行）；它"回来了"要么是预取侥幸，
  要么是 mboot 回退 ⟹ **本次会话里可能从来没有一次成功的交接**。
- 已证伪：`primary_entry` 在 `.rodata.text` 但是 **CODE** 段（IDMAP_TEXT，专门给"MMU 关按 PA 跑"用），
  所以 `0x20ABA038` 是对的；`kernel_size` 的 1.24 MB 富余不是原因（同头同 `at` 的基线能起）；
  tramp slot `0x6b6c00` 确实在 `__hyp_text` 尾部填充里，不压活代码；两个 zfix 的字节都对。

### 本日已做的改动（都过了静态检查）
| 改动 | 文件 | 静态验证 |
|---|---|---|
| MMU 关入口只 `b 8f`，不再 `mov x5,xzr`、不再走公共路径 | `tramp-postmmu.S:_start` | `+0x0 = 0x14000081` ✓；`=pa` 路径上**无**任何写 x0/x1/x2/x5 的指令 ✓ |
| 记录页 `0x23080000` → `0x28000000` | `abort-postmmu.S` | `movz x6,#0x2800` ✓，旧值已消失 ✓ |
| `pe/ps/mmen/emm` 四个 head.S 站点点 | `tools/host/ckpt.py` | `bl` 目标与入口表一致 ✓ |
| 一键符合性检查 | `tools/host/check-flow.sh` | 逐条比对地址/衔接/env，`pe3` = 8 PASS / 0 FAIL ✓ |
| 探针运行器（不等 Debian） | `tools/host/run-probe.sh` | 一次 run 从 ~7 min 降到 **183 s** ✓ |

### 结果与下一步
`pe3`（`primary_entry` 检查点 + x0..x5 保留 + 记录页 0x28000000）跑完 **Android 未回来** ✗
⟹ MMU 关入口的交接**仍然不通** ✗。

**下一步建议（按证据强度排序）**：
1. **改用文档里验证过的旧桩组合**：`probes/handoff/abort-vendor.S` / `abort-verify.S`
   （`run-image.sh` 时代，`code1 → 桩` 直达、✅ 到达）—— 现在的 `abort-postmmu.S`（post-MMU 仪器）
   从来没有在 MMU 关入口上被证明过。
2. 跑 `d0=kva`（正确世界）作为**正对照**：读 **`SAVE_PA=0x20d35000`** 而不是 0x23080000。
3. 给 `0x28000000+0x1000` 在内建 DTS 里加 `reserved-memory`，否则 Android 可随时回收该页。

## 7. 2026-12-09 12:5x：连"文档验证过的最小 rung-0"也不通

用 `abort-vendor.S` 的配方新写 `probes/handoff/abort-rung0.S`（112 B，静态审计：**没有任何指令写
x0..x5**；常量 `0x23080000/0x30000800/0x20280000/0x12d4a00/0x21220000` 全部有出处；
`code1 -> 0x1400000` = 桩首），打成 `m7642-rung0.img`（md5 `176a47a79c25336c5747b95b62917ce8`）后：

**Android 120 s 内没回来** ✗（一次 run 186 s）。

⟹ **连"当年记录里 ✅ 到达"的那套最小交接都不成立** ⟹ 问题在**交接仪器之下**：
"从 `0x45000000` 把我们的容器 `bootm` 起来"这一步，或者板子当前的装载/暂存状态。

### 下次开工必须先做的事（顺序不能反）
1. **先恢复一个能起 Debian 的基线**：`tools/host/ws.sh build/image <ws>` + `boot-file.sh`，
   `preflight.sh` 必须 PASS。**这一步不通过，任何探针实验都没有意义**（今天整下午的读数都建在
   "镜像被 boot 起来"这个未验证的假设上）。
2. 基线通过后再确认"容器真的被执行"：把 `abort-rung0` 简化成"只写 `M764` 到 `0x23080000` 然后
   `b .`（死循环）"，此时板子不回 Android 是**预期**；随后 **不再 powercycle**，而是等 mboot 自己
   超时/回退 —— 只有这样才能区分"没被执行"和"执行了但交接失败"。
3. `0x23080000` 与 `0x28000000` 的取舍按 §6 H2 修正：`save` 类读 `SAVE_PA=0x20d35000`；
   `handover` 类读桩写的那页（`abort-rung0.S` 仍用文档称 "proven" 的 `0x23080000`）。

### 今天确认有效的东西（可复用）
- `tools/host/run-probe.sh`：探针运行器，不等 Debian，一次 **~186 s**（原 ~7 min）。
- `tools/host/check-flow.sh`：一键静态符合性检查（容器头 / 常量 vs System.map / 每跳衔接 /
  镜像内地址范围 / env 与分区），`pe3` 上 8 PASS / 0 FAIL。
- `probes/handoff/abort-rung0.S`：最小交接桩（文档配方），静态审计通过。
- 交接路径的完整逐步记录：本文件 §1，每条都带出处。

## 8. ★★★ 2026-12-09 12:5x：真正的问题被切出来了

| 镜像 | 内核 | 仪器 | 结果 |
|---|---|---|---|
| `m7642-b004.img`（`work/b004/out/`，md5 `de427349161f0507ac693d92f8427918`）| **7.3.5+** | 无 | **back in Debian after 20 s**；ssh 进去 `debian_version=13.8`、`uname -r=7.3.5+` ✓ |
| `m7642-plain74.img`（md5 **`5d1666780c1dbc3a8e3901fdb99986cb`**）| **7.4-rc6** | **无**：`code1` 已恢复成内核自己的 `0x1420e80d`（`b 0x83a038` = `primary_entry`），无桩、无 tramp、无检查点 | **did not reach Debian / No route to host** ✗ |

**结论**：
1. 刷写通路、`ANDROID!` 容器格式、`ext4load`/`bootm`/`stagecmd`、env、BCB —— **全部正常** ✓（7.3.5 同一套流程 20 s 起 Debian）。
2. **7.4-rc6 在零仪器的情况下也起不来** ✗ ⟹ 今天有关"检查点/交接/记录页/站点限制"的全部怀疑**与本问题无关** ✗。
3. 问题被切成两半后只剩：**7.4-rc6 内核本身**（config / bootargs / 早期代码）。比较对象现成：
   `work/b004`（7.3.5，能起）vs `work/t74c`（7.4-rc6，起不来）。

**下一步（干净的单变量）**：
- 先比两份 `config.used`（`diff` 之后按子系统分组），从"7.4-rc6 相对 7.3.5 新增/改变的项"里挑；
- 再比 bootargs（`m7642.dtsi`/板级 DTS 里的 5 项）；
- 复现命令：`python3 tools/host/mk-mainline-abort.py --image <Image> --stub <任意> --out ...`
  然后把 payload 首 8 字节里的 `code1`（page+4）改回 `0x1420e80d` —— 这样得到"零仪器纯内核"镜像，
  是唯一能干净回答"这个内核到底能不能起"的形态（本次就是这么做的）。

### TODO（记下，先不做）
- [ ] 把 `abort-rung0.S` 的记录页从 `0x23080000` 改到 **`0x31F00000`**（`stagecmd` 的 32 MiB 缓冲尾部；
      `stagecmd` 先写、桩后写；该区域实测能活到 Debian ⟹ 记录可在 Debian 里用 ssh + `mmio-dump` 读）。
      **先不动**，等当前环境/数据核实完再说。

## 9. 2026-12-09 13:5x：当天的定论

### 成立的事实（介质可证）
- 刷写通路正常：7.3.5 同流程 **20 s** 进 Debian 13.8。
- **7.4-rc6 能到 `late_initcall`，但到不了 `/init`**：`p12` 的 `kernel boot` +1、`userspace boot` +0。
- **initramfs 体积是硬变量**：`work/t74c/initramfs` 7.9 MB ⟹ `Image` 15.2 MB ⟹ `kernel boot` 不动；
  换成 `mini`(780 K) ⟹ `Image` 11,129,344 ⟹ `kernel boot` +1。
  与 RULES §7:144/§7:155（"随体积出现的猝死先查装载"）一致。
- **`fs_initcall` 里做块设备 I/O 会把内核挂死**：给 `bblog` 加 `fs_initcall` 早戳后 `kernel boot` 不再前进
  ⟹ 已 revert（树 `103772d10efe clean`，`Image` 回到 11,129,344）。
- 交接桩：112~120 B、常量全部有出处、`x0..x5` 不动、暂存内容与厂方备份逐字节相同、暂存地址避开
  `MI_CM4_VOICE`/`MI_DISP_FRC_R2` —— **仍然不通** ✗，且**不可观测**（无串口 / DRAM 跨冷启动丢 / 裸机无 eMMC）。

### 结论
**裸机交接桩在"可观测"这一维上是死路**；能用的判据只有内核侧黑匣子（`p12` 的两个计数），
而它依赖驱动 ⟹ 最早只能到"卡可用"那一刻，**且不能用 `fs_initcall` 提前**。

### 下次开工的顺序
1. 先确认 `Image` 尺寸与 initramfs（`mini`），`kernel boot` 能 +1 —— 这是所有实验的地基。
2. 用 `kernel boot` / `userspace boot` 两档判据，二分 **`late_initcall` → `/init`** 这一段
   （根文件系统、`prepare_namespace`、initramfs 内容、`CONFIG_*`）。
3. 交接桩等"7.4 能进 Debian"之后再回头修。

## 10. ★ 可用的早期二分判据（2026-12-09 14:0x 验证）

### 判据（三个独立里程碑，全在介质上，跨挂死/跨复位）
| 名称 | 含义 | 读法 |
|---|---|---|
| `kernel boot` | 我们内核跑到 `bblog` 的 `late_initcall` | `bb-read.sh` 的 `kernel   header` |
| `Mk` marker | 自定义：`m7642_bb_log("Mk: <point>")` | `strings bb-*.img \| grep "Mk:"` |
| `userspace boot` | 我们内核执行了 `/init` | `bb-read.sh` 的 `userspace header` |

### 三条硬规则（都踩过）
1. **marker 只能放在 `late_initcall` 之后** ✗ —— `bb_file` 由 `bblog` 的 `late_initcall` 打开；
   更早调用（尤其 `fs_initcall`）会在块层未就绪时做 I/O，**把内核挂死**（已 revert，见 §9）。
2. **每次只加一行 marker**，加完**先静态核对 `Image` 尺寸不变（11,129,344）** —— 尺寸一变就不是单变量。
3. `kernel_init` 是 kthread ⟹ 里面做 `vfs_fsync` 这类阻塞 I/O 是合法的。

### 已验证结果
`init/main.c` 在 `do_basic_setup();` 之后插 `m7642_bb_log("M2: after do_basic_setup")`：
`Image` 11,129,344 不变 ✓、`kernel boot` 273→274 ✓、**M2 出现 1 次 ✓**、`userspace boot` 271 不变 ✗
⟹ **7.4-rc6 过了 `do_basic_setup()`，死在它之后**。

### 剩余的刀（每刀一次构建，尺寸必须不变）
| 刀 | 位置 | 出现 ⟹ | 消失 ⟹ |
|---|---|---|---|
| M3 | `wait_for_initramfs()` 之后 | initramfs 解包完成 | 卡在解包（很可能 ✓）|
| M4 | `prepare_namespace()` 之后 | 根挂上了 | 卡在挂根 |
| M5 | `run_init_process("/init")` 之前 | 到 execve | 卡在 execve / 缺 `/init` |

### TODO（用户 2026-12-09 15:0x 指示：不阻塞主任务，有空再查）
- [ ] **initramfs 解包把 rootfs 打爆的上限在哪里？**
      已知：解包 0.78 MB ✓ 能起；3.0 MB ✓ 能起（到 switch_root）；8.8 MB ✗ 静默挂死。
      `CONFIG_INITRAMFS_COMPRESSION_GZIP=y` ⟹ `Image` 尺寸对"零填充"不敏感，变量是**解包量**。
      要查：`unpack_to_rootfs()` 里分配失败的具体点（`rootfs` 页分配 / `memblock` 余量）、
      二分出确切阈值、以及是否能通过 `mem=`/reserved-memory 改善。
