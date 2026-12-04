# B 阶梯设计：一次上电拿到 R2/R3/R4（静态分析，无硬件）

> **⚠ 跑镜像的流程已于 2026-12-01 20:0x 变更。** 现在的唯一入口是
> `tools/host/boot-file.sh <tag>`（从 userdata 的 `/boot/our.img` 启动，见 [RULES.md](../RULES.md) §1）。
> 本文里凡是"怎么把镜像弄上板"的步骤都属于**旧做法（刷 recovery 槽 + BCB）**，
> 已统一存档在 [OLD-recovery-slot.md](OLD-recovery-slot.md)；其余内容（原理、判据、历史记录）不受影响。


> 2026-11-27 16:2x。**全部结论只来自读文件 + 离线汇编/反汇编**，没有上机、没有跑
> `run-image.sh`/`preflight.sh`/`ladder-down.sh`、没有 adb/红外/网络。构建树里除本文件与
> `/home/emfox/coding/m7642-build/tmp/` 下的临时产物外，**没有改动任何东西**。
>
> 标注：**[实测]** = 仓库文档/日志里有真机读数；**[推论]** = 本文从代码或二进制推出来的、
> 有确定证据链但没上机；**[推测]** = 有可能但证据不足。
>
> 基准：`linux-735-out`，`Image md5 3cca0c7a39cdd02b307668015edf7b33`，
> `System.map md5 59fc747c398a3c5d39c0eda7a0b120ab`，`.config md5 e5e8d222bc845120fd72c21b7d782904`，
> `Image` 大小 `0x5f3200`，`_text = 0xffffffc080000000`，`_end = 0xffffffc080670000`。

---

## 0 三句话结论

1. **`wb*` 不是"未知台阶"**：22 张镜像可以完整逆向——每张 = 当前内核 + 同一套仪器
   （tramp@0x36c000、`d0=save`、`code1→fdt shim`、align 修正、`nop@preserve_boot_args+0x20`）
   **+ 一个检查点**，入口一律是 `bl 0x36c500`（`_start_restore` → 记录 → **交接**：把厂内核拷回
   `0x20280000` 并跳进去）。它们**不是**"记录+复位"，也**不是**"记录+返回"。
2. **R2/R3/R4 的落点不是函数入口，而是各自序言里那条 `mov x29, …`**：
   `Image+0x455048` / `+0x463844` / `+0x460928`。选它的理由只有一个：**重放它不需要任何地址、
   而且 `x30` 已经被存进栈帧**——这两点直接决定了 `bl` 桩能不能"记录+返回"。
3. **推荐 甲+乙 叠加，但记录页不要写 `0x23090000`**：内核侧记录写到**镜像尾部 12 KB linker padding**
   （`0x66e000` → VA `0xffffffc0806ee000` / PA `0x208ee000`），它在 MMU 关、identity map、
   内核 image map 三种世界下**都可写**；最后由 `/init` 一次性拷到 `0x23090000`（+`0x28000000`
   +`0x54400000` 冗余）再触发 AEON 复位。这是"一次上电拿全部档位"的唯一不依赖猜映射的落法。

---

## 1 现有机器：mboot → `mk-multi.sh` → tramp

### 1.1 链条

```
mboot (MMU off, EL2, SCTLR_EL2=0x30C50830 M=C=I=0 [实测 confirmed-facts §19])
  └─ 从 boot/recovery 容器把 kernel_size 字节搬到 0x20280000，跳 Image+0x4
        Image+0x4 = code1，被 mk-mainline-abort.py 改成 `bl <stub>`（默认 → tramp 的 fdt 入口）
        └─ _start_fdt：记录 mboot 寄存器到 0x23090000，x0=0x23000000，跳 primary_entry(PA)
              └─ primary_entry …（R2 在这里）
                    └─ __primary_switch → __enable_mmu → __pi_early_map_kernel
                          └─ start_kernel（R4）→ setup_arch（R3）…
```

`mk-multi.sh` 做三件事：`--word <ALIGN_OFF>=0xaa1f03f9`（2 MB 对齐修正）、
`--nop <zfix_nop>`（`preserve_boot_args+0x20` 的 `b dcache_inval_poc`）、
`--patch <off>=<target>`（把某条指令改成 `bl target`，`target` 是 tramp 里的入口）。

### 1.2 tramp 入口表（`tramp-postmmu.S` + `tramp-entries.env`，2026-11-27 13:42 版）

blob 落在 `Image+TRAMP_AT`。`TRAMP_AT` **不是常量**：`mk-multi.sh` 用
`tools/host/resolve-params.py` 找 `.text` 里最高的 ≥0x880 字节全零段，当前 Image 得到
**`SLOT_OFF=0x36dc00`**（`0x36dc00..0x370000` 共 `0x2400` 字节，已验证**全零**）。
`tramp-entries.env` 里的 `TRAMP_AT=0x380c00` 是 13:42 那次针对另一棵树/另一次构建的**陈旧值**，
对当前 Image 无效（`0x380cf8` 处已经有数据）——**别照抄**。

| blob 偏移 | 名字 | 干什么 | 返回内核? | 用到的寄存器 | 栈 | cache 维护 |
|---|---|---|---|---|---|---|
| `0x000` | `_start` | 世界 A：`mov x5,xzr` → 公共路径 → 交接 | ❌ | x0..x5,x8,x19,x20,x21..x26 | 无（`mov sp,xzr`） | `dc civac` 刷整个镜像 + `ic iallu` |
| `0x010` | `_start_kva` | 世界 B 入口：算 VA→PA 跳公共路径 | ❌ | 同上 | 无 | 同上 |
| `0x0c0` | `_start_fdt` | 记 mboot 的 x0..x5/x30 到 `0x23090000`，`x0=0x23000000`，跳 `PRIMARY_ENTRY_PA` | ❌（换序言） | x6,x7,w7,x0 | 无 | `dsb sy` |
| `0x110` | 公共路径 `1:` | 存 x21..x26、dc civac 刷镜像、`dsb/ic`、建 1 GB 恒等表、切 TTBR0、跳 `HANDOVER_PA` | ❌ | 大量 | `mov sp,xzr`（**故意不建栈**） | `dc civac`+`ic iallu` |
| `0x400` | `_start_save` | 存 TCR/TTBR0 到 `SAVE_VA`，写 "M764"/"SAVE"，**模拟被替换的指令后 `ret`** | ✅ | x0,x16,x17 | 不用栈 | 只 `dsb sy` |
| `0x500` | `_start_restore` | 把 `SAVE_VA` 的 TCR/TTBR0 写回 + `tlbi vmalle1`，然后走公共路径→交接 | ❌ | x16,x17 | 无 | dsb/isb |
| `0x600` | `_start_readout` | 同上恢复，读 8 个内核变量进 `SAVE_VA+0x40..`，然后交接 | ❌ | x16..x18 | 无 | `dsb sy` |
| `0x700` | `_start_count` | 计数 N 次后不再返回（`SAVE_VA+0x78`），前 N 次**重放被替换指令 + `ret`** | 前 N 次 ✅ | x16,x17,x27 | 不用栈 | `dsb sy` |
| `0x800` | `_start_regdump` | 存 x0..x3 到 `SAVE_VA+0x40`，恢复 TTBR0，交接 | ❌ | x16,x17 | 无 | dsb/isb |
| `0x900/0x960/0x9c0` | `save1/2/3` | 同 `save`，槽 1/2/3（`SAVE_VA+0x100/0x200/0x300`） | ✅ | 同 save | 不用栈 | `dsb sy` |

