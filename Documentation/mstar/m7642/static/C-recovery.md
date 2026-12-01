> **⚠ 跑镜像的流程已于 2026-12-01 20:0x 变更。** 现在的唯一入口是
> `tools/host/boot-file.sh <tag>`（从 userdata 的 `/boot/our.img` 启动，见 [RULES.md](../RULES.md) §1）。
> 本文里凡是"怎么把镜像弄上板"的步骤都属于**旧做法（刷 recovery 槽 + BCB）**，
> 已统一存档在 [OLD-recovery-slot.md](OLD-recovery-slot.md)；其余内容（原理、判据、历史记录）不受影响。

> ⚠ **本文件是 2026-11-27 16:0x 的快照**。其中 §… 的 `recoverycmd` 是**修复前**的值
> （含 `mmc read.p 0x23000000 dtb …` 与装载地址 `0x25000000`），**两者后来都被证明有害**；
> 现行值见 `tools/host/set-env-rec.sh` 与 `BASELINES.md` §一·补七。

# C-recovery：纯离线考古 —— 归档里的 env、misc/BCB、"81 W 无 ping" 的死因清单与最小成本恢复决策树

> **本文的边界（必读）**：全篇只读文件、只算哈希、只读源码。**没有 adb、没有 mihome、没有 ping、
> 没有跑 `run-image.sh` / `preflight.sh` / `clear-bcb.sh` / `set-env-rec.sh` / `tvstate.sh` / `mboot-env.sh`。**
> 设备现在是**整机断电**、上一次刷写后 Android 没起来。凡是需要上机的动作，本文只写"怎么做 + 前提判据"，
> **不代做**。
>
> 结论标注：**实测** = 本次或文档里有可复算的读数；**推论** = 由实测/源码直接推出，但没在真机验证过这条推论；
> **推测** = 证据不足，只能排序。
>
> 归档的实际位置（本文所有路径都是这一份）：
> `~/coding/m7642-build/ref/emmcboot/e64.bin`（67,108,864 B，md5 `7e7a308f62f63fd0f85ef666833baff4`）。

---

## 〇、三十秒结论

| # | 结论 | 档 |
|---|---|---|
| 1 | 归档里两份 env **与文档要求不一致**：`recoverycmd` **没有** `mmc erase.p misc;` 前缀，**整块里根本没有 `stagecmd` 这个键**（共 128 条，数据区到 `0x121A`），`MstarUpgrade_complete=0`。 | 实测 |
| 2 | 这份 env 是 **2026-11-19 19:3x 之前的快照**（md5 `16248b92…`，等于 `env-primary.bin` / `env-backup.bin` / `t.bin`），**早于** 11-20 的自愈写回，**也早于** 11-27 的误写事故。 | 实测 |
| 3 | 归档**覆盖了 misc**（misc = LBA 104448..120832，e64 到 LBA 131072，**恰好**卡在 misc 末尾）⟹ "归档无法判 BCB"这个说法**在本机不成立**；但它是 8 天前的 misc，**判不了现在的 BCB**。归档那一刻 misc 是**全零**（md5 `620f0b67…`，与 18:37 的 `misc.head.bin` 同值）。 | 实测 |
| 4 | `81 W` 本身就能**排除 PM51 待机**（待机实测 4–11 W）。 | 实测（文档读数）+ 推论 |
| 5 | 死因排序第一：**运行期写坏的 `/data`（或其它运行期持久数据）**，因为 14:1x→14:4x 之间**没有任何写入动作**，静态分区内容不可能变。 | 推论 |
| 6 | 零风险观测**值得先做一次**：拔掉 U 盘 → 插座上电 → 只按红外 `POWER`，看功率曲线 + 画面。一次上电同时回答 6 个问题（§四.1）。 | 建议 |
| 7 | `tvstate.sh` 的 `BOOT_FP` / `DTB_FP` 仍是全零占位 ⟹ §五 的"boot/dtb 指纹"判据**从未落地**。归档可离线给出**候选值**（§五.3），但**必须下次上机实测确认**。 | 实测 |

---

## 一、任务 1：把 env 从归档里挖出来

### 1.1 位置与格式（与 `mboot-env.md` §一/§二 完全对上）

```
MPOOL(p2) 起始 LBA 14336 ⟹ 全盘字节 7,340,032 = 0x700000
主 env = MPOOL + 0x2E0000 = 全盘 0x9E0000 = 10,354,688  ⟹ dd bs=4096 skip=2528
备 env = MPOOL + 0x2F0000 = 全盘 0x9F0000 = 10,420,224  ⟹ dd bs=4096 skip=2544
每份 64 KiB（0x10000）；0x0000 是 crc32(小端)，覆盖 [0x0004, 0x10000)
```

**实测**：两份**逐字节相同**，`md5 = 16248b92a72cecdc3eb544700d13da19`；
`stored crc32 = 0x37BDCF02`，`zlib.crc32(blk[4:]) = 0x37BDCF02` ⟹ **CRC 自洽**（不是坏块、不是随机数据）。
`blk[4:]` 里 128 条 `key=value`，最后一个非零字节在块内 `0x121A`。

### 1.2 直接可复制的解析命令

```sh
cd ~/coding/m7642-build/ref/emmcboot

# 粗看（主=2528 备=2544，单位是 4096 B 块）
dd if=e64.bin bs=4096 skip=2528 count=16 2>/dev/null | strings | head -20

# 正经解析（CRC + 全部条目 + 只挑关键键）
python3 - <<'PY'
import zlib, hashlib
p = 'e64.bin'
for name, off in (('primary', 0x9E0000), ('backup', 0x9F0000)):
    with open(p, 'rb') as f:
        f.seek(off); blk = f.read(0x10000)
    stored = int.from_bytes(blk[0:4], 'little')
    calc   = zlib.crc32(blk[4:]) & 0xffffffff
    body   = blk[4:].rstrip(b'\x00')
    ents   = [e.decode('latin1') for e in body.split(b'\x00') if e]
    d      = dict(e.split('=', 1) for e in ents if '=' in e)
    print(f'== {name} @0x{off:X}  md5 {hashlib.md5(blk).hexdigest()}  '
          f'crc stored=0x{stored:08X} calc=0x{calc:08X} ok={stored==calc}  '
          f'entries={len(ents)}  data_end=0x{4+len(body):X}')
    for k in ('bootcmd', 'recoverycmd', 'stagecmd', 'verify', 'upgrade_mode',
              'WDT_ENABLE', 'MstarUpgrade_complete', 'mboot_default_env',
              'ForceUpgradePath', 'first_bootup', 'first_setup'):
        print(f'   {k:24} = {d.get(k, "<<ABSENT>>")}')
PY
```

