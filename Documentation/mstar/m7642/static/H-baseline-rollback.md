# 基线回退清单（2026-11-27 20:5x 核过一遍；每项都有"怎么查/期望值/怎么恢复"）

> **⚠ 跑镜像的流程已于 2026-12-01 20:0x 变更。** 现在的唯一入口是
> `tools/host/boot-file.sh <tag>`（从 userdata 的 `/boot/our.img` 启动，见 [RULES.md](../RULES.md) §1）。
> 本文里凡是"怎么把镜像弄上板"的步骤都属于**旧做法（刷 recovery 槽 + BCB）**，
> 已统一存档在 [OLD-recovery-slot.md](OLD-recovery-slot.md)；其余内容（原理、判据、历史记录）不受影响。


> 这份文件回答一个问题：**现在能不能随时把基线完整恢复？**
> 分三层：**主机侧产物**、**电视侧状态**、**env**。三层都齐才算"能回退"。
> 查询一律先跑 `tools/host/tvstate.sh`（它一次把电视侧三层都查一遍）。

## 一、主机侧：镜像与身份（**已保存**）

| 项 | 位置 | 值（实测） | 怎么查 |
|---|---|---|---|
| `bl1` 镜像 | `~/coding/m7642-build/out/m7642-bl1.img` | md5 `618c4cda4059841b2d7d122f38001193`，33,554,432 B | `preflight.sh` 会校验 |
| `bl2` 镜像 | 同目录 | `3ab444aaca0e67f966eb14d9a166bd92` | 同上 |
| `up7` 镜像 | 同目录 | `45525a459c6f005d29c49340a9a70f7a` | 同上 |
| `base1` 镜像 | 同目录 | `6df40bfcaa423a59cb28fe6f48df8ab4` | 同上 |
| 代码身份 | `kernel/linux-git` | git tag `m7642-bl1` / `m7642-bl2` / `m7642-up7`（base `m7642-7.3.5`） | `git tag \| grep m7642-` |
| 配置身份 | `probes/configs/` | `m7642-bl1.config`、`m7642-735-usb-bl2.config`、`m7642-735-up1.config`（up7） | `ls probes/configs/` |
| 一键重建 + 校验 | `tools/host/build-baseline.sh bl1\|bl2 [--check]` | 会校验 tag + config md5 再构建 | — |

**判据提醒**：镜像 md5 不是稳定身份，**行为才是**（见 BASELINES §一·补）。所以"能回退"的最终证明
永远是 `run-image.sh <tag>` 跑出文档里那几行标记，不是哈希对得上。

## 二、电视侧状态（**已保存，且现在首次全部有实测值**）

| 项 | 期望 | 怎么查 | 怎么恢复 |
|---|---|---|---|
| 分区表 | p2 `14336` / p7 `120832` / p8 `186368`、p12 `264832` | `tvstate.sh` | 不重建（动它风险极高） |
| `boot[0:16 MiB]` | md5 **`6734c79f52cb6c82f3c5d490729dc6da`**（实测 2 次，与 11-19 归档一致） | `tvstate.sh` → PASS | `dd if=backups/partitions/boot-stock-backup.bin of=by-name/boot` |
| `dtb[0:32 KiB]` | md5 **`d47f1ef1315b9215d0b6f6972b9d9a27`** | `tvstate.sh` → PASS | `dd if=backups/dtb.img of=by-name/dtb` |
| `recovery` 槽（静止） | 厂值整片 md5 **`7c2f467bbda49053951c0ce547d11a00`** | `tvstate.sh --full` | `dd if=backups/partitions/rec/recovery_full.bin of=by-name/recovery` |
| `misc`/BCB | 前 32 B 全零 | `tvstate.sh` | `tools/host/clear-bcb.sh` |
| `MBOOT`（bootloader） | md5 **`2db7eb81c0209e18a1b5d15a79bb2cf9`**（与 11-19 归档逐字节相同） | `logs/mboot-now.bin` vs `logs/mboot-archive.bin` | **不要动**；真要恢复用救援包 |

**归档完整性（已核）**：
`backups/partitions/rec/recovery_full.bin` = `7c2f467b…` ✓、`backups/partitions/boot-stock-backup.bin` = `6272b10d…` ✓、
`backups/dtb.img` = 1 MiB ✓、`backups/misc.img` = 8 MiB ✓。**厂 recovery 的整片备份是有的**（这一条以前没写清）。

## 三、env（**今天新增的归档；这是今天踩的最大坑**）

