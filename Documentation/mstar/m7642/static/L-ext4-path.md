# L — ext4/`mount()` 到底卡在哪：三处被推翻的结论 + 一件新仪器

2026-11-28 凌晨。本文**修正** `emmc.md` 末节与 [HANDOFF.md](../HANDOFF.md) §〇.❌1 的结论。
所有"实测"都标了出处；没有出处的都是**推测**。

---

## 0. 一句话

`emmc.md` 说"连 `tmpfs` 都挂 ⟹ 不是 ext4、是 `mount()` 这条路"——**这条结论不成立**：
那一发实验的 `m7642_fs_probe=1` 因为一个**差一错误**根本没有按 stage 1 跑，实际跑的是全部 9 档；
同时镜像里的内核**没有 `CONFIG_TMPFS`**，也**没有 `CONFIG_EXT4_FS`**（`emmc1` 基线两者都没有），
而 `/init` 在 **0.72 s** 就执行，eMMC **1.83 s** 才探测完 —— 那一批实验里所有 `mount()` 都是对着
**不存在的设备**失败的，**不可能挂**。

真正要查的"1024 B `sb_bread`"这条线，静态分析给出的是**另一批**嫌疑点：
不是尺寸，而是**厂方从未编译过的那三分之一分支**，以及**四行没有出口的 `while(1)`**。

---

## 1. 三个被推翻的结论（都有证据）

### 1.1 "stage 1 只挂 tmpfs，所以不是 ext4" —— 差一错误

`probes/initramfs-init.c` 里解析 stage 的代码原来是：

```c
p = strstr(b, "m7642_fs_probe=");
if (p && p[16] >= '1' && p[16] <= '6') n = p[16] - '0';   /* 旧 */
```

`"m7642_fs_probe="` 是 **15** 个字符（下标 0..14），数字在下标 **15**。`p[16]` 取到的是数字后面那个
字节（空格或 `\0`），永远不在 `'1'..'6'` 里 ⟹ `n` 一直是默认值 **9**（全部档）。

**验证**：从归档镜像里把内建 DTB 的 `bootargs` 抠出来（`strings m7642-fs5.img | grep 'console=tty0'`）：

```
fs5   : ... m7642_fs_probe=1 ...
fs3   : ... m7642_fs_probe=1 ...
fs2_1 : ... m7642_fs_probe=1 ...
```

五发全是 `=1`。`=1` 的语义是"只做 tmpfs 对照"，而实际每一发都跑满了 9 档
（tmpfs → ext4 ro → ext4 rw → create/write/fsync/read/unlink）。所以：

* "stage 1 就挂" ⟹ **不成立**，那一发没有停在 stage 1；
* 于是"tmpfs 也挂 ⟹ 不是 ext4"这条**推理链整个断掉**。

### 1.2 那批镜像里的内核没有 tmpfs / ext4

| 证据 | 结论 |
|---|---|
| `probes/configs/m7642-735-emmc.config:1939` `# CONFIG_TMPFS is not set`、`:1887` `# CONFIG_EXT4_FS is not set` | `emmc1` 基线两个都没有 |
| `tools/host/mk-config.sh --with-ext4` 只 `--enable EXT4_FS`，**不碰 TMPFS** | 那批实验的 tmpfs 对照是**无效对照** |
| `strings m7642-fs5.img \| grep -c 'EXT4-fs (device'` = 1，`m7642-emmc1.img` = 0 | fs3/4/5 有 ext4，基线没有 |
| `# CONFIG_MODULES is not set` 但 `CONFIG_SHMEM=y` | shmem **总**注册 `"tmpfs"`（`mm/shmem.c:5308-5317`，`CONFIG_TMPFS` 只决定**选项**），所以"mount tmpfs"在没开 TMPFS 时返回 `-EINVAL` 而不是"没有这个文件系统" |

**2026-11-28 00:27 的实跑（`bbl2`，基线配置）证实**：`CONTROL mount tmpfs -> -1 errno=22 (EINVAL)`、
`mount system(ro) -> -1 errno=19 (ENODEV)`。**两个都是立即返回，没有任何一个挂住。**

### 1.3 `/init` 比 eMMC 探测早 1 秒（这条最要命）

| 镜像 | `Run /init as init process` | `mmc0: new high speed MMC card` |
|---|---|---|
| `emmc1`（带 `m7642_emmc_wtest`） | 3.055 s | 1.83 s |
| `bbl2`（不带 wtest） | **0.725 s** | **1.830 s** |