**"是否返回内核"决定了能不能做阶梯**：只有 `save*`（以及 `count` 的前 N 次）会 `ret` 回内核；
`pa/kva/fdt/restore/readout/regdump/公共路径` 全部是**单向**（交给厂内核）。所以
HANDOFF §2.3 说"工装里目前只有 `save`/`restore`"是准确的：**没有"记录+返回"的通用入口**，
只有"记录 + 把某个被替换的指令重放 + 返回"。

### 1.3 patch 点必须是什么？

- **不必是函数入口**。`mk-multi.sh` 只要求 `off` 落在镜像内、目标在 ±128 MiB 内
  （`mk-mainline-abort.py` 里 `assert -(1<<27) <= delta < (1<<27)`），
  并把该 4 字节写成 `bl`。它是**任意指令**。
- 但"任意"有两层硬约束：
  1. **被替换的指令要能被重放**（否则语义丢了）：`stp/mov/add` 可以原样重放，
     `adrp` 要换成 `movz/movk` 常量，**`bl`/`b` 不能重放**（我们没有链接期地址，
     只能 `movz/movk` 拼绝对地址 + `br`，而那个绝对地址在"MMU 关/开"两种世界里不一样）。
  2. **`x30` 必须在 patch 点已经"死"**。`bl` 会把 `x30` 改成 `site+4`。若 patch 在函数第一条
     `stp x29,x30,[sp,#-112]!` 上，重放它就会把**假 LR** 写进栈帧，函数返回时跳回 `site+4`
     ⟹ 死循环。**所以绝不能把函数入口当桩点**（这正是本设计把 R3/R4 挪到 `+0xc` 的原因）。
- `count` 那条路说明了另一个限制（confirmed-facts §34.71）：**只有原指令编码是 `…c0`
  （`ret`）的站点**才能用 `mov x0,#0xc0; ret` 这种"假装函数返回"的桩。

### 1.4 ±128 MiB 与 `KADDR=0x20280000`

`bl` 的 imm26 是 **±128 MiB**（±2^27 字节）。本方案的实际距离：

| patch 点（Image 偏移） | tramp 目标 | Δ 字节 | 结论 |
|---|---|---|---|
| `0x455048`（R2） | `0x36e600` | −944 712（−0xE6A48） | ✅ |
| `0x463844`（R3） | `0x36e700` | −1 003 844（−0xF5144） | ✅ |
| `0x460928`（R4） | `0x36e800` | −991 528（−0xF2128） | ✅ |

镜像只有 6.2 MB，桩在 `Image+0x36e6xx`，**任何内核符号离它都远小于 128 MiB** ⟹ 这条约束
在本机**永远不会成为问题**（它是为"桩追加在 `+0x1400000` 之外"那种情况留的保险）。
注意 `KADDR`（`0x20280000`）只影响**物理**基址，不影响 `bl` 的相对性（VA 与 PA 差一个常量）。
真正要小心的是：**patch 点与 tramp 必须落在同一个映射里**（本设计两者都在镜像内，天然满足）。

---

## 2 `wb*` 到底是什么（逐镜像逆向）

### 2.1 逆向方法

22 张图都没有 `.meta`（`ls m7642-wb*.meta` = 空）。所以直接从镜像反推：

1. 解 `ANDROID!` 头：`page=0x800`，`kernel_addr=0x20280000`，`kernel_size=0x1400800`（20 MB，含桩）；
2. 取 payload，与今天的 `Image` 逐字比较 ⟹ **只有 13 段差异**（共 362 字），全部可解释；
3. 每张图相对"基图"（`wb2-b1b`）**只差一个字**——就是它那个检查点。

### 2.2 共同部分（22 张全一样）

| 偏移 | 内容 | 判读 |
|---|---|---|
| `0x4` | `bl 0x36c0c0` | `code1 → _start_fdt`（tramp 的 fdt 入口） |
| `0x36c000..0x36c554` | tramp blob（≈0x558 字节） | **⚠ 压掉了活代码**，见 §2.4 |
| `0x463960` | `bl 0x36c400` | `d0 = setup_arch+0x128` → `_start_save`（把 TCR/TTBR0 存起来） |
| `0x465a24` | `0xaa1f03f9` | 2 MB 对齐修正（`__pi_early_map_kernel+0x3c`） |
| `0x468060` | `0xd503201f` | `preserve_boot_args+0x20` 的 `b dcache_inval_poc` 改 `nop` |
| `0x3b5ddc…`, `0x5e6204…` | 版本串/`init_uts_ns` | 说明内核是**同一份源码的另一次构建**（build 时间不同） |

⟹ 镜像是 **`linux-735-out` 同一份 Image 的重建**：`Image md5` 与今天**不同**（版本串那几行不一样），
但**符号地址与指令字节完全一致**。这一点很关键：`ckpt.py` 的 delta 今天依然能用（我逐个核对过，见 §2.3）。

### 2.3 检查点清单（逆向结果，全部对齐当前 `System.map`）

