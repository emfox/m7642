# 05 · 救砖与恢复：按代价排序的升级阶梯

## 现在是什么状态

2026-12-01 20:0x 之后，**换内核不再刷 recovery 槽**：`recoverycmd` 改成
`ext4load ... /local/root/boot/our.img`，坏镜像的代价是 **0 次额外上电**（`mmc erase.p misc`
在 `ext4load` 之前执行，BCB 已被清，下一次冷启动自动回 Android）。所以现在真正需要"救"的场景
只剩三类：① env 写坏（**唯一不可恢复的一类**）；② 卡在 sticky BCB 的 recovery 循环里；
③ 分区内容被写坏到 Android 起不来。三类的出口都在 U 盘救砖包或物理按键，**没有任何纯软件零风险
路径**（mboot 没有 `bootcount`/`altbootcmd`/A-B 槽，内核没有 watchdog 驱动，BCB 非消费式，
原厂 recovery 的 adbd 不自动起）。
本文按"代价从小到大"给出阶梯，并写清每一步**不许做什么**。

---

## 1. 恢复阶梯（按代价排序，先试小的）

### 第 0 级 · 什么都不做，再切一次插座（代价 0 次额外上电）

适用：镜像坏了、内核没起来。

因为 `recoverycmd` 第一条就是 `mmc erase.p misc`，BCB 已被清掉 ⟹ **下一次冷启动走 `bootcmd`
⟹ Android**。实测（2026-12-01）：装一个 4 KiB 随机内容当 `our.img`、打 BCB、切插座，
**同一次上电直接起 Android** 且 misc 已清零。

```sh
tools/host/boot-file.sh <tag>        # scp → p26 → 校验 md5 → 打 BCB → 切插座 → 等 Debian
# 失败时它会打印 did not come back within 200s (next cold boot goes to Android)
```
⟹ 看到这句就**再切一次插座**，不要做别的。

### 第 1 级 · 清 BCB（代价：一次上电，Android 可能还活着）

适用：卡在"每次上电都进 recovery"。

```sh
tools/host/clear-bcb.sh              # Android 能连上时用；run-image.sh 收尾已自动调用
```

`clear-bcb.sh` 把 `misc` 前 32 B 清零 = 把 `command[]` 变成空串 = "没有命令" ⟹ 走正常启动，
**方向正确**。

⚠ 但这个脚本自身有两个历史缺陷（C-recovery §四.6 静态审计）：
`mboot-env.sh --fix` 走的是**整盘 `/dev/block/mmcblk0` 写**（静默无效），且写回的 `recoverycmd`
**不带自愈前缀** ⟹ **只用 `set-env-rec.sh`**（或 `boot-file.sh --env`）。

### 第 2 级 · 断电 + 红外 POWER（代价：一次到场/一次插座动作）

适用：sticky BCB、Android 起不来但还没到必须刷机。

```
断电 10 s → 上电（直接进待机、不显示 logo）→ 红外 POWER
```

注意：
- **红外只换电源、不换内容**。misc 里的 `boot-recovery` 不会因为它消失 ⟹ 这一级只对
  "不是 sticky BCB 的失败"有效。
- 回待机 = **PM51 直接切电 = 硬断电**（不是正常关机）。反复这样做会伤 `/data`。
- **只按 POWER**。`MsBoot.c:407-424` 里 IR 键可以直接选 `EN_BOOT_MODE_RECOVRY_WIPE_DATA`
  （→ `recovery_wipe_partition data`）和 `EN_BOOT_MODE_USB_UPGRADE`（→ `custar`）
  ⟹ **启动瞬间乱按遥控器可能擦掉 `/data` 或触发刷机。**

### 第 3 级 · U 盘救砖包 `rescue-fast.bin`（首选，保 data，约 4 秒）

| 项 | 值 |
|---|---|
| 包 | `~/coding/m7642-build/backups/fix/rescue-fast.bin` |
| 大小 / md5 | **47,263,776 B** / **`7e8ef7a725e163672af7fb824b066abc`**（**按 md5 认，别按名字**；`326132c7…` 是 `rescue-norecovery.bin`，不含 recovery 段） |
| 覆盖 | `misc`（擦）、`dtb`、`recovery`、`boot`、`bootcmd`/`recoverycmd`/`WDT_ENABLE`（`saveenv`） |
| 不覆盖 | system / vendor / **userdata** / optee / tvservice / factory_a ⟹ **保 `/data`** |
| 尾部 | `crc32(header)=0xc773300f`、常量 `0xb74aabba`、`hdr[:16]` 一致 |