`m7642_emmc_wtest` 自己在 `late_initcall` 里 `msleep(200)` 重试**等设备**，所以它把 `/init` 一起拖到 3 s，
"顺便"把时序修正了。**去掉它以后 `/init` 在 eMMC 之前跑**，于是：

```
[0.824] ladder: opening /dev/mmcblk0p22 and /dev/mmcblk0p12
[0.840] ladder: open r=-1(wr=6) w=-1(wr=6)        <- ENXIO，设备还不存在
```

⟹ **任何在 `/init` 里直接 open 分区节点的实验，都必须先等设备出现**（`wait_dev()`，最多 20 s）。

---

## 2. 当时那五发到底为什么会"NO RETURN"——**仍未查明**

按 §1 的三条，`mount()` 全是快速失败，`/init` 应该在 ~7 s 走完 dump + AEON reset。它没有回来。
可能性（**都是推测**，按代价排序）：

1. `sw_reset()` 没生效，而当时**没有任何兜底**（没有 `m7642_wdg`、没有硬件看门狗）⟹ 静默停住。
   现在 `/init` 在 reset 失败后会 `wdt_arm_ms(15000)`（硬件看门狗，不依赖 CPU 配合）。
2. `mknod()`/`mkdir()` 那一小段里撞到别的东西（`fs_probe` 是 `/init` 里唯一做这两件事的地方）。
3. 那几发里某处真的挂死，但**没有任何记录**（既没有 DRAM dump，也没有介质记录）。

**教训（已记进 RULES.md §7）**：仪器必须先证明自己能出数据，再拿它回答问题；
"NO RETURN" 本身**不是**任何结论的证据。

---

## 3. 现在的仪器：三通道 + 一个兜底

| 通道 | 位置 | 覆盖什么 | 谁写 |
|---|---|---|---|
| **介质黑匣子** | eMMC `p12`（dtb）blk 504/520..1031 | **硬挂、断电**（页缓存也 bypass：每条记录 `fsync`） | `/init` 的 `bb_log()` |
| DRAM 信标 | `0x23081000`/`0x23082000`/`0x23090000` | panic 交接后、AEON reset 后 | 内核 `m7642-logdump.c` 每秒 |
| panic 日志 | `0x230a0000` | panic 时的整段 dmesg | `CONFIG_M7642_PANIC_LOG` |
| **兜底** | 硬件看门狗 `0x1f006000` | `sw_reset()` 不生效时保证复位 | `wdt_arm_ms()` |

外加 `/init` 里的 **`run_step()` 超时包装**：每个可能不返回的系统调用都在**子进程**里跑，
父进程等 20–90 s；超时就写 DRAM + `sw_reset()` + 看门狗。
**⟹ 一发挂死不再是一发白烧：父进程一定把日志留下来并自己复位。**

介质记录格式与读法见 [O-instrument.md](O-instrument.md)（`tools/host/bb-read.sh`）。

---

## 4. 介质黑匣子的 I/O 形状：只用**已验证**的

`emmc1` 基线验证过的是 **4 KiB、4 KiB 对齐**的写 + `fsync` + 读回。
黑匣子每步写的是 **512 B**（单块）——这一形状在 2026-11-27 23:32 的 `m7642_emmc_rdladder`
里已经被反复验证过（8 档 × 每档两笔 512 B 写 + `fsync`，事后由厂内核读回，标记 `ok=1`），
所以它不是"未验证的形状"。**但**它**确实**引入了 CMD24 + CMD6(`FLUSH_CACHE`)，
这两样在 `emmc1` 那次验证里也出现过（wtest 的 4 KiB 写 + fsync）。
⟹ 结论：黑匣子没有引入新的 I/O 形状；不过它把 I/O 次数从 2 次变成 ~40 次，
**在驱动本身有 bug 的时候，它也会把"撞到 bug"的概率放大**。判读时要记住这一点。

---

## 5. 1024 B 读：静态分析说了什么（推翻 HANDOFF §2.1 的猜测）

| HANDOFF 原猜测 | 静态事实 |
|---|---|
| "`JOB_BL_CNT = dmalen>>9` 在 1024 B 时算成几块，可能算错" | 算成 **2**，与 `BLK_SIZE=512`、`MIU_DMA_LEN=1024` **自洽**；4 KiB 是 8，512 B 是 1，语义一样 |
| "轮询等待很可能没有超时 ⟹ 死等" | **有超时**：`eMMC_FCIE_WaitEvents` 10 s / 1 s（`eMMC_hal_v5.c:99-134`） |
| "buffer_head 与页缓存两条路在驱动里是否落到不同分支" | **不落**。读路径没有 `if (dmalen…)`、没有对齐检查、没有 PIO 回退；两者只有块数不同 |