| 镜像 | patch 偏移 | 解出的符号 | `ckpt.py` 名 |
|---|---|---|---|
| `wb-b1` | `0x463ba0` | `setup_arch+0x368` | `b1` |
| `wb2-b1b` | `0x463ba4` | `setup_arch+0x36c` | `b1b` |
| `wb-c1` | `0x463a0c` | `setup_arch+0x1d4` | `c1` |
| `wb-c2` | `0x463a2c` | `setup_arch+0x1f4` | `c2` |
| `wb2-trap_init` | `0x460918` | `trap_init`（= `start_kernel-4`，空函数） | `trap_init` |
| `wb2-zonelists` | `0x364380` | `build_all_zonelists` | `zonelists` |
| `wb-sched_init` | `0x46cc2c` | `sched_init` | `sched_init` |
| `wb-console_init` | `0x46e024` | `console_init` | `console_init` |
| `wb3-pre_mmcore` | `0x460cd0` | `start_kernel+0x3b4` | `pre_mmcore` |
| `wb3-post_mmcore` | `0x460cd4` | `start_kernel+0x3b8` | `post_mmcore` |
| `wb4-mm1` | `0x4733d0` | `mm_core_init+0x58` | `mm1` |
| `wb4-mm2` | `0x473440` | `mm_core_init+0xc8` | `mm2` |
| `wb4-mm3` | `0x473444` | `mm_core_init+0xcc` | `mm3` |
| `wb4-mm4` | `0x473448` | `mm_core_init+0xd0` | `mm4` |
| `wb5-mm5` | `0x47344c` | `mm_core_init+0xd4` | `mm5` |
| `wb5-mm7` | `0x473450` | `mm_core_init+0xd8` | `mm7` |
| `wb5-mm8` | `0x473458` | `mm_core_init+0xe0` | `mm8` |
| `wb6-kc1` | `0x477348` | `kmem_cache_init+0xc8` | `kc1` |
| `wb6-kc2` | `0x477364` | `kmem_cache_init+0xe4` | `kc2` |
| `wb6-kc3` | `0x477368` | `kmem_cache_init+0xe8` | `kc3` |
| `wb6-kc4` | `0x477518` | `kmem_cache_init+0x298` | `kc4` |
| `wb6-panic` | `0x4774b8` | `kmem_cache_init+0x238` | `panicpath` |

（`mm_core_init` 基址 `0x473378`、`kmem_cache_init` 基址 `0x477280`、`start_kernel` 基址 `0x46091c`、
`setup_arch` 基址 `0x463838` — 全部按**今天的** `System.map` 复算命中，误差 0。）

### 2.4 通道与"信任度"

- **读回通道**：记录写在 **`0x23080000`**（不是 `0x23090000`），由 `abort-postmmu.S` 的
  `handover_phys` 写 0xB0 字节（`M764`/`MMMU`/x30/x0..x4/x21..x26/MIDR/CTR/TCR/MAIR/
  `ID_AA64MMFR0`/`MPIDR` + readout 槽）。读完靠 `probeRW.ko`。**这是 `0x23080000`，
  CHANNEL.md 说它会被我们自己/Android 覆盖，跨复位不保。**
- **不是复位**：`_start_restore` 之后走公共路径 → `handover_phys` → **把 `0x30000800` 的厂内核拷回
  `0x20280000`（0x12D4A00 字节）并跳 `0x21220000`** ⟹ 是"**记录 + 暖交接进 Android**"，
  DRAM 不动，但**下一次 mboot 一进来就把 `0x20280000..0x21554A00` 全盖掉**。
- **静态可信性判据（回答"别只看名字"）**：
  1. **偏移可信 ✅**：22 个站点与今天 `System.map` 完全对齐（§2.3），说明内核布局没漂；
  2. **`Image md5` 不可信 ❌**：镜像内嵌的内核是 11-23 那次重建，`md5` 与今天不同
     （差异只在版本串 3 处 + `__ex_table` 附近 4 字）；**用 `md5` 判"同一内核"会误判**，
     正确判据是"符号偏移 + 该站点指令字"；
  3. **仪器不可信 ❌❌**：tramp 放在 `0x36c000`，而当前镜像是 `_etext=0x370000`，
     `0x36c000` 落在 `.text` **正文**里：`_raw_spin_trylock_bh+0x38`、`_raw_spin_trylock+0x24`、
     `queued_spin_lock_slowpath+0xb0..+0x1b0`（`0x36c400`/`0x36c500` 就压在
     `queued_spin_lock_slowpath` 里）。**这 22 张图把自旋锁的实现刷成了 tramp 机器码**
     —— 只要有一次 `queued_spin_lock_slowpath` 被调用（竞争/慢路径），CPU 就跑进 blob。
     这与 commit `8450dd7`/`a4f6c66` 记的"blob 覆盖 `_raw_spin_trylock`"是同一件事；
     11-23 那批 ✅ 能回来，**推测**是因为单核无竞争时慢路径没被走到。
  ⟹ **结论：`wb*` 的档位列表（§2.3）可以照抄当"检查点目录"，但它们的结果不能再用，
  镜像本身也在当前 `resolve-params.py` 下**过不了**零区校验**（`SLOT_OFF` 已经是 `0x36dc00`）。

### 2.5 顺带发现的现存 bug（建议单独修）

`mk-multi.sh` 只校验 `0x880` 字节零区，但 `tramp-postmmu.bin` 现在是 **2564 B = 0xa04**：
**校验窗口比实际写入短 0x184 字节**。今天没出事只是因为 `0x36dc00..0x370000` 这 `0x2400`
字节恰好全是零（我逐字节验过）。**加新入口后必须把 `need=0x880` 改成 `≥ blob 实际长度`**，
否则下次换配置就可能静默压代码——这正是 11-25 那次事故的翻版。

---

## 3 R2 / R3 / R4 的精确落点

### 3.1 换算公式（已双向核对）

```
Image 偏移 = 符号 VA − 0xffffffc080000000          (= KIMAGE_VADDR)
物理地址   = 0x20280000 + Image 偏移               (= KADDR)
KIMAGE_OFFSET = 0xffffffc080000000 − 0x20280000 = 0xffffffc05fd80000
```

`text_offset = 0`：Image 头 `+0x8 = 0`、`+0x10 = image_size = 0x670000`、`+0x38 = "ARM\x64"`（已读原始字节）。
所以 **Image 偏移 0 就是 `_text`**，没有额外 header 位移。

双向核对（`objdump -d vmlinux` vs `Image` 原始字）：

| 符号 | VA | Image 偏移 | Image 里的字 | 反汇编 |
|---|---|---|---|---|
| `_text` | `ffffffc080000000` | `0x000000` | `0x4d5a40fa`(code0) | — |
| `primary_entry` | `ffffffc080455038` | `0x455038` | — | `bl record_mmu_state` |
| `primary_entry+0x10` **R2** | `ffffffc080455048` | **`0x455048`** | `0xaa1f03fd` | `mov x29, xzr` |
| `setup_arch` | `ffffffc080463838` | `0x463838` | — | `stp x29,x30,[sp,#-112]!` |
| `setup_arch+0xc` **R3** | `ffffffc080463844` | **`0x463844`** | `0x910003fd` | `mov x29, sp` |
| `start_kernel` | `ffffffc08046091c` | `0x46091c` | — | `stp x29,x30,[sp,#-112]!` |
| `start_kernel+0xc` **R4** | `ffffffc080460928` | **`0x460928`** | `0x910003fd` | `mov x29, sp` |
| `__primary_switch` | `ffffffc080455580` | `0x455580` | — | `bti c; adrp...; bl __enable_mmu` |
| `__pi_early_map_kernel` | `ffffffc0804659e8` | `0x4659e8` | — | — |
| `preserve_boot_args` | `ffffffc080468040` | `0x468040` | — | `mov x21,x0` |
| `_etext` | `ffffffc080370000` | `0x370000` | — | `.text` 结束 |
| `early_init_stack` | `ffffffc08066d000` | `0x66d000` | （文件外） | `.bss` 尾部 padding 起点 |
| `_end` | `ffffffc080670000` | `0x670000` | （文件外） | 镜像末尾 |

