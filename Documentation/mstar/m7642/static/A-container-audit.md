# A · boot 容器静态审计（纯离线，未接触任何硬件）

> **⚠ 跑镜像的入口变了（2026-12-01 20:0x）**：现在用 `tools/host/boot-file.sh <tag>` 从
> `/boot/our.img` 启动（[RULES.md](../RULES.md) §1）。本文里"把镜像弄上板"的步骤属于**旧做法**
> （刷 recovery 槽 + BCB），已统一存档在 [OLD-recovery-slot.md](OLD-recovery-slot.md)；
> 本文其余内容（原理 / 判据 / 当轮记录）不受影响。


- 审计对象：`~/coding/m7642-build/out/m7642-{ep2,ep1,hov3,hov2,hov1,bl1,bl2,base1,base2,chan1,up7}.img`
  以及 `out/m7642-wb*.img`（共 22 张）。
- 手段：`python3` 直接解析 `ANDROID!` 头 + `aarch64-buildroot-linux-gnu-objdump -D -b binary -m aarch64`
  反汇编 + 与 `probes/resetstub/*.bin`、`probes/handoff/*.bin` 逐字节比对。**没有运行**
  `run-image.sh` / `preflight.sh` / `ladder-down.sh` / `clear-bcb.sh`，**没有** adb / mihome-ctl / ping（设备断电）。
- 证据等级沿用 `RULES.md` §0：**实测 / 推论 / 推测**。
- 本文只写这一份文件；仓库其它文件未改动，未生成任何镜像。

---

## 〇·结论速览

| 镜像 | 判定 | 一句话 |
|---|---|---|
| `ep2` | ❌ **FAIL（双致命）** | `code1` 的 `bl 0x21680000` 编码是对的，但桩实际在 `0x2167F800`（差 `page_size` = 0x800），目标处是**全零**；且 `code0` = `0x00000000` = `udf #0`，mboot 跳到 `Image_base` 第一条就陷阱。**任何入口模型下都进不了桩。** |
| `ep1` | ✅ **PASS（唯一可用的裸机桩镜像）** | `code0`=`0xfa405a4d`（EFI `ccmp`，无害且落空进下一条）、`code1` 的 `bl` 目标 = `Image+0x1400000`，该处 100 B **与 `entryprobe.bin` 逐字节相同**。⚠ 但桩写的魔数拼错（见 §三），记录头不会是文档写的 `34 36 37 4d`。 |
| `hov3` | ❌ **FAIL（与 ep2 同两个错）** | `handover.bin` 放在 `Image+0x13FFF800`，`bl` 指向 `Image+0x1400000`（全零）；`code0=udf #0`。 |
| `hov2` | ❌ **FAIL（历史已知）** | `code0 = code1 = 0x00000000` ⟹ mboot 跳进全零页（`udf #0`）。桩同样错位 0x800。 |
| `hov1` | ❌ **FAIL（历史已知）** | `kernel_size=0x800`，桩在 `Image+0x0`（能进），但 `code1` 不是分支；且桩在拷贝目标 `0x20280000` 上，**自己把自己拷掉**。 |
| `bl1` `bl2` | ✅ **PASS** | `code1` 是 `bl`，目标 = `Image+0x358CC0` / `Image+0x37E840` = `tramp _start_fdt(+0xC0)`；`abort-postmmu.bin` 在 `Image+0x1400000` 逐字节相同。 |
| `base1` `base2` `chan1` `up7` | ✅ **PASS** | 同上，目标 = `Image+0x380CC0`（`tramp _start_fdt`）。`chan1` 的 tramp 与今天的 `tramp-postmmu.bin` **逐字节相同**；其余几张的 7–21 B 差异里有 2 B 是各自的 `primary_entry`（`br x6` 立即数），属正常重链。 |
| `wb-*`（22 张） | ✅ **PASS（入口正确）** | 22 张布局完全一致：`code1` 的 `bl` → `Image+0x36C0C0` = tramp 的 `_start_fdt`；shim 指令与今天的 tramp 相同；`Image+0x1400200` 的交接入口是可执行代码（`mrs sctlr_el1…`）。⚠ 它们用的是**旧一版** tramp（与今天的 bin 差 1088/2564 B），且**没有 `.meta`**。 |

三条头条：

1. **`ep2` 是坏的，且坏法与 commit 829be33/8207f93 想修的那个问题同源**：`bl` 写对了，但 `mk-reset-container.py`
   把桩写在**文件偏移** `0x1400000`，而 `bl` 的目标是**镜像内偏移** `0x1400000`（= 文件 `0x1400800`），
   两者差恰好一个 `page_size`。（实测：`ep2` 文件 0x1400800 起 64 B 全零。）
2. **`ep2`/`hov2`/`hov3` 的 `code0` 是 `0x00000000`**。AArch64 里 `0x00000000` 不是 NOP，是 **`udf #0`**。
   文档的入口模型是「mboot 跳 `Image_base`，`code0` 是落空的无害指令（EFI 的 `MZ` `ccmp`），`code1` 才是分支」
   （`confirmed-facts.md` §B）。所以即使把 §1 的错位修好，这三张仍然死在第一条指令。`check-image.sh` 完全看不到这一点。
