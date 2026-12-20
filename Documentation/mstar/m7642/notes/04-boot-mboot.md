# 04 · 启动链：mboot 环境、容器格式、阶梯设计

## ★ 2026-12-05 受影响的两处（base003）

* **`/init` 的顺序改了**：挂根分区 + `switch_root` 提到一切探测之前（11.9 s 挂根、12.5 s 交给
  sysvinit）⟹ 本文里"探测 → dump → sw_reset → 再 switch_root"那套时序**已不再成立** ✓
* **`sw_reset`/看门狗的兜底**只在**不进 Debian**（没有 `.m7642-switch-root` 标记）时才有意义；
  进了 Debian 就由 `base003` 在 switch_root 前 `wdt_disarm()` ✓


## 现在是什么状态

启动链**已经完全查清并且可控**：mboot 是 U-Boot 2011.06 派生，env 存在 `MPOOL`(p2) 的两份
64 KiB 块里（带 CRC32），决定走向的只有 `bootcmd` / `recoverycmd` / `stagecmd` 三个键；
`bootm` 对 `ANDROID!` 容器的处理已用反汇编逐条确认（拷 `kernel_size` 字节到 `kernel_addr`、
`flush_cache`、`smc #0` 交 ATF/OP-TEE、**入口 = `kernel_addr+0` 即 `code0`、零校验**）。
2026-12-01 起**不再刷 recovery 槽**：`recoverycmd` 改成 `ext4load` 从 userdata 的
`/local/root/boot/our.img` 起我们的内核，坏镜像的代价降到 **0 次额外上电**（`mmc erase.p misc`
先把 BCB 清掉，下一次上电自动回 Android）。阶梯设计（一次上电拿 R2/R3/R4 三档）设计完成、
静态复核完成，`B` 的三处常量被 `E` 修正；**记录页/扳机的最终选择是"tramp 槽区 4 KiB + AEON 复位"**。

---

## 1. env：位置、格式、改法

**⚠ 这两块在 `MPOOL`(p2) 里，不在 `MBOOT`(p1)。**（2026-11-20 实测更正）

| 分区 | LBA 起 | LBA 数 | 字节范围 |
|---|---|---|---|
| `MBOOT`(p1) | 4096 | 10240 | 2,097,152 .. 7,340,032 |
| `MPOOL`(p2) | 14336 | 6144 | 7,340,032 .. 10,485,760 |

| | 全盘偏移 | MPOOL 内偏移 | LBA(bs=512) | bs=4096 的 seek | 长度 |
|---|---|---|---|---|---|
| 主 | `0x9E0000` = 10,354,688 | `0x2E0000` | 20224 | **736** | 64 KiB |
| 备 | `0x9F0000` = 10,420,224 | `0x2F0000` | 20352 | **752** | 64 KiB |

主备**逐字节相同**（md5 一致），不是带编号的冗余对，只是简单镜像。
出处是 cmdline 自己写的 `ENV=EMMC ENV_VAR_OFFSET=0x0 ENV_VAR_SIZE=0x10000`。
`0x1D800`、`0x2D800` 是 misc/boot 的 LBA，**别与这里混**。

**格式**：

```
0x0000  crc32, little endian, covers bytes [0x0004, 0x10000)
0x0004  key=value, NUL separated, zero padded to 0x10000
```

数据区实际到 `0x121A` 结束，**128 条**。两条独立证据说明没有隐藏字段：
`zlib.crc32(blk[4:])` = `0x37BDCF02`（小端 pack 正好是文件头 `02 cf bd 37`）；
`envtool.py set` 以原值改写整块结果逐字节相同。⟹ 改写只需重算 CRC 并同时写主备两份。

**工具**：`tools/host/set-env-rec.sh`（**只用这个**）、`tools/host/envtool.py`、
`tools/host/env-map-check.sh`。

```sh
envtool.py set env-primary.bin recoverycmd='...'
envtool.py verify env-primary.bin
```

**写回（2026-11-20 实测过的正确姿势）**：