（同一段脚本可把 `e64.bin` 换成任意 64 KiB env 块，例如
`~/coding/m7642-build/ref/emmcboot/env-primary.bin`、`now/env-after.bin`。工具
`tools/host/envtool.py list|get|verify` 是等价的本地解析器，**不连设备**，可以随便跑。）

### 1.3 归档里的真实内容（实测，逐字）

```
bootcmd      = mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 boot     0x02000000; bootm 0x25000000
recoverycmd  = mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 recovery 0x02000000; bootm 0x25000000
stagecmd     = <<ABSENT>>            ← 不是空值，是这个键**根本不存在**
verify       = n
upgrade_mode = null
WDT_ENABLE   = 1
MstarUpgrade_complete = 0
mboot_default_env = 0
ForceUpgradePath = /v8-t652t03-lf1v147.bin
ForceUpgrade_path = V8-T652T03
first_bootup = 1        first_setup = 1
```

### 1.4 判断：**不合规**，而且是"缺两条"的不合规

对照 `BASELINES.md` §〇·补 2 的期望表：

| 键 | 要求 | 归档实际 | 判定 |
|---|---|---|---|
| `recoverycmd` | 以 `mmc erase.p misc;` 开头（自愈） | **没有** | ❌ |
| `recoverycmd` | 含 `run stagecmd`（staging） | 没有 | ❌ |
| `stagecmd` | `mmc read.p 0x30000000 boot 0x2000000` | **键不存在** | ❌ |
| `verify` | `n` | `n` | ✅ |
| `upgrade_mode` | `null` | `null` | ✅ |
| `MstarUpgrade_complete` | 0/1 皆可 | `0` | ✅ |
| `WDT_ENABLE` | 厂值 `1`，不要改 | `1` | （见 §三.4 的更正：这个键在本版 mboot 里没有读者） |

**这张表就是"锁死三次"的完整现场**：
`recoverycmd` 不带 `mmc erase.p misc` ⟹ BCB 非消费式忠实地每次开机都进 recovery ⟹ 挂一次永久锁死；
`run stagecmd` 既不写在 `recoverycmd` 里、`stagecmd` 键又不存在 ⟹ 交接桩 `probes/handoff/abort-postmmu.S`
从 `0x30000000` 拷到的是**垃圾**、然后跳 `0x21220000` ⟹ 所有镜像"静默死在 logo"。
（`HANDOFF.md` §〇 记录的 11-27 根因链与此一致。）

### 1.5 这是**哪个时间点**的快照

四条独立证据把它钉在 **2026-11-19 19:3x 之前**：

| 证据 | 内容 | 档 |
|---|---|---|
| env 内容 | md5 `16248b92…` = `env-primary.bin` = `env-backup.bin` = `t.bin`，即 `mboot-env.md` §4.1 里"**更早的备份（16248b92…，已被救砖包覆盖，仅存档）**"那一份 | 实测 |
| 缺 `stagecmd` | 128 条。`stagecmd` 是 11-20 为 staging 才引入的键；线上正确的块应有 129 条 | 实测 |
| misc | 归档里 misc **全 8 MiB 全零**，前 4096 B 的 md5 `620f0b67a91f7f74151bc5be745b7110` **正是** `misc-bcb-readout.md` §二"18:37 `misc.head.bin` 全零"那个值 | 实测 |
| recovery 槽 | 归档里 recovery 前 4096 B md5 `8575bff3…`，与厂值 `recovery_full.bin` 的头部**同值**（全片 `7c2f467b…`）⟹ 那一刻槽里是**原厂 recovery**，不是我们的镜像 | 实测 |

补充旁证：归档里 `MPOOL+0x2E0000/+0x2F0000` 之外，MPOOL 只有 `0x0..0x295A9` 有数据（mboot 的 mpool 结构），
其余全零 —— 与"11-20 还没往 env 之外写过东西"吻合。

### 1.6 这份归档**能证明**什么、**不能证明**什么

**能证明（可以当判据用）**

1. `rescue-fast.bin` 重写后的 env 长什么样：**没有自愈、没有 stagecmd**。所以"救完必须 `set-env-rec.sh`"
   不是习惯问题，是**必然**（§二.5 给出了救援包脚本原文，直接看到 `setenv recoverycmd`）。
2. 2026-11-27 "把 env 写到 `MPOOL+0x2E000`（少一个 0）"那片**本来就是全零**：
   归档里 `0x72E000` / `0x72D000` 各读 0x20000 字节，`nonzero = 0`（实测）。
   ⟹ 那次误写**没有覆盖任何有效数据**（前提：11-19 之后没人往那块写过；见下"不能证明"）。
3. 分区表本身（§二.1 就是从这个归档里解析出来的）。
4. `bootargs` 的完整厂值（1172 字节，含 `root=/dev/mmcblk0p22`、`PM51_ADDR=0x43FF0000`、`delaylogo=true`、
   `recovery_fbaddr=0x2D100000`），要复核 cmdline 时不必上机。

**不能证明（别拿它下结论）**

1. **现在的 env**。11-20 写回、11-21 全量刷写、11-27 多次救援 + 两次 `set-env-rec.sh`，中间还有
   `env-wdt-1121.bin`（`recoverycmd` 里带 `wdt_enable 10`）这类实验值。现在的块**极可能不是这份**。
2. **现在的 BCB**（§二.3 详述）。
3. **现在的 boot / dtb / recovery 槽**：`boot` 在 LBA 186368（字节 95,420,416）、`dtb` 在 LBA 264832
   （字节 135,593,984），**都超出 64 MiB**，归档里根本没有。`recovery` 只有前 5 MiB。
4. **`/data` 的任何东西**（§三.3）。
5. 11-27 那次误写"绝对无害"：归档只说明 11-19 那天那片是零。要 100% 确认，得看现在那块
   （需要能读 `MMC`，即设备得能起来或走 U 盘脚本）。

> ⚠️ **一条实操警告（由上面第 1 条直接推出）**：`env-primary.bin` / `env-backup.bin` / `t.bin` / `e64.bin`
> 里的 env **不能当"正确 env"原样写回** —— 它缺 `stagecmd`，写回去之后 `run stagecmd` 会变成一条
> 不存在的命令（U-Boot 报错、继续往下跑），交接桩照样跳垃圾。**要写就只用 `set-env-rec.sh` 生成的那份**
> （它从现场块读、只改 `recoverycmd`，`stagecmd` 保留现场值）。

