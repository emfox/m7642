# O — 介质黑匣子（instrument）与 2026-11-28 凌晨四次上机的实测账

---

## 1. 为什么要有它

硬挂没有扳机：不 panic ⟹ panic→交接的 trampoline 不跑 ⟹ DRAM 那两个页读不回来；
而 `/init` 又不一定活到 dump 那一步。2026-11-27 晚的五发 `NO RETURN` 就是这样**一份证据都没有**。

eMMC 写已在 `emmc1` 基线里验证过，所以**每一步先把记录写到介质、再做那一步**：
挂死之后断电重启（env 自愈回 Android），用 `tools/host/bb-read.sh` 读回来，
最后一条"没有后续结果"的记录就是死点。

---

## 2. 通道盘（现在一共四条）

| 通道 | 位置 | 覆盖 | 谁写 |
|---|---|---|---|
| 介质黑匣子 | eMMC `p12`（dtb）blk 504/505 + 两个环 | **硬挂、断电** | `/init` 的 `bb_log()`（用户环）、内核 `m7642-bblog.c`（内核环） |
| DRAM 信标 | `0x23081000` / `0x23082000` / `0x23090000` | panic 交接后（**Android 会清零，必须马上读**） | `m7642-logdump.c` 每秒 |
| panic 日志 | `0x230a0000` | panic 时的整段 dmesg | `CONFIG_M7642_PANIC_LOG` |
| 兜底复位 | 硬件看门狗 `0x1f006000` | `sw_reset()` 不生效时 | `/init` 的 `wdt_arm_ms()` |

外加 `/init` 的 **`run_step()` 超时包装**：每个可能不返回的调用都在子进程里跑，父进程等
20–90 s，超时就 dump + `sw_reset()` + 看门狗。**这是"一发挂死不再等于一发白烧"的关键。**

---

## 3. 介质布局（dtb = `mmcblk0p12`，1 MiB，真 DTB 只有 ~23 KiB）

| 块 | 大小 | 用途 |
|---|---|---|
| 0..47 | 24 KiB | 真 DTB（**不动**） |
| 112..119 | 4 KiB | I/O 阶梯的写目标 |
| 128..135 | 4 KiB | `m7642_emmc_wtest` scratch |
| 504 | 512 B | 用户环头：`magic "6BB4" ver boot next` |
| 505 | 512 B | 内核环头（同格式，独立计数） |
| 512..519 | 4 KiB | `m7642_emmc_rdladder` 的"最后一步"标记 |
| 520..1031 | 256 KiB | 用户环：512 条 × 512 B |
| 1032..1543 | 256 KiB | 内核环：512 条 × 512 B |

记录格式（512 B，小端）：

```
+0x00 u32 magic 0x3436374d "M764"   +0x04 u32 ver = 1
+0x08 u32 tag 1=step 2=result 3=text +0x0c u32 boot
+0x10 u32 seq                        +0x14 u32 ms
+0x18 u32 len                        +0x1c 保留
+0x20 char text[480]
```

读：

```sh
tools/host/bb-read.sh            # 拉 p12 的 blk 496..1560 + 解码两个环
tools/host/bb-read.sh --clear    # 清头（换 boot 号、清游标）
tools/host/bb-read.sh --raw FILE # 解一个已经拉下来的镜像
```

解码器会额外打印**"某条 step 之后没有 result"**，那一条就是死点。

---

## 4. 2026-11-28 凌晨的实测账（四次上机，全部记录在案）

| # | tag | 配置 | 结果 | 学到什么 |
|---|---|---|---|---|
| 1 | `bbl2` | 基线配置（**无** ext4/tmpfs） | **RAN**，+20 s 回来 | ① `m7642_fs_probe=1` 因为差一错误跑的是 stage 9；② `mount tmpfs → EINVAL`、`mount ext4 → ENODEV`（配置里没有）；③ **`/init` 0.72 s，eMMC 1.83 s**：那时打开分区全是 `ENXIO` |
| 2 | `bbf2` | fs 配置（`EXT4+TMPFS`）+ 我加的"四行 `while(1)` 有界化" | 回来（+37 s），**报告页/介质全空** | 与 3 对照：有界化能把"死"变成"能回来" |
| 3 | `bbf3` | fs 配置，**去掉**有界化，加内核 bblog | **NO RETURN**（242 s），介质空 | 见 §5 |
| 4 | `bbl3` | **基线配置** + 新 `/init`（`wait_dev`）+ 内核 bblog | **NO RETURN**（202 s），介质空 | 与 5 对照 ⟹ **是"在探测窗口里碰分区"挂的**，不是 ext4 配置 |
| 5 | `bbl4` | 基线配置，第一次介质写**推迟到 3 s**，bblog 关闭 | **RAN**（+60 s），**介质 55 条记录全在** | **仪器成立**。I/O 阶梯 15 档全过；`mount tmpfs → EINVAL`、`ext4 → ENODEV`（配置里没有） |
| 6 | `bbf5` | `--with-fs` 配置（`EXT4+TMPFS`），同样的延迟 | **RAN**（+59 s），55 条记录 | **`mount tmpfs` rc=0、`mount system ext4 ro noload` rc=0**；只剩 `build.prop` ENOENT / `userdata` EINVAL 两个错误码 |