```sh
BB=/vendor/bin/busybox            # 注意：toybox dd 的 conv= 在这个 ROM 里被禁用
DEV=/dev/block/by-name/MPOOL
$BB dd if=env-new.bin of=$DEV bs=4096 seek=736 count=16 conv=notrunc   # 主 0x2E0000
$BB dd if=env-new.bin of=$DEV bs=4096 seek=752 count=16 conv=notrunc   # 备 0x2F0000
sync
$BB dd if=$DEV bs=4096 skip=736 count=32 2>/dev/null | md5sum          # 读回比对
```

**风险**：env 改坏 mboot 可能完全不启动，兜底只有 U 盘强制升级（`rescue-fast.bin`，会清 `/data`）。
⟹ 改前必须留存原始块（`emmcboot/now/env-now.bin` 是写入前的现场值，回滚就用它）。

⚠ **`rescue-fast.bin` 会重写 env** ⟹ 救砖之后必须重做自愈前缀，不能沿用旧文件
（2026-11-20 那次救砖把 `MstarUpgrade_complete` 打回 0，md5 从 `16248b92…` 变成 `505fa09a…`）。

---

## 2. 决定启动走向的键（精确值）

### 2.1 当前生效值

```
bootcmd     = mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 boot 0x02000000; bootm 0x25000000
recoverycmd = mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000
stagecmd    = mmc read.p 0x30000000 boot 0x2000000
```

（`bootcmd` **一个字没动**；从 2026-12-01 20:0x 起只有 `recoverycmd` 被改成"从文件启动"。
更早的版本是 `mmc read.p 0x45000000 recovery 0x02000000`。）

### 2.2 全部相关键

| 键 | 值 | 作用 |
|---|---|---|
| `bootcmd` | 见上 | 正常启动：dtb → **boot** 槽 |
| `recoverycmd` | 见上 | recovery 启动：`mmc erase.p misc`（自愈）→ 从 p26 的 ext4 文件载我们的镜像 |
| `stagecmd` | `mmc read.p 0x30000000 boot 0x2000000` | 把**厂内核**预读到 `0x30000000`，供我们镜像的交接桩拷到 `0x20280000` 并跳 `0x21220000` |
| `upgrade_mode` | `null` | 非 null 走升级路径 |
| `ForceUpgradePath` | `/v8-t652t03-lf1v147.bin` | **U 盘强制升级要找的文件名** |
| `ForceUpgrade_path` | `V8-T652T03` | 前缀形式 |
| `MstarUpgrade_complete` | `0`（一次性标志） | 刷完置 1 用于清盘；**下次启动会被 mboot 自己改回 0** |
| `mboot_default_env` | `0` | 0 = 用这份 ENV；1 = 用 bootloader 内嵌默认 |
| `first_bootup` / `first_setup` | `1` / `1` | `/data` 清空后重走首次开机 |
| `WDT_ENABLE` | `1` | ⚠ **在 mboot 全树没有读者**，真正生效的是 `WDT_TIMEOUT` |
| `verify` | `n` | — |

★ **U 盘刷机"根目录只能有一个 `.bin`、名字固定 `V8-T652T03-LF1V147.bin`"这条规矩，出处就是
`ForceUpgradePath`。** 名字不对 ⟹ mboot 找不到 ⟹ 当没插盘处理。

★ `first_bootup=1` 与 `/data/app`=0、`/data/data`=0 同时成立，是"`/data` 又被清空"的直接现场证据。

### 2.3 `MstarUpgrade_complete` 是一次性标志（实测）

设成 `1` → 重启 → 再读，值回到 `0`，**其余 127 项一字未动**，主备两份同步重算 crc
（`33a74f41` → `9b6d7716`）。⟹ 读到 1 就跳过 U 盘升级、然后自己复位。所以这个 key
**不需要（也无法）长期保持为 1**；救砖后补一次即可。

⟹ **`recoverycmd` 在整个启动过程中稳定不变**，这是自愈机制成立的前提。

### 2.4 `bootcmd` vs `recoverycmd`：唯一的分叉点

```
bootcmd      : dtb → boot      → bootm
recoverycmd  : dtb → recovery  → bootm
```

两者读同一份 dtb（`0x00100000`），**只有第三个参数（分区名）不同**。所以在 ENV 层面把
`recoverycmd` 改成与 `bootcmd` 相同，就能让"选 recoverycmd 的那次启动"实际从 boot 槽起来
（这是 11-19 时代的应急手法，现在已不需要）。