### 3.2 三个点的现场与"能不能 patch"

| | R2 `primary_entry+0x10` | R3 `setup_arch+0xc` | R4 `start_kernel+0xc` |
|---|---|---|---|
| 原指令 | `mov x29, xzr` | `mov x29, sp` | `mov x29, sp` |
| 重放难度 | 0（纯寄存器） | 0 | 0 |
| `x30` 状态 | mboot 留的（没人要） | **已存进栈帧**（`+0` 的 stp） | **已存进栈帧**（`+0` 的 stp） |
| 栈可用? | **无栈**（`sp` 刚被 `mov sp,x1` 设过，值可疑，见下） | ✅ 真内核栈 `init_task` | ✅ 真内核栈 |
| 当前 EL | **EL2**（[实测] §19） | EL1 | EL1 |
| MMU/页表 | **关**（[实测] SCTLR_EL2.M=0, C=0, I=0） | 开：TTBR1=image map，TTBR0=init_idmap | 同左 |
| 能不能用 `dc cvac`? | **不能**（MMU 关时按 VA 的 cache 维护在本机会 data abort，[实测] confirmed-facts §I.16） | ✅ | ✅ |
| 能读 EL1 系统寄存器? | **不能**（EL2 下 `mrs sctlr_el1` 是 UB/trap；`record_mmu_state` 自己也先判 CurrentEL） | ✅ | ✅ |
| 需保存的寄存器 | x0..x3（boot args）、x19（**不能被我们破坏**：`record_mmu_state` 已经算好；但 R2 在它之后，必须原样留着） | x0（`setup_arch` 的参数，`+0x14` 才搬去 x20）、x19..x28 | x19..x28（`start_kernel` 序言会存，必须原值） |
| FP/SIMD | 不碰 ⟹ 无需保存 | 同 | 同 |

- **栈的坑（重要）**：R2 现场 `sp` 是 `adrp x1, early_init_stack; mov sp, x1` 刚设的，
  VA 是 `0xffffffc08066d000`，而 [实测] §18 里同一位置读出的却是**物理** `0x206ED000`。
  两者差一个 `KIMAGE_OFFSET`。**这说明"MMU 关时把 VA 当 PA 用"在这颗 SoC 上确实能落地**
  （[推测]：MIU 只解码低 36 位，`0x…c08066d000` 截断后落进第二段 DRAM；或 mboot 留了别名）。
  **本设计不去解释它，而是绕开它**：R2 桩**完全不碰 `sp`**，只用 `x9..x16`，
  记录里把 `sp` 原样存下来（这本身就是一条有用的读数）。
- `CONFIG_ARM64_PTR_AUTH=n`、`CONFIG_ARM64_BTI=n`、`CONFIG_SHADOW_CALL_STACK=n` ⟹ 桩入口
  **不需要 `bti c`/PACIASP**，也不欠 SCS 一次 push（桩里不发任何 `call`）。

---

## 4 ★ 一次上电拿全部档位：设计

### 4.1 记录页选址（本设计的核心）

**写 `0x23090000` 在 R3/R4 是不可靠的**，理由要算清楚：

- MMU 开后，低地址只有 **identity map** 可用；`__pi_create_init_idmap`（`map_kernel.c`）
  只映射 **`_stext.._end`** = `0x20290000..0x208f0000`，再加上 `map_fdt(fdt)` 映射
  **`fdt..fdt+MAX_FDT_SIZE(2 MB)`**。`x0=0x23000000` 是 `_start_fdt` 强行设的（[实测] tramp 注释 +
  confirmed-facts §1309），所以 `0x23000000..0x23200000` **在 R3/R4 是 identity 可写的**
  —— 也就是说 `0x23090000` 在 **R3/R4 恰好能写**（`0x23090000 − 0x23000000 = 0x90000 < 2 MB`）。
- **但 `cpu_uninstall_idmap()`（`setup_arch+0x148`）之后整张 TTBR0 换成 `reserved_pg_dir`**，
  `0x23090000` 和 FDT 那 2 MB **一起消失** ⟹ `trap_init`/`mm*`/`kc*`/`console_init`
  **一个都写不了 `0x23090000`**（除非像 `restore` 那样把内核的 TTBR0 塞回去再还回来）。
  而阶梯的价值恰恰在这些"拆 idmap 之后"的档位上。
- 线性映射（`PAGE_OFFSET + phys − memstart_addr`）在建 `paging_init`→`map_mem` 之前**不存在**，
  `memstart_addr` 在此之前是毒值 −1（tramp 注释里已经踩过一次）。

⟹ **改用一个"三种世界都能写"的页：镜像尾部 `.bss` 的 linker padding**

```
0x66c000..0x66cfff   4 KB  early C 栈（sp 起点 0x66d000，向下长）
0x66d000..0x670000   12 KB ALIGN(SEGMENT_ALIGN) 的纯 padding   ← 记录页放这里
```

`vmlinux.lds.S` 里 `early_init_stack = .` 之后紧跟 `. = ALIGN(SEGMENT_ALIGN); _end = .;`，
`System.map` 也印证 `early_init_stack=0x66d000`、`_end=0x670000`（中间**没有任何符号**）。
选 **`0x66e000`**（离栈顶留 4 KB）：

| 世界 | 用什么地址 | 为什么行 |
|---|---|---|
| R2（MMU 关，EL2） | PA `0x208ee000` | Device-nGnRnE 明文直写 DRAM；`str` 不需要映射 |
| R3/R4（image map） | VA `0xffffffc0806ee000` | `_data.._end` 被 `map_segment` 映成 `PAGE_KERNEL`（RW） |
| 拆 idmap 之后所有档 | 同一个 VA | image map 走 TTBR1，**与 TTBR0 无关**，永远有效 |
| `/init` | PA `0x208ee000` | `/dev/mem` |

安全性证据：
- `arm64_memblock_init()` 里 `memblock_reserve(__pa_symbol(_text), _end - _text)` ⟹
  这页**永久保留，不进 buddy**，内核永远不会分配它；
