# HANDOFF — m7642 现状与下一步

> 动手前必读：**[RULES.md](RULES.md)**（唯一规则文件，§7 是血账）。
> 本文只写**结论 + 下一步命令**；过程与实测记录在各自的专项文档里，见文末索引。
> 最后更新：2026-11-28（下午：WiFi 那节被推翻，见 §二）。**未完成/未测/待整理的完整清单在 [TODO.md](TODO.md)。**

## 〇、一句话

**基线 `emmc1` 可用（eMMC 读写完整）；ext4 文件级读写、4 核 SMP 均已打通；
WiFi 驱动层通了（`wlan0` + MAC），只差关联。但当前挡路的是另一件事：
凡是"基线 + 任何东西"的镜像都会在 `/init` 之前无声猝死（§二）。**

| 目标 | 状态 | 详见 |
|---|---|---|
| 1 零风险扫描 | ✅ | 11 个分区全 ext4；厂 DTB 已提取 |
| 2 长时运行 | ⬜ 未做 | 观测通道已就绪（见 §三） |
| 3 reboot | ✅ | `arch/arm64/kernel/m7642-restart.c`（AEON_SW_RESET） |
| 4 网络 / WiFi | 🟡 驱动通、关联未通；且**早期猝死未解**（§二） | [static/N-wifi-miu.md](static/N-wifi-miu.md) §17 |
| 5 ext4 / 根文件系统 | ✅ | [static/L-ext4-path.md](static/L-ext4-path.md) |
| — 多核（SMP） | ✅ 4 核 | [static/M-smp-psci.md](static/M-smp-psci.md) |

## 〇·补、基线 `emmc1`

| 项 | 值 |
|---|---|
| 镜像 | `out/m7642-emmc1.img` md5 `1069b170a784cc6543eceb6b94f75a64` |
| 代码 | tag `m7642-emmc1` → `1c777fb35`（分支 `m7642-usb-upstream`） |
| 配置 | `probes/configs/m7642-735-emmc.config` md5 `9c5325f8ea48e9aa7634d5d94ac9c1ab` |
| 一键校验 | `tools/host/build-baseline.sh emmc1 --check` |
| 判据 | `Run /init as init process`；`mstar: 26 partitions`；`wtest RESULT … diff=1` |

## 一、已完成的三件事（结论）

### ext4（目标 5）

`mount userdata rw` → 建文件 → 写 4 KiB → `fsync` → 读回**逐字节一致** → unlink → 卸载 → **重挂成功**。
做实验用 `linux-735-fs` 树（`mk-config.sh --with-fs`）；**基线不含 ext4**。四个曾经的"假障碍"
（stage 开关差一、没编 `EXT4_FS`、`noload`+脏日志、**没编 `CONFIG_QUOTA`**）记在 L 文 §12。

### SMP

DTS 里加 `psci` 节点 + `enable-method = "psci"`，并**去掉 bootargs 里的 `maxcpus=1`** ⟹
`PSCIv1.0 detected`、`CPU1/2/3 Booted`、4 核。厂方本就走 PSCI（`tee_mode=optee`），邮箱那套
在本机从未被 arm 过 —— 见 M 文 §5。

### WiFi 驱动层

固件（厂方 blobs 改名）下载 193 块 → `start_firmware ret=0` → 芯片初始化 → `wlan0` + MAC
`b8:ab:62:09:23:7c`。**关键修复**：`mt7615_init_work` 里的 `mt76_connac_mcu_del_wtbl_all()`
这颗固件不回，跳过它（`m7642_skip_del_wtbl`，默认开）。见 N 文 §13–14。

## 二、★ 当前唯一开放项：镜像在 `/init` 之前**无声猝死**（不是 WiFi 问题）

**现象**（2026-11-28 下午实测，见 [static/N-wifi-miu.md](static/N-wifi-miu.md) §17）：
基线与"基线 + 任何东西"的镜像行为完全不同 ——

| 镜像 | 配置 | 结果 |
|---|---|---|
| `bbl6` ×2 | 基线 | **完整跑通**（内核侧 20 条记录 + `/init` boot 56 全步骤） |
| `net1`/`net1s`/`net1i` | 基线 + `CONFIG_NET` | 0.15–2.1 s 猝死 |
| `base2`/`base2i`/`base3` | 基线 + EXT4 全配方 | 0.14–2.4 s 猝死 |
| `base4` | 同上，**全新空树完整编译** | NO RETURN 215 s |
| `x4a` | **只加 `CONFIG_EXT4_FS`**（6 项） | NO RETURN 211 s |

**已排除的**：
* 不是某个配置项 —— 两个坏配置与基线的 diff 分别是 75 项 / 24 项，**交集为空**；
* 不是投送（整槽 md5 校验通过）、不是"树脏"（`base4` 全新建树照样死）；
* **光把 ext4 编进来（`x4a`，6 项）就会死**，而基线配置 2/2 跑通；
* 不是 bootargs（`base3` 换回 08:22 之前的参数照样死）；
* 不是 panic 路径（`0x230a0000` 从未写入；**全程无 panic/BUG/oops**）。

**现在的仪器（都实测过，别再重建）**：
| 通道 | 开关 | 判读 |
|---|---|---|
| 内核侧黑匣子（**不依赖 `/init`**） | `m7642_bblog=5000`（默认已开） | `bb-read.sh` 的 `kernel header: boot=N` 变了才算这一发到了 `late_initcall` |
| DRAM 信标 | `m7642_beacon_ms=200`（默认已开） | 报告页 `ver=4` + 日志页；200 ms 一次，死点收窄到 200 ms |
| `/init` 黑匣子 | 自动 | `userspace header: boot=N` |
| 硬挂兜底 | `m7642_wdg=60` | 60 s 无用户态就 panic 交接（**真·总线硬挂时它不咬**，只能断电） |