**触发（必须从"关机状态"起步）**：

1. 拔电源插头，等 **10 s**；
2. 手指**按住机身上的实体电源键**（**不是遥控器**）不放；
3. 插回电源，继续按住 **10–15 s**，屏幕出现进度条后松手。

依据：mboot 的 `get_boot_mode_from_keypad`。机身键日常功能与红外电源键相同，但**只在"上电时
按住"这一种情况下**被当成强制升级键。不是"插电进待机再按一下"。

**放法**：FAT32 U 盘**根目录只放一个 `.bin`**，改名 **`V8-T652T03-LF1V147.bin`**。
名字出处是 env 的 `ForceUpgradePath=/v8-t652t03-lf1v147.bin`；mboot 用 prefix+postfix 拼名字，
TCL 前缀是 `V8-` ⟹ **只放 `MstarUpgrade.bin` 根本不会被读**。

**收尾**：`rescue-fast.bin` **不设** `MstarUpgrade_complete=1` ⟹ 救完要**手工置 1**，
否则下次插 U 盘又会强制升级。

### 第 4 级 · 官方全量包（会清 `/data`）

`backups/fix/V8-T652T03-LF1V147.bin`（27,492,384 B，md5 `3aab78e4…`）。
这是"恢复原厂商用状态"的最终手段，代价是 `/data` 被 mboot 擦掉。

### 第 5 级 · 部分升级包（保 data，按病灶选）

| 包 | 大小 | 写的分区 | `/data` |
|---|---|---|---|
| `rescue-fast.bin` | 47.3 MB | misc · dtb · recovery · boot | 保 |
| `v5-system-full.bin` | 3.0 GB | 上述 + **system** + **vendor** | **保** |
| `V8-T652T03-LF1V147-v5.bin` | 3.3 GB | 全部 | 清 |

判读链：

```
刷 v5-system-full.bin（保 data）
  ├─ 能进系统  ⟹ 病在 system/vendor，data 无辜
  └─ 仍 3 s 回待机 ⟹ 病在 /data，再刷全量包（清 data）
        └─ 全量刷完仍 3 s ⟹ 病不在软件，在 eMMC 或 PMIC
```

⚠ boot/dtb/misc/recovery 已验为厂值时，只写这四个的包（如 `rescue-fast.bin`）**属于白刷**。

### 第 6 级 · 智能插座（不是"恢复"，是"恢复的前提"）

几十块钱，远程断市电 —— **唯一能远程做到"物理断电"的手段**，比红外和 `adb reboot` 都强
（`adb reboot` 进待机 = PM51 切电 = 硬断电，效果一样但依赖 Android 活着）。

⚠ **插座功率不能当实时状态用**：云端读数有明显延迟/缓存（logo 卡死时读到 11.55 W，
重启后仍是 11.55 W）⟹ 判"起来没有"以 ping/ssh/adb 为准，功率只是**粗判**。

### 永远够不到的几级（别浪费时间去试）

| 想法 | 为什么不成立 |
|---|---|
| 红外"救砖" | 红外接收器挂 GIC 中断 **130**，是主 SoC 外设 + 内核 input 驱动 ⟹ 内核不跑就没解码。**唯一例外是电源键**（待机 MCU PM51 自己解码，见上） |
| 远程进 recovery 操作 | 原厂 recovery 的 `prop.default` 是 `ro.debuggable=0`、`ro.adb.secure=1`，`init.rc` 里 `service adbd ... (disabled)` ⟹ **adbd 根本不自动启动**；就算手动拉起也要屏幕上点授权，而 recovery UI 只有遥控器能操作 |
| 用 U 盘放 `boot.scr` 让 U-Boot 执行任意命令 | 实测扫描 26 个分区首扇区，**没有一个带 FAT 签名**（`fatstr=0`）⟹ `fatload mmc 0 boot.scr` 必然失败。内置默认 env 的 `bootcmd` 是 U-Boot 通用默认值，在本机是死代码 |
| mboot 启动失败自动回退 | 静态：无 `bootcount` / `altbootcmd`；`do_createMbootBak` 是**手动命令**。WDT 复位标志的两个消费者（`do_bootcheck`、`If_Boot_To_PM`）**只打印一行日志**，不改变启动哪个内核 |
| 用 `/impdata/power_mode.bin` 切启动模式 | 已否证：`STBC` 与 `power_mode` 两个字符串**都不在 mboot.bin 里** ⟹ 那是 Android 侧 MStar PM 驱动记录的电源状态。改它只会破坏电源状态记录 |

