# HANDOFF — m7642 现状与下一步

> 动手前必读：**[RULES.md](RULES.md)**（唯一规则文件，§7 是血账）。
> 本文只写**结论 + 下一步命令**；过程与实测记录在各自的专项文档里，见文末索引。
> 最后更新：2026-11-28。**未完成/未测/待整理的完整清单在 [TODO.md](TODO.md)。**

## 〇、一句话

**基线 `emmc1` 可用（eMMC 读写完整）；ext4 文件级读写、4 核 SMP 均已打通；
WiFi 驱动层通了（`wlan0` + MAC），只差关联，卡在一条内核配置问题上。**

| 目标 | 状态 | 详见 |
|---|---|---|
| 1 零风险扫描 | ✅ | 11 个分区全 ext4；厂 DTB 已提取 |
| 2 长时运行 | ⬜ 未做 | 观测通道已就绪（见 §三） |
| 3 reboot | ✅ | `arch/arm64/kernel/m7642-restart.c`（AEON_SW_RESET） |
| 4 网络 / WiFi | 🟡 **驱动通、关联未通** | [static/N-wifi-miu.md](static/N-wifi-miu.md) |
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

## 二、★ WiFi 还剩什么（当前唯一开放项）

**现象**：从"基线 + 只打开 `CONFIG_NET=y`"起，内核就进不了 `/init`（8.2 MB 镜像）；
同一时段基线 `emmc1` RAN。配置 diff 仅 92 项、全是网络栈自己的。

**按顺序三发**：

1. **跑 `out/m7642-wf64.img`**（基线+`CONFIG_NET`+新的 DRAM 启动标记 `ver=9`），只判一格：

   | 报告页 `0x23081000` | 介质记录 | 结论 | 之后 |
   |---|---|---|---|
   | 有 `M764` | 无 | 内核活着、`/init` 跑了 ⟹ **eMMC 仪器通道坏了** | 修仪器，别改内核 |
   | 无 | 无 | 内核死在 `/init` 之前 | 走第 2 步 |

2. **二分**：`NET` → `+NETDEVICES` → `+PACKET,UNIX` → `+WLAN,CFG80211,MAC80211` → `+MT7663U`
   → `+INET`（要 IP 才需要）。每项只加一个，判据同上。
3. **关联**：`/init` 已会 `mount p26`（`ext4,MS_RDONLY,"noload"`，实测可挂）并执行
   `/mnt/local/tmp/wifi/wpa_supplicant`（真 2.11 静态；配置 `zzz_5G`/`zcbm2576`，`-dd` 输出接 `/dev/kmsg`）。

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