3. **dtb 覆盖的静态结论：结论方向对（`0x23090000` 能用），但给出的理由不成立。**
   `rp6/rp6b` 的原始 dump 是硬证据（实测 2/2，且暴露路径与 ep2 一模一样）；而「dtb 只有 23,283 B ⟹ 只写到
   `0x23005AF3`」这个推理是错的 —— env 的读取长度写死 `0x00100000`，分区本身就是 1 MiB（2048 扇区 @LBA 264832），
   23,283 B 只是**内容长度**，不是**传输长度**。详见 §四。

---

## 一、`tools/host/check-image.sh` 到底校验了什么

### 1.1 它实际做的五件事（逐行）

| # | 行 | 做的事 | 备注 |
|---|---|---|---|
| 1 | 26 | 头 8 B == `ANDROID!` | 只打印，不设退出码 |
| 2 | 27–31 | 偏移 8 起 8 个 u32 解成 `kernel_size, kernel_addr, ramdisk_size, ramdisk_addr, second_size, second_addr, tags_addr, page_size` | **字段名/偏移是对的**（Android boot header v0，实测：11 张镜像都是 `ka=0x20280000, ra=0x21280000, tags=0x20280100, ps=0x800`，与 `confirmed-facts.md` 的厂值头一致） |
| 3 | 36–41 | 取 `file[page_size+4]` 当"入口字"，判 `(w>>26)==0x25`（BL），再算 `tgt = 4 + imm26*4` | 见缺陷 D3/D4 |
| 4 | 43–49 | 假定桩在 `container+0x1400000`，打印 PA、判 `stub_off < kernel_size`、把 `d[ps+0x1400000:+256]` 前 16 B 打出来并存盘 | 见缺陷 D2/D6/D7 |
| 5 | 51–56 | 用硬编码的 `copy 0x30000800→0x20280000, len 0x12d4a00, jump 0x21220000` 判"桩是否落在交接拷贝区里" | 见缺陷 D8 |

第 58–68 行再加一段 `objdump`：把 `file[0x800:0xC00]` 反汇编 0x20 B，把上面那 256 B "桩" 反汇编。

### 1.2 它**没有**做的事

- 没有 `code0` 语义检查（**最关键**，见 D1）。
- 没有"`bl` 目标 == 桩所在偏移"的断言（D2）。
- 没有把桩字节与 `probes/resetstub/*.bin`（或任何期望值）比对——只 `hex` 打前 16 B（D6）。
- 没有 `PASS/FAIL`、没有非零退出码、没有 md5、不读 `.meta`（D6/D9）。

### 1.3 缺陷清单（按危害排序）

**D1（致命 · 语义）只审 `code1`，不审 `code0`。**
本仓库自己的入口模型写在 `confirmed-facts.md` §B（第 37–45 行）：*「入口 = `Image_base`，`code1` 是 PC 相对跳转」*，
两张厂镜像的 `code1` 都是相对跳转，所以「mboot 只要跳 `Image_base+0` 就进得去」——前提是 `code0` 必须**落空**
（厂/我方都是 EFI stub 的 `MZ` `ccmp`，`0xfa405a4d`）。`check-image.sh` 只读 `ps+4`，因此
`ep2`/`hov2`/`hov3` 的 `0x00000000`（`udf #0`）一路绿灯。证据：脚本对这三张的输出与 `ep1` 无法区分。

**D2（致命 · 语义）不判"目标是否落在我们放的桩里"。**
`tgt` 算出来只用于打印；`stub_off = 0x1400000` 是硬编码常量，**两者相等与否从不比较**。
`ep2` 的 `tgt=0x1400000` 与"桩应在的偏移"数值相同，但桩实际在文件 `0x1400000`
（镜像内 `0x13FFF800`）——脚本读的 `d[ps+0x1400000]` 恰好是 `bl` 的落点，读到 64 B 零也不报警。

**D3（潜在 · 位移计算）`imm26` 没做符号扩展。**
第 39 行 `tgt = 4 + ((w & 0x3ffffff) << 2)`：`imm26` 是 **26 位有符号**（bit25 为符号位），后向 `bl` 会算成巨大正数。
数值示例（`delta = -4100`，即 `bl 0x2027F000`，`w = 0x97FFFBFF`）：

| | 值 |
|---|---|
| 真目标（PA） | `0x2027F000` |
| check-image 打印 | `PA 0x3027F000`（高 0x10000000，且落在镜像外也照样打印） |

目前 11+22 张镜像的 `bl` 全部是**前向**，所以这是**尚未触发的潜在 bug**（实测：22+11 张 `imm` 的 bit25 全为 0）。
一旦有人把桩放到 `code1` 之前（例如放回 `Image+0x100`），这个检查就会给出完全错误的地址。