**真正的差异不在尺寸，在编译开关**（下文 §6）。

---

## 6. 厂方 HAL 与我们：三个开关换掉了整条数据通路

`eMMC_hal_v5.c` 与厂方**逐字节一致**；真正的分野在 `eMMC_linux.h`：

| 开关 | 厂方 4.9 生产 | 我们（`linux-git`） | 后果 |
|---|---|---|---|
| `ENABLE_FCIE_ADMA` | **1** | **0** | 读/写走 `#else` 分支（线性 MIU DMA），而**厂方从未编译过这段** |
| `ENABLE_eMMC_INTERRUPT_MODE` | **1** | **0** | 中断 + 工作队列 → 纯轮询自旋 |
| `ENABLE_EMMC_ASYNC_IO` | **1** | **0** | 同上 |

**厂方现场寄存器的指纹**（`probes/fcie/regs-reference.txt`，厂内核空闲时读的）：
`03=9680`、`05=0010`、`08=0001` ⟹ `MIU_DMA_ADDR=0x9680`、`MIU_DMA_LEN=0x10`（**一个 16 B 描述符**）、
`JOB_BL_CNT=1`（**一个 job**）。而我们的线性路径写的是 `JOB_BL_CNT=块数`、`DMA_LEN=字节数`。
**同一颗控制器，我们跑的是它的另一套状态机。**

> 这一条不改"1024 B 会不会挂"，但它把"厂方能挂载、我们不能"的第一顺位嫌疑
> 从"尺寸/对齐"搬到了"**搬运模式**"。

---

## 7. 会永远转圈的只有四行（且都不会 panic）

| # | 位置 | 形式 | 等什么 | 超时 |
|---|---|---|---|---|
| 1 | `eMMC_hal_v5.c:715` `eMMC_FCIE_ClearEvents` | `while(1)` | `MIE_EVENT` 读回为 0 | **无** |
| 2 | `eMMC_hal_v5.c:731` `eMMC_FCIE_ClearEvents_Reg0` | `while(1)` | 同上（且**不** W1C `SD_STATUS`） | **无** |
| 3 | `eMMC_hal_v5.c:546` `eMMC_FCIE_Reset` 断言段 | `while(1)` | `FCIE_RST` 状态位 | **无**（计数器只打印） |
| 4 | `eMMC_hal_v5.c:559` `eMMC_FCIE_Reset` 释放段 | `while(1)` | 同上 | **无** |

而**所有有界超时的最终出口都是 `panic()`**（`eMMC_hal_v5.c:286-300` → `eMMC_linux.h:557-558`）：

```
⟹ "没 panic" 是一条硬约束：机器不是死在"超时放弃"，而是死在这四行里。
```

**已做**：这四行现在都有计数上限，超限时打印 `event/status/ctrl/mode/blk_cnt/blk_size/dma_len/dma_addr`
并 `panic()`。panic 入口已打补丁交给厂内核，`CONFIG_M7642_PANIC_LOG` 会先把整段 dmesg 写到
`0x230a0000`。**⟹ 下一次挂死会带现场回来，而不是静默停住。**

值得注意但不该先动的两处（**推测**，见 §8 的判别器）：

* `mstar_mci_v5.c:1657`：我们把厂方的 `eMMC_FCIE_ClearEvents()`（会 W1C `SD_STATUS` 的
  粘滞错误位）换成了 `ClearEvents_Reg0()`（不清）。代码上方那段注释描述的是**这个改动的危险**，
  而代码做的正是危险的那件事 —— 注释与代码自相矛盾。
* `mstar_mci_v5.c:1699-1700`：只有 opcode==18 时给 `SD_MODE` 置 **bit7 `BIT_SD_DMA_R_CLK_STOP`**；
  厂方的 ADMA 读路径根本不写 `SD_MODE`。这是移植独有的位。

---

## 8. 下一步（按性价比，全部先静态/离线）

1. **`bbf2` 一发**（已就位）：`m7642_fs_probe=9` + 介质黑匣子 + 超时包装 + 四行有界化 + `EXT4_FS/TMPFS`。
   它会回答：I/O 阶梯的哪一档（如果有）过不去；ext4 `sb_bread` 之后能不能挂上。