---

## 2. 绝对不能做的事（按后果排序）

### 2.1 ★ env 写坏 = **唯一不可恢复的一类**

| 项 | 说明 |
|---|---|
| 后果 | mboot 回落到内置默认 env（`mboot_default_env=1`），`bootcmd` 是 U-Boot 通用默认值（指向 `uImage`/`boot.scr`），**本机起不来** |
| 唯一出路 | U 盘强制升级（按下机身键上电）。它走 **`get_boot_mode_from_keypad` 的 mboot 内部逻辑，不读 `recoverycmd`**，所以这条路不受 env 影响 |
| 纪律 | **只用 `envtool.py` / `set-env-rec.sh` 写**；改前**必须留存原始块**（`emmcboot/now/env-now.bin` 是写入前现场值）；主备**两份都要写**且 CRC 重算 |

`rescue-fast.bin` 会 `saveenv` 重写 env ⟹ **救砖之后必须重做自愈前缀**，不能沿用旧文件
（2026-11-20 那次救砖把 `MstarUpgrade_complete` 打回 0，md5 从 `16248b92…` 变成 `505fa09a…`）。

### 2.2 不要反复"按一下看看这次行不行"

「回待机」是 PM51 直接切电 = **硬断电**。ext4 在反复硬断电下会损坏，而损坏又让下一次启动更容易
失败 ⟹ **每一次失败的启动尝试都在继续伤 `/data`**（自我强化循环）。要观测就**一次做完**。

### 2.3 不要盲扫 MMIO / 不要写 `0x20100000`

- 盲扫：按 `0x100` 步长扫 EHCI 签名曾让**设备当场重启**（未实现空洞 ⟹ external abort ⟹ panic）。
- **`0x20100000` 是 mboot 的活动代码区**（写进去的字节重启后变成 ARM 指令），**绝对不要碰**。
- dtb 分区 `+64 KiB` 之后是安全落点（真 DTB 只有 23,283 B）。

### 2.4 刷 recovery 槽之前必须先关掉 `install-recovery.sh`

```
必须：/system/etc/install-recovery.sh      absent
      /system/etc/install-recovery.sh.disabled  present
```
否则**每次 Android 启动都会用 `/system/etc/recovery.img` 把槽整段覆盖掉**，刷了也白刷。

### 2.5 `boottest.sh arm` 只能 arm 一次

它每次都无条件备份"当前槽内容" ⟹ 第二次 arm 会把我们自己的镜像当成厂值备份，
`/data/local/tmp/rec.head.bin` 就失效了（正常 md5 应为 `0f6e1705f077935e1c3018973e658bfa`；
若读到的是镜像自己的 md5，说明槽被 arm 过两次、厂值回滚文件已丢）。

### 2.6 工具陷阱（都实测踩过）

| 陷阱 | 现象 | 正解 |
|---|---|---|
| toybox `dd` 禁用 `conv=` | `dd: conv option disabled`，**退出码 1，写操作静默失败**（重定向到 `2>/dev/null` 时完全看不出来） | 用 `/vendor/bin/busybox dd`（1.19.2 支持）；或整块读-改-写 |
| sh 里 `DD=$(busybox) dd` | 赋值后**执行** `dd`，后续 `$DD if=…` 展开成 `busybox if=…` ⟹ "not found"，一个字节没写 | 二进制名与 applet 名分成两个词 |
| `dd if=misc bs=1 count=16` | 拿到的是 **recovery header**，不是 misc 偏移 0 ⟹ `boottest.sh show` 打印的"BCB"是假读数 | **只用 `bs=512 count=1`** |
| 自制小包 | 16 KB 只含 `mmc erase.p misc` 的包会被 mboot 判成 `Empty Script` 直接拒 | 用 `rescue-fast.bin` |
| 改脚本不重算 CRC | 包被拒（v3/v4 就是这么被拒的，"脚本区不能改"那条结论已推翻） | `mkbin.py` / `fix_footer_crc.py` 自动算 |

---

## 3. BCB 语义（源码实证）

### 3.1 结构

```
struct bootloader_message:
  command[32]   在 misc 偏移 0
  status[32]
  recovery[768]
```