**D4（中等 · 单位混淆）打印的 "container+0x%x" 少加了 `page_size`。**
`tgt` 是**镜像内（kernel-relative）偏移**，`code1` 所在的位置是镜像内 4 / 文件 `ps+4`，所以
文件偏移 = `ps + tgt`。脚本却把 `tgt` 直接标成 `container+…`。对 `ep2` 它打印
`container+0x1400000`，而那条 `bl` 真正落在**文件 `0x1400800`**。这个 0x800 的标签错误正好把 D2 和
`mk-reset-container.py` 的 0x800 错位一起盖住了（两者互相"印证"）。

**D5（中等 · 判据过窄）只认 `0x25`（BL），把厂方自己的写法判成 "NOT a bl"。**
`confirmed-facts.md` §B 的表：原厂 4.9 `code1 = 0x143e7fff`、7.3 `code1 = 0x1411540d`，两条的 bit31..26 都是
`0b000101` = **`b`**，不是 `bl`。本项目要用 `bl` 是合理的（桩把 `x30` 记下来当"确实从 `code1` 进来"的凭据），
但脚本的文案 "NOT a bl" 会被读成 "镜像坏了"。

**D6（中等 · 没有判定）脚本永远 `exit 0`，桩只打前 16 B。**
实测：把 `ep2` 的桩换成 64 B 零、或换成任意垃圾，脚本输出里唯一的区别是 `stub bytes` 那一行 16 字节的 hex。
它**不会**说"桩不对"。`RULES.md` §1/§8 要求的"先离线审一遍"因此只挡得住 `hov1/hov2` 那种"
`code1` 不是分支"的形态，挡不住"分支进零页"。

**D7（轻微 · 一致性）第二段把 `page_size` 写死成 `0x800`。**
第 64 行 `d[0x800:0x800+…]` 用的是常量，第一段用的是头里的 `ps`。头一旦不是 2048 就会反汇编错地方。

**D8（轻微 · 假设未断言）交接常量写死且不回查头。**
`copy_src/copy_len/entry` 写死（`0x30000800 / 0x12d4a00 / 0x21220000`），但 `lo/hi` 用头里的 `ka`。
`confirmed-facts.md` 记过一次"把 `kernel_addr` 改成 `0x20400000` 就硬挂" ⟹ 脚本应当断言
`ka == 0x20280000 and ps == 0x800`，现在没有。

**D9（流程）不读 `.meta`、不比 md5。**
`RULES.md` §4 要求"每张镜像旁边留 `.meta`（image md5 / kernel md5 / sysmap / config / 参数）"。
实测：`bl1/bl2/base1/base2/chan1/up7` 有 `.meta`；**`ep1/ep2/hov1/hov2/hov3` 和全部 22 张 `wb-*` 没有**。

> 小结：`check-image.sh` 现在是一个**打印器**，不是**检查器**。它对本次任务最有价值的两条
> （`code0` 是否可执行、`bl` 目标是否落在桩上）恰好都不看。

---

## 二、逐镜像审计

### 2.1 公共事实（全部实测）

| 事实 | 值 | 证据 |
|---|---|---|
| 容器头 | `ANDROID!` + v0 八字段；`kernel_addr=0x20280000`、`ramdisk_addr=0x21280000`、`tags_addr=0x20280100`、`page_size=0x800` | 11+22 张全部一致 |
| `kernel_size` | 除 `hov1`（0x800）外全部 `0x1400800`（20 MiB + 2 KiB） | 实测 |
| arm64 Image 头 | `code0=0xfa405a4d`（除 ep2/hov2/hov3 的 `0`、hov1 的 `0xd2800009`）；`+0x38` 处 `ARM\x64` 魔数在 | 实测 |
| `image_size`（Image 头 +0x10） | `0x670000`(wb) / `0x6c0000`(bl1,ep1) / `0x700000`(up7) / `0x710000`(base1/2,chan1) | 实测 |
| mboot 按 **`kernel_size`** 而不是 `image_size` 拷贝 | 交接家族的 `abort-postmmu` 落在 `Image+0x1400000`（**远超** `image_size`），而 `Image+0x1400200` 是**实际被执行的交接入口**（`confirmed-facts.md` §34.5 坑 4 记录过跳空会 `udf`）⟹ 0x1400200 之前的字节确实被拷进去了 | 实测（间接） |
| `0xfa405a4d` 的含义 | `ccmp x18, #0, #0xd, pl`（EFI stub 的 `efi_signature_nop`，"MZ" 就藏在低 16 位 `0x5a4d`），**不跳转、落空** | 反汇编实测 |

### 2.2 主表（resetstub 家族 —— 这轮"判 mboot 进没进容器"用的就是这批）