> 两次挂死后都是"断电 10 s / 上电 / 红外 POWER"救回，`tvstate.sh` 复核 **PASS**；
> env 自愈前缀工作正常。

---

## 5. ★ 已知缺陷：仪器自己会在 ~1.9 s 把机器挂住

证据链：

* `bbl2`（**没有** `wait_dev`、**没有** bblog）→ 一切正常，只是所有打开都失败（`ENXIO`）。
* `bbl3`（基线配置，加了 `wait_dev` + bblog）→ 挂死，**介质上一条记录都没有**。
* 介质的第一条记录由 `bb_open()` 在 `fs_probe` 开头写（`/init` 0.72 s 起，等设备到 ~1.9 s）。
  **介质空 ⟹ 挂死在"第一次写介质"之前或之中**，也就是
  `wait_dev()` → `open(p12)` → `pread(头)` → `pwrite(头)` → `fsync` 这一段。
* 同一段代码在 `m7642_emmc_rdladder`（`late_initcall`，~0.9 s）里跑过很多次都没事；差别是**时刻**：
  现在落在 **mmc 探测窗口（1.83–2.6 s）之内**。

**最可能**（推测）：在卡还在 `mmc_rescan`/分区扫描时就去 `open` + 读写分区设备，
与探测线程抢同一个 `disk->open_mutex` / `host` 锁，形成互等；单核 + 轮询驱动 ⟹ 整机停。

**已验证的修法**：把第一次介质写推迟到 **3 s 之后**
（`fs_probe()` 开头 `sleep(3)`；内核 bblog 平时关掉，需要时改成
`schedule_delayed_work(..., 3*HZ)`）。**`bbl4`/`bbf5` 两发都因此正常出记录**。

**恢复办法（已验证）**：断电 10 s → 上电 → 3 s → 红外 `POWER`；`tvstate.sh` 复核。
注意 env 自愈只保证"下一次上电回 Android"，**不会**在你按住电源键之前生效。

---

## 6. 顺带修正的两处"仪器会骗人"

1. **DRAM 页会被 Android 清零**（`0x23081000` 一带在厂 DT 里不是 reserved）。
   所以"读到全零"**不能**证明我们的内核没跑过——必须**在 Android 起来之前**读，或者用介质。
   `bbl2/bbf2` 那两次"全零"就是被清零的，不是"没写"。
2. **`/init` 跑得比 eMMC 探测早**（0.72 s vs 1.83 s）。
   `emmc1` 之所以"没事"，是因为 `m7642_emmc_wtest` 自己在 `late_initcall` 里 `msleep` 等设备，
   顺手把 `/init` 一起拖到 3 s。**任何在 `/init` 里碰分区的代码都必须自己等。**

---

## 7. 剩下的活（按性价比）

1. 按 §5 推迟第一次介质写 → 拿到第一份介质记录。
2. 介质记录通了之后，重跑 `m7642_fs_probe=9`（fs 配置），读黑匣子：
   哪一档 I/O 挂住、ext4 `sb_bread` 是否过去。
3. 四行 `while(1)` 的有界化**现在不在树里**（为了做 A/B 已 revert），补丁存在
   `probes/pending/m7642-fcie-stuck-bound.patch`（`patch -p0` 应用到
   `linux-git/drivers/mmc/host/mstar-mci/eMMC_hal_v5.c`）。
   `bbf2` 那次证明它能把"死"变成"panic → 交接 → 能读回"。
   ⚠ 该补丁里复位循环用的是**独立的 `u32` 计数**——原变量的类型是 `U16`，会回绕，
   直接拿它比上限是**永远不会触发**的（第一版就写了这个错）。
4. 内核 bblog 的 `m7642_bb_log()` 已经 `EXPORT_SYMBOL_GPL`，可以给 usb/mt76 直接用
   （WiFi 那批 bulk 实验就靠它）。