---

## 二、任务 2：BCB / misc 的状态

### 2.1 misc 在哪（分区表直接从 e64 的 LBA1 解析，**实测**）

MStar 自有分区表：LBA0 引导扇区，从 LBA1 起每扇区一条，`[0:4]=0x5840`、`[4:8]=0`、`[8:12]=start_lba`、
`[12:16]=size_sect`、`[16:32]=ASCII 名`。共 26 条：

| p | 名字 | start LBA | size | 字节范围 | e64 覆盖？ |
|---|---|---|---|---|---|
| 1 | MBOOT | 4096 | 10240 | 2,097,152 | ✅ |
| 2 | MPOOL | **14336** | 6144 | 7,340,032 | ✅ |
| 3 | tvcertificate | 20480 | 16384 | — | ✅ |
| 4 | eeprom_a | 36864 | 2048 | — | ✅ |
| 5 | tvconfig | 38912 | 65536 | 19,922,944..53,477,376 | ✅ 整片 |
| 6 | **misc** | **104448** (`0x19800`) | 16384 | **53,477,376..61,865,984** | ✅ **整片** |
| 7 | recovery | **120832** (`0x1D800`) | 65536 | 61,865,984..95,420,416 | ⚠ 只前 5,242,880 B |
| 8 | **boot** | **186368** (`0x2D800`) | 65536 | 95,420,416..128,974,848 | ❌ 超出 |
| 12 | dtb | 264832 | 2048 | 135,593,984 | ❌ |
| 22 | system | 544384 | 5242880 | 278,724,608 | ❌ |
| 26 | **userdata(/data)** | **7,657,088** | 52,799,864 | **3,920,429,056** | ❌ |

对照 `misc-bcb-readout.md` §一 / `mboot-env.md` §一 / `BASELINES.md` §〇·补：p2=14336、p7=120832、p8=186368、
misc=`0x19800` 全部**逐位对上**（实测）。`tsstate.sh` 里写死的三个 LBA 也是这三个。

### 2.2 归档到底覆没覆盖 misc —— 算清楚

```
e64.bin 长度 67,108,864 B = 131,072 扇区（LBA 0..131071）
misc 占 LBA 104448..120831   ⟹ 完全落在 0..131071 内
recovery 起于 LBA 120832     ⟹ recovery 的 0 字节正好接在 e64 的边界上
```

**结论（实测）**：e64 **覆盖 misc 整 8 MiB**，且覆盖到 recovery 的前 5 MiB；`boot`（186368）、`dtb`（264832）、
`/data`（7,657,088）**都在 64 MiB 之外**。
⟹ "e64 太小、判不了 BCB"这个担心**不成立**；真正的限制是**时间**，不是**覆盖范围**。

### 2.3 于是：归档能不能判 BCB？

**能判 2026-11-19 那一刻，判不了现在。**

| | 值 | 档 |
|---|---|---|
| 归档里 misc 前 32 B | `00…00`（全零），前 4096 B md5 `620f0b67…`，整 8 MiB 非零字节数 = **0** | 实测 |
| ⟹ 那一刻有没有 `boot-recovery` | **没有** ⟹ 那一刻冷启动会走 `bootcmd` → boot 槽 | 实测 |
| 现在的 misc | **未知** | — |

为什么不能外推到现在（三条，都硬）：

1. **时间跨度**：11-19 19:3x → 11-27 15:5x，8 天，中间至少 5 次救援刷写、2 次全量刷写、十余次
   `adb reboot recovery` 与 `clear-bcb.sh`；misc 是**最容易被随手改**的分区。
2. **归档当晚就变过**：`misc-bcb-readout.md` §二记录 19:19 的整片 dump 里前 **48 字节非零**
   （是 recovery header 的副本），而归档里是**全零**。同一晚、几十分钟内就出现过两种状态
   ⟹ 一个 8 天前的快照，对"现在"没有任何约束力。
3. **BCB 的写入方是 Android/命令，不是我们的静态动作**：`adb reboot recovery`、`install-recovery.sh`、
   recovery 自己都会动它。

**判现在的 BCB 只有两条路**（都不在本文范围内，因为都要连设备）：
Android 起来时 `tools/host/tvstate.sh`（它查 `dd if=/dev/block/by-name/misc bs=13 count=1` 里有没有
`boot-recovery`）；或 U 盘脚本里 `mmc read.p` + 眼睛看。

### 2.4 BCB 的字段 + "非消费式"的具体表现（源码实证）

从 `ref/mstar-mboot` 的源码读出来的（**实测 = 读到了源码**）：

```
MstarApp/src/MsBoot.c:435  get_boot_mode_from_mtd0()
    snprintf(cmd, "mmc read.p 0x<BOOT_MODE_TMP_BUF_ADDR> misc 32")   ← 读 misc 起始
    struct bootloader_message *p_msg = (void*)BOOT_MODE_TMP_BUF_ADDR;
    if (strlen(p_msg->command) == strlen("boot-recovery\0")           ← 必须正好 13 字节
        && 0 == strncmp(p_msg->command, "boot-recovery", 13))
            mode = EN_BOOT_MODE_RECOVERY;
    /* 读完到这里就结束了 —— 整个函数没有任何写回/清零动作 */
```

- **字段**：`struct bootloader_message.command[32]` 在 misc **偏移 0**（后面 `status[32]`、`recovery[768]`，
  与 `clear-bcb.sh` 里 `dd … bs=1 count=32` 的假设一致）。长度必须是 **13**（`strlen("boot-recovery\0")`），
  所以 `clear-bcb.sh` 把前 32 B 清零 = 把 `command` 变成空串 = "没有命令" = 走正常启动，**方向正确**。
- **非消费式的具体表现**：mboot **只读不写**。所以：
  ```
  写 boot-recovery → 上电 → 进 recovery → 挂住 → 拔电 → 上电 → 又读到同一个 boot-recovery → 又进 recovery
  ```
  这就是"一次刷坏 = 永久锁死"，跟"拔电多久"、"按几次电源键"**完全无关** ——
  与 RULES §2、`HANDOFF.md` §〇 的描述一致。