实测布局：`offset 0` = `"boot-adb\0"`，`offset 8` 起 10 个 u32（值形如 `0x003be700`、`0x003be7b3`…递增），
`offset 51` 起全 0 到 4K 结束。**command 字段不是标准 BCB 的 32 字节**——它后面紧跟着一串值，
所以**写更长的命令会覆盖它们**，必须先备份、后校验。

### 3.2 mboot 怎么读（`MsBoot.c:435` `get_boot_mode_from_mtd0()`）

```c
snprintf(cmd, "mmc read.p 0x<BOOT_MODE_TMP_BUF_ADDR> misc 32");    /* 读 misc 起始 */
struct bootloader_message *p_msg = (void*)BOOT_MODE_TMP_BUF_ADDR;
if (strlen(p_msg->command) == strlen("boot-recovery\0")            /* 必须正好 13 */
    && 0 == strncmp(p_msg->command, "boot-recovery", 13))
        mode = EN_BOOT_MODE_RECOVERY;
/* 读完到这里就结束了 —— 整个函数没有任何写回/清零动作 */
```

⟹ **非消费式 = 只读不写**。所以：

```
写 boot-recovery → 上电 → 进 recovery → 挂住 → 拔电 → 上电 → 又读到同一个 boot-recovery → 又进 recovery
```

这就是"一次刷坏 = 永久锁死"，**跟"拔电多久""按几次电源键"完全无关**。

### 3.3 为什么自愈前缀有效（`MsBoot.c:244` `boot_mode_recovery()`）

只检查 `recoverycmd` 的**前 4 字节是不是 `"mmc "`**（`BOOT_COMMAND`，`MsBoot.h:84`），
之后整条交给 `run_command()` ⟹ 开头插一条 `mmc erase.p misc;` 完全合法，且**执行时机在
"已决定走 recovery"之后**，只影响**下一次**上电。

### 3.4 启动模式的完整优先级（`MsBoot.c:735` `do_bootcheck`）

```
AC 自动升级（本版被编译掉） → IR 键 → 机身键 → BCB(misc) → env(upgrade_mode / MstarUpgrade_complete) → bootcmd
```

⟹ **只要红外/机身键在启动瞬间被按到特定键，BCB 和 env 都排在它后面。**

### 3.5 判 BCB 的两种正确方法

- Android 起来时：`tools/host/tvstate.sh`（查 `dd if=/dev/block/by-name/misc bs=13 count=1`
  里有没有 `boot-recovery`）；
- U 盘脚本里：`mmc read.p` + 眼睛看。

⚠ 18:37 前 4096 B 全零（md5 `620f0b67…`）是**当天下午多次刷机**（每包第一条 `mmc erase.p misc`）
的结果，**不能用它判断 BCB 归因**。

---

## 4. U 盘 BIN 的格式（官方版式，逐字节核对过）

```
+0x0000  16 KiB   纯文本 MBOOT 脚本，最后一行 "% <- this is end of script symbol"，余填 0xFF
+0x4000  payload   按脚本出现顺序拼接，每 part 4 字节对齐，空隙填 0xFF
EOF-32   footer
```

footer **32 字节**：

```
"12345678"          8    magic
u32 crc32(header)   4    覆盖前 16 KiB（是 header，不是 payload）
u32 0xb74aabba      4    本机型常量（两个 system 不同的官方包取值相同 ⟹ 不是 payload 校验）
header[0:16]        16   "#-------------US"
```

⚠ **社区工具 `mstar-bin-tool` 打的是另一种 40 字节尾部**（两个 u64 CRC + header16）。
本仓库现在一律按**官方 32 字节版式**生成（`tools/host/rescue/mkbin.py`）——官方包在这台机器上
刷成功过两次，社区版式**没有在真机验证**。

**真正的闸门 = footer 里的 `crc32(header)`，不是"脚本不能改"**：

| 包 | 脚本 | `crc32(header)` | footer 存的 | 结果 |
|---|---|---|---|---|
| 原厂 | 原样 | `0xedd2f756` | `0xedd2f756` | 能刷 |
| v3 | 改过 | `0x48ccd168` | `0xedd2f756` | 被拒 |
| v4 | 改过 | `0x41f1ec06` | `0xedd2f756` | 被拒 |
| v5 | 原样 | `0xedd2f756` | `0xedd2f756` | 能刷 |

⟹ 改 bootargs、删掉 `userdata` 段（保住 `/data`）在原理上可行，**只要 CRC 跟着更新**。
⚠ 未确认：`0xb74aabba` 在新脚本下是否也要变。