**谁来选**：mboot 读 `misc` 偏移 0，`strlen==13` 且等于 `boot-recovery` ⟹ 走 recovery 路径
（源码 `MsBoot.c:435`，**全程不写回** ⟹ "非消费式" = 只读不写，拔多少次电都一样）。
`MsBoot.c:251` 只校验 `recoverycmd` 前 4 字节 `"mmc "` ⟹ 自愈前缀机制成立。

### 2.5 自愈前缀为什么有效

`recoverycmd` 开头插一条 `mmc erase.p misc`：

1. mboot 读 BCB = `boot-recovery` ⟹ 决定走 recovery（**读 BCB 在这步之前**）
2. 执行 `recoverycmd`，第一条就擦 misc —— BCB 没了
3. 读 dtb → 载镜像 → `bootm` 起测试镜像
4. 测试镜像起不来 ⟹ 断电重上电 ⟹ misc 是空的 ⟹ **走 `bootcmd` ⟹ 起 boot 槽 ⟹ Android**

**关键：擦 BCB 发生在"已经决定走 recovery"之后、"起内核"之前**，所以不影响本次进 recovery，
只影响下一次。代价：以后每次进 recovery 都会清 BCB ⟹ **recovery 不能"重启再进"**。

**2026-12-01 的实测更正**：坏镜像的代价是 **0 次**额外上电，不是 1 次 ——
装一个 4 KiB 随机内容当 `our.img` → 打 BCB → 切插座，**同一次上电直接起 Android**且 misc 已清零
（`mmc erase.p misc` 执行过的证人）。

### 2.6 从文件启动（当前正式路径）

Debian 的 `/` 就是 `p26[/local/root]`，所以同一个文件有三个视角：

| 视角 | 路径 |
|---|---|
| Debian | `/boot/our.img` |
| **mboot**（它读的是 ext4 根） | **`/local/root/boot/our.img`** |
| Android | `/data/local/root/boot/our.img` |

好处：Debian 里换内核就是 `cp` 到 `/boot/`，不用再挂 p26（曾因路径混了白踩一次）。
工具：`tools/host/boot-file.sh <tag>`（scp → p26 → 校验 md5 → 打 BCB → 切插座 → 等 Debian），
`tools/host/powercycle`。实测：40 s 后 ping 通，**178 s** 时 ssh 进 Debian 13.8。

> **2026-12-20 深夜更正**：厂方 U 盘整机包把 `recoverycmd` 重置回了原厂值
> （`mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 recovery 0x02000000; bootm 0x25000000`）；
> 于是 `adb reboot recovery` 进的是 stock recovery（屏幕“没有指令”），不是我们的文件启动。
> 已从 stock recovery 的 **HDMI2 串口 root shell** 把 `recoverycmd` 写回文件启动值
> （env block md5 `05a8330440a59f4a4992b5098de08100`，两副本读回一致）。
> 现在的起镜像路径：镜像放到 `/data/local/root/boot/our.img` → 确认 env `recoverycmd` 是文件启动值 →
> **`adb reboot recovery`**（不需要在 Android 里写 `misc`）。
> 厂方 Android 上 `su -c` 不提升（uid 2000）、`su -p -c` 虽 euid 0 但 SELinux 仍拒绝块设备；
> `boot-file.sh` 的 Android `env_read`/`env_write`/`arm_bcb` 因此不可用，详见
> [RESUME-2026-12-20.md](RESUME-2026-12-20.md) §七。

---

## 3. `ANDROID!` 容器格式（实测）

### 3.1 头（boot header v0，小端）

| 偏移 | 字段 | 实测值 |
|---|---|---|
| 0x00 | magic | `ANDROID!` |
| 0x08 | `kernel_size` | **`0x1400800`**（20 MiB + 2 KiB）；`hov1` 例外 = `0x800` |
| 0x0c | `kernel_addr` | **`0x20280000`** |
| 0x10 | `ramdisk_size` | — |
| 0x14 | `ramdisk_addr` | `0x21280000` |
| 0x18 | `second_size` | — |
| 0x1c | `second_addr` | — |
| 0x20 | `tags_addr` | `0x20280100` |
| 0x24 | `page_size` | **`0x800`** |