2. 若这四行里哪一行咬住 ⟹ 直接拿到 `event/status` 数值 ⟹ 按 §7 的两个候选改（各一行）。
3. 若挂点是 `sb_bread` 本身（阶梯第 2 档）⟹ 把 `ENABLE_FCIE_ADMA` 改回厂方的 **1**
   （`CONFIG_M7642_ADMA_DEBUG` 已在 Kconfig 里）——这是"回到厂方生产配置"，不是新发明。
4. 顺带修（确定是缺口，与挂死无关）：读路径 `JOB_BL_CNT = dmalen>>9` 没有厂方的
   `if (dmalen >= 0x200)` 保护（写路径已经补了）；`dmalen<512` 时 `JOB_BL_CNT=0`
   会让控制器"零块完成、不报错"。
5. 清理请求路径上的调试残留：`mstar_mci_v5.c:2175-2182` 每次 CMD6 都 `dump_stack()`
   + 每条请求一行 `MMCDBG`（现在 dmesg 里 40% 是它）。

---

## 9. 证据分级

| 结论 | 档位 |
|---|---|
| `p[16]` 差一错误、那五发实际跑 stage 9 | **实测**（源码 + 归档镜像里的 bootargs） |
| 基线/那批镜像的 TMPFS、EXT4 配置状态 | **实测**（`.config`、镜像字符串、`bbl2` 的 errno 22/19） |
| `/init` 0.72 s vs eMMC 1.83 s | **实测**（两次 dmesg） |
| 五发 NO RETURN 的第一因 | **未查明**（列了三种可能） |
| 1024 B 读"自洽、无特殊分支" | **有对照的推论**（源码 + 已实测的 512 B/4 KiB 请求） |
| ADMA→线性 是"厂方没跑过的配置" | **有对照的推论**（厂方寄存器指纹 `05=0010/08=0001`） |
| 四行 `while(1)` 是唯一的无界挂点 | **有对照的推论**（穷举 + "没 panic"这一硬约束） |
| `ClearEvents_Reg0` / `CLK_STOP` 是触发点 | **推测** |

---

## 10. ★ 2026-11-28 01:0x 实测：**ext4 挂得上**

仪器修好（第一次介质写推迟到 3 s，见 [O-instrument.md](O-instrument.md) §5）之后，
用 `--with-fs` 配置（基线 + `EXT4_FS` + `TMPFS`）跑了一发（tag `bbf5`），介质黑匣子记录：

| 步骤 | 结果 |
|---|---|
| I/O 阶梯 15 档（512 B / 1024 B@1024 / 1024 B 非对齐缓冲 / 2048 / 4096@1024 / 8192 / 64 KiB 读；512/1024/4096/8192 写） | **全过**（`ok`，耗时 ~0.26 s/档） |
| `read 1024 @1024`（ext4 超级块） | `ok -> 1024`，**magic `53ef`** |
| `mount tmpfs`（对照） | **`rc=0`**，并在其上建文件写 5 B 成功 |
| `mount p22(system) ext4 ro noload` | **`rc=0` —— 挂上了** |
| `open /mnt/build.prop` | `rc=-1 errno=2 (ENOENT)` ← 待查 |
| `umount` | `rc=0` |
| `mount p26(userdata) ext4 rw` | `rc=-1 errno=22 (EINVAL)` ← 待查 |

同一发在基线配置（无 ext4/tmpfs）下是：`mount tmpfs → EINVAL`、`mount ext4 → ENODEV`（tag `bbl4`）。
两发都**正常返回**（没有硬挂）。

⟹ **"文件系统层没通"这件事不存在**。块设备路径、buffer_head、1024 B 读、ext4 超级块解析、
`mount()` 本身，全部工作。目标 5 剩下的只是两个**具体错误码**。

### 剩下的两个 EINVAL/ENOENT（下一发就能定）

* `build.prop` 的 `ENOENT`：Android 上 `/system/build.prop` 确实在分区根（实测 `ls /system`）。
  所以要么是 `noload` + 脏 journal 让目录项还没落盘，要么是那次挂载的根不是我以为的那个
  （下一发在挂载后 `readdir` 打前几个名字即可）。
* userdata 的 `EINVAL`：**它是 ext4**（实测超级块 `53 ef`，与 system 相同）。
  与 system 的唯一区别是 **没加 `noload`** ⟹ 只可能是 journal 相关
  （我们的机器都是硬断电，`s_state` 不干净）。下一发：`mount rw + noload` 与 `mount ro` 各一次，
  把"journal 回放"和"rw 本身"分开。