**脚本里可用的命令**（从 mboot 二进制实证）：`mmc read.p` / `mmc write.p`（6 处引用，写分区的主力）/
`filepartload <addr> <file> <offset> <size>` / `setenv` / `saveenv` / `cleanallenv` /
`mmc erase` / `mmc slc` / `mmc rmgpt` / `delay <ms>` / `fatwrite` / `spi2usb`。
`filepartload` 的偏移是**文件绝对偏移**，所以第一块载荷固定在 `0x4000`。

⚠ **没有 `booti`**（搜到的 5 处都是 `booting` 的子串）。这一代 U-Boot（2011.06）的 `bootm`
只按 32 位起核，**没法把 arm64 `Image` 直接从 U 盘引导起来** ⟹ 想跑我们的内核，必须先把镜像
落到某个分区（或 p26 的文件），再让 mboot 自己的 arm64 加载路径去启动它。

**刷前静态校验必须做完**（设备没有错误通道：坏包和找不到包表现完全一样 —— 无进度条、直接开机）：

```sh
python3 tools/host/pkgcheck.py <pkg.bin>
```

---

## 5. 入口诊断阶梯：怎么知道"镜像到底有没有被进入"

这一段回答"值是屏幕花屏还是我们的代码在跑"这类问题。**它属于诊断，不属于恢复**，
但恢复决策经常卡在这里。

### 5.1 先钉死三个事实

| 项 | 值 |
|---|---|
| 厂值 4.9 的 `code1` | **`143e7fff` = `b Image_base+0xFA0000`** —— `+0xFA0000` 是**原厂写死的真入口** |
| 我们 7.3 的 `code1` | `1411540d` = `b Image_base+0x455038`（`primary_entry`） |
| `text_offset` | 厂值 `0x80000` vs 我们 `0x0`（**不影响入口**，`code1` 是 PC 相对） |
| `image_size` | 厂值 `0x1552000` vs 我们 `0x670000` |

`code0` 两边同机制（MZ + `ccmp`/`add`），`flags` 都是 `0x0A`。
⟹ **mboot 只要跳 `Image_base+0` 就进得去**，这解释了"绿检查点总能出来"。

### 5.2 颜色阶梯（整屏纯色才有意义）

蓝/黄两级证明"进了镜像"，白/红/绿才证明"进了内核"：

| 偏移 | 颜色（RGB565） | 意味着 |
|---|---|---|
| `code1` @ +4 = `b +0x600000`，`+0x600000` 涂**蓝** `0x001f` | 蓝 | bootloader 按 `code1` 进入镜像 |
| `+0xFA0000` = `b +0xF9FF00`，`+0xF9FF00` 涂**黄** `0xffe0` | 黄 | bootloader 按 vendor 入口偏移进入镜像 |
| `+0x455038`（`primary_entry`）= 白 → 红 → 绿 `0xffff`/`0xf800`/`0x07e0` | 白/红/绿 | 内核自己跑到哪（`record_mmu_state` → `preserve_boot_args` → `create_init_idmap`） |

**颜色必须写成 16 位 RGB565 再复制到 32 位字的两半**（`c | c<<16`）：这块 fb 是 8 MB、
**每像素一个 32 位字，有效颜色只在低 16 位**。
⚠ 早期 `ladder.S` 按 32 位 ARGB 写，"蓝级变纯黑、黄级变纯白" ⟹ **两个梯级的判读同时反向**
（黑会被读成"没被进入"，白会被读成"`primary_entry` 跑到了"）。现在用 `movz`/`movk` 各取
`#COLOUR`，非 16 位常量**编译期报错**。

**判读纪律**：只看**整屏纯色**。条纹、花屏、渐变都不算数。`0xCCCC` 是我们 stub 自己的填充色，
**不能当读数**。`0x2d100000` 不是 mboot 写死的显存地址（4 处命中全是跨字边界假阳性，`mod4=2`）。

### 5.3 4.19 对照实验的颜色（ARGB8888 下的**实际**显示）

三级写的是 RGB565 但 GOP 实测是 `a8r8g8b8`（r@16 g@8 b@0 a@24）⟹ 实际颜色与设计意图不同：