11 + 22 张镜像全部一致。

### 3.2 载荷的前两个指令字

| 位置 | 含义 | 实测 |
|---|---|---|
| 文件 `page_size+0` = 镜像内 `+0` | **`code0`** | `0xfa405a4d` = `ccmp x18, #0, #0xd, pl`（EFI stub 的 `efi_signature_nop`，"MZ" 藏在低 16 位 `0x5a4d`）—— **不跳转、落空** |
| 文件 `page_size+4` = 镜像内 `+4` | **`code1`** | 我们把它改成 `bl <stub>`（`mk-mainline-abort.py`）；厂方是 `b`（4.9: `0x143e7fff`、7.3: `0x1411540d`，bit31..26 = `0b000101`） |

⚠ **`code0 = 0x00000000` 不是 NOP，是 `udf #0`**。AArch64 里第一条就陷阱，放在那儿的 `bl`
永远执行不到。`ep2`/`hov2`/`hov3` 三张镜像就是这么死的。

arm64 Image 头 `+0x38` 处有 `ARM\x64` 魔数；`image_size`（Image 头 `+0x10`）实测
`0x670000`(wb) / `0x6c0000`(bl1,ep1) / `0x700000`(up7) / `0x710000`(base1/2,chan1)。

### 3.3 `STUB_AT = 0x1400000` 与那个 0x800 的错位

`mk-reset-container.py`：

```python
STUB_AT = 0x1400000                                   # 第 33 行
img = hdr + b"\0"*(at-PAGE) + stub                    # 第 46 行 → 桩在【文件】0x1400000
tgt = KERNEL_ADDR + at                                # 第 52 行 → bl 指向【镜像内】0x1400000
```

**同一个常量被当成两种偏移用**，两者差恰好一个 `page_size`：
文件 `0x1400000` = 镜像内 `0x13FFF800` = PA `0x2167F800`，而 `bl` 落点 PA `0x21680000`
（镜像内 `0x1400000`）是**全零**。

修法二选一：桩写到 `PAGE + at`（`0x1400800`），或 `tgt = KERNEL_ADDR + at - PAGE`；
`kernel_size` 也要保证覆盖到桩尾。

⚠ **潜在隐患（2026-12-04 提出，未触发）**：`HANDOVER_PA = KADDR + STUB_AT + 0x200` 与桩的实际落点
`max(len(kern), 0x1400000)`（页对齐）在 `len(kern) > 0x1400000` 时会分歧。今天的 17 MB 内核
**还没触发**，但这是隐患。

### 3.4 mboot 的 `bootm` 做了什么（反汇编，`do_bootm` @ VA `0x27497ca4`，基址 `0x27400000`）

1. 解析 `ANDROID!`：源 = `image + page_size`，长度 = **`kernel_size`**，目标 = 头里的 `kernel_addr`；
2. `memmove(kernel_addr, image+page_size, kernel_size)`，**没有大小上限**，之后 `flush_cache`；
3. 建 ATAG，`cleanup_before_linux`（关 cache + `ICIALLU`），然后 **`smc #0` 交给 ATF/OP-TEE**；
4. **入口 = `kernel_addr + 0`（即 `code0`），不是 code1**；mboot 自己一条 payload 指令都不执行；
5. **没有任何操作码/大小/魔数校验**（无 `bl` 检查、无 `MZ`、无 arm64 magic）。

- mboot 按 **`kernel_size`** 而不是 `image_size` 拷贝 ⟹ `Image+0x1400000` 的交接桩
  （**远超** `image_size`）确实被拷进去了，而 `Image+0x1400200` 是**实际被执行的交接入口**。
- `kernel_size == 0` 会中止；`kernel_size` 没有上限。
- 特例：`kernel_addr == 0x10008000` 时改成"就地 XIP"。

**装载基址 `0x27400000`**（code 从文件偏移 `0x2400` 开始，第一个字 `0x00002400` 就是头长度 ⟹
`VA = 0x27400000 + (文件偏移 - 0x2400)`）。5 MiB 分区里只有前 `0x2dc60f` 字节有内容，其余是填充。

**mboot 镜像结构**（`fw/mboot/mboot.bin`，2,958,848 B）：