| 镜像 | md5 | `code0`（PA `0x20280000`） | `code1`（PA `0x20280004`） | `bl` 目标（镜像内） | 目标处实际内容 | 桩实际位置（镜像内 / 文件） | 判定 |
|---|---|---|---|---|---|---|---|
| `ep2` | `ebefc994…` | `00000000` **`udf #0`** | `944fffff` = `bl 0x21680000` | `0x1400000` | **全零**（`udf #0`） | `0x13FFF800` / `0x1400000`（`entryprobe.bin` 100 B，逐字节相同） | ❌ **FAIL** |
| `ep1` | `c50f181b…` | `fa405a4d` ccmp（无害） | `944fffff` = `bl 0x21680000` | `0x1400000` | **`entryprobe.bin`**（100 B，md5 `df1ad5a8…` 逐字节相同） | 同左（正确） | ✅ **PASS** |
| `hov3` | `74ee5d1c…` | `00000000` **`udf #0`** | `944fffff` = `bl 0x21680000` | `0x1400000` | **全零** | `0x13FFF800` / `0x1400000`（`handover.bin` 104 B） | ❌ **FAIL** |
| `hov2` | `8bc3b128…` | `00000000` | `00000000`（非分支） | — | — | `0x13FFF800` / `0x1400000`（`handover.bin`） | ❌ **FAIL** |
| `hov1` | `9562cc78…` | `d2800009` = `mov x9,#0`（桩首条） | `f2a46109` = `movk`（非分支） | — | — | `0x0` / `0x800`（`handover.bin`） | ❌ **FAIL**（桩自我覆盖） |

`ep2` / `hov3` 的错位量 = `0x800` = `page_size`。桩 100/104 B 结束于 `0x2167F864`，
`bl` 落点 `0x21680000` 在其后 `0x79C` 处；落点仍在 `kernel_size`（0x1400800）覆盖范围内，所以拷进去的是**零**。

### 2.3 主表（交接家族 —— 走厂内核交接的常规镜像）

| 镜像 | md5 | `code0` | `code1` | `bl` 目标（镜像内） | 目标处 | `Image+0x1400000`（交接桩） | 判定 |
|---|---|---|---|---|---|---|---|
| `bl1` | `618c4cda…` | `fa405a4d` | `940d632f` | `0x358CC0` | tramp `_start_fdt`（+0xC0） | `abort-postmmu.bin` **逐字节相同** | ✅ PASS |
| `bl2` | `3ab444aa…` | `fa405a4d` | `940dfa0f` | `0x37E840` | 同上 | 逐字节相同 | ✅ PASS |
| `base1` | `6df40bfc…` | `fa405a4d` | `940e032f` | `0x380CC0` | 同上 | 逐字节相同 | ✅ PASS |
| `base2` | `984dccd2…` | `fa405a4d` | `940e032f` | `0x380CC0` | 同上 | 逐字节相同 | ✅ PASS |
| `chan1` | `e7dc770c…` | `fa405a4d` | `940e032f` | `0x380CC0` | 同上 | 逐字节相同 | ✅ PASS |
| `up7` | `45525a45…` | `fa405a4d` | `940e032f` | `0x380CC0` | 同上 | 逐字节相同 | ✅ PASS |

与今天的 `probes/handoff/tramp-postmmu.bin`（2564 B，md5 `26382584…`）逐字节比：

| 镜像 | tramp 基址（文件） | 差异字节 | 首个差异 |
|---|---|---|---|
| `chan1` | `0x381400` | **0** | — |
| `base1`/`base2` | `0x381400` | 7 | `+0x106` |
| `up7` | `0x381400` | 8 | `+0x12C` |
| `bl2` | `0x37EF80` | 12 | `+0x108` |
| `bl1` | `0x359400` | 21 | `+0x106` |

差异点分布在 `+0x106…+0x6B9`。其中最靠前的一两处是 shim 末尾 `movz x6, #imm` 的立即数
（`up7`/`bl2` 连这半边都相同，所以它们首个差异在 `+0x12C`/`+0x108`）。
**这个立即数不是"小改"，而是每张镜像自己的 `primary_entry`** —— tramp 的 `code1` shim 末尾是
`movz x6,#lo / movk x6,#hi / br x6`，各镜像必须指向自己的内核。实测各镜像的 `x6`（= `br` 目标）：

| 镜像 | shim 的 `br x6` | 镜像内偏移 | 目标处头 8 B | 判 |
|---|---|---|---|---|
| `bl1` | `0x206C2038` | `+0x442038` | `f1570094 03580094`（两条 `bl`） | ✅ 落在本镜像内、是函数入口 |
| `bl2` | `0x206EC038` | `+0x46C038` | `f16f0094 03700094` | ✅ |
| `chan1` / `up7` | `0x206FC038` | `+0x47C038` | `f16f0094 03700094` | ✅（与今天的 tramp 相同） |
| `base1` / `base2` | `0x206FD038` | `+0x47D038` | `456c0094 576c0094` | ✅ |
| `wb-*`（22 张） | `0x206D5038` | `+0x455038` | `ef4b0094 014c0094` | ✅（与文档里 7.3 的 `primary_entry=+0x455038` 吻合） |

⟹ 除这 2 个字节（每代自己的 `primary_entry`）外，入口区 `+0x0 / +0x10 / +0xC0` 全部一致，
所以"与今天的 probe 逐字节不同"**不代表镜像坏了**，只代表重链过；**不能用今天的 bin 做逐字节校验**。
全部 6 张的交接入口 `Image+0x1400200` 都是 `mrs x16, sctlr_el1 / mov x27,x16 / tbz …`（关 MMU 那段）——
**不是零**，与 §34.5 坑 4 的"跳进零字节会 `udf`"对照，这几张是好的。

### 2.4 主表（`wb-*` 22 张，布局完全相同）

