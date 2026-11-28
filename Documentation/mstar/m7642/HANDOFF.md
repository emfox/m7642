# HANDOFF — m7642 现状与下一步

> 动手前必读：**[RULES.md](RULES.md)**（唯一规则文件，§7 是血账）。
> 本文只写**结论 + 下一步命令**；过程与实测记录在各自的专项文档里，见文末索引。
> 最后更新：2026-11-29（凌晨：**有线网 ping 通**，基线 `net75`（两跑一致、RX 纯中断），见 §〇·补二）。**未完成/未测/待整理的完整清单在 [TODO.md](TODO.md)。**

## 〇、一句话

**合并基线 `base5` 已成立：eMMC + ext4（rw 挂载/写/fsync/读回一致/重挂）+ 4 核 SMP 同时在跑，
两次验证一致（§二）。** 那个"基线 + 任何东西就无声猝死"的绊脚石是 hand-over stub 踩坏
initramfs 造成的，已修好。WiFi 驱动层通（`wlan0` + MAC），只差关联。
**有线网（RJ45）已通**：`192.168.10.61/24` 与网关/构建机互相 ping 通，基线 `net75`（§〇·补二）。

| 目标 | 状态 | 详见 |
|---|---|---|
| 1 零风险扫描 | ✅ | 11 个分区全 ext4；厂 DTB 已提取 |
| 2 长时运行 | ⬜ 未做 | 观测通道已就绪（见 §三） |
| 3 reboot | ✅ | `arch/arm64/kernel/m7642-restart.c`（AEON_SW_RESET） |
| 4 网络 | ✅ **有线（RJ45）ping 通**：`192.168.10.61/24` ↔ 网关/主机 ICMP 回应（N 文 §43）；WiFi 暂停在认证阶段 | [static/N-wifi-miu.md](static/N-wifi-miu.md) §43 |
| 5 ext4 / 根文件系统 | ✅ **已并入合并基线 base5** | [static/L-ext4-path.md](static/L-ext4-path.md) |
| — 多核（SMP） | ✅ 4 核 | [static/M-smp-psci.md](static/M-smp-psci.md) |

> 上游化路线已决定：**走 `macb` glue（B）**，判据与三步验证见 [UPSTREAM.md](UPSTREAM.md)。

## 〇·补二、基线 `net75`（有线以太网，RX 纯中断）

| 项 | 值 |
|---|---|
| 镜像 | `out/m7642-net75.img` md5 `f70e7de5…`（通过时构建；重建 md5 会变，见 BASELINES 注） |
| 代码 | 树 `kernel/linux-735-net`，源 `kernel/linux-git` @ `a21497948`（分支 `m7642-usb-upstream`） |
| 配置 | `tools/host/mk-config.sh --with-net`（`.config` md5 `8e89616bf683e87662c73bc93f1bb196`） |
| 判据 | 介质里 `ping: reply N bytes, icmp type 0`（网关与主机各一）+ `stats[…]: rx_b` 增长 |
| 状态 | ✅ 2 跑通过（boot 177/178，均正常返回） |
| 复现 | `build-image.sh linux-735-net net75` → `preflight.sh` → `run-image.sh net75` → `bb-read.sh` |
| 未包含 | ethtool 速率/双工、DHCP、与 `--with-wifi` 的联合 profile |
| 细节 | [static/N-wifi-miu.md](static/N-wifi-miu.md) §36–§43 |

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

### WiFi（2026-11-28 晚，最新状态见 N 文 §28–§35）

**做到的**：固件下载 → 芯片初始化 → **`ip link set wlan0 up` 成功**（首例）→
nl80211 初始化 → **扫描 39 ms 拿到 5–11 个 BSS** → 选中 AP → 组 RSN/WPA IE 与 PSK →
**数据帧（probe）发送与完成都正常**（`tx submit ret 0` / `tx done status 0`）。