- 它**不在** `__init*` 段（`.pgtbl` 之后、`ALIGN` 之前，`free_initmem()` 不碰）⟹ 不会被"init 段毒化"；
- 它**不是**页表页 ⟹ `mark_rodata_ro`/`STRICT_KERNEL_RWX` 不会把它设成只读；
- 容器 `kernel_size = 0x1400800`，`0x66e000 < 0x1400000` ⟹ mboot 会把这段**零填**加载进来
  （不是残留 RAM）。

### 4.2 方案甲：三点"记录+返回" + `/init` 统一复位

```
R2 桩：写记录 → 重放 `mov x29,xzr` → ret
R3 桩：写记录 + dc cvac → 重放 `mov x29,sp` → ret
R4 桩：写记录 + dc cvac → 重放 `mov x29,sp` → ret
（可选再加）trap_init / sched_init / console_init / pre_sched 同 R4 桩
/init：读 PA 0x208ee000 → 校验魔数 → 写 0x23090000 / 0x28000000 / 0x54400000
       → 记一档 "USRP" → AEON 软复位（已有 sw_reset()，2/2 实测）
Android 起来后用 probeRW 读 0x23090000（备 0x28000000）
```

- **能拿到什么（一次上电）**：所有**到达过**的档位的 11 个字段（§5.2）+ `/init` 那一档；
  没到达的第一档就是死区上界，前档是下界 ⟹ **死区被夹到一条指令级**。
- **前提**：内核必须跑到 `/init`。**若中途死掉，没有扳机**（甲的唯一洞）。
- 代价：零风险（全是 `str`/`dc`/`ret`，不改任何内核语义）。**推荐做主方案**。

### 4.3 方案乙：R2 裸机装 WDT 当安全网

**可行性（RIU 在 primary_entry 能不能碰）——有直接证据，是 [实测] 级**：
`arch/arm64/kernel/m7642-dtb.S` 的 `m7642_beacon()` 在 `primary_entry` 的每个检查点被调用，
它写的是 **`0x1f240604` / `0x1f2407fc`（= RIU `0x1F000000 + 0x240604`）**，用 `strh`，
注释明说"runs before early_init_stack exists"，而**面板颜色曾经是当时的观测通道**
（`head.S` 里 9 个颜色检查点就是这么读出来的）。⟹ **MMU 关、EL2、无栈的状态下，
对 RIU 窗口做 16 位 store 是通的**（同一 aperture，离 WDT 的 `+0x6000` 只有 0x240000−0x6000 的偏移）。
另外厂 HAL 里 `HAL_WDT_Start()/Stop()` 是**空桩**（`vendor-wdt-xiu.md`）⟹ **没有时钟/电源使能步骤**，
[推论] 该块常开。

**寄存器与换算**（[实测] 来自 `/init` 的 2/2 + [推论] 来自厂头文件）：

| 偏移 | 宽度 | 值 | 依据 |
|---|---|---|---|
| `+0x00` | u16 | `1` = 装载/喂狗 | `w[0x6000/2]=1`（[实测]） |
| `+0x08` | u16 | `1` = 清"上次是狗咬的" | [实测] |
| `+0x10` | u16 | ticks 低 16 位 | `MST_XTAL_CLOCK_HZ=12000000`（厂 `mstar_chip.h`） |
| `+0x14` | u16 | ticks 高 16 位 | 同上；`WDT_SET_TIMER(x)` = `x*12e6`（x 是**秒**） |

`12 MHz` ⟹ **ticks = ms × 12000**；32 位计数器上限 `2^32/12e6 = 358 s`。
例：`60000 ms → 720000000 = 0x2AEA5400 → +0x10 := 0x5400, +0x14 := 0x2AEA`（已 objdump 核对，§6）。
厂头文件 `mstar_chip.h` 写的是 `+0x04`(rst)/`+0x08`(max)/`+0x0A`(max2)，与实测的
`+0x08/+0x10/+0x14` **不一致**（多半是别的 die 的布局）⟹ **以实测的 `/init` 序列为准**。

**WDT 复位后 `0x23090000` 是否必然丢？——证据互相矛盾，必须实测分清**

| 证据 | 内容 | 指向 |
|---|---|---|
| `vendor-wdt-xiu.md`（[实测] 2/2） | `m7642_wdt_ms=20000` 复位回来后，`0x23081000`/`0x23090000` **全零** | "WDT 复位丢 DRAM" |
| `wdt-beacon.md` §三（[实测]） | 厂内核 `panic` → 狗咬 → 复位后，**pstore/ramoops 里 127 KB dmesg 完整**（ramoops 在 `0x41900000`，是**保留区**） | "WDT 复位**不**丢 DRAM" |

两种解释都自洽：
- **(a) 复位源不同**：`AEON_SW_RESET`（厂 `MDrv_SYS_ResetAeon()`，我们 `/init` 抄的就是它）只复位
  AEON/CPU 侧，DDR 控制器不受影响 ⟹ DRAM 保；WDT 咬的是另一条复位线，可能连 DDR 一起复位，
  或者让 mboot 走"冷启动"分支重init DDR（`confirmed-facts` 记过"mboot 每次启动都重新初始化 DDR"）。
- **(b) 不是 DRAM 丢，是有人把这两页写成 0**：`0x2308/0x2309` 是**普通 System RAM**，
  完整 Android 起来后由 buddy 分配并清零；而 ramoops 是 `reserve-memory`，谁都不碰
  ⟹ 同一颗狗咬，保留区活、普通页死，**完全可以同时成立**。
- 判别实验（**一发，值一发**）：`/init` 同时写 `0x23090000` 和 `0x419c0000`（ramoops pmsg 区，
  内核不分配；注意**只能从 `/init` 写**，从 EL2/code1 写会挂，见 `wdt-beacon.md` §三），
  然后**装狗不喂**；回来后同时读两页。
  - pmsg 有、`0x23090000` 全零 ⟹ **(b)**：WDT 复位**保 DRAM**，方案的可用空间大一倍；
  - 两页都没 ⟹ **(a)**：WDT 通道只能当"自动爬回来"，不能当数据载体。

**与甲叠加的安全性**：
- 叠加是**可行**的，但不能互相破坏，三条纪律：
  1. **狗的超时必须远大于"到 `/init`"的时间**（日志里 3–5 s；给 60 s 上限 358 s 内）；
  2. **`/init` 先把狗改成"长超时 + 喂一口"，再做拷贝与 AEON 复位**（"停狗"的确切语义没测过，
     别赌 `Stop()`；它本来就是空桩）；
  3. **记录绝不放在会因狗咬而丢的地方**——记录在镜像 `.bss` 与 `0x23090000`，
     若 (a) 成立，狗一咬两者都归零 ⟹ **乙不能替代甲，只能替代"人去拔电"**。