- **解药为什么有效**：`boot_mode_recovery()`（`MsBoot.c:244`）只检查 `recoverycmd` 的**前 4 字节是不是 `"mmc "`**
  （`strncmp(s, BOOT_COMMAND, 4)`，`BOOT_COMMAND` 见 `MsBoot.h:84`），之后整条字符串交给 `run_command()`。
  于是在开头插一条 `mmc erase.p misc;` 就合法，且**执行时机在"已决定走 recovery"之后**，
  只影响**下一次**上电。这就是 `mboot-env.md` §7 的机制，源码验证通过。
- **启动模式的完整优先级**（`MsBoot.c:735 do_bootcheck`）：
  `AC 自动升级(本版被编译掉)` → **IR 键** → **机身键** → **BCB(misc)** → **env(`upgrade_mode`/`MstarUpgrade_complete`)**
  → 正常 `bootcmd`。⟹ **只要红外/机身键在启动瞬间被按到特定键，BCB 和 env 都排在它后面**
  （见 §四.0 的红线）。
- **一个文档里没写的坑（实测源码）**：`MsBoot.c:407-424` 里 IR 键可以直接选
  `EN_BOOT_MODE_RECOVRY_WIPE_DATA`（→ `recovery_wipe_partition data`）和 `EN_BOOT_MODE_USB_UPGRADE`
  （→ `custar`，即 U 盘升级）。**启动瞬间乱按遥控器，有可能擦掉 `/data` 或触发刷机。**
  这条直接决定了 §四.0 的处理方式。

---

## 三、任务 3：解释"81 W、无 ping、断电 10–30 s 不恢复"

### 3.1 先把功率这个读数的含义钉死

| 状态 | 插座功率 | 出处 |
|---|---|---|
| 待机（PM51 已切电、背光灭） | **0–4 W**（另一处记 **11 W**） | `confirmed-facts.md:2432`、`:4747`（实测） |
| 亮屏 / SoC 在跑 | **78 W 以上** | 同上（实测） |
| 内核挂死、无 adb、无复位 | **80–82 W** | 多处（实测） |

⟹ **81 W = SoC 带电、有负载、面板亮着**。所以：

- **"PM51 待机切电"这条基本可以划掉**（待机是 4–11 W）。**档：实测读数 + 推论**。
  唯一的翻案空间是"功率读数不可靠"（`baseline.md:93` 与 `confirmed-facts.md:2432` 都提醒过会读到空/0），
  所以判这条的**唯一干净做法是：断电→上电后头 10 秒内连读 3–4 次功率**，看它是稳在 80 上下还是掉到 10 左右。
- "面板/背光已亮但系统没起来" —— 这不是**原因**，这是**81 W 的直接解释**。它把问题变成：
  **屏幕上是"logo"还是"文字"还是"黑底 recovery UI"**（`pm51-standby.md` §五.3 给的判据：
  logo → 文字 = 内核走到了 console；一直 logo = 没走到）。

### 3.2 一条极强的逻辑过滤器（本次分析的关键发现）

`BASELINES.md` 一·补六 + `HANDOFF.md` §〇 记录的时序：

```
14:1x  收工，盒子已恢复 Android（boot_completed=1），BCB 已清
14:4x  再看：81 W、无 ping、断电 12 s / 30 s 都回不来
14:1x → 14:4x 之间：没有任何刷写/写入动作被记录
```

**推论（强）**：静态分区内容（`boot` / `dtb` / `misc` / `recovery` / `env`）在这半小时里**不可能变**
（没有写入者；Android 的 `install-recovery.sh` 只会写 recovery 槽，且那正是厂值）。
⟹ **"boot 槽坏了"、"env 被救援包覆盖了"、"BCB 又变 sticky 了"这些解释，与时间线矛盾。**

这与 `flash-and-recovery.md` §十四.3 的思路是同一条：能"刷完好了、跑一阵又坏"的，只能是
**运行期写入的持久数据**（或硬件）。⟹ 排序时把静态内容类的假设往下压。

### 3.3 按可能性排序的原因表

| # | 假设 | 与 81 W 相容 | 离线可检验的证据 | 必须上机才能验的部分 |
|---|---|---|---|---|
| **1** | **`/data`（ext4）被反复硬断电写坏** ⟹ Android `init` 挂住、或 `fs_mgr` 挂不上 `/data` 而反复重启/退到 recovery | ✅ 内核在跑、面板亮 | **归档看不到 `/data`**：`userdata` 在 LBA 7,657,088 = 字节 3,920,429,056（约 3.65 GiB 处），e64 只到 64 MiB。superblock 在分区内 +1024 B（ext4 默认），即全盘 3,920,430,080 —— **完全在归档之外**。`backups/` 下也没有任何 `/data` 副本（只有 boot/dtb/misc/tvconfig/recovery）。⟹ **离线只能论证"看不到"，不能论证"坏/没坏"** | ① 屏幕是"logo 不动"还是"android 动画/黑屏"；② 能起一瞬间就 `dmesg \| grep -iE "ext4\|fsck\|mmcblk0p26"`；③ 最终判据只有 `wipe data` 后能否起来 |
| **2** | **Android 其实起来了，但 WiFi / USB 链路死了 ⟹ "无 ping"是假阴性** | ✅ | `RULES.md` §3 明写"adb 走 WiFi，只等于 Android 完整起来了"；`BASELINES.md` 一·补五记录当天 WiFi bulk 一有流量就硬挂 ⟹ **WiFi 挂了 ≠ Android 没起** | 屏幕/遥控：按一个**非电源**键（音量、菜单），UI 有反应 ⟹ Android 活着，问题只在网络；`ping` 只有在这一条被排除后才算判据 |
| **3** | **停在原厂 recovery UI**（`ro.debuggable=0` ⟹ 不起 adbd；不认遥控） | ✅ | `BASELINES.md` §〇·补 5：厂值 recovery 在该槽"能起，但停在原厂 recovery：不认遥控、不起 adbd"⟹ **症状完全一致且会永久稳定**。触发它的候选：`/data` 挂不上 → `init` 退 recovery；或某次 `boot-recovery` 残留（与 3.2 的过滤器冲突，故排在 /data 之后） | 屏幕：是不是黑底彩字/进度条的 recovery 界面；这一步不需要网络 |
| **4** | **内核算活着但 `init` 之前就卡住**（mmc/optee/PMIC 早期初始化挂） | ✅ | 无（运行期不改静态内容） | 屏幕"logo → 文字"这条；或 1-bit 通道/交接记录（要刷镜像，**违反本文边界**） |
| **5** | **mboot 卡在自己的 logo（内核一次都没跑）** | ✅ | 归档里 boot 槽内容在 64 MiB 之外 ⟹ 判不了；但 3.2 的过滤器说明**没有写入者**，所以要成立必须是 mmc 读失败/介质问题。旁证：`check-medium.sh` 的存在本身就说明"读回 OK 但介质没写"发生过 | 屏幕：mboot logo 是固定的厂图；`delaylogo=true`、`recovery_fbaddr=0x2D100000`。若 30 s 后画面**一帧都没变**且没有 android 动画 ⟹ 偏这条 |
| **6** | **PM51 待机切电** | ❌（待机 4–11 W ≠ 81 W） | 待机功率读数（文档实测值） | 连读功率：掉到 ~10 W 就是这条；否则划掉 |
| **7** | **eMMC 介质/控制器硬件退化** | ✅ | 无 | `check-medium.sh`（3 轮写→drop_caches→读回）——但它要 Android，鸡生蛋；只能等第 5 步救援后跑 |
| **8** | **U 盘还在机上，触发了升级路径** | ✅ | **源码实测**：`ENABLE_AUTO_USB_UPGRADE` 在这棵 mboot 树里**从未定义** ⟹ `MsBoot.c:748` 那段 AC 自动升级被编译掉，**普通上电不会自动升级 U 盘**；但 `MsBoot.c:416` 的 `IR_FORCEUGRADE_KEY` 会（见 §四.0 红线） | 拔掉 U 盘再上电（零写入），症状若消失 ⟹ 这条 |