| 偏移 | 内容 |
|---|---|
| `0x000` | MStar 头：魔数 `0x00002400`、加载地址 `0x27400000`、结束 `0x276D0040`、长度 `0x2D2440` |
| `0x0A0` | `MBOT-1106.0.10.1426731` |
| `0x100` | Board info：`Board=MT167B_10AT_MT5888_M7642_CUS19`、`MBoot_IN=MMC_FLASH`、`Kernel=64BIT`、`Security=OPTEE`、`Load_DTB=True` |
| `0x2B8B98` | **内置默认 env**，第一项是 `mboot_default_env=1` |

内置默认 env 里的 `console=` 是 **`ttyS2,115200n8`**（不是 ttyS0）——接串口时要注意（见
[08](08-hardware-misc.md)）。

---

## 4. 装载地址：哪些不能用

| 地址 | 结论 |
|---|---|
| **`0x25000000`** | ❌ **从今天起不要再用**。`0x25000000 + 0x02000000 = 0x27000000`，压在 mboot 自己的 `MI_BOOTLOGO_BUF_ADR/LEN = 0x24E00000/0x1000000`（`0x24E00000..0x25E00000`）与 `MI_DISP_AUTO_DOWNLOAD_ADR/LEN = 0x25E0C000/0x32E000`（`..0x2613A000`）上 ⟹ 现场症状是 **logo + 下半屏彩色花屏** |
| `0x45000000` | ✅ 推荐（与 mboot 自己编译进去的默认命令一致：`mmc read.p 0x45000000 recovery 0x00800000; bootm 0x45000000`） |
| `0x30000000` | ⚠ `run stagecmd` 把 32 MiB 读到这儿，与 `MI_CM4_VOICE_ADR=0x30F00000`、`MI_DISP_FRC_R2_ADR=0x31D03000` 重叠 —— **同样可疑**，交接暂存区需要重新选址 |
| `0x23000000` | ⚠ **不要读 dtb 到这儿**，见 §4.1 |

四组对照（载荷都是已知能起的厂 `boot.img`）：

| # | recoverycmd | 结果 |
|---|---|---|
| 1 | `read.p 0x25000000 boot 0x02000000; bootm 0x25000000` | ✅ +10 s |
| 2 | `read.p 0x25000000 recovery 0x02000000; bootm 0x25000000` | ❌ 不回来 |
| 3 | `read.p 0x45000000 recovery …; read.p 0x25000000 boot …; bootm 0x25000000` | ✅ +10 s（证明 recovery **读**本身没问题） |
| 4 | `read.p 0x45000000 recovery 0x02000000; bootm 0x45000000` | ✅ +10 s |

⟹ **读 recovery 没问题，读到 `0x25000000` 才会出事**。
⚠️ 未确认：为什么"读 boot 到 `0x25000000`"（#1/#3）不挂而"读 recovery 到同一地址"挂 ——
两组读长度相同（`0x02000000`），机理没有定论；结论只到"别用 `0x25000000`"。

### 4.1 ★ `recoverycmd` 里**绝不能**有 `mmc read.p 0x23000000 dtb …`

这是 2026-11-27 14:0x 起"所有镜像都起不来"的**真根因**，用两发实证：

| 发次 | 大块读 | 结果 |
|---|---|---|
| ep4 ×4 | ≤2（recovery / +dtb / +stagecmd） | ✅ +20/+21 s |
| ep4 ×3 | **3（dtb + recovery + stagecmd）** | ❌ 3/3 挂 |
| `rp6` | 2（recovery + stagecmd，**无 dtb**） | ✅ +20 s，magic `34 36 37 4d`，dmesg 10445 B |
| `bl1` | 2（同上，**无 dtb**） | ✅ +27 s，magic ✓，dmesg 26973 B |

**机理**：内核 `CONFIG_MSTAR_M7642_BUILTIN_DTB=y`，但 `early_map_kernel()` **先**解析 x0 指向的
FDT，之后 `setup_arch()` 才有机会换成内建树。env 里只要有 `mmc read.p 0x23000000 dtb 0x00100000`，
`0x23000000` 上就是**厂方 DTB** ⟹ 内核拿到厂方 `chosen/bootargs`（`console=ttyS0,…`），
**一个 `m7642_*` 开关都没有** ⟹ `/init` 不 dump、不复位、不交接 ⟹ **静默挂住**，与"镜像坏"
完全无法区分。去掉那一条，`0x23000000` 是不合法 FDT，校验失败后回落到内建 DTB，一切恢复。