**下一发（按顺序）**：
1. **体积/边界对照**：基线配置 + 只加体积、不加 initcall（例如 `__initconst` 大表），
   Image 做到 ≈7.8 MB。死 ⟹ 装载边界问题（查 `0x1400000` 装载区与 DTS 保留区）；活 ⟹ 体积排除。
2. 用**判定法**做二分：候选镜像一律
   `maxcpus=1 initcall_debug m7642_beacon_ms=200 m7642_bblog=5000`。
   1 核把它变成"复位可救 + DRAM 日志保留"，`last calling X` 无配对 `returned X` 即凶手。
3. 顺序按"碰硬件的程度"：`dma_atomic_pool_init` → `ramoops` → `irq_sysfs` →
   **eMMC 分区扫描** → 才是网络栈。

**不要再做**：`CONFIG_NET` 逐项二分（前提已被证伪）、靠 DRAM 页判"内核有没有跑"
（硬挂必被断电清掉）、把 `wf62/63/64` 再跑一遍（它们连早期标记都不带）。


## 三、观测通道（四条，够用）

| 通道 | 用途 | 怎么用 |
|---|---|---|
| **介质黑匣子** | 硬挂后仍能读回"走到哪一步" | `/init` 逐步写 `p12`；`tools/host/bb-read.sh` 解码，直接指出"哪一步没有结果" |
| **DRAM 启动标记** | 区分"没进 `/init`"与"介质写失败" | `/init` 第一件事写报告页 `M764`/`ver=9` |
| **`give_up()`** | 可疑调用超时后自动 dump+复位 | 见 `probes/initramfs-init.c` |
| **硬件看门狗** | 最后的兜底复位 | bootargs `m7642_wdg=60` |

## 四、构建树怎么选

| 树 | 用途 |
|---|---|
| `kernel/linux-735-base` | **基线**（`emmc1`）；`mk-config.sh --check` 必须过 |
| `kernel/linux-735-fs` | 文件系统实验（`mk-config.sh --with-fs`） |
| `kernel/linux-735-wifi2` | **WiFi 用这棵**（`mk-config.sh --with-wifi` = 基线 + 网络/无线链） |
| `kernel/linux-735-wifi` | 旧 wifi 树，已不可靠，弃用 |

## 五、工件

| 工具 | 用途 |
|---|---|
| `tools/host/preflight.sh` | 总闸；FAIL 不许刷 |
| `tools/host/tvstate.sh` | 分区指纹 / BCB / env（含两条安全断言） |
| `tools/host/run-image.sh` | 唯一上机循环（三重验证重启） |
| `tools/host/build-baseline.sh` / `mk-config.sh` / `build-image.sh` | 基线校验 / 生成配置 / 构建镜像 |
| `tools/host/bb-read.sh` | 读介质黑匣子（`--clear` 会重置 boot 号，**读之前别用**） |
| `tools/host/build-wpa.sh` | 交叉编译 libnl 3.9 + hostap 2.11（静态，供 `/data` 用） |
| `tools/host/set-env-rec.sh` | **唯一**该用的 env 写入工具 |
| `tools/host/ladder-down.sh` / `clear-bcb.sh` / `check-medium.sh` / `tvpower.sh` / `tvsh.sh` | 回退 / 清 BCB / 判写落盘 / 红外 / 单条 adb |

内核侧仪器：`arch/arm64/kernel/m7642-emmc-wtest.c`（写自测 + 读尺寸阶梯）、
`m7642-bblog.c`（内核侧介质日志）、`m7642-logdump.c`（DRAM 信标）、
`block/partitions/mstar.c`（分区解析器）。

## 六、设备恢复速查

1. `tools/host/tvstate.sh` 看状态；不在 Android → 断电 10 s / 上电 / 等 40 s，
   起不来再红外 `POWER`（`tvpower.sh on`；插座用 `action --siid 2 --aiid 1` 切换）。
2. 仍不行 → 插 U 盘 + **按住机身电源键**再插电 10–15 s；只想救 env 用 `rescue-envfix.bin`。
3. 救完 `clear-bcb.sh` + `set-env-rec.sh` + `tvstate.sh` 复核。
4. 每发之前 `preflight.sh`；结束确认 BCB 已清。

## 七、文档索引（过程与实测都在这里）

* [RULES.md](RULES.md) — 规则 + §7 血账
* [BASELINES.md](BASELINES.md) — 台阶与镜像表
* [emmc.md](emmc.md) — eMMC 移植全过程
* [CHANNEL.md](CHANNEL.md) — 复位与跨复位存活的页
* [static/L-ext4-path.md](static/L-ext4-path.md) — ext4 为什么曾经"挂死"
* [static/M-smp-psci.md](static/M-smp-psci.md) — 副核走 PSCI
* [static/N-wifi-miu.md](static/N-wifi-miu.md) — WiFi 逐发记录（最长的一份）
* [static/O-instrument.md](static/O-instrument.md) — 介质黑匣子与实测账
* [USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md)、[usb.md](usb.md)、[smp.md](smp.md)、[vendor-wdt-xiu.md](vendor-wdt-xiu.md) — 专项历史