**为什么把 `/data` 放第一**（与 `flash-and-recovery.md` §十四.8 的措辞保持一致，不夸大）：

- 它是**唯一的高频写入者**（dex2oat、应用数据、日志）——推论；
- 今天约 **10 次硬断电**（RULES §2 明写会伤 `/data`，且"回待机 = PM51 切电 = 硬断电"会**自我强化**）——实测；
- 时间线过滤掉全部静态分区假设（§3.2）——推论；
- **但不是唯一结论**：正确表述是"病灶在这批**运行期可变/易损**的位置里，`/data` 最可疑"。
  `cache`（Android 会读 `/cache/recovery/*`）、`tcluserdata`、`tclconfig` 都没被排除。

### 3.4 `/data` 的离线检验：能做到什么程度（明确写清"做不到"）

| 想验的 | 离线能不能 | 说明 |
|---|---|---|
| 看 `/data` 的 ext4 superblock / journal | ❌ | 分区起点 3,920,429,056 B，e64 只到 67,108,864 B。**e64 里不存在 `/data` 的任何字节** |
| 看 `/data` 的历史镜像 | ❌ | `backups/` 里没有：只有 `boot-stock-backup.bin`、`dtb.img`、`misc.img`、`tvconfig.img`、`rec/*`(recovery)、`fix/*`(升级包) |
| 从**升级包**推"上次是否清过 /data" | ✅ 有限 | `rescue-*.bin` 的 16 KiB 头是明文脚本，可直接读（`dd if=… bs=1 count=16384 \| tr -d '\000'`）：`rescue-fast` 只 `erase.p misc/dtb/recovery/boot` + `saveenv`，**不碰 userdata** ⟹ **救砖不改 `/data`**，所以"救完还起不来"不能归因于救援包 |
| 推 `/data` 会不会"自己越来越坏" | ✅（机制层） | 每次"回待机"= PM51 切电 = 硬断电 ⟹ ext4 在反复硬断电下损坏，且损坏让下次更容易失败（`flash-and-recovery.md` §十四.4，实测三轮） |

**结论**：`/data` 这条**没有离线判据**，只有"离线排除其它假设"的价值（§3.2 那条过滤器才是本文最硬的离线成果）。

---

## 四、任务 4：最小实机成本的恢复决策树

成本目标：**尽量少插电/断电、尽量不插 U 盘、绝不乱写**。
每步只写：**前提判据**（不依赖 Android）、**动作**、**证明了什么 / 证伪了什么**。

### 四.0 第 0 步（强烈建议先做）：**一次零风险观测**

> **零风险** = 只上电 + 按一次红外 `POWER`，**不写 eMMC、不刷任何镜像、不跑 preflight/run-image**。

**红线（都由源码推出，必须遵守）**

1. **先把 U 盘从机器上拔掉。** 理由：`MsBoot.c:407-424` 里 IR 键可直接选 `USB_UPGRADE`（→`custar`）
   与 `RECOVRY_WIPE_DATA`（→`recovery_wipe_partition data`）。盘在机上 + 启动瞬间按错键 = **真写 eMMC**。
2. **启动过程中只按 `POWER`，别按别的键**（同上；`IR_RECOVERYWIPEDATA_KEY` 会擦 `/data`）。
3. **不要"按一下看看行不行"反复试**（RULES §2、`flash-and-recovery.md` §十四.4：每次失败都在继续伤 `/data`）。
   要观测就**一次做完**。
4. 插座上电 ≠ 开机：本机**上电一律进待机**（`pm51-standby.md` 开头），必须再发一次红外 `POWER` 才是启动。

**动作序列（人做，命令只读）**

```sh
# 0) 前提：U 盘已拔、整机断电 ≥10 s
# 1) 插座上电（米家插座 did 2188570626）。上电后 10 s 内连读 3–4 次功率：
#      功率 ≈ 0–11 W  ⟹ 在待机（正常），继续第 2 步
#      功率 ≈ 78–82 W ⟹ 已经在跑（上电没进待机），直接看画面
# 2) 红外开机（这条脚本只按一次 POWER，且 Android 不在时才按，天然安全）：
~/coding/m7642/tools/host/tvpower.sh on          # 会用 mihome-ctl ir-send --remote 电视 --key POWER
#    它会自己轮询 adb 120 s 并打印结果；超时退出码 3 = 没等到 adb
# 3) 全程每 5 s 记一次功率 + 画面（手机拍一张就行），持续 3 分钟
~/coding/m7642/tools/host/tvpower.sh status      # 只读：adb 状态 + ping
```

> 注：`mihome-ctl` 的 token 会过期（现象是 `ir-send` 卡住，修复 `mihome-ctl extract --relogin`，
> 见 `NEXT-SESSION.md:68`）。功率读数会间歇读到空/0（`baseline.md:93`）⟹ **连读多次、看趋势**。

**这一次上电能同时回答的 6 个问题（把多个问题压到一次上电）**