- 收益：死在半路时盒子 **60 s 后自己回 Android**（不用插座/红外），我们得到"**没到 `/init`**"
  这一个比特；代价是那一刻的记录没了。
- 所以：**乙是甲的保险丝，不是甲的替代品。**

### 4.4 方案丙：记录写在 `0x23090000` 之外、Android 不碰的页，跑到底再复位

- **"Android 不碰的页"** 只有两类：① `reserve-memory`（ramoops `0x41900000..0x41A00000`、
  framebuffer `0x2D100000`）；② 实测 2/2 存活的普通页（`0x23090000`、`0x28000000`、
  `0x41700000`、`0x54400000`、`0x180000000`）。
- 但**内核侧在拆 idmap 之后只有 image map 可用**，上面这些地址**全都不可达**（除非再写一次
  TTBR0 切换、或等到 `paging_init` 之后用线性映射）。所以丙的"跑到底再复位"实际上只能：
  1. **把记录留在镜像里**（本设计的做法），靠 `/init` 拷出去；
  2. 或者等 `paging_init` 之后（`c2` 档起）用线性映射写 `0x28000000`/`0x54400000`。
- 丙能多拿的信息：如果 `/init` 之前就死，**一个字节也拿不到**（没有扳机）。
  所以丙**不比甲多**，只是把"记录→退役页"的搬运从 `/init` 挪到内核里，复杂度和风险都更高。
- **丙唯一值得保留的部分**：`/init` 里做**多页冗余**（`0x23090000` + `0x28000000` + `0x54400000`），
  成本 3 次 `memcpy`，把"某页被 Android 分配"这个风险压到可忽略。

### 4.5 推荐

**甲为主 + 乙做保险 + 丙的多页冗余**，具体：

1. R2/R3/R4 三个"记录+返回"桩（再加 `trap_init`/`sched_init`/`console_init` 三档，共 6 档/一次上电）；
2. R2 桩尾部顺手装狗（60 s），`/init` 改长超时 + 喂狗 + 拷贝 + AEON 复位；
3. `/init` 把记录扇到 3 个实测存活页；
4. **先做 §4.3 那个"pmsg vs 0x23090000"判别实验**（一发），它决定以后要不要把狗当数据通道。

**一次上电能拿回多少信息**：6 档 × 11 字段（大约 600 字节 hexdump）+ 交接现场 +
"最后一档 = 死区下界"这一条结论。**若死区在 R2 之前（mboot/暂存层），本设计什么也拿不到
——那属于 HANDOFF §2.2 `ep2` 的问题域，不归阶梯管。**

---

## 5 实现清单（只给规格，不落地）

### 5.1 tramp 新入口

在 `tramp-postmmu.S` 尾部追加（**全部落在 `0x36dc00..0x370000` 的零区里**）：

| blob 偏移 | 名字 | 世界 | 大小 | 内容 |
|---|---|---|---|---|
| `0xa00` | `_start_rec0` | PA（MMU 关） | 0xa4 | 记录，`REC_PA`，**无 cache op**，重放 `mov x29,xzr` |
| `0xb00` | `_start_rec1` | VA（image map） | 0xd0 | 记录，`REC_VA`，`dc cvac`×3 + `dsb`，重放 `mov x29,sp` |
| `0xc00` | `_start_rec2` | VA | 0xd0 | 同上（`R4`） |
| `0xd00` | `_start_wdt` | PA | 0x2c | 装狗，`ret` |
| （预留）`0xe00/0xf00/0x1000/0x1100/0x1200` | `rec3..rec7` | VA | 各 0xd0 | 同 `rec1`，重放各自站点的原指令（`0x100` 一槽，因为每个桩 0xd0 长） |

约束：
- `blob` 总长 = `0xd2c`（只做 R2/R3/R4 + 狗）/ `0x12d0`（把 `rec3..rec7` 全用上），
  都 < `0x2400` 零区 ✅；`mk-multi.sh` 的零区检查 **必须从
  `0x880` 改成 `≥ blob 实际长度`**（见 §2.5）；
- `build-postmmu.sh` 现在断言 `_start=0 / _start_kva=0x10 / _start_fdt=0xc0`，**新增三条**：
  `_start_rec0==0xa00`、`_start_rec1==0xb00`、`_start_wdt==0xd00`；
- 新增 `-D`：`-DREC_PA=0x208ee000 -DREC_VA=0xffffffc0806ee000 -DREC_OFF=0x66e000 -DWDT_MS=60000`，
  并**在 build 时复算** `REC_OFF`：`early_init_stack ≤ REC_OFF < _end − 0x1000` 且
  `REC_OFF+0x1000 ≤ kernel_size(0x1400800)`，不满足就 fail；
- 桩内**只用 `x9..x16`**（`x0..x8` 是现场、`x17`/`x18` 留给调用约定/SCS、`x19..x29` 是 callee-saved）；
- 桩内**不发 `bl`**（不需要栈），结尾一律 `ret`（`x30` 由 patch 点的 `bl` 设好 = `site+4`）。

### 5.2 记录格式（4 KiB 页）

```
+0x000  u32 magic   0x4d373634  ← **必须用读取端的字节序**（见下）
+0x004  u32 "ORPR"   0x5250524f  ← 让 tools/host/read-cands.sh 认成报告页
+0x008  u32 version = 1
+0x00c  u32 tag      "LADR" (0x5244414c)
+0x010  u32 seq      ← 每进一个桩 +1（唯一"递增"字段）
+0x014..0x03f 保留
+0x040 + id*0x80  每档 0x80 字节（一档两行 cache line）
    +0x00 u32 magic 0x4d373634
    +0x04 u16 id（1=R2 2=R3 3=R4 4..=后续档，0x0f=`/init`；0 号不用，留给将来）
    +0x06 u16 保留
    +0x08 u64 x0        （R3 的 setup_arch 参数 / R2 的 fdt 指针）
    +0x10 u64 x1
    +0x18 u64 x30       （= site+4，本身就是"哪一档"的证据）
    +0x20 u64 sp
    +0x28 u64 daif      （`mrs daif`，含 D/A/I/F）
    +0x30 u64 nzcv
    +0x38 u64 currentel （EL2=0x8 / EL1=0x4）
    +0x40 u64 cntpct_el0（时间戳；见下）
    +0x48 u64 mpidr_el1
    +0x50 u64 sctlr_el1 （**仅 VA 世界写**；EL2 下不可读，置 0）
    +0x58 u64 tcr_el1   （同上）
    +0x60..0x7f 保留
```

16 档 = `0x40 + 16*0x80 = 0x840`，一页装得下。