| 项 | 值 |
|---|---|
| 归档块 | `~/coding/m7642-build/backups/partitions/env-good-20261127.bin`（64 KiB，md5 `8b9c8fb53403ee286ea3029354f6f940`，CRC 自洽） |
| `recoverycmd` | `mmc erase.p misc; mmc read.p 0x45000000 recovery 0x02000000; run stagecmd; bootm 0x45000000` |
| `stagecmd` | `mmc read.p 0x30000000 boot 0x2000000` |
| 写回工具 | **只用** `tools/host/set-env-rec.sh`（它按 `by-name/MPOOL` seek 736/752 写两份并回读校验；`mboot-env.sh --fix` 走整盘、静默无效，**别用**） |
| 手工恢复 | `dd if=env-good-20261127.bin of=/dev/block/by-name/MPOOL bs=4096 seek=736 count=16 conv=notrunc`，再对 `seek=752` 重复一遍 |

**两条不许再犯的**：
1. **`recoverycmd` 里不要有 `mmc read.p 0x23000000 dtb 0x00100000`** —— 它把厂方 DTB 搬到 0x23000000，
   `early_map_kernel()` 会先吃它，于是内核拿到**厂方 bootargs**（没有 `m7642_*` 开关）⟹ `/init` 不 dump、
   不复位 ⟹ 静默挂住。**这就是 11-27 14:0x 起"所有镜像起不来"的根因**（见 `static/F-run-2026-11-27.md` §十三）。
2. **装载地址必须是 `0x45000000`** —— `0x25000000 + 32 MiB` 覆盖 mboot 自己的
   `MI_BOOTLOGO_BUF`(0x24E00000)/`MI_DISP_AUTO_DOWNLOAD`(0x25E0C000) ⟹ 面板"logo + 下半屏花屏"+ 挂死。

## 四、从零恢复的顺序（照抄即可）

```sh
cd ~/coding/m7642
tools/host/tvstate.sh            # 先看状态；不在 Android 就按 RULES §2 断电 10 s/上电/3 s/红外 POWER
tools/host/set-env-rec.sh        # 写回自愈 + 正确装载地址（救援包会冲掉它，每次都补）
tools/host/tvstate.sh            # 必须 "TV-side state matches the baseline"
tools/host/preflight.sh          # 必须 OK
tools/host/ladder-down.sh        # bl1 → up7 逐级验证文档标记，第一级失败就是结论
```

## 五、这两个坑已做成断言（20:5x 已补上）

`tools/host/tvstate.sh` 现在会对 `recoverycmd` 直接判：

| 断言 | 命中时的提示 |
|---|---|
| 含 `0x25000000` | `recoverycmd load address` MISSING → "uses 0x25000000 (clobbers mboot logo buffers) -> set-env-rec.sh" |
| 含 `mmc read.p 0x23000000 dtb` | `recoverycmd dtb read` MISMATCH → "reads the factory dtb to 0x23000000 -> steals our cmdline -> set-env-rec.sh" |

因为 `preflight.sh` 会调 `tvstate.sh`，而 `run-image.sh` / `ladder-down.sh` 开头都会调 `preflight.sh`，
所以**这两个坑从此会在刷写前就被拦住**，不会再以"镜像起不来"的假象出现。
另：`run-image.sh` 每发都把当时的 `recoverycmd` 打进日志与 `out/runs.log`。

## 六、结论

| 层 | 是否已保存 | 备注 |
|---|---|---|
| 主机侧产物（4 张基线镜像 + git tag + config） | ✅ | `preflight.sh` 每发校验 md5 |
| 电视侧静态状态（boot / dtb / recovery / misc / MBOOT） | ✅ | **归档齐全**，且 `boot`/`dtb` 指纹今天首次成为实测判据 |
| env | ✅ | 归档 `backups/partitions/env-good-20261127.bin`（md5 `8b9c8fb5…`）+ `set-env-rec.sh` 一键写回 |
| 回退流程 | ✅ | `tvstate.sh` → `set-env-rec.sh` → `preflight.sh` → `ladder-down.sh` |
| 防再犯 | ✅ | 上面两条 env 断言 + 每发记 `recoverycmd` |

**⚠ 唯一不能靠本地归档恢复的是 `MBOOT`**（bootloader）：它没被动过（md5 与 11-19 归档一致），
但**如果它被写坏，只能靠 U 盘救援包**（`backups/fix/rescue-fast.bin` 或 `rescue-envfix.bin`）。
救援包会重写 env ⟹ **救完必须再跑一次 `set-env-rec.sh`**。