| 观测到的现象 | 同时得到的结论 | 档 |
|---|---|---|
| 上电后功率 0–11 W，按 POWER 后升到 78+ | 待机/上电逻辑正常；`POWER` 键路径有效 | — |
| 按 POWER 后 **3 秒左右掉回 ~10 W** | = 文档里的"logo → 3 s → 回待机"病灶**复现** ⟹ 硬断电循环仍在继续伤 `/data` | 实测判据（`pm51-standby.md`、`flash-and-recovery.md` §十四.2） |
| 稳在 80 W，**画面一直是 mboot logo 不动** | 强烈偏向 **#5 mboot/介质**，几乎排除 #1–#3 | 推论 |
| 稳在 80 W，**logo → 文字/黑屏/内核 log** | 内核起来了 ⟹ 问题在 Android 侧（#1/#3） | 推论 |
| 稳在 80 W，**黑底 recovery 界面**（不认遥控） | = **#3 停在原厂 recovery**，不必再猜网络 | 推论 |
| 稳在 80 W，**有 Android 界面/动画** | = **#2 Android 起来了、只是 WiFi 死** ⟹ 立刻能 adb 就得救（见第 2 步） | 推论 |
| 按**音量/菜单**（非电源）键，UI 有反应 | Android userspace 活着 ⟹ `ping` 失败与系统无关 | 推论 |

**这一步证明了什么**：把 8 条假设一次性压到 2–3 条，且**没有写任何东西**。
**证伪了什么**：至少能干净地划掉 #6（功率没掉）和 #2（画面/遥控没反应）。

### 四.1 第 1 步：分流（只依赖第 0 步的观测）

```
观测结果 A：能 adb / boot_completed=1
   ⟹ 直接跳到第 2 步（这是最好结局，且不改任何东西）

观测结果 B：80 W + Android 界面 / 遥控有反应，但 adb 不通
   ⟹ #2 WiFi 死。不刷机、不改 env。等 WiFi 恢复或直接用 U 盘刷"保 data 的 system+vendor 包"
      （代价：不碰 /data；见 flash-and-recovery.md §十四.5 的判读链）

观测结果 C：80 W + 一直 mboot logo（一帧不变）
   ⟹ #5/#7。这一步**只能靠 U 盘**（第 5 步）。不要试图用"再断电"解决。

观测结果 D：80 W + recovery 界面
   ⟹ #3。要么 U 盘救援（第 5 步），要么赌"原厂 recovery 的 wipe data 菜单"（要人按键，且会清 /data）

观测结果 E：3 秒掉回 ~10 W（复现"logo→3 s→待机"）
   ⟹ 硬断电循环。**这是最急的一种**：每试一次都在继续伤 /data ⟹ 立刻停手，直接第 5 步
```

### 四.2 第 2 步（只在 Android 能起来时跑，**顺手把 §五 的基线补上**）

```sh
cd ~/coding/m7642
tools/host/tvstate.sh --record      # 分区指纹 / BCB / env / 在线；--record 会打印该回填的两行
tools/host/env-map-check.sh        # env 两份与 mboot 读的是不是同一块（p2 vs 整盘两种视图 md5）
tools/host/check-medium.sh         # 写→drop_caches→读回 3 轮：判"写有没有落到 eMMC"
# /data 健康（只在 Android 起来时可做）：
~/coding/m7642/tools/host/tvsh.sh 'dmesg | grep -iE "ext4|fsck|mmcblk0p26|EXT4-fs error"'
~/coding/m7642/tools/host/tvsh.sh 'ls -l /cache/recovery/ 2>/dev/null; cat /proc/mounts | grep -w /data'
```

**证明**：写路径是否真的落盘（`check-medium.sh` 3/3 一致 ⟹ `run-image.sh` 的"槽校验"是可信的；否则
**所有"已刷入"的结论全废**）、`/data` 有没有 ext4 错误记录。
**证伪**：如果 `check-medium.sh` 3/3 失败 ⟹ #7（介质/写路径），且此前所有刷写结论作废。

### 四.3 第 3 步：`/data` 嫌疑落地（有代价，要和用户确认）

Android 起不来、且第 0 步排除了 #5 ⟹ 接受"`/data` 坏"这个结论时：

| 方案 | 动作 | 代价 | 前提 |
|---|---|---|---|
| 3a（软） | 原厂 recovery UI 里 `wipe data/factory reset` | 清 `/data`（已怀疑坏，实际损失小） | 屏幕能显示 recovery 且能按键（本机 recovery **不认遥控**，需要机身键或 U 盘键盘，未验证） |
| 3b（硬，推荐） | U 盘刷**保 data 的 system+vendor 包** `backups/fix/V8-T652T03-LF1V147.bin`（3,077,484,576 B，md5 `3aab78e4…`，`pkgcheck.py` PASS） | 不动 `/data`；只写 misc/recovery/boot/dtb/system/vendor | 走第 5 步同一套 U 盘触发 |
| 3c（最后） | 全量包 `V8-T652T03-LF1V147-v5.bin` | **清 /data** | 3a/3b 都失败之后 |

**判据链**（`flash-and-recovery.md` §十四.5）：
```
3b 能起来  ⟹ 病在 system/vendor，/data 无辜
3b 仍不行  ⟹ 病在 /data 或另外 12 个分区 ⟹ 3c
3c 仍不行  ⟹ 病不在软件（eMMC/PMIC）
```

### 四.4 第 5 步（**最后一招**）：必须人插 U 盘救援

**前提判据**（满足任一条才做）：第 0 步落在 C/D/E；第 3 步的包方案无效；或 Android 永远起不来。

**包的选择（按 md5 认，不按名字认）**

| 包 | md5 | 会不会把 env 打回"无自愈" | 评价 |
|---|---|---|---|
| `backups/fix/rescue-envfix.bin` | `4e99d8c764c0f9d910826d53c99ab9d6` | **不会**（脚本里 `setenv recoverycmd` 自带 `mmc erase.p misc; … run stagecmd;`） | **首选** |
| `backups/fix/rescue-fast.bin` | `7e8ef7a725e163672af7fb824b066abc` | **会**（见下方脚本原文） | 次选；救完**必须**补 `set-env-rec.sh` |

两个包**同尺寸 47,263,776 B**、头 16 KiB 都是明文脚本（`dd if=… bs=1 count=16384 | tr -d '\000'` 可读）。
`rescue-fast.bin` 的 `set_config` 段（实测原文）：