> ⚠ **魔数的字节序有两种写法，选错就"记录不在"**：
> - tramp 的 `_start_fdt` 写的是 `movz w7,#0x374d; movk w7,#0x3436,lsl16` = **`0x3436374d`**
>   （内存里是 `4d 37 36 34`，即字符串 "M764" 的**正序**）；
> - 而**读取端**比的是**字节** `34 36 37 4d` = 字 **`0x4d373634`**
>   （`tools/host/run-image.sh` 的 `MAGIC`、`tools/host/read-cands.sh:56` 的 `w[0]`、
>   HANDOFF §2.2 的判读表）。`read-cands.sh` 还要求 `w[1] == 0x5250524f`（"ORPR"）。
>
> ⟹ 本设计的页头用 `0x4d373634` + `0x5250524f`，**故意不用 tramp 那个顺序**：
> 这样现有读回工具不用改就能认。同一个字写成两种顺序、结果"桩跑了、复位了、记录却没有"
> 是一发就能白扔的坑（本仓 2026-11-27 已经在 `ep2` 的桩里踩过一次）。

**时间戳**：`mrs x, cntpct_el0`（编码 `0xd53be040`）。安全性有依据：
- at EL2（R2）：永远允许；
- at EL1（R3/R4 及以后）：Linux 自己在 `arch/arm64/include/asm/el2_setup.h` 的
  `__init_el2_timers` 里 `msr cnthctl_el2, #3<<10`（EL1PCTEN|EL1PCEN），`init_kernel_el`
  跑完就允许 ⟹ [推论] 安全；
- 唯一不确定的是"R2 时到底在哪个 EL"：`confirmed-facts` §19 三次实测都是 **EL2**，而 EL2 读
  `cntpct_el0` 永远允许 ⟹ 按实测无风险。**若哪天实测变成 EL1**（mboot 换了交接方式），
  把 `cntpct` 那两行包进 `cbz x15, 1f … 1:`，R2 入口置 `x15=0` 即可（离线样例里没开这个开关）。

**PSTATE** 用三个原始 `mrs`（`daif`/`nzcv`/`currentel`）而不是拼位：早期现场最要紧的是
"中断是否已屏蔽、在哪个 EL"，原始值最不容易读错。

### 5.3 cache 维护（记录必须落到 DRAM）

```
VA 世界（rec1/rec2/…，MMU 开）：
    dc  cvac, x13            ; 该档的槽（64 B 对齐，正好一行）
    add x12, x13, #0x40
    dc  cvac, x12            ; 槽的第二行
    dc  cvac, x10            ; 页头那一行
    dsb sy

PA 世界（rec0，MMU 关）：
    **什么都不做**（store 是 Device-nGnRnE，直达 DRAM）
    ⚠ 本机 MMU 关时 `dc ivac` 会 data abort（[实测] confirmed-facts §I.16）
```

- 用 `cvac`（clean+invalidate）而不是 `civac`：我们没有别的核在写这页，clean 到 PoC 就够；
  `cvac` 也顺带把"可能存在的旧行"清掉，对"上一次开机残留"更稳。
- **不需要** `ic iallu`（我们不在运行期改代码），**不需要** `tlbi`（不动页表），
  **不需要** 保存 FP/SIMD（桩不碰 q 寄存器）。
- `/init` 侧：`/dev/mem` 在 arm64 上是 `ioremap`（Device）⟹ 写出去就进 DRAM，
  不需要（也无法）做用户态 cache 维护。[实测] `rp6` 写 12 页跨复位 2/2 存活。

### 5.4 `mk-multi.sh` 的 `case "$ent" in` 要加的行

```sh
	rec0)    tgt=$(( TRAMP_AT + 0xa00 )) ;;   # R2  primary_entry+0x10 (MMU off)
	rec1)    tgt=$(( TRAMP_AT + 0xb00 )) ;;   # R3  setup_arch+0xc
	rec2)    tgt=$(( TRAMP_AT + 0xc00 )) ;;   # R4  start_kernel+0xc
	rec3|rec4|rec5|rec6|rec7)
	         tgt=$(( TRAMP_AT + 0xe00 + 0x100*(${ent#rec}-3) )) ;;  # 预留
	wdt)     tgt=$(( TRAMP_AT + 0xd00 )) ;;
```
还要在 `tools/host/ckpt.py` 的 `LADDER` 里加三条（**符号相对**，重建后自动跟随）：

```python
    "r2": ("primary_entry", 0x10, "R2: primary_entry 序言里 mov x29,xzr（建栈后、MMU 关）"),
    "r3": ("setup_arch",    0x0c, "R3: setup_arch 序言里 mov x29,sp（x30 已存栈）"),
    "r4": ("start_kernel",  0x0c, "R4: start_kernel 序言里 mov x29,sp"),
```
⚠ 这三条**不是函数入口**，`ckpt.py` 原来的名字全是 `sym+0`，加进来时要照上面写清楚，
否则后来的人会手贱改成 `setup_arch+0`——那是死循环（§3.2）。

另外三处**必须**一起改：
1. 零区校验 `need=0x880` → `need=$(( $(stat -c%s tramp-postmmu.bin) ))` 上取整
   （否则新 blob 的后 `0x184` 字节没人验）；
2. `build-postmmu.sh` 把 `REC_PA/REC_VA/REC_OFF/WDT_MS` 传进汇编，并断言 `REC_OFF` 仍落在
   `[early_init_stack, _end)` 且 `REC_OFF+PAGE ≤ 0x1400000`；
3. `mk-multi.sh` 的 `.meta` 里**新增** `rec_off:` / `rec_pa:` / `tramp_blob_md5:` 三行
   （这一批 `wb*` 没有 `.meta`，事后只能靠本文这种逆向复原，成本远高于写三行）。

### 5.5 `/init` 侧规格

```
1. 若命令行有 m7642_ladder：
   a) mmap /dev/mem, PA 0x208ee000, 4 KiB
   b) 校验 +0x00 == 0x4d373634 且 +0x04 == 0x5250524f（"ORPR"）
   c) 写一档 id=0x0f 的 "USRP" 记录（含 uptime / cntpct 换算后的秒）
   d) 4 KiB 分别写 PA 0x23090000 / 0x28000000 / 0x54400000
   e) 回读三次比对（写失败要能被看见）
2. 若同时有 m7642_wdt_ms：把超时改成 358000 ms 并喂一口（保守的"停狗"）
3. sw_reset()   ← 现有实现，2/2 实测
```

---

## 6 离线汇编验证（`/home/emfox/coding/m7642-build/tmp/rec-stub.S`）

命令：`aarch64-buildroot-linux-gnu-gcc -c rec-stub.S -o rec-stub.o && objdump -D rec-stub.o`
（工具链 `~/coding/m7642-build/toolchain/gcc13`，13.3.0）。关键编码：