⟹ 这也解释了"同样的 md5 昨天能起今天不能"——**变的不是镜像，是 env**。

---

## 5. 阶梯设计（一次上电拿 R2/R3/R4）

### 5.1 三个检查点

| 档 | 落点（相对 `primary_entry`/函数） | 世界 | 重放的指令 |
|---|---|---|---|
| **R2** | `primary_entry+0x10` | EL2、MMU **关**、Device 语义 | `mov x29,xzr` |
| **R3** | `setup_arch+0xc` | MMU **开**、VA | `mov x29,sp` |
| **R4** | `start_kernel+0xc` | MMU **开**、VA | `mov x29,sp` |

**为什么挂 `mov x29,…` 而不是函数入口**：重放它**不需要任何地址**，而且 `x30` 已经被上面那条
`stp x29,x30,[sp,#-112]!` 存进栈帧 ⟹ 桩只需"记一笔 + 重放这条 + `ret`"，`ret` 回到 `site+4`。
⚠ **绝不能挂函数入口**：重放 `stp x29,x30` 会把 `site+4` 当 LR ⟹ 死循环。

**实际偏移（以 `linux-735-base` 为准）**：`primary_entry = 0x47c038`、`setup_arch = 0x493840`、
`start_kernel = 0x49091c`（`Image 偏移 = VA − 0xffffffc080000000 = PA − 0x20280000`）。
**必须用"符号 + 偏移"解析，绝不用裸 `0x…`**。

### 5.2 被 `E` 修正掉的 B 的三处常量（三处会踩空）

| B 的说法 | 实际 |
|---|---|
| `R2 = Image+0x455048`、`R3 = +0x463844`、`R4 = +0x460928` | **偏移全部差 `0x30000`**（用了旧 System.map） |
| 记录页 `Image+0x66e000`"是 linker padding" | **`0x66e000` 在 `.data` 里面**（`.data` = `0x5e0000..0x679620`）⟹ 写进去就是改活数据 |
| `[__bss_stop,_end)` 可当 padding | **不行**：`0x701000..0x70f000` 放着 `bm_pmd`/`bm_pte`/`__pi_init_pg_dir`（页表），`0x70f000..0x710000` 是 `early_init_stack` 本身 |
| `R2` 处"无栈" | **有栈**：`primary_entry+0x0c` 就是 `mov sp,x1`（`sp = 0xffffffc08070f000`），`+0x10` 处 sp 可用 |

### 5.3 记录页：用 tramp 自己的槽区

```
REC_OFF = 0x1000（相对 TRAMP_AT）
PA = 0x20280000 + 0x380c00 + 0x1000 = 0x20601c00
```

- 在镜像内 ⟹ `memblock_reserve(_text,_end)` 永久保留、`kernel_size` 会把它零填；
- 在 `.text` 的 padding 里 ⟹ R3/R4 时 `.text` 还没被 `mark_readonly()`（那是 `start_kernel` 后段），可写；
- **MMU 关（R2）写 PA、MMU 开（R3/R4）写 VA**，两者都不依赖任何页表假设。

`resolve-params.py` 说槽在 `0x380c00..0x381480`，但**实测那段零区一直到 `0x390018`**
（`_etext = 0x390000`），即 **62,488 字节（`0xf418`）真正空闲** —— `mk-multi.sh` 里
`need = 0x880` 的校验**比 blob（0xa04）还短，是个现存 bug**。

⚠ **它必须被搬走**：下一轮 mboot 会把 Android 内核加载到 `0x20280000`，**正好覆盖 `0x20601c00`**
⟹ `/init` 必须先把 4 KiB 记录拷到 `0x23090000`/`0x41700000`/`0x54400000`，再复位。

**记录格式**（与 `read-cands.sh` 一致，`w[0]==0x4d373634`、`w[1]==0x5250524f`）：