```
setenv bootcmd mmc read.p 0x23000000 dtb 0x00100000\; mmc read.p 0x25000000 boot 0x02000000\; bootm 0x25000000
setenv recoverycmd mmc read.p 0x23000000 dtb 0x00100000\; mmc read.p 0x25000000 recovery 0x02000000\; bootm 0x25000000
setenv WDT_ENABLE 0
saveenv
```

⟹ `recoverycmd` **无自愈、无 `run stagecmd`**（`HANDOFF.md` §〇 的根因链，**此处原文证实**）。
`rescue-envfix.bin` 的同一段则是：
`setenv recoverycmd mmc erase.p misc; … recovery 0x02000000; run stagecmd; bootm 0x25000000`（**实测原文**）。

**操作（一次物理动作，别重复）**

```sh
# 前提：包的 md5 核对过、U 盘是 FAT32、根目录只有这一个 .bin、名字必须叫 V8-T652T03-LF1V147.bin
md5sum ~/coding/m7642-build/backups/fix/rescue-envfix.bin      # 期望 4e99d8c764c0f9d910826d53c99ab9d6
python3 ~/coding/m7642/tools/host/pkgcheck.py <该 .bin>         # 期望 RESULT: PASS（主机侧，零风险）
```
1. **整机断电**（拔插头或插座断电）≥ 10 s；
2. **按住机身实体电源键不放**；
3. 插电，**按住 10–15 s** 直到出现进度条（进度条约 4 秒走完）；
4. 松手 → 停待机 → 按一次红外 `POWER` 开机。

**救完必须补的两步（顺序不能反，且必须在 Android 起来之后做）**

```sh
cd ~/coding/m7642
tools/host/clear-bcb.sh      # 清 misc 前 32 B 的 command 字段（救砖脚本已经 erase.p misc，这步是复核+兜底）
tools/host/set-env-rec.sh    # 按文档写回自愈 recoverycmd（走 by-name/MPOOL，seek 736/752，主备两份）
tools/host/tvstate.sh        # 收尾自检：env 五项 + BCB + 分区指纹
```

> `set-env-rec.sh` **必须**做，因为 `rescue-fast.bin` 会 `saveenv` 覆盖 `recoverycmd`；
> 用 `rescue-envfix.bin` 时它已是正确值，但仍建议跑一次 `set-env-rec.sh` 复核（脚本只改这一条，代价为零）。
> 反过来的坑：**不要**用 `mboot-env.sh --fix` 代替它 —— 见 §四.6。

### 四.5 成本预算（按上电次数算）

| 路线 | 断电/上电次数 | 插 U 盘 | 写 eMMC | 适用 |
|---|---|---|---|---|
| 只做第 0 步观测 | 1 | 否 | 否 | **无论如何先做这个** |
| 观测 + Android 起来 + 第 2 步自检 | 1 | 否 | 否 | 最好结局 |
| 观测 + U 盘救援 + 补两步 + 复检 | 3（救、开、复检重启） | 是（1 次） | 是（4 分区） | 观测落在 C/D/E |
| 上述 + 3b 保 data 包 | +2 | 是（2 次） | 是 | 救完还起不来 |

### 四.6 顺带发现的两个工具缺陷（静态代码审计，**别踩**）

1. **`tools/host/mboot-env.sh --fix` 的写回是无效的**：它用
   `dd … of=/dev/block/mmcblk0 bs=4096 seek=2528`（**整盘设备**）写 env —— 而 `RULES.md` §5 明写
   "整盘 `/dev/block/mmcblk0` 的写是**静默无效**的"，`env-map-check.sh` 存在的唯一目的就是查这件事。
   ⟹ **修 env 只用 `set-env-rec.sh`**（它走 `by-name/MPOOL`）。`mboot-env.sh` 的**读**功能没问题。
   另外它的 `--fix` 会把 `recoverycmd` 写回**不带自愈**的版本（`RC=` 那行没有 `mmc erase.p misc`），
   与 `set-env-rec.sh` 的定义相反。
2. **`WDT_ENABLE` 在这个 env 里很可能是死键**：`ref/mstar-mboot` 全树 `getenv()` 的键里**没有** `WDT_ENABLE`；
   真正的看门狗键是 **`WDT_TIMEOUT`**（`MsAppRegister.c:364-384`，`#if CONFIG_WDT`，`wdt_enable <秒>`）。
   ⟹（**推论**）归档里的 `WDT_ENABLE=1`、救援包的 `setenv WDT_ENABLE 0`、`BASELINES.md` §〇·补 2 的
   "改成 0 也会被 mboot 写回"，三处说的**可能都不是这台机器实际生效的东西**。
   真正生效过的看门狗写法是 `env-wdt-1121.bin` 里那种：把 `wdt_enable 10;` **直接塞进 `recoverycmd`**。
   （**保留怀疑**：出厂 mboot 二进制未必等于这棵源码树。）

---

## 五、任务 5：`tvstate.sh` 的 `BOOT_FP` / `DTB_FP` 是全零占位

### 5.1 事实（实测）

`tools/host/tvstate.sh:36-37`：

```sh
BOOT_FP=00000000000000000000000000000000          # md5 of boot[0:16 MiB]  -- TBD
DTB_FP=00000000000000000000000000000000           # md5 of dtb[0:32 KiB]   -- TBD
```

`:63-75` 的逻辑是：`want` 等于 32 个 0 就**只打印 `(TBD -- record this)`、不计 PASS、也不计 MISMATCH**。

### 5.2 后果：§五 的恢复判断缺一条基线

`BASELINES.md` §〇·补 1 表里，`boot` / `dtb` 两行的"基线为什么依赖它"写着
**"内容不对 ⟹ 所有镜像静默死在 logo"**，判据指定为 `boot[0:16 MiB]` / `dtb[0:32 KiB]` 的 md5。
而这两个值**从未记录过** ⟹ 现实后果：

1. `tvstate.sh` **永远不会**对 boot/dtb 报 MISMATCH，只会一直打印 TBD ⟹ "boot 槽是不是厂值"这件事
   **目前没有任何机检手段**，只能靠"归档 md5 是 6272b10d…"这种**整片**值去比，
   而整片值又天生会被救援包写短（只写前 19,745,280 B）而失真 —— 这就是当初改用前缀 md5 的原因，改了一半没落地。
2. 于是"所有镜像静默死在 logo"这个**最重要的症状**，少了一条能区分
   "**是我们的镜像坏**" vs "**是交接依赖的 boot 槽内容变了**"的读数。
   `BASELINES.md` 一·补五已经把这条列为"待回填"，`HANDOFF.md` 也没提 —— 所以它一直挂着。