| 语义 | 汇编 | 机器码 | 备注 |
|---|---|---|---|
| `0x208ee000` | `movz x10,#0xe000` + `movk x10,#0x208e,lsl16` | `d29c000a` `f2a411ca` | REC_PA |
| `0xffffffc0806ee000` | movz/movk ×4 | `d29c000a` `f2b00dca` `f2dff80a` `f2ffffea` | REC_VA |
| `0x1F006000` | `movz x6,#0x6000` + `movk x6,#0x1f00,lsl16` | `d28c0006` `f2a3e006` | WDT 基址 |
| `dc cvac, x13` | — | **`d50b7a2d`** | clean+invalidate by VA |
| `mrs x12, cntpct_el0` | — | **`d53be02c`** | 时间戳 |
| `mrs x14, currentel` | — | **`d538424e`** | EL 判定 |
| `mrs x12, sctlr_el1` / `tcr_el1` | — | `d538100c` / `d538204c` | VA 世界才读 |
| `mov x29, xzr` | — | `aa1f03fd` | R2 重放（== 原指令 ✅） |
| `mov x29, sp` | — | `910003fd` | R3/R4 重放（== 原指令 ✅） |
| 页头魔数 `0x4d373634` | `movz w12,#0x3634` + `movk w12,#0x4d37,lsl16` | `5286c68c` `72a9a6ec` | 读取端的字节序 |
| `"ORPR" 0x5250524f` | `movz w12,#0x524f` + `movk w12,#0x5250,lsl16` | `528a49ec` `72aa4a0c` | `read-cands.sh` 的 w[1] |
| `strh w7,[x6,#0x10]` / `#0x14` | — | `790020c7` / `790028c7` | WDT 超时低/高 |
| 60 s ticks | `60000*12000 = 0x2AEA5400` | low=`0x5400` high=`0x2aea` | 已核对 |

`bl` 编码核对（`mk-mainline-abort.py` 的算法，`0x94000000 | ((delta>>2)&0x3ffffff)`）：

```
R2: site 0x455048 → tgt 0x36e600 : delta = -0xE6A48  → 0x97fc656e   （✓ |Δ| << 2^27）
R3: site 0x463844 → tgt 0x36e700 : delta = -0xF5144  → 0x97fc2baf
R4: site 0x460928 → tgt 0x36e800 : delta = -0xF2128  → 0x97fc37b6
```

桩的实际长度（离线 `objcopy -O binary` 实测）：`rec0 = 0xa4`、`rec1 = rec2 = 0xd0`、
`wdt = 0x2c` ⟹ blob 末尾 `0x36e92c`（`0x36dc00 + 0xd2c`），
`_etext = 0x370000` ⟹ **留 0x16d4 字节余量**。

---

## 7 风险清单（按"要我一次上电成功"排序）

| # | 风险 | 级别 | 缓解 |
|---|---|---|---|
| 1 | 内核死在 `/init` 之前 ⟹ 没有扳机、记录拿不出来 | **高** | 乙（WDT）保证自动回 Android；§4.3 的判别实验决定狗能不能同时当数据通道 |
| 2 | R2 桩碰了 `dc`/EL1 寄存器/栈 ⟹ 直接挂在新桩上（比原来更难查） | 高 | 已按 [实测] §I.16 + §19 定死：R2 **只用 x9..x16、只 `str`、只读 EL2 合法寄存器** |
| 3 | 桩点在函数入口 ⟹ 假 `x30` 进栈帧、返回跳回 `site+4`（死循环） | 高 | 三处都选序言里的 `mov x29,…`，`x30` 已存栈；**新增档位前必须逐个确认这一点** |
| 4 | `REC_OFF=0x66e000` 随内核改动漂移（配置一变 `_end` 就动） | 中 | `build-postmmu.sh` 从 `System.map` 复算 `REC_OFF` 并断言区间 + 断言容器 `kernel_size` 覆盖它 |
| 5 | `mk-multi.sh` 的零区校验窗口比 blob 短（今天的 `0x880` vs `0xa04`） | 中 | 改成按 blob 实际长度校验（§2.5） |
| 6 | `0x23090000`/`0x28000000` 被 Android 分配掉 | 中 | 三页冗余 + 只在复位前一刻写 |
| 7 | 狗在 `/init` 之前咬 ⟹ 记录全丢（若 §4.3 判为 (a)） | 中 | 60 s 超时 + `/init` 第一件事就改长超时 |
| 8 | `sctlr_el1`/`tcr_el1` 在 EL2 读 ⟹ trap/UB | 低 | 桩内先 `mrs currentel`，`==0x8` 就跳过（`record_mmu_state` 同款保护） |
| 9 | 桩破坏 `x19`（`record_mmu_state` 的结果）⟹ `preserve_boot_args` 走错分支 | 低 | 桩不用 x19/x20/x21..x29 |
| 10 | 我们改完仍"全都不起来"，说明故障在 mboot/暂存层 | 中 | 先用 `ep2`（HANDOFF §2.2）判"mboot 有没有进容器"，别把两件事混在一发里 |

---

## 8 一次上电的执行序列（建议）

```sh
# 只构建，不刷（离线）
cd ~/coding/m7642
# 1) 先验 tramp 新入口的偏移与零区（build-postmmu.sh 的新断言会替你做）
# 2) 一张图六个桩：
probes/handoff/mk-multi.sh ladder1 r2=rec0 r3=rec1 r4=rec2
#   （或不经 ckpt.py：mk-multi.sh ladder1 0x455048=rec0 0x463844=rec1 0x460928=rec2）
# 3) tools/host/check-image.sh 过一遍（离线审计）
# 4) 上机时：命令行带 m7642_ladder 与 m7642_wdt_ms=60000
# 5) 读回：probeRW 读 0x23090000 / 0x28000000（各 0x400）
```

（本轮**不执行**以上任何硬件/镜像动作；上面只是留给下一步的规格。）

---

## 附：本文用到的、可直接复算的命令

```sh
K=~/coding/m7642-build/kernel/linux-735-out
python3 tools/host/resolve-params.py $K/arch/arm64/boot/Image $K/System.map   # ALIGN_OFF / SLOT_OFF
python3 tools/host/ckpt.py --sysmap $K/System.map --image $K/arch/arm64/boot/Image trap_init
aarch64-buildroot-linux-gnu-objdump -d --start-address=0xffffffc080455038 \
        --stop-address=0xffffffc080455060 $K/vmlinux
od -A x -t x4 -N 64 $K/arch/arm64/boot/Image      # 头：text_offset=0, image_size=0x670000
```

**产物**：`/home/emfox/coding/m7642-build/tmp/{rec-stub.S,rec-stub.o,wb-inspect.py,wb-vs-tree.py}`
（临时验证用，未入库、未生成任何 `.img`）。