`wb-b1, wb-c1, wb-c2, wb-console_init, wb-sched_init, wb2-b1b, wb2-trap_init, wb2-zonelists,
wb3-post_mmcore, wb3-pre_mmcore, wb4-mm1..mm4, wb5-mm5, wb5-mm7, wb5-mm8, wb6-kc1..kc4, wb6-panic`

| 项 | 值 | 证据 |
|---|---|---|
| `code0` | `0xfa405a4d`（ccmp，无害） | 实测（22/22） |
| `code1` | `0x940db02f` = `bl 0x205EC0C0` ⟹ 镜像内 `0x36C0C0` | 实测（22/22） |
| 目标处 | tramp 的 `_start_fdt`（tramp 基址 `Image+0x36C000` = 文件 `0x36C800`）；shim 与今天的 tramp 只差 `+0x106` 那个 `movz` 立即数（`x6 = 0x206D5038` = 本镜像的 `primary_entry`，见 §2.3 表） | 实测 |
| tramp 整体 | 与今天的 `tramp-postmmu.bin` 差 **1088/2564 B**（`+0x106…+0xA03`）⟹ 旧一版（检查点/记录串不同） | 实测 |
| `Image+0x1400000` | 有 `abort-postmmu` 形态的桩（前 0x200 B 为零，入口在 `+0x200`，即 `Image+0x1400200`），与今天的 bin 差 115/812 B（正文差异），**入口 `+0x200` 是可执行代码** | 实测 |
| `.meta` | **缺失（22/22）** | 实测 |
| 判定 | ✅ **入口正确**（`bl` 目标落在桩上、桩是 shim） | — |

> 注意：`wb-*` 与今天的 `probes/handoff/tramp-postmmu.bin` 不是同一版，**不能**用今天的 bin 做逐字节校验；
> 要校验必须按那张镜像自己的 `.meta`/构建时代重编。这不影响"入口是合法 `bl`、落在我们桩上"这一判定。

---

## 三、`ep2` 入口桩逐条核对（HANDOFF §2.2）

桩字节 = `probes/resetstub/entryprobe.bin`（100 B，md5 `df1ad5a8…`），`ep2` 里位于文件 `0x1400000`
（镜像内 `0x13FFF800`，PA `0x2167F800`）——注意 `bl` 的落点是 `0x21680000`，**不在桩上**（§二）。

以下按 `--adjust-vma=0x21680000` 反汇编（即"假如它真的被从 0x21680000 执行"）：

```text
2167F800: d2800009  mov  x9, #0x0            ; ⚠ 实际执行地址是这个，不是 21680000
2167F804: f2a46129  movk x9, #0x2309, lsl #16      ; x9 = 0x23090000  ✓
2167F808: 5286e6ca  mov  w10, #0x3736
2167F80C: 7289a68a  movk w10, #0x4d34              ; w10 = 0x4D343736  ✗ 见 §3.3
2167F810: b900012a  str  w10, [x9]                 ; -> 0x23090000
2167F814: 5289e84a  mov  w10, #0x4f42
2167F818: 728a89ea  movk w10, #0x544f              ; w10 = 0x544F4F42 = "BOOT" ✓
2167F81C: b900052a  str  w10, [x9, #4]
2167F820: f9000520  str  x0,  [x9, #8]             ; FDT 指针 ✓
2167F824: f900093e  str  x30, [x9, #16]            ; 返回地址 ✓
2167F828: f9000d21  str  x1,  [x9, #24]            ; 文档没写这一条（多写的）
2167F82C: d283f981  mov  x1, #0x1fcc
2167F830: f2a3e401  movk x1, #0x1f20, lsl #16      ; x1 = 0x1F201FCC ✓ MHEG5_CPU_STOP
2167F834: 52800022  mov  w2, #0x1
2167F838: 79000022  strh w2, [x1]                  ; 16 位写 1 ✓（RIU 是 16 位寄存器）
2167F83C: d2a00803  mov  x3, #0x400000             ; 4,194,304 次空转
2167F840: f1000463  subs x3, x3, #1
2167F844: 54ffffe1  b.ne 2167F840                  ; ≈ 4.2M 周期（1 GHz 下 ~4–8 ms）
2167F848: d2842184  mov  x4, #0x210c
2167F84C: f2a3e404  movk x4, #0x1f20, lsl #16      ; x4 = 0x1F20210C ✓ AEON_SW_RESET
2167F850: 79400085  ldrh w5, [x4]
2167F854: 121f38a5  and  w5, w5, #0xFFFE           ; 清 bit0（读-改-写）✓
2167F858: 79000085  strh w5, [x4]
2167F85C: 79000082  strh w2, [x4]                  ; 再置 bit0 ✓
2167F860: 14000000  b    .                         ; 死循环 ✓
```

### 3.1 与 HANDOFF §2.2 的逐条对照