3. 连带影响：`preflight.sh` 只要不查这两项，任何"这次刷写条件与基线一致"的断言都缺一环。

### 5.3 归档能先给出**候选值**（离线算好，**待实测确认**）

用两份厂值归档算（**实测**，可复算）：

```sh
cd ~/coding/m7642-build
md5sum backups/partitions/boot-stock-backup.bin          # 6272b10dcaf5e9efa40491d87f2c1289（= 文档的厂值 boot）
md5sum backups/dtb.img                                   # b3e1886db49b2299e363bf1f611e7d97（= 文档的厂值 dtb）
python3 - <<'PY'
import hashlib
def md5(p, n):
    h = hashlib.md5()
    with open(p, 'rb') as f:
        left = n
        while left > 0:
            b = f.read(min(1 << 20, left))
            if not b: break
            h.update(b); left -= len(b)
    return h.hexdigest()
print('boot[0:16MiB]', md5('backups/partitions/boot-stock-backup.bin', 16 << 20))
print('dtb [0:32KiB]', md5('backups/dtb.img', 32 << 10))
PY
```

**本次算出的候选值**：

| 项 | 候选值（来自归档） | 档 |
|---|---|---|
| `BOOT_FP` = md5(boot[0:16 MiB]) | **`6734c79f52cb6c82f3c5d490729dc6da`** | 实测（归档 `6272b10d…`） |
| `DTB_FP` = md5(dtb[0:32 KiB]) | **`d47f1ef1315b9215d0b6f6972b9d9a27`** | 实测（归档 `b3e1886d…`） |
| `REC_FACTORY`（已在脚本里） | `7c2f467bbda49053951c0ce547d11a00` | 实测（`rec/recovery_full.bin` 整片复核一致） |

⚠️ 这只是**归档侧的期望值**，**不等于**盒子里现在的值。写进文档时必须标清来源
（"归档算" ≠ "实测"），否则又会变成"拿没验证的数当基线"（`BASELINES.md` 一·补四的教训）。

### 5.4 下次任何一次上机（哪怕只是观测）都顺手记下来

**前提**：Android 能起来（`tvstate.sh` 第 46 行会先查 `boot_completed`，起不来直接 `exit 2`）。
如果这次观测的结果是"起不来"，那就在**下一次**能起来时第一件事做这个。

```sh
cd ~/coding/m7642
tools/host/tvstate.sh --record          # 一条命令：既自检，又把该回填的两行打印出来

# 等价的单条命令（只要这两个数，最省时间）：
~/coding/m7642/tools/host/tvsh.sh '/vendor/bin/busybox dd if=/dev/block/by-name/boot bs=1M count=16 2>/dev/null | /vendor/bin/busybox md5sum'
~/coding/m7642/tools/host/tvsh.sh '/vendor/bin/busybox dd if=/dev/block/by-name/dtb  bs=1024 count=32 2>/dev/null | /vendor/bin/busybox md5sum'
# 顺手把 env 两份与 BCB 也读一遍（零写入，只读）：
tools/host/env-map-check.sh
```

**这两个值应当写到哪里（三处，缺一不可）**

| 位置 | 写什么 |
|---|---|
| `tools/host/tvstate.sh:36-37` | 把 `BOOT_FP=` / `DTB_FP=` 的 32 个 0 换成实测 md5（注释里的 `-- TBD` 删掉） |
| `BASELINES.md` §〇·补 1 表，`boot` 行（现写"首次实测后回填"） | `md5(boot[0:16 MiB]) = <实测值>`（实测日期） |
| `BASELINES.md` §〇·补 1 表，`dtb` 行（现写"首次实测后回填"） | `md5(dtb[0:32 KiB]) = <实测值>`（实测日期） |

**记完之后必须复核一次**：`tools/host/tvstate.sh` 不再打印 `TBD` 而是 `PASS`，才算这条基线真的立起来了
（"改了脚本没验证"= 又一条没验证的基线，参见 `BASELINES.md` 一·补四）。

---

## 附录 A：本次分析的判定来源一览

| 结论 | 来源 |
|---|---|
| env 两份逐字节相同、CRC 自洽、128 条、数据区到 `0x121A` | e64.bin 实测（脚本 §1.2） |
| `recoverycmd` 无自愈 / 无 `stagecmd` 键 | e64.bin 实测 |
| 26 条分区表、misc=104448、recovery=120832、boot=186368、userdata=7,657,088 | e64.bin LBA1 解析实测 |
| e64 覆盖 0..LBA 131072（含 misc 整片、recovery 前 5 MiB） | 算术实测 |
| 归档里 misc 全零（`620f0b67…`） | e64.bin 实测 |
| `boot-recovery` 的判定字段/长度/只读不写 | `ref/mstar-mboot/MstarApp/src/MsBoot.c:244,435`；`include/ShareType.h:95` |
| `recoverycmd` 只校验前 4 字节 `"mmc "` | `MsBoot.c:251`、`MsBoot.h:84` |
| 启动模式优先级 IR → keypad → BCB → env | `MsBoot.c:735` 起 `do_bootcheck` |
| IR 键可触发 wipe data / USB upgrade | `MsBoot.c:407-424` |
| `ENABLE_AUTO_USB_UPGRADE` 未定义（AC 上电不自动升级） | 全树 grep 无定义（推论） |
| `WDT_ENABLE` 无读者、真正生效的是 `WDT_TIMEOUT` | `MsAppRegister.c:95-384`（推论） |
| `rescue-fast.bin` / `rescue-envfix.bin` 的脚本差异 | 两个包前 16 KiB 明文实测 |
| 待机 4–11 W / 亮屏 78+ W | `confirmed-facts.md:2432,4747`（文档实测） |
| 候选 `BOOT_FP` / `DTB_FP` | `boot-stock-backup.bin` / `dtb.img` 实测 |
| `mboot-env.sh --fix` 走整盘设备 | 该脚本第 84 行 + `RULES.md` §5 |

## 附录 B：本文**没有**做的事（留给上机会话）

- 没有读现在的 env（要 adb 或 U 盘）⟹ "env 现在是否合规"**未知**；
- 没有读现在的 BCB ⟹ "BCB 是否已清"只能引用 14:1x 的记录；
- 没有读 boot/dtb/recovery 槽现在的内容 ⟹ `BOOT_FP`/`DTB_FP` 仍是候选值；
- 没有上电、没有跑任何 `tools/host/*.sh`；
- 不能判 `/data` 好坏（离线不可判，见 §3.4）。