```
+0x00  0x4d373634   "M764"（读者比较的字）
+0x04  0x5250524f   "ORPR"
+0x08  format version = 1
+0x0c  0x4441524c   "LARD"
+0x10  running seq
+0x40 + id*0x80  每档一个槽：
   +0x00 magic / +0x04 u16 id / +0x08 x0 / +0x10 x1 / +0x18 x30
   +0x20 sp / +0x28 daif / +0x30 nzcv / +0x38 currentel / +0x40 cntpct_el0
   +0x48 mpidr_el1 / +0x50 sctlr_el1 / +0x58 tcr_el1
```

- **R2 不许 `dc`**：本机 MMU 关时 `dc ivac` 会 **data abort**（实测）。MMU 关时访问是 Device
  语义，直接落 DRAM；R3/R4 用 `dc cvac` 刷、`dsb sy` 收尾。
- 桩只许用 `x10..x14`（`x19/x20/x21` 在 `primary_entry` 里是 mmu state，动不得）。

⚠ **两套 `M764` 字节序并存，是历史误判的来源**：

| 来源 | 常量 | 内存字节 |
|---|---|---|
| `init.c:248`、`read-cands.sh:56`、`handover.S`、`HANDOFF §2.2` | `0x4D373634` | `34 36 37 4D` |
| `tramp-postmmu.bin +0xC0`（shim） | `0x3436374D` | `4D 37 36 34` = ASCII `M764` |
| **`probes/resetstub/entryprobe.S`（错）** | `0x4D343736` | `36 37 34 4D` = "674M"（两个半字写反） |

⟹ 判读时必须写清"按 u32 读还是按字符串读"。`entryprobe.S` 已改为 `0x4d373634`，
并在 `+0x20` 再写一份 ASCII 序 `0x3436374d`，两种读法都能命中（112 B）。

### 5.4 扳机（谁来按复位）：只有两个候选

| 扳机 | 数据 | 需要活着的 CPU | 可用性 |
|---|---|---|---|
| **`/init` 的 AEON 复位**（`m7642_reset_after_dump`，实测 2/2，DRAM 保留） | ✅ | ✅ 需要 | 只有内核跑到 `/init` 才有 |
| **WDT**（`RIU+0x6000`，实测 2/2 能自回 Android） | ⚠ 争议 | ❌ 不需要 | 只要进了我们的入口就能布防 |

**WDT 布防序列（入口 shim 里，MMU 关时也能用）**：