| 文档说法 | 实际 | 判 |
|---|---|---|
| 「`ep2` 的入口是 `bl 0x21680000`」 | `code1` 的**编码**确实是 `bl 0x21680000`（`delta=+0x13FFFFC`），但 (a) `code0` = `udf #0` 先死；(b) 桩不在 0x21680000 | ❌ **不符** |
| 「100 字节桩」 | `entryprobe.bin` = 100 B，镜像内逐字节相同 | ✅ 相符 |
| 「写 `M764`/`BOOT` + x0 + x30 到 `0x23090000`」 | 地址 ✓、`BOOT` ✓、`x0`@+8 ✓、`x30`@+16 ✓；**`M764` 写错**（见 §3.3）；另外还写了 `x1`@+24（文档未提） | ❌ **部分不符** |
| 「`0x1F201FCC` `MHEG5_CPU_STOP=1`」 | `strh #1` ✓ | ✅ |
| 「延时」 | `0x400000` 次 `subs/b.ne` ≈ 4–8 ms | ✅（与已实测的 `/init` 版 `usleep(1000)`=1 ms 同量级；**推论**够用，未单测） |
| 「`0x1F20210C` 清 bit0 再置 bit0」 | `ldrh / and #0xFFFE / strh / strh #1` ✓ 顺序与 `/init` 的 `sw_reset()` 完全一致 | ✅ |
| 「→ 脉冲 AEON 复位（温复位保留 DRAM）」 | 顺序正确；`0x23090000` 存活有 `rp6` 实测背书（§四） | ✅（复位本身无实测证据，因为桩从未被执行过） |

### 3.2 两个致命问题（为什么 `ep2` 一定进不了桩）

1. **`code0 = 0x00000000` = `udf #0`。** mboot 跳 `Image_base`（`0x20280000`）第一条规定性未定义指令异常；
   VBAR_EL2 是 mboot 留下的、MMU 关，基本等于挂死。**放在那里的 `bl` 永远执行不到。**
   （`mk-reset-container.py` 第 48–50 行的注释把 `code0` 的零当成"全零页"、以为 `code1` 的 `bl` 能救，
   这条假设只在"0x00000000 是 NOP"时成立——AArch64 不是。）
2. **`bl` 落点与桩差一个 `page_size`。** `mk-reset-container.py`：
   - 第 33 行 `STUB_AT = 0x1400000`，第 46 行 `img = hdr + b"\0"*(at-PAGE) + stub` ⟹ 桩在**文件** `0x1400000`，
     即镜像内 `0x13FFF800`、PA `0x2167F800`；
   - 第 52 行 `tgt = KERNEL_ADDR + at` ⟹ `bl` 指向**镜像内** `0x1400000`、PA `0x21680000`。
   同一常量被当成两种偏移用。修法二选一：桩写到 `PAGE + at`（`0x1400800`），或 `tgt = KERNEL_ADDR + at - PAGE`。
   `ksz` 也要相应保证覆盖到桩尾（现在 `0x1400800` 刚好只够覆盖"零"那一侧）。

> **稳健性**：这两条互相独立。即使有人坚持"mboot 其实跳 `Image_base+4`"，`bl` 仍落进零页 ⟹ 仍 FAIL；
> 即使把桩挪到 `0x21680000`，`code0` 的 `udf` 仍先死 ⟹ 仍 FAIL。**`ep2` 在两种入口模型下都不成立。**

### 3.3 记录值拼错（`M764` → `674M`）

`entryprobe.S`：

```asm
	movz	w10, #0x3736
	movk	w10, #0x4d34			/* "M764" */
```

`w10 = 0x4D34_3736`，小端落内存是 `36 37 34 4D`。而文档/工具链一致期望的是 **`0x4D373634`**（内存 `34 36 37 4D`）：

| 来源 | 常量 | 内存字节 | 判 |
|---|---|---|---|
| `HANDOFF.md` §2.2 判读表 | 期望 `34 36 37 4d` | `34 36 37 4D` | 基准 |
| `probes/initramfs-init.c:248` `w[0]=0x4d373634` | `0x4D373634` | `34 36 37 4D` | ✅ 一致 |
| `tools/host/read-cands.sh:56` `w[0]==0x4d373634` | `0x4D373634` | `34 36 37 4D` | ✅ 一致 |
| `probes/resetstub/handover.S`（`movz #0x3634` / `movk #0x4d37`） | `0x4D373634` | `34 36 37 4D` | ✅ 一致 |
| **`probes/resetstub/entryprobe.S`（`movz #0x3736` / `movk #0x4d34`）** | **`0x4D343736`** | **`36 37 34 4D`** | ❌ **半字写反** |
| `probes/handoff/tramp-postmmu.bin` `+0xC0`（`movz #0x374d` / `movk #0x3436`） | `0x3436374D` | `4D 37 36 34` = ASCII `M764` | ⚠ 另一种约定 |

⟹ **两个后果**：
1. 用 `ep2`/`ep1` 的记录判"mboot 进没进容器"时，按 `HANDOFF.md` 的 `34 36 37 4d` 去比对**一定不等**，
   会被误判成"没进去"——这正是历史上浪费轮次的那种误判。
2. 顺带暴露一个**文档级不一致**：`init.c`/`handover`/`read-cands.sh` 用「值 = 0x4D373634」，
   而 `tramp` 的 `code1` shim 用「ASCII 串 `M764`」（值 0x3436374D）。同叫 "M764"，字节相反。
   建议统一在文档里写清"按 u32 读还是按字符串读"，并修 `entryprobe.S` 的两个半字。

