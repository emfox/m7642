# 阶梯镜像的实现规格（已逐条对着当前 Image/System.map 复核）

> 2026-11-27 16:3x，离线。基线 = `kernel/linux-735-base`（当前 `Image` md5 `02b5b6f0…`，
> 与 `chan1` 同一份输入，`_text = 0xffffffc080000000`，`text_offset = 0`，
> **Image 偏移 = VA − 0xffffffc080000000 = PA − 0x20280000`**）。
> 本文修正 [B-ladder-design.md](B-ladder-design.md) 中三处**会踩空**的常量。
>
> ⚠ **先看清是哪棵树**：`mk-multi.sh` 的 `KERNEL` 默认值指向 **`kernel/linux-735-out`**
> （`Image` 还是 11-24 的，槽在 `0x36dc00`，缺 `m7642_panic_dump`，直接跑会报错退出）。
> B 的 `0x455048/0x463844/0x460928` 与 `0x36dc00` 都是**按这棵树**算的；本文所有常量按
> **`linux-735-out` 之外的 `linux-735-base`** 算 —— 那才是产出 `bl1/up1..up7/base1/chan1` 的树。
> **每次显式传 `KERNEL=`**，别吃默认值。

## 〇、先说结论：B 的三处常量有一处会写坏活数据、一处全错

| B 的说法 | 实际（`readelf -SW vmlinux` / `System.map` / objdump） |
|---|---|
| `R2 = Image+0x455048`、`R3 = +0x463844`、`R4 = +0x460928` | **偏移全部差 0x30000**（用的是旧 System.map）。真实：`primary_entry = 0x47c038`、`setup_arch = 0x493840`、`start_kernel = 0x49091c` |
| 记录页 `Image+0x66e000`"是 linker padding" | **`0x66e000` 在 `.data` 里面**（`.data` = `0x5e0000..0x679620`）⟹ 写进去就是改活数据 |
| `[__bss_stop,_end)` 可当 padding | **不行**：`0x701000..0x70f000` 放着 `bm_pmd`/`bm_pte`/`__pi_init_pg_dir`（页表），`0x70f000..0x710000` 就是 `early_init_stack` 本身 |
| `R2` 处"无栈" | **有栈**：`primary_entry+0x0c` 就是 `mov sp,x1`（`sp = 0xffffffc08070f000`），所以 `+0x10` 处 sp 可用 |

**但 B 选的三条指令是对的**（这一点它赌对了，而且是这个设计的支点）：

```
primary_entry+0x00: bl record_mmu_state
                 +0x04: bl preserve_boot_args
                 +0x0c: mov sp,x1              ← sp 从这条开始有效
                 +0x10: mov x29,xzr            ← R2 挂这里（x30 已被上面两条 bl 弄死）