```asm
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
"是不是狗咬的"读 `+0x08` bit0。厂方内核 `+0xFA0000` 的第一条指令就是 `ldr x5,[+0xFA0240]`
→ 读 `0x1F001CE0`，这是"MMU 关时 RIU 可访问"的硬证据 ⟹ 入口布狗不引入新假设。

⚠️ **`WDT_MS` 不能短**：Android 起来要 20–26 s，而狗的布防状态**跨复位保留**，
设成 20 s 会变成**开机自咬的循环**。建议 **≥ 90 s**。

### 5.5 阶梯设计的结论（可照做）

1. **`wb-*` 那 22 张不是阶梯，且静态不可信**：它们是"记录 + 交接厂内核"，tramp 压在
   `_raw_spin_trylock*`/`queued_spin_lock_slowpath` 的**正文**上，无 `.meta`，
   `tramp-entries.env` 里的 `TRAMP_AT=0x380c00` 是**陈旧值**（当前应为 `0x36dc00`）。
   **不许拿来当台阶。**
2. **推荐"方案甲 + 乙"叠加**：三点"记录 + 返回" + R2 裸机布 WDT 当安全网；
   记录先落 tramp 槽区，`/init` 一次性搬到 `0x23090000`(+`0x28000000`+`0x54400000`) 再 AEON 复位。
3. **`0x23090000` 在 R3/R4 未必不可达**（`推论`，未实测）：`map_fdt()` 把 FDT 起 `MAX_FDT_SIZE = 2 MiB`
   identity 映射（`0x23000000..0x23200000`），TTBR0 直到 `setup_arch` 里
   `cpu_uninstall_idmap()`（`arch/arm64/kernel/setup.c:332`）才换成零页，而 R3/R4 都在这之前。
   **但不要拿它当唯一通道**，只作冗余。
4. **WDT 复位到底丢不丢 DRAM：证据冲突，未定**。
   `vendor-wdt-xiu.md` 说丢（读回全零）；`wdt-beacon.md` 说 panic→狗咬→warm reset 后
   pstore 127 KB 完好。`F-run` 的 `ep4` 实测"WDT 复位后 `0x23090000`/`0x23081000` 全零"
   ⟹ **当前按"丢"处理**，同页实测的 AEON 复位则 2/2 存活。判别办法：`/init` 同时写
   `0x23090000` 与 ramoops pmsg `0x419c0000`，装狗不喂，起来后读两处。
5. **`mk-multi.sh` 的坑**：`KERNEL` 默认值指向陈旧的 `linux-735-out`（`Image` 是 11-24 的、
   槽在 `0x36dc00`、缺 `m7642_panic_dump`，直接跑会报错退出）⟹ **每次显式传 `KERNEL=`**。
   零区校验 `0x880` 要改成按 blob 实际长度（`stat -c %s tramp-postmmu.bin`）。

### 5.6 `tramp` 入口表（记录"哪些入口能返回内核"）

blob 落在 `Image+TRAMP_AT`，`TRAMP_AT` **不是常量**（`resolve-params.py` 找 `.text` 里最高的
≥`0x880` 字节全零段）。

| 偏移 | 名字 | 返回内核？ | 说明 |
|---|---|---|---|
| `0x000` | `_start` | ❌ | 世界 A，`mov x5,xzr` → 公共路径 → 交接 |
| `0x010` | `_start_kva` | ❌ | 世界 B：算 VA→PA |
| `0x0c0` | `_start_fdt` | ❌ | 记 mboot 的 x0..x5/x30 到 `0x23090000`，`x0=0x23000000`，跳 `primary_entry` |
| `0x110` | 公共路径 | ❌ | `dc civac` 刷镜像、建 1 GB 恒等表、切 TTBR0、跳 `HANDOVER_PA` |
| `0x400` | `_start_save` | ✅ | 存 TCR/TTBR0 到 `SAVE_VA`，写 "M764"/"SAVE"，**重放被替换的指令后 `ret`** |
| `0x500` | `_start_restore` | ❌ | 写回 TCR/TTBR0 + `tlbi vmalle1` |
| `0x600` | `_start_readout` | ❌ | 恢复后读 8 个内核变量进 `SAVE_VA+0x40..` |
| `0x700` | `_start_count` | 前 N 次 ✅ | 计数 N 次后不再返回 |
| `0x800` | `_start_regdump` | ❌ | 存 x0..x3 |
| `0x900/0x960/0x9c0` | `save1/2/3` | ✅ | 槽 1/2/3（`SAVE_VA+0x100/0x200/0x300`） |

⟹ **只有 `save*`（以及 `count` 的前 N 次）会 `ret` 回内核**；其余全是**单向**（交给厂内核）。
所以"记录 + 返回"的通用入口**不存在**，只有"记录 + 重放某个被替换的指令 + 返回"。

**patch 点的硬约束**：`mk-multi.sh` 只要求 `off` 落在镜像内、目标在 ±128 MiB 内
（`assert -(1<<27) <= delta < (1<<27)`），并把该 4 字节写成 `bl` —— 它是**任意指令**。
但：**被替换的指令要能被重放**（`stp/mov/add` 可以原样重放，`adrp` 要换成 `movz/movk` 常量，
**`bl`/`b` 不能重放**，因为没有链接期地址）。

---

## 6. 容器/save 区被踩坏的那个 bug（跨文件必读）

stub 的保存区原来用**写死的内核虚拟地址**（`SAVE_VA=0xffffffc08061a000`、
`TABLE_VA=0xffffffc080601000`）。内核一变长，这两个地址就落到 `.init.data` ——
**内置 initramfs 中间**，于是 stub 开机第一笔写就改坏 gzip 存档 ⟹ `junk within compressed archive`
⟹ 0.34 s 在 async work 里 panic ⟹ **整机静默猝死**。

修法是 `.bss` 里两个 4 KiB 对齐的块（`m7642_handover_save`/`m7642_handover_table`）+
`build-postmmu.sh` 从 System.map 解析并**硬断言**类型/范围/不与 `__initramfs_start` 重叠。
完整机理与验证见 [02-wifi-mt76.md](02-wifi-mt76.md) §6.1。