### 3.4 结论

- `ep2` = **不可用**（`code0` 陷阱 + 落点错位 + 记录魔数错，三个独立问题）。
- `ep1` = 结构上**唯一正确**的裸机桩镜像（入口、落点、字节、复位序列都对），但**记录魔数仍是错的**；
  要用它，先修 `entryprobe.S` 的两个半字并重出镜像（那是"生成新镜像"，超出本次审计范围，未做）。
- `hov3` = 与 `ep2` 同样的两个致命问题（桩换成 `handover.bin`）。

---

## 四、"dtb 覆盖不到 `0x23090000`" 的判断：证据评估

### 4.1 待验命题（两条要分开）

- **P1（结论）**：`0x23090000` 可以作为"跨 AEON 复位"的记录页 ⟹ **能用**。
- **P2（理由）**：因为 dtb 分区实测只有 23,283 B ⟹ 只覆盖 `0x23000000..0x23005AF3` ⟹ **碰不到** `0x23090000`。

### 4.2 支持 / 反驳 P1、P2 的证据

| # | 证据 | 内容 | 支持谁 | 等级 |
|---|---|---|---|---|
| E1 | `out/rp6-cands.txt.raw` / `out/rp6b-cands.txt.raw`（原始 dump） | `/init` 种 12 页 → 用户态写 `0x1F201FCC/0x1F20210C` 复位 → Android 起来后 `probeRW` 读回。`0x23090000` = `34 36 37 4d` `4f 52 50 52`(="ORPR") `02 00 00 00` … `de c0 de c0`（哨兵完好），**两次运行一致**。同一份 dump 里 `0x23081000`（ver=4 信标）、`0x23082000`（我们内核的 dmesg 文本）也都还在。 | **P1 强支持** | **实测** |
| E2 | 同 E1（暴露路径） | 这三页都在 `0x23000000..0x230FFFFF` 内；而 Android 起来必然经过 mboot 的 `bootcmd`（`mmc read.p 0x23000000 dtb 0x00100000; …; bootm`）。⟹ **跨过一次完整的 mboot dtb 装载**仍然活着。 | **P1 强支持 / P2 的理由被削弱** | 实测 + 推论 |
| E3 | `confirmed-facts.md` §I.1 | `code1` 探针写在 `0x23080000..0x230F0000` 的 8 页，Android 起来 32 s 后**8 页全部完好**。 | P1（这些页 Android 不碰） | 实测（同一次启动内写入，跨启动信息弱） |
| E4 | `flash-and-recovery.md:484,507`、`ramoops.md:22` | 厂方升级脚本对 dtb 只用 `0x5AF3` = **23,283 B**；厂 DTB 的 `totalsize` 也是 `0x5af3`。 | P2 的**前半句**（内容长度） | 实测 |
| E5 | `mboot-env.md:61`、`tools/host/set-env-rec.sh:34`、`confirmed-facts.md:564` | `bootcmd` **和** `recoverycmd` 写的都是 `mmc read.p 0x23000000 dtb 0x00100000`，即**传输长度 1 MiB**。 | **反驳 P2**（长度写死 1 MiB） | 实测（env 原文） |
| E6 | `confirmed-facts.md:4069`（26 分区表）`mboot-bootmode.md:85`、`BASELINES.md:27` | `dtb` = p12，`start=264832, size=2048 扇区` = **1 MiB**；归档 1,048,576 B。⟹ 1 MiB 的读**不会**因为分区太短而失败。 | **反驳 P2**（分区够大，读满 1 MiB 合法） | 实测 |
| E7 | `confirmed-facts.md` §34.3、`wdt-beacon.md:83` | 文档明写 `0x23080000 / 0x23090000` 都落在 dtb 装载窗口内 ⟹「跨启动必被覆盖」，`HANDOFF.md` §2.2 表格第 2 行据此写"需换页"。 | 反驳 P1 | **推论/文档断言**（从 E5 推的，没测） |
| E8 | `confirmed-facts.md:1618`（kva6 那一发） | 同一启动内读 `0x23090000` 读到的是 `code1` shim 的 `M764/FDT` 记录。 | 中性（同启动，不涉跨启动） | 实测 |
| E9 | `confirmed-facts.md:1368`（08:03 假阳性） | 以为进了 recovery、实际走了 `bootcmd`，此时 stash 读回的是"**dtb 残渣**"。 | 弱支持 E7（说明该区确实可能被 dtb 数据写过） | 推测（事后追述） |
| E10 | `vendor-wdt-xiu.md:46` | **WDT 复位**后 `0x23081000/0x23090000` 全零 ⟹ 那是"待机切电丢 DRAM"，与 AEON 温复位不是一回事。 | 限定 P1 的适用范围（只对 AEON 复位成立） | 实测 |

### 4.3 判定