| 级 | 写入值 | ARGB8888 下实际显示 | 证明什么 |
|---|---|---|---|
| 1 | `0x07FF07FF` | **洋红**（R=FF G=07 B=FF，alpha `0x07`） | mboot 按 `code1` 跳进来了 |
| 2 | `0xFC00FC00` | **绿**（R=00 G=FC B=00，alpha `0xFC`） | `el2_setup`/`__create_page_tables`/`__cpu_setup` 全过 |
| 3 | `0x07E007E0` | **紫红**（R=E0 G=07 B=E0，alpha `0x07`） | MMU 已开、idmap 已切，即将进 C |

**洋红现在是最坏情况之一，不再是"没进来"的同义词** —— 与旧版 runbook 相反。
判读：紫红 = 最好；绿 = 低层启动全过 ⟹ 问题在 7.3 自己的新机制上；洋红 = 4.19 和 7.3 死在
**同一类**地方 ⟹ 问题在 mboot 交接状态 / 内存属性；**纯黑** = 连第 1 级都没到 ⟹ 查
`kernel_size`、槽大小、`code1` 编码。

⚠ 早期结论"`adb reboot recovery` 会让 mboot 去加载 recovery 槽"在整个流程里是**唯一没被实测
验证过的环节**（`boottest.sh reboot` 从未实跑验证）。

### 5.4 屏幕这条通道的三个旧误判（都已被推翻）

| 旧判断 | 实际 |
|---|---|
| "屏幕看不见，钩子执行了但没显示" | **屏幕通道是好的**：改 `code1` 指向 `+0x600000` 那几次整屏涂出了纯色（5 次一致） |
| "洋红底 + 竖白条纹是我们的画面" | 那是 **mboot 自己的 logo**（原厂内核加钩子也卡在同一画面） |
| "`0x2d100000` 是 mboot 写死的显存地址" | mboot 二进制里**没有**这个常量，地址是运行时算的 |

⟹ 真实结论只有一条：**镜像被进入过，屏幕通道是好的**。"死在 `primary_entry` 附近"不能从这些
证据得出来。

---

## 6. 卡住时的死因清单（"81 W、无 ping、断电 10–30 s 不恢复"）

按可能性排序（`推测`）：

1. `/data` 被硬断电写坏（内核在跑、init 挂）；
2. Android 其实起来了但 WiFi 死（"无 ping"可能是**假阴性**）；
3. 停在**原厂 recovery UI**（无 adbd、不认遥控，症状完全吻合）；
4. init 之前内核卡住；
5. 卡 mboot logo；
6. PM51 待机（**81 W 基本排除**，待机 4–11 W）。

**最强的一条过滤器**（实测）：14:1x Android 正常 → 14:4x 81 W，中间**没有任何写入操作**
⟹ `boot`/`dtb`/`misc`/`recovery`/env 的静态内容**不可能变** ⟹ 别去刷这些分区。

**`/data` 无法离线检验**：superblock 在字节 **3,920,430,080**，而 `e64.bin` 只到 67,108,864。

**`tvstate.sh` 的 `BOOT_FP`/`DTB_FP` 仍是 32 个 0**（`:36-37`），遇零只打印 `(TBD)`、
既不 PASS 也不 MISMATCH ⟹ "boot 内容不对"这条**永远无法机检**。归档给出的候选值（`推论`，
待 `tvstate.sh --record` 覆盖）：

```
md5(boot[0:16MiB]) = 6734c79f52cb6c82f3c5d490729dc6da
md5(dtb[0:32KiB])  = d47f1ef1315b9215d0b6f6972b9d9a27
```

（`boot[0:16 MiB]` 而不是整片：救援包只写前 19,745,280 B，整片 md5 会天然不一致。）

---

## 7. 观测用的零风险前置动作（每次上机都该做）

```sh
# 0) 前提：U 盘已拔、整机断电 ≥10 s
# 1) 插座上电后 10 s 内连读 3–4 次功率：
#    0–11 W ⟹ 在待机（正常）；78–82 W ⟹ 已经在跑
# 2) 红外开机（只按一次 POWER）
# 3) 每 5 s 记一次功率 + 画面，持续 3 分钟
```

红线：**只按 POWER，别试别的键**；**不要连着按**（那是硬断电，会自我强化地伤 `/data`）。
只要 adb 通了，立刻 `tvstate.sh --record` 把 boot/dtb 指纹落下来。

**零风险验证 U 盘通道**：BIN 不对时 mboot 只会忽略它、照常启动，**这一步本身不写 flash**。
所以第一张盘只放**已经和现网完全相同**的 payload（原厂镜像写回原厂内容），观察量是
"插盘上电后会不会自动重启 / 分区 md5 有没有变"。变了 = 通道成立。