setup_arch  +0x00: stp x29,x30,[sp,#-112]!     ← 原 x30 已入栈
            +0x0c: mov x29,sp                  ← R3 挂这里
start_kernel+0x00: stp x29,x30,[sp,#-112]!
            +0x0c: mov x29,sp                  ← R4 挂这里
```

三处都是 `mov x29,…`，桩只需"记一笔 + 重放这条 + `ret`"：`ret` 回到 `site+4`，
而 `x30` 在这三处**本来就已经是死的**，所以不需要保存/恢复任何返回地址。
**绝不能挂函数入口**（那样 `stp x29,x30` 会把 `site+4` 当 LR，重放后 `ret` 成死循环）。

## 一、记录页：用 tramp 自己的槽区（不需要改内核源码）

`resolve-params.py` 说槽在 `0x380c00..0x381480`，但**实测那段零区一直到 `0x390018`**
（`_etext = 0x390000`），即 **62,488 字节（0xf418）真正空闲** —— `mk-multi.sh` 里
`need = 0x880` 的校验太保守（而且它现在已经比 blob（`0xa04`）还短，是个**现存 bug**）。

```
记录页 REC_OFF = 0x1000（相对 TRAMP_AT）
  PA = 0x20280000 + 0x380c00 + 0x1000 = 0x20601c00
  VA = KIMAGE_OFFSET + 0x20601c00   （KIMAGE_OFFSET 由 build-postmmu.sh 传入）
```
- 在镜像内 ⟹ `memblock_reserve(_text,_end)` 永久保留、`kernel_size` 会把它零填；
- 在 `.text` 的 padding 里 ⟹ `R3`/`R4` 时 `.text` 还没被 `mark_readonly()` 设成只读（那是
  `start_kernel` 后段），可写；
- **MMU 关（R2）写 PA、MMU 开（R3/R4）写 VA**，两者都不依赖任何页表假设。

⚠ **但它必须被搬走**：下一轮 mboot 会把 Android 内核加载到 `0x20280000`，
**正好覆盖 `0x20601c00`**。所以 `/init` 必须先把 4 KiB 记录拷到
`0x23090000` / `0x41700000` / `0x54400000`（都是实测 2/2 跨复位存活的页），再复位。

## 二、扳机：AEON 复位已经在跑，不用改

当前 cmdline（内建 DTB 的 `/chosen/bootargs`）**已经含** `m7642_reset_after_dump`，
而 `probes/initramfs-init.c`（与 `~/coding/m7642-build/initramfs/init.c` **逐字节相同**）
在那条开关下就是 `wdt_disarm(); sw_reset();` —— 也就是**已实测 2/2 的 AEON 复位**。
⟹ **不需要改 /init 的复位逻辑**，只需要加"拷记录页"这一小段。

早期就死的情况仍然没人按扳机 ⟹ 需要 WDT（`RIU+0x6000`），**在入口 shim 里布防**。
厂方内核 `+0xFA0000` 的**第一条指令**就是 `ldr x5,[+0xFA0240]` → 读 `0x1F001CE0`，
这是"MMU 关时 RIU 可访问"的硬证据（`实测`于反汇编），所以入口布狗不引入新假设。

```asm
	/* arm: clear rst flag, set timeout, load counter, never kick */
	movz	x6, #0x6000
	movk	x6, #0x1f00, lsl #16		// 0x1F006000 = RIU + 0x6000
	mov	w7, #1
	strh	w7, [x6, #0x08]			// 清"上次是狗咬的"
	movz	w7, #((MS*12000) & 0xffff)
	strh	w7, [x6, #0x10]			// 超时低 16 位
	movz	w7, #(((MS*12000) >> 16) & 0xffff)
	strh	w7, [x6, #0x14]			// 超时高 16 位
	mov	w7, #1
	strh	w7, [x6, #0x00]			// 装载，之后不再喂
```
上限：32 位 tick / 12 MHz ≈ **357,913 ms**（`WDT_MS*12000` 必须 < 2^32）。
"是不是狗咬的"读 `+0x08` bit0（`HAH_WDT_ClearRstFlag` 的语义已从 `utpa2k.ko` 反汇编确认）。

## 三、两个阶段，先做便宜的那个

### L1a（**不加任何 kernel patch**，只改入口 shim）

入口 shim（`tramp-postmmu.S` 的 `_start_fdt`）在写完 `M764`/`FDT ` 之后、跳
`primary_entry` **之前**，插上面那段布狗（`WDT_MS` 取一个比 Android 启动慢的值，
**建议 ≥ 90 s**，理由见下）。

一次上电回答三件事：
1. `0x23090000` 有 `M764`/`FDT ` ⟹ mboot 进了容器（和一个字节都不用改就能读的基线一致）；
2. 盒子在 ~90 s 后**自己**回 Android ⟹ 内核没跑到 `/init`（是狗咬的，`RIU+0x6008` bit0 可验）；
3. 盒子在 ~20 s 回 Android ⟹ 跑到 `/init` 并做了 AEON 复位 ⟹ **整条早期链全通**。
   ⚠ `WDT_MS` 不能短：Android 起来要 20–26 s，而狗的布防状态跨复位保留，
   设成 20 s 会变成**开机自咬的循环**。

L1a 的代价：一次构建 + 一次上电；收益：以后**任何**挂死都自动回 Android，
不再需要人拔电/插盘（这一条对后面 WiFi/eMMC 的每一发都生效）。

### L1b（加三个记录桩）

`tramp-postmmu.S` 追加（`.org` 与现有 `0x400/0x500/…/0x9c0` 的风格一致）：

| 入口 | `.org` | 世界 | 重放的指令 |
|---|---|---|---|
| `_start_rec0` | `0xa00` | PA（MMU 关） | `mov x29,xzr` |
| `_start_rec1` | `0xb00` | VA（MMU 开） | `mov x29,sp` |
| `_start_rec2` | `0xc00` | VA（MMU 开） | `mov x29,sp` |
| `_start_wdt` | `0xd00` | 任意 | —（只布狗） |

`mk-multi.sh` 的 `case "$ent" in` 加四行：
```sh
	rec0) tgt=$(( TRAMP_AT + 0xa00 )) ;;
	rec1) tgt=$(( TRAMP_AT + 0xb00 )) ;;
	rec2) tgt=$(( TRAMP_AT + 0xc00 )) ;;
	wdt)  tgt=$(( TRAMP_AT + 0xd00 )) ;;
```
并把零区校验从写死的 `0x880` 改成 `$(stat -c %s tramp-postmmu.bin)`（**现存 bug**，
不然加桩后必然假失败）。规格行形如
`primary_entry+0x10=rec0 setup_arch+0xc=rec1 start_kernel+0xc=rec2`，
**用符号 + 偏移**，绝不用裸 `0x…`（B 的教训：差 `0x30000`）。

记录格式（沿用 `read-cands.sh` 的读法，`w[0]==0x4d373634`、`w[1]==0x5250524f`）：

```
+0x00  0x4d373634   "M764"（读者比较的字）
+0x04  0x5250524f   "ORPR"
+0x08  format version = 1
+0x0c  0x4441524c   "LARD"
+0x10  running seq
+0x40 + id*0x80  每档一个槽：
   +0x00 0x4d373634 / +0x04 u16 id / +0x08 x0 / +0x10 x1 / +0x18 x30
   +0x20 sp / +0x28 daif / +0x30 nzcv / +0x38 currentel / +0x40 cntpct_el0
   +0x48 mpidr_el1 / +0x50 sctlr_el1 / +0x58 tcr_el1
```
- **R2 不许 `dc`**：本机 MMU 关时 `dc ivac` 会 data abort（实测）。MMU 关时访问是
  Device 语义，直接落到 DRAM，不需要维护；R3/R4 用 `dc cvac` 刷，`dsb sy` 收尾。
- 桩只许用 `x10..x14`（`x19/x20/x21` 在 `primary_entry` 里是 mmu state，动不得）；
  R2 处 sp 有效，需要更多寄存器可以 `stp` 到栈上。

`/init` 加一段（**唯一的内核侧改动**）：把 `PA 0x20601c00` 的 4 KiB 记录拷到
`0x23090000`/`0x41700000`/`0x54400000`，然后走已有的 `wdt_disarm(); sw_reset();`。

## 四、还开着的两个判断（都会改设计，但都能**并进同一次上电**）

1. **WDT 复位到底丢不丢 DRAM**：`vendor-wdt-xiu.md` 说丢（读回全零），
   `wdt-beacon.md` 说 panic→狗咬→warm reset 后 pstore 127 KB 完好。两者矛盾。
   我的判断（`推测`）："全零"更可能是**Android 起来把那两页清了**（HANDOFF §二 已证明
   普通 DRAM 页会被 Android 清零），而不是 DRAM 掉了。
   若成立，L1b 连"死在中途"都能拿到数据（狗咬 → 回来 → 读 `0x23090000`），一次上电闭环。
   **判别办法**（并进 L1a，不额外上电）：`/init` 同时写 `0x23090000` 与 ramoops pmsg
   `0x419c0000`，装狗不喂；Android 起来后读两处。
2. **`0x23090000` 在 R3/R4 是否可达**：`map_fdt()` 把 FDT 起 `MAX_FDT_SIZE = 2 MiB`
   identity 映射进 `reserved_pg_dir`，TTBR0 直到 `setup_arch` 里 `cpu_uninstall_idmap()`
   （`arch/arm64/kernel/setup.c:332`）才换成零页；R3/R4 都在这之前 ⟹ **大概率可写**（`推论`）。
   **不要依赖它**：记录页仍放 tramp 槽区；`0x23090000` 只作 `/init` 的落地页。

## 五、动手顺序（每步都离线可验）

1. ✅ `mk-multi.sh` 的 `0x880` → 改成按 blob 实际长度（已改；`PLAIN=1` 冒烟通过：
   `tramp 2564 B at Image+0x380c00 (PA 0x20600c00)`、`patch at 0x4 -> bl 0x380cc0`）。
2. `tramp-postmmu.S`：加 `0xa00..0xd00` 四个入口 + `REC_OFF` 常量；`build-postmmu.sh`
   传 `-DREC_PA/-DREC_VA/-DWDT_MS`，并在 `tramp-entries.env` 里导出四个偏移。
   记录页落点（对 `linux-735-base`）：`0x380c00 + 0x1000 = 0x381c00`，
   blob 尾 `0x381604` 之后 ⟹ **不冲突**；零区到 `0x390018` 才结束，余量 `0xf418`。
3. 构建后**静态断言**（必须进 `check-image.sh` 或独立脚本）：
   `TRAMP_AT+0xd2c < _etext`、四个 `bl` 目标 == 对应 `.org` 偏移、
   记录页不与 `bm_pmd/bm_pte/__pi_init_pg_dir/early_init_stack` 重叠、`bl` 全部在 ±128 MiB 内。
4. L1a（只加布狗）→ 一次上电 → 决定 L1b 的扳机策略。
5. L1b（加三个记录 + `/init` 拷贝 4 KiB）→ 一次上电拿全档。