| 命题 | 判定 | 等级 | 说明 |
|---|---|---|---|
| **P1：`0x23090000` 可用作跨 AEON 复位的记录页** | ✅ **成立（能用）** | **实测**（E1 的 2/2，且失败面与 `ep2` 协议完全一致） | 注意适用条件：只对 **AEON 温复位**成立；WDT 复位/断电会丢（E10）。另外 `CHANNEL.md` 提醒它落在日志页尾（`0x23082000..0x23091fff`），信标写超 `0xE000` 会盖它；`ep2/ep1` 没有内核、不写日志，所以对本协议无影响。 |
| **P2 的推理：23,283 B ⟹ 只覆盖到 `0x23005AF3` ⟹ 碰不到** | ❌ **不成立（推理错）** | 推论 | **把"内容长度"当成了"传输长度"**。env 明写 `0x00100000`（E5），分区本身就是 1 MiB（E6），所以**声明的**写入范围是 `0x23000000..0x230FFFFF`，包含 `0x23090000`。E1 只能证明"**实际上**没写到那么远"，不能证明"因为内容短所以没写"。 |
| **`HANDOFF.md` §2.2 表格第 2 行「记录会被 dtb 覆盖、需换页」** | ❌ **应当删除/改写** | — | 与 E1 直接冲突（2/2 存活）；更糟的是它给出的诊断路径会误导：`ep2` 本来就是坏的（§三），读不到 `M764` 时按这一行会判成"被覆盖了"，而真因是"根本没进桩"。 |

### 4.4 要把 P2 钉死，需要一次直接测量（都是一次上电，不用改镜像）

按性价比排序，任选其一即可把"实际写多远"变成实测：

1. **同启动内看 `0x23005AF3` 之后的内容**：在 `tools/host/read-cands.sh` 的候选列表里加两个页
   （`0x23006000`、`0x2300A000`，各读 32 B；**只改读回脚本，不碰镜像**），与 DTB 尾部之后的擦除填充对比：
   若是**擦除填充**（`00` 或 `FF`，与分区尾部一致）⟹ mboot 确实写了不止 23 KB（P2 错，E1 只能归因于"那次启动没走 dtb 装载/或读被钳位"）；
   若是**旧 RAM 残渣/我们的记录** ⟹ 写入确实止于 DTB 尾部（P2 对）。
2. **在 Android 侧直接读 dtb 分区尾部**（`dd if=/dev/block/by-name/dtb skip=…`）看是不是全 `FF`/`00`，
   确认"内容长度"与"分区长度"确实不同（这一步离线也能做：`backups/` 里的 dtb 归档就有 1 MiB）。

> 也就是说：**P1 可以直接用（实测已背书），但文档里不要再用 P2 这句话当理由**，改成
> "实测：`0x23090000` 跨 AEON 复位存活 2/2（`rp6/rp6b`），机制未定（读写长度写死 1 MiB，但实际未观察到覆盖）"。

---

## 五、复现命令（全部离线）

```sh
# 头 + 入口字 + bl 目标（本审计用的核心脚本，等价于下面几行）
python3 - <<'PY'
import struct
for t in ["ep2","ep1","hov3","hov2","hov1","bl1","bl2","base1","base2","chan1","up7"]:
    d=open("/home/emfox/coding/m7642-build/out/m7642-%s.img"%t,'rb').read()
    ks,ka=struct.unpack_from('<2I',d,8); ps=struct.unpack_from('<I',d,36)[0]
    w0,w1=struct.unpack_from('<2I',d,ps)
    imm=w1&0x3ffffff; simm=imm-(1<<26) if imm&(1<<25) else imm
    print(t,hex(w0),"bl" if w1>>26==0x25 else "NOT-bl","koff",hex(4+simm*4))
PY

# 桩字节比对
python3 -c 'import sys;d=open("/home/emfox/coding/m7642-build/out/m7642-ep2.img","rb").read();p=open("/home/emfox/coding/m7642/probes/resetstub/entryprobe.bin","rb").read();print(d[0x1400000:0x1400000+len(p)]==p, d[0x1400800:0x1400800+len(p)]==p)'

# 反汇编（入口 / 桩）
OBJ=~/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-objdump
$OBJ -D -b binary -m aarch64 --adjust-vma=0x20280000 <(dd if=…/m7642-ep2.img bs=1 skip=$((0x800)) count=16 2>/dev/null)
$OBJ -D -b binary -m aarch64 --adjust-vma=0x21680000 ~/coding/m7642/probes/resetstub/entryprobe.bin

# 今天这份审计本身（只读）
tools/host/check-image.sh ~/coding/m7642-build/out/m7642-ep2.img   # 注意：它会打印 "bl -> …" 且不报错
```

## 六、边界声明

- 全程**没有**执行 `run-image.sh` / `preflight.sh` / `ladder-down.sh` / `clear-bcb.sh`，**没有** adb、`mihome-ctl`、ping。
- **没有**生成任何镜像、**没有**修改 `probes/`、`tools/`、`out/` 里的任何文件；只新增本文件。
- 本文里标"推论"的地方（例如 `0xfa405a4d` 的语义、mboot 跳 `Image_base+0`、复位延时够不够）都基于仓库文档与反汇编，
  **没有**硬件复现；标"实测"的只指"对镜像文件的静态测量"。