**没做到的**：认证帧。wpa 发出 `NL80211_CMD_AUTHENTICATE` 后，**扫描后的第一次
`CHANNEL_SWITCH` 就没人应答**（20 s 后才浮现超时），随后 **MCU 的 bulk OUT 端点全线 -110**，
而**同一时刻数据端点仍然健康** ⟹ 是"单端点被毒住"（§11.6 的模式），不是芯片死了。

**下一步（二选一，都写在 N 文 §35.3）**：
1. `-ETIMEDOUT` 后 `usb_reset_endpoint()`（或整设备 `usb_reset_device()`）把端点拉回来；
2. 减少切频道次数（避免扫描风暴）。

⚠ 仪器教训（都已改）：wpa 的日志**必须**用 `-f <file>`（这个构建默认发 syslog，initramfs 没有 `/dev/log`）；
逐条写介质（每条一次 fsync）会把机器拖挂，wpa 日志只留尾部 40 行；
窗口内每 10 s 只落 ring 尾部 6 KB（`t:` 前缀）。

### WiFi 驱动层

固件（厂方 blobs 改名）下载 193 块 → `start_firmware ret=0` → 芯片初始化 → `wlan0` + MAC
`b8:ab:62:09:23:7c`。**关键修复**：`mt7615_init_work` 里的 `mt76_connac_mcu_del_wtbl_all()`
这颗固件不回，跳过它（`m7642_skip_del_wtbl`，默认开）。见 N 文 §13–14。

## 二、★ 已解决的"早期无声猝死"（2026-11-28 下午）

**根因**：`probes/handoff/build-postmmu.sh` 给 hand-over stub 的保存区用**写死的镜像 VA**
（`0xffffffc08061a000` / `0xffffffc080601000`，原意是 `.bss`）。内核长到一定程度后它们落进
**`.init.data`＝内置 initramfs 中间**，stub 在开机第一个检查点写入 24 字节保存记录
（`"M764" "SAEV"`，实测 VA `0xffffffc08061a610` / PA `0x208b9f96`）⟹ gzip 存档被改
⟹ `unpack_to_rootfs()` 返回 `junk within compressed archive` ⟹ async work 里
`panic_show_mem()` panic，交接不成立 ⟹ **/init 从未运行**，介质/DRAM/boot 计数全都不动。

**为什么看着像"配置问题"**：只跟**镜像大小**有关 —— 基线镜像不受影响，"基线＋任何子系统"都被推过那个地址。

**修法**：`arch/arm64/kernel/m7642-handover.c` 提供 `.bss` 里的真符号，`build-postmmu.sh`
从 System.map 解析并**硬断言**（存在、`b/B`、在镜像内、不压 initramfs，缺一拒绝构建）。
详见 [static/N-wifi-miu.md](static/N-wifi-miu.md) §19。

**新的合并基线 `base5`（eMMC + ext4 + 4 核）实测 2/2**：
`SMP: Total of 4 processors activated`；ext4 `sb magic 53ef`、rw 挂载 / 写 4096 B / fsync /
读回 `diff=0` / unlink / 重挂全部 rc=0；内核黑匣子与 `/init` 黑匣子都逐发 +1。
镜像 `out/m7642-base5.img`（md5 `5f23c31bde75601bc83ddf49ed40ea91`），
配置 `mk-config.sh --with-fs`（md5 `65369358`）。

⚠ 这套参数的镜像**不要**再把 `maxcpus=1` 加回去验证"是不是 SMP"——16.x 那一整轮已经证过：
1 核也死，问题不在核数。

⚠ 树里的 `bootargs` 当前是 **WiFi 实验版**（`m7642_init_sleep_ms=5000` + `m7642_xiu/wdg`，
见 [static/N-wifi-miu.md](static/N-wifi-miu.md) §25.3）；`base5` 基线版是
`m7642_init_sleep_ms=6000 m7642_fs_probe=9`（本节上表的镜像用的就是它）。

**原则（2026-11-28 定）**：行为**尽量跟厂商一致**，除非厂商实现被证明有 bug。
每个"我们和厂商不一样"的点都要么有 A/B 结论、要么有 bug 证据，否则一律改回厂商行为。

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
