# ★ 基线：2.4 GHz 数据面打通（2026-12-03，已验证）

**这是本项目第一个"WiFi 真的能用"的基线。以后任何实验之前，先能回到这里。**

## 内核代码

| 内容 | 标识 |
|---|---|
| 内核提交（含 DMASHDL/RX 聚合修复）| `79fec383d`，git tag **`m7642-24g-working`** |
| 追加"WTBL 速率写保持关闭" | `9305f5349`，git tag **`m7642-24g-working-v2`** |
| 5G 尝试（**未打通**，仅供参考）| 分支 **`5g-attempts`**（`b961b2c03`；2026-12-05 改名为 `m7642-dev`）|

## 模块 md5（必须是这三个组合）

```
mt7615-common.ko             4e8d73b801c1
mt7663-usb-sdio-common.ko    eee60bb203b4
mt76-usb.ko                  2582f380bd0a
```

## 驱动默认参数（全部是默认值，无需手动设置）

```
dmas_vendor=1        ← 关键：DMASHDL Q_MAP/REFILL/PKT_MAX_SIZE + RX_AGG_PKT_LMT 用厂方值
force_ep_idx=5       ← 数据帧走 out_ep[5] = endpoint 9（ep6 上永不完成）
no_wtbl_key=1        ← 不做 WTBL 寄存器访问（USB 上必超时）
no_wtbl_rates=1      ← 不写 WTBL 速率（会卡死；代价是 TX 停在 MCS0）
skip_wtbl_poll=1
flat_sta_rec=1       ← 发厂方 136 字节站点记录（早发关，不等应答）
wmm_parms=1
feature_to_fw=0      ← 0x70 关联后会卡
vendor_bss=0         ← 0x11 有害
no_calib=0  hold_5g=0   ← 保持默认关（开了会破坏 2.4G）
hdr_fmt=-1
```

## 复现步骤

```bash
tools/host/boot-file.sh wifi241          # 或任何含上述模块的镜像
mount -t debugfs none /sys/kernel/debug
ip link set wlan0 up
ip addr flush dev wlan0 && ip addr add 192.168.10.250/24 dev wlan0
ip route replace 192.168.10.1/32 dev wlan0 src 192.168.10.250
wpa_supplicant -B -i wlan0 -c /root/wpa43.conf -Dnl80211
# 等 "Key negotiation"
ip neigh del 192.168.10.1 dev wlan0   # 让真 ARP 跑一遍
ping -I wlan0 -c10 192.168.10.1
```

## 验证过的结果（2026-12-03 18:4x）

```
ping 网关 192.168.10.1   → 15/20 ~ 17/20 收到，RTT 2.6~107 ms
ping 远端 192.168.10.100 → 3/5 ~ 4/5 收到
TCP 192.168.10.100:3080  → TCP-OK
RX: 149496 字节 / 685 包；TX: 9042 字节 / 81 包
m7642_txstat: submit 87 done 87   （零滞留）
ARP: 8e:d6:73:67:09:50 REACHABLE
```

## ★ 必须注意：MAC 地址（2026-12-03 查明的"时好时坏"根源）

我们的网卡默认 MAC 是 **`b8:ab:62:09:23:7c`，也就是这台电视自己的 WiFi MAC**。
AP 里若还留着电视 Android 的会话，会把新关联当成重复设备**直接拒绝**
（`CTRL-EVENT-AUTH-REJECT … status_code=1`），表现为"关联失败"或"关联成功但 ping 不通"。

**所以：每次验证都用随机 MAC**（wpa_supplicant 的 `mac_addr=1`），
或 `ip link set wlan0 address 02:xx:…` 改成不同 MAC。

```
network={
    ssid="zzz"
    psk="…"
    mac_addr=1        ← 关键
}
```

用原 MAC 时是否成功，取决于 AP 里有没有残留会话 —— 这是**环境**问题，不是驱动问题。

## 注意

- **一台 AP 一次关联**：同一 boot 内二次关联不稳，实验前冷启动。
- 绑定 AP 时要用当时的 BSSID；换了信道/BSSID 后静态 ARP 会失效（表现为 ping 不通但 ARP 能解析）。
- 若 ping 不通但 `ip neigh` 能 REACHABLE ⟹ 单播 TX 有问题；若 ARP 都不解析 ⟹ RX/TX 都断了。

---

# 基线清单与回退手册（BASELINES）

> **⚠ 本文是镜像台账**：历史条目里写 `run-image.sh <tag>`（刷 recovery 槽）的都是**当时**的做法。
> 现在的唯一入口是 `tools/host/boot-file.sh <tag>`（从 `/boot/our.img` 启动），见 [RULES.md](RULES.md) §1；
> 旧流程存档在 [static/OLD-recovery-slot.md](static/OLD-recovery-slot.md)。


> 目的：**任何时候都有一个"已知能跑"的台阶可以退回去**。新实验出问题就退到最近基线，
> 再出问题再退上一个。每个基线都记清楚：镜像是什么（md5）、内核代码是什么（git 提交）、
> 配置是什么（config 文件 + md5）、以及**怎么用它**（怎么跑、怎么读 dmesg、怎么换 `/init`）。
>
> 相关文件：`RULES.md`（怎么做/不许做什么）、`USB-WIFI-HANDOFF.md`（USB/WiFi 当前状态）、
> `baseline.md`（最早的跑镜像路线）、`usb-port.md`（逐轮历史）。

## 〇、三条铁律

1. **基线必须是可复现的产物**：镜像 md5 + config 文件 + git 提交三件齐，缺一不算基线。
2. **改任何东西之前先记下当前台阶**；每级台阶的判定至少**跑两遍**（同一镜像会时通时挂）。
3. **`out/` 里的历史镜像不要删**——它们是"当时确实能跑"的物证，配置丢了也能拿镜像回归。


## 〇·补、基线的另一半：**电视侧基线状态**（缺一即"基线跑不起来"）

> 一条基线 = **(git tag, config)** + **电视侧状态** + **构建机环境**。
> 以前只记了第一项，于是"盒子状态变了"被反复误判成"内核坏了"。

### 1. 分区内容（厂值 md5 是判据）

| 分区 | 期望（厂值） | 基线为什么依赖它 |
|---|---|---|
| `boot`（p8，LBA 186368） | 归档 `6272b10dcaf5e9efa40491d87f2c1289`（33,554,432 B）；**判据用 `boot[0:16 MiB]` 的 md5**（救援包只写前 19,745,280 B，整片 md5 会天然不一致）⟹ 从 `e64.bin` 算出的**候选** `6734c79f52cb6c82f3c5d490729dc6da`（11-19 快照，**非实测**，首次上机请 `tvstate.sh --record` 覆盖） | env `stagecmd` 把它预读到 `0x30000000`；我们镜像的交接桩把它拷到 `0x20280000`、跳 `0x21220000`。**内容不对 ⟹ 所有镜像静默死在 logo** |
| `dtb`（p12） | 归档 `b3e1886db49b2299e363bf1f611e7d97`（1,048,576 B）；**判据用 `dtb[0:32 KiB]` 的 md5**（救援包只写前 23,283 B）⟹ 候选 `d47f1ef1315b9215d0b6f6972b9d9a27`（同上，**非实测**） | mboot 总是读到 `0x23000000`；我们的内核吃自带 DTB（`CONFIG_MSTAR_M7642_BUILTIN_DTB=y`），但分区必须存在可读 |
| `recovery`（p7，LBA 120832） | 静止时 = 厂值 **`7c2f467bbda49053951c0ce547d11a00`**（32 MiB 全片）；实验时 = 本轮刷进去的镜像 | 我们的镜像从这里启动 |
| `misc`（p6） | 前 32 B **全 0**（无 `boot-recovery`） | BCB **非消费式**：带着旧标志刷 = 每次开机都回 recovery |
| `MPOOL`（p2，LBA 14336，size 6144） | env 在 **`+0x2E0000` / `+0x2F0000`**（`dd seek=736/752`） | 整盘 `/dev/block/mmcblk0` 的写**静默无效**；只有分区设备能落盘 |

> **重建基线时的配置**：`tools/host/mk-config.sh probes/configs/m7642-735-emmc.config`
> 必须得回 `9c5325f8…`（解析器 + `MMC_BLOCK_MINORS=32` 是基线的一部分）；
> 加 `--with-ext4` 才是带 ext4 的**实验**配置（ext4 目前 `mount()` 会挂，不属于基线）。

### 2. mboot env（`MBOOL+0x2E0000`，主备两份，CRC = crc32[4:0x10000]）

| 键 | 期望 | 缺了会怎样 |
|---|---|---|
| `recoverycmd` | 以 `mmc erase.p misc;` 开头，且含 `run stagecmd`，读 `recovery 0x02000000` | 无自愈 ⟹ 挂了就锁死；无 staging ⟹ 交接失败（**今天锁死三次的根因**） |
| `stagecmd` | `mmc read.p 0x30000000 boot 0x2000000` | 交接桩拷到垃圾并跳进去 |
| `verify` | `n` | 我们的镜像没签名，会被拒 |
| `upgrade_mode` | `null` | 非 null 会走升级路径 |
| `MstarUpgrade_complete` | 0/1 皆可（一次性标志；1 = 不再自动升级） | 0 时插盘会强制升级 |
| `WDT_ENABLE` | 厂值 `1`（**不要改**，改成 0 也会被 mboot 写回） | — |

### 3. 设备在线状态

| 项 | 期望 |
|---|---|
| `adb connect 192.168.10.60:5555` | 可连 |
| `getprop sys.boot_completed` | `1`（adb 走 WiFi，**只有 Android 完整起来才有**） |
| 单 adb 属主 | `/tmp/m7642-adb.pid`（`run-image.sh` 串行化）；`boot-file.sh`/`test-file-boot.sh` 统一用 bundled adb 且每次先 `connect` |
| 电源/红外 | `~/.local/bin/mihome-ctl`，插座 `--did 2188570626`，遥控名 `电视` |

### 4. 执行前检查（可复用）

```sh
tools/host/tvstate.sh          # 电视侧：分区指纹 / BCB / env / 在线（约 20 s）
tools/host/tvstate.sh --record # 同时打印"该回填到本表的值"
tools/host/tvstate.sh --full   # 再加整槽 md5（约 50 s）
tools/host/preflight.sh        # 总闸：构建机 + 电视侧 + 归档镜像 md5，FAIL 即拒绝刷写
```

`run-image.sh`（旧）/ `ladder-down.sh` / `wifi-round.sh` 开头都调用 `preflight.sh`；
`boot-file.sh` 与 `test-file-boot.sh` 不调用它，改用 `test-file-boot.sh preflight` 做启动链自检。

### 5. 已知的"场地"负结论（别再重复）

| 做法 | 结论 |
|---|---|
| 厂值 **boot** 镜像（`6272b10d…`）写进 **recovery** 槽 → `adb reboot recovery` | **起不来 Android**（2026-11-20 实测，今天我又重犯一次）⟹ 不能拿它当"槽可用"的判据 |
| 厂值 **recovery** 镜像在该槽 | 能起，但停在原厂 recovery：不认遥控、不起 adbd |
| `boot` 分区内容非厂值 | logo 停住，按电源只是重播 |

### 6. 构建机环境（次要，仅构建需要）

| 项 | 值 |
|---|---|
| 交叉工具链 | `~/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-*`，gcc **13.3.0** |
| adb | `~/coding/m7642/tools/tv/adb/platform-tools/adb`（1.0.41 / 37.0.1） |
| python3 | **3.14.10**；`md5sum`/`dd` 常规 |
| 内核源码 | `~/coding/m7642-build/kernel/linux-git`，基线 tag **`m7642-up7`** |
| 构建树 | `kernel/linux-735-base`（有效 config md5 `e5c5fa85`）、`kernel/linux-735-wifi`（`26df3b9c`） |
| initramfs | `~/coding/m7642-build/initramfs/`、`initramfs-mt76/` |
| 磁盘 | `~/coding` 剩余 ≥ 5 GB |

## 一、基线总表（**当前基线：有线网 = `net75`；USB/WiFi = `up7`**）

| # | 名称 | 镜像（`out/`） | 镜像 md5（当次产物） | git tag / 分支 | config 文件 | 状态 |
|---|---|---|---|---|---|---|
| 1 | **up7**：上游形态（5 个提交：寄存器布局 quirk / 128B 对齐 / phy 驱动 / glue / DTS）+ 4 个 bring-up 提交，**MT7663 枚举** | `m7642-up7.img` | `45525a459c6f005d29c49340a9a70f7a` | `m7642-up7` → 分支 **`m7642-usb-upstream`** | `probes/configs/m7642-735-up1.config` | ✅ 累计 6 跑通过（含整槽校验） |
| 2 | **mod17**：WiFi 全栈做成**模块**（`CONFIG_MODULES=y`），由 `/init` 逐个 `init_module`；停在 bulk 提交之前 | `m7642-mod17.img` | `3b77240ae3df92888913ec243538d1ae` | `m7642-up7` + 模块化 config | `probes/configs/m7642-735-wifi-mod.config` | ✅ RAN（WiFi 未起，见 USB-WIFI-HANDOFF §8） |
| 3 | **bl1**：裸 7.3.5 + dmesg 通道（无 USB） | `m7642-bl1.img` | `618c4cda4059841b2d7d122f38001193` | `m7642-bl1` → `254c5bbd8`（旧分支） | `probes/configs/m7642-bl1.config`（归一 `b35b3268…`） | ✅ 2 跑通过 |
| 4 | **bl2**：旧厂方 EHCI 栈，**MT7663 枚举**（历史基线，仅作回退） | `m7642-bl2.img` | `3ab444aaca0e67f966eb14d9a166bd92` | `m7642-bl2` → `254c5bbd8`（旧分支 `m7642-usb-mstar`，tag `vstack-20261126`） | `probes/configs/m7642-bl2.config`（归一 `1aaf0f59…`） | ✅ 3 跑通过 |
| 5 | **emmc1**：**eMMC 读写完整**（MStar/mboot 分区解析器 + 26 个分区 + 4 KiB 写/fsync/读回，并且**介质侧由厂内核验证**），USB 栈沿用 up7（`0e8d:7663` 仍枚举） | `m7642-emmc1.img` | `1069b170a784cc6543eceb6b94f75a64` | `m7642-emmc1` → `1c777fb35` | `probes/configs/m7642-735-emmc.config`（md5 `9c5325f8…`） | ✅ 1 跑通过（RAN + 26 分区 + wtest diff=1 + 厂内核读到写入模式） |
| 6 | **net75**：**有线以太网 ping 通，RX 纯中断**（轮询已删除）；`/init` 配 `192.168.10.61/24`，网关 `192.168.10.1` 与构建机 `192.168.10.100` 都回 ICMP Echo Reply | `m7642-net75.img` | `f70e7de5bf4c52a09da5be60c9119549`（当时通过的那份；重建为 `ab329e75…`，见下注） | `a21497948`（分支 `m7642-usb-upstream`，树 `linux-735-net`） | `tools/host/mk-config.sh --with-net`（`.config` md5 `8e89616bf683e87662c73bc93f1bb196`） | ✅ **2 跑通过**（boot 188/189：均 `RETURNED`、各 8 条 `icmp type 0`） |
| — | klog（历史，bl1 的前身） | `m7642-klog.img` | `1a26bcfeb433…` | 早于 USB 移植 | **未归档** | ✅ 当时 4/4 通过 |

- 内核仓库：`~/coding/m7642-build/kernel/linux-git`
  - **`m7642-usb-upstream`**（当前工作分支，base `m7642-usb-upstream`）：5 个上游候选提交 + 4 个 bring-up 提交；
  - `m7642-usb-mstar`（旧的整体厂方移植，22,645 行）：保留在 tag **`vstack-20261126`**，只作参照/回退。
- 基线身份 = **(git tag, config 文件)** 这一对；代码进 git，配置不进 git。
- 2026-11-27 05:32 收尾时把实验用的 9 个 `.ko` 移出 `initramfs/`（移到
  `~/coding/m7642-build/modules-staging/`）后重建过一次：`up8`（md5 `0ccd23a6…`）——
  **RAN + `0e8d:7663` 枚举**，命令行无任何 `m7642_*` 实验开关，确认清理没有破坏基线。
- 构建树（out-of-tree）：`~/coding/m7642-build/kernel/linux-735-base`

## 一·补、实验镜像索引（**不是基线**，但都是真机跑过的物证）

同一份代码，只改配置或命令行；判读时必须先 `grep "Kernel command line" <readback>` 确认开关真的进了内核。

| 镜像 | md5 | 一句话 | 结果 |
|---|---|---|---|
| `up1`/`up3`/`up5` | `cdec8c59…` / `b2e3f646…` / `c78dcd03…` | up7 之前的迭代（工具逐步加入） | ✅ 枚举 |
| `ab32` | `a2946761…` | 128→32 字节 qTD/QH 对齐 | ✅ 枚举（对齐非必需） |
| `abphy` | `1bb5e0cc…` | 去掉 `hub_control` 里的 PHY 唤醒 | ✅ high-speed 枚举（唤醒本是空操作） |
| `clean1` | `ed6468f9…` | 时序去噪 + probe 里 `phy_power_on` | ✅ 枚举 |
| `dtpool` | `9a139516…` | URB 池改由 DT `memory-region` 描述 | ✅ 枚举 |
| `wu1` | `f466e12e…` | 完整 WiFi 栈内建 + `EXTRA_FIRMWARE` | ❌ 不启动 |
| `wu2` | `15d7eeb2…` | 同上但**无 mt76** | ✅ 跑通并枚举 |
| `wu3` | `ee24049d…` | wu1 但固件缺席 | ❌ 不启动 |
| `wu4` | `ea6a6636…` | wu3 + 30 s 看门狗（panic） | ❌ 不回（内核态 panic 换不来交接） |
| `wu5` | `885d2988…` | wu4 + 关 local-mem 池 | ❌ 不回 |
| `wu6`/`wu6p` | `3ab655f0…`/`a43f8b53…` | 换 `MT76x0U`（不 probe）/ 其 PLAIN 镜像 | ❌ 不回 |
| `wu8` | `061a8b2f…` | mt76 代码在核里但不注册驱动 | ❌ 不回 |
| `wu9` | `cda2d373…` | 完整 WiFi 栈但关掉本移植的 EHCI/PHY | ❌ 不回 |
| `odd1`/`odd2` | `e721f345…`/`cba5283e…` | 想单独验证 `NET_DEVMEM`/`PAGE_POOL`/`ZCRX` | ⚠ 都是空转（符号被 Kconfig 丢弃/无法独立开关） |
| `bloat1` | `82342bd7…` | up1 + 3.5 MB **数据** | ✅ 跑通 |
| `tb610`/`tb620`/`textbloat` | `578d43f8…`/`d6a8089d…`/`6e98e2b6…` | up1 + 2.5/2.7/2.8 MB **text** | ✅ / ❌ / ❌（text 悬崖，与 WiFi 无关） |
| `mod1` | `3790ef1e…` | 模块化 WiFi，首个能启动的 WiFi 内核 | ✅ RAN |
| `mod2`/`mod9` | `cb18758e…`/`58a40ba9…` | 全量模块加载 | ❌ 硬挂（bulk 流量） |
| `mod8`/`mod10` | `6082de96…`/`b8a46419…` | 少加载一个 / probe 桩 | ✅ RAN |
| `mod14`/`mod16` | `afbe8218…`/`f1c0d1c0…` | 停在 power-on 之后 / 停在 `alloc_mcu_queue` | ✅ / ❌ |
| `mod18` | `e9b7661f…` | mod9 但关 local-mem 池 | ❌ 硬挂 |
| `calib3`/`fb1`/`paint1` | `956debe9…`/`82a0d787…`/`501f2e0c…` | 屏幕通道标定（fbcon 活、面板只显示 logo） | — |
| `os1` | `1a73fd35…` | WiFi 内核用 `-Os` 压 text 到 0x510000 | ❌ 仍不启动（⟹ text 不是 WiFi 的原因） |
| `flush1` | `afef0acd…` | 加回厂方 MIU 冲刷 | ❌ 硬挂 |

> ⚠ **镜像 md5 不是稳定身份**。同一对 (tag, config) 重复构建，md5 也会变
> （内核版本串/initramfs 里文件 mtime 等）。镜像 md5 只用来指认"磁盘上这一份产物"；
> **基线的可复现性靠"跑"来验证，不靠哈希**。
> 一键复现/校验：`tools/host/build-baseline.sh bl1|bl2 [--check]`（会校验 tag、config md5，
> 再用它构建，最后提示去 `run-image.sh` 验证行为）。

> 🔴 **2026-11-27 16:0x 离线审计：本表之外还有一批镜像必须当成"废的"**（明细见
> [static/A-container-audit.md](static/A-container-audit.md)、结论见
> [static/D-conclusion.md](static/D-conclusion.md)）。全库 668 张扫过，入口有致命缺陷的只有 6 张：
> `ep2`、`hov1`、`hov2`、`hov3`、`fac1`、`rst1` —— 症状是 `code0 = udf #0` 和/或
> 桩错位一个 `page_size`，**它们从来没被执行过，所以任何"NO RETURN"都不构成证据**。
> 同类里**结构正确**的是 `ep1`（`code0` 用无害指令、`code1` 是 `bl` 且目标处真有桩）。
> 这批裸机桩容器（`ep*` / `hov*`）在 2026-11-27 晚清理时已删，**结论留在 `check-image.sh` 的断言里**：
> `code0` 不得为 `udf #0`，`code1` 的目标必须真落在桩上（差一个 `page_size` 的错已经害过两次）。
> 另有 **`wb-*` 22 张不是阶梯**（"记录+交接"，tramp 压在 `_raw_spin_trylock*` /
> `queued_spin_lock_slowpath` 正文上，无 `.meta`，`TRAMP_AT` 陈旧）⟹ **不许当台阶、不许当回退**。

### 基线之间差什么（就这些）

| 项 | bl1 | bl2（历史） | **up7（当前）** |
|---|---|---|---|
| `CONFIG_USB_SUPPORT` / `CONFIG_USB` | 关 | y | **y** |
| `CONFIG_USB_EHCI_HCD` / `_ROOT_HUB_TT` | 关 | y / y | **y / y** |
| `CONFIG_MP_USB_MSTAR`（旧厂方 glue） | — | y | **符号已不存在** |
| `CONFIG_USB_EHCI_MSTAR` + `CONFIG_PHY_MSTAR_M7642_USB2` | — | — | **y / y** |
| `CONFIG_USB_ANNOUNCE_NEW_DEVICES` | 关 | y | y |
| 其余（DEVMEM/SYSRQ/DEVTMPFS/内建 initramfs/无 NET） | — | — | 一致 |

### 判定标记（读 dmesg 时看这几行）

| 项 | bl1 | bl2 |
|---|---|---|
| `CONFIG_USB_SUPPORT` / `CONFIG_USB` | 关 | **y** |
| `CONFIG_USB_EHCI_HCD` / `_ROOT_HUB_TT` | 关 | **y / y** |
| `CONFIG_MP_USB_MSTAR`（厂方 EHCI glue） | 关 | **y** |
| `CONFIG_USB_ANNOUNCE_NEW_DEVICES` | 关 | **y**（枚举日志更清楚） |
| 其余（DEVMEM/SYSRQ/DEVTMPFS/内建 initramfs/无 NET） | 一致 | 一致 |

### 判定标记（读 dmesg 时看这几行）

| 基线 | 应看到 | 不应看到 |
|---|---|---|
| bl1 | `Run /init as init process`、`Linux version 7.3.5+` | 任何 `usb 1-1:` / `0e8d:7663` |
| bl2 | `hub 1-0:1.0: 1 port detected`、**`usb 1-1: New USB device found, idVendor=0e8d, idProduct=7663`** | `device descriptor read/…, error -71/-110` |
| **up7** | `ehci-mstar 1f022600.usb: USB 2.0 started, EHCI 1.00`、`hub 1-0:1.0: 1 port detected`、**`usb 1-1: New USB device found, idVendor=0e8d, idProduct=7663`**、`Product: Wireless_Device` | 任何 `device descriptor read/…, error -71/-110`；`intc: SPI 36` 的 unmask 失败（会表现为中断永不来、枚举不动） |

## 二、怎么跑（读 dmesg 的标准路径）

```sh
cd ~/coding/m7642
tools/host/build-image.sh linux-735-net wifiNNN    # 编，10 s
tools/host/boot-file.sh wifiNNN                    # 上机：/boot/our.img → 打 BCB → 切插座，2–3 min
ssh root@192.168.10.61 'dmesg | grep -E "mstar:|m7642:"'   # 直接读，不再读回 DRAM
tools/host/test-file-boot.sh all                   # 动过 env / 启动链之后必须全绿
```

* 判据：**ssh 进 Debian**（`head -1 /etc/debian_version` 出 `13.x`）**且** debugfs 里有
  `m7642_wtbl_poke`（证明起来的是我们这张镜像）。
* 失败：坏镜像**同一次上电就回 Android**（实测），不需要额外上电。
* **旧流程**（`run-image.sh` 刷 recovery 槽、`M764` 报告页 + `probeRW` 读回、SysRq 交接给厂内核）
  已统一存档在 [static/OLD-recovery-slot.md](static/OLD-recovery-slot.md)。
  台账里历史条目的 `run-image.sh <tag>` 仍然照原样可读 —— 那时确实是这样跑的。

## 三、`/init` 是怎么产生 dmesg 的（以及怎么替换它）

源码：`~/coding/m7642-build/initramfs/init.c`（编译产物同目录的 `init`，静态链接）。
内建进内核的方式：`CONFIG_INITRAMFS_SOURCE="/home/emfox/coding/m7642-build/initramfs"`。

流程：

```c
mount devtmpfs/proc/sysfs
sleep(10);                       // 等 USB 枚举 / 驱动 probe 把日志都打出来
n = syslog(SYSLOG_ACTION_READ_ALL, buf, 64K);
memcpy(PA 0x23082000, buf, n);   // 日志页
r = { magic=0x4d373634, ver=3, len=n }; memcpy(PA 0x23081000, &r, sizeof r);
open("/proc/sysrq-trigger"); write("c");   // 触发 panic → tramp 交接
for (;;) pause();
```

**当前 `init.c` 已参数化**（全部通过内核命令行，不用重编）：源码备份在本仓
`probes/initramfs-init.c`（与设备上的 `~/coding/m7642-build/initramfs/init.c` 同步）。

| 命令行 | 作用 |
|---|---|
| `m7642_init_sleep_ms=N` | 日志窗口（默认 10000 ms）。**这是二分"挂死点"的唯一手段** —— 只有 `/init` 从用户态 panic 才能换来 tramp 交接（内核上下文 panic 换不来，wdg4 vs wdg5 实测） |
| `m7642_paint` | 把整块 scan-out buffer 涂成纯绿（判"面板到底扫不扫我们写的 framebuffer"；实测本机面板不显示） |
| `m7642_load_mods` | 依次 `init_module(2)` 加载 `/lib/modules/*.ko`（模块化 WiFi 用） |
| `m7642_mods=N` | 只加载前 N 个模块（二分挂点） |
| `m7642_fork_last` | 最后一个模块在 fork 的子进程里加载；父进程 4 s 后照常 dump+panic |
| `m7642_mod_args=...` | 给最后一个模块传 insmod 参数（如 `m7642_mod_args=m7642_rx_limit=1`） |

⚠ **纪律**：这些开关写在板级 DTS 的 `bootargs` 里，`git checkout` 恢复 DTS 时会被**一并回退**
⟹ 每发实验**先 `grep "Kernel command line" <readback>` 确认开关真的进了内核**再判读结果
（这一轮因此白跑过两次）。

**换 /init 的做法（标准三步）**：

```sh
cd ~/coding/m7642-build/initramfs
vim init.c
aarch64-buildroot-linux-gnu-gcc -static -O2 -o init.new init.c && mv init.new init
# 然后重新 build-image.sh（initramfs 目录被 kbuild 打进内核，不必手工做 cpio）
```

⚠ 两个坑：**改完必须手工重编 `init`**（只改 `init.c` 不生效）；**注释别写坏**
（一次 `sed` 吃掉注释结尾的 `*/`，`sleep()` 被吞进注释里，白跑一轮）。

### 内核侧信标（`/init` 跑不到时用）

`arch/arm64/kernel/m7642-logdump.c`：`postcore_initcall` 起 1 Hz timer，每秒把 dmesg 写进
同样两页（`ver=4`）。好处：**内核在 `/init` 之前挂死也能读到死前最后几行**。
它依赖 DTS 里那两页的 `reserved-memory` 保留；别删。

## 四、这一轮学到的两条硬约束（已变成基线纪律）

1. **initramfs 必须保持小**。把 MT7663 的两个固件（720 KiB）放进
   `initramfs/lib/firmware/mediatek/` 后，内核在 `/init` 之前就挂死
   （`NO RETURN`，连 30 s 看门狗都不触发）；同一 config、同一代码，**只把固件移出去
   就立刻恢复正常并枚举成功**。⟹ 固件要走 `CONFIG_EXTRA_FIRMWARE`（编进内核）或运行时加载，
   **不要塞进 initramfs**。固件原件留在 `~/coding/m7642-build/fw-mt7663/mediatek/`。
2. **不要在 timer/软中断上下文里 `panic()`**。tramp 交接要整块切世界（TTBR/TCR），只能在进程上下文做；
   从 timer 里 panic 会把盒子挂死（看门狗那次实验因此整个提交被 revert）。
   如果以后还要"卡死自动交接"，务必用 workqueue。

## 五、回退阶梯

```
bl2 (USB 枚举)  ←── 现在所在这级
 │  出问题：tools/host/run-image.sh bl2 回到这级；两跑都过再继续
 ▼
bl1 (裸内核 + dmesg 通道)
 │  出问题：run-image.sh bl1；若连它都不行，说明问题在"跑镜像这条路线"，不在内核
 ▼
厂固件（Android 自带 recovery）
     用 `tools/host/restore-boot.sh` / 重新 `adb reboot recovery` 由厂镜像接管
```

判据：**退回哪一级就必须在那级看到它表格里的"应看到"标记**，否则不是"回退成功"而是"又变了"。

## 六、复现（从零重建某一级）

```sh
cd ~/coding/m7642
tools/host/build-baseline.sh bl2 --check   # 只校验：tag 指向、config 是否"归一化"
tools/host/build-baseline.sh bl2           # 用归档的 (tag, config) 重建镜像
FAST=1 tools/host/run-image.sh bl2         # 验证行为（看 BASELINES 的"应看到"标记）
```

手工等价步骤（脚本内部就是这些）：

```sh
git -C ~/coding/m7642-build/kernel/linux-git checkout m7642-bl2
cp ~/coding/m7642/probes/configs/m7642-bl2.config \
   ~/coding/m7642-build/kernel/linux-735-base/.config
make -C ~/coding/m7642-build/kernel/linux-git O=~/coding/m7642-build/kernel/linux-735-base \
     ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- olddefconfig
~/coding/m7642/tools/host/build-image.sh linux-735-base bl2
```

> 注：`olddefconfig` 会把手写 config 归一化（`# CONFIG_X is not set` 的位置/写法会变），
> 所以**归一的 md5 才是构建时的 md5**（bl2 归一后 `1aaf0f59…`）。比对时用 `include/config/auto.conf`
> 更可靠：它只有真实生效的 `=y/=m` 行。

## 一·补二、2026-11-27 的实验镜像（通道/多核，都跑过真机）

| 镜像 | 变化 | 结果 | 一句话结论 |
|---|---|---|---|
| `smp2` | `mstar-spin-table` cpu_ops + `maxcpus=2` | ✅ RAN | 邮箱写了、**从核不回 ack**，1 CPU |
| `smp4` | 同上 + 无栈汇编桩当 pen 入口，桩写 `0x23090000` | ✅ RAN | **桩计数不变** ⟹ 从核根本没到我们的地址 |
| `smp5` | 主线 `spin-table` + `maxcpus=2`（PA `0x100510`） | ✅ RAN | `CPU1: failed to come online` |
| `rp1` | 种 12 页 + eMMC 写探测 + 复位 | ❌ 81 W 硬挂 | eMMC 写把整机搞死；教训见 RULES 六·补三 |
| `rp2` | 种 12 页 + `sysrq b` | ❌ 80 W 硬挂 | 内核 restart handler **不复位** |
| `rp3` | 种 12 页 + 用户态 RIU 写 + 自旋 | ❌ 80 W 硬挂 | 同 rp2（当时还没 fail-open） |
| **`rp6`/`rp6b`** | 关 `MMC_MSTAR_MCI` + 种 12 页 + 用户态软件复位 | ✅ **2/2 复位成功** | **DRAM 跨复位保留**；5 个页存活（`0x23090000` 首选）。见 `CHANNEL.md` |

- 新增配置：`probes/configs/m7642-735-nommc.config`（up1 减 `CONFIG_MMC_MSTAR_MCI`）。
- 新增 `/init` 开关：`m7642_reset_probe`、`m7642_emmc_probe`（危险）。
- 内核侧：commit `21138ff79`（两种从核协议 + 诊断），DT 已恢复 `spin-table` / `maxcpus=1`，
  所以当前工作树 + `up1` 配置 = `up7` 基线行为（`maxcpus=2` 只会多打印两条错误）。

## 一·补三、2026-11-27 第二轮实验镜像

| 镜像 | 变化 | 结果 |
|---|---|---|
| `smp6`/`smp7` | `mstar-spin-table` + `maxcpus=2` + `m7642_smp_late`（3 s 后重写邮箱再 `add_cpu()`，重试 4 次） | ✅ RAN、**4 次重试全不灵**（`SMP: Total of 1`），⟹ 不是"太早"，是根本不听 |
| `wdt1`/`wdt2` | `/init` 装 WDT（5 s / 4 s）+ `m7642_wdt_wait` | ✅ 到点**自己复位**（+20 s / +26 s），但页面全零 ⟹ WDT 复位**丢 DRAM** |
| `xiu1` | 只使能 XIU 探测器 + 自测（写） | ✅ RAN（写不触发超时），IRQ 注册成功 |
| `xiu2` | XIU + 读 DRAM 空洞 | ✅ RAN（读 0x43000000 返回 0，不是空洞） |
| `mt76xiu`/`mt76xiu2` | XIU 探测器 + mt76 全量加载（ISR 先 panic、后改成只记录） | ❌ **NO RETURN 2/2** ⟹ XIU 救不了 bulk 硬挂 |
| **`mt76wdt`** | `m7642_wdt_ms=20000` + mt76 全量加载 | ✅ **RETURNED +44 s / +53 s（2/2）** ⟹ 硬挂可自动恢复 |
| `base1` | 恢复 `up1` 配置 + 基线命令行重建（含 `m7642-xiu.o` 但默认不开） | 见下 |

- 新配置目录：`initramfs-mt76/`（带 9 个 mt76 `.ko` 的 initramfs 副本，供 `CONFIG_INITRAMFS_SOURCE` 用；
  `initramfs/` 本身保持干净）。
- 厂方模块存档：`~/coding/m7642-build/vendor-mods/`（`utpa2k.ko` 25 MB、`mik.ko` 6.7 MB、`misck.ko`）。
- 寄存器/驱动情报：**[vendor-wdt-xiu.md](vendor-wdt-xiu.md)**。

## 一·补四、2026-11-27 的基线记账（★ 以后每一发都要落在这一节里）

> 教训：不记账 ⟹ "验证过的"和"没验证的"混在一起用 ⟹ 拿没通过的镜像当基线，
> 机器一天锁死三次。**结论：只有过了"应看到"标记的东西才叫基线；其余一律标"未验证"。**

### 已通过（可当台阶用）

| 名称 | 镜像 md5 | 代码 | 配置 | 通过的标记 | 时间 |
|---|---|---|---|---|---|
| `bl1` | `618c4cda…` | `m7642-bl1` | `m7642-bl1.config` | `Run /init as init process`（2 跑） | 2026-11-26 |
| `up7` | `45525a45…` | `m7642-up7` | `m7642-735-up1.config` | EHCI starter + `hub 1-0:1.0` + **`0e8d:7663`**（累计 6 跑） | 2026-11-26 |
| `base1` | `6df40bfc…` | 树 `85b6b4462` | `m7642-735-up1.config` | RAN + 枚举（09:37 一发） | 2026-11-27 09:37 |
| `rp6`/`rp6b` | — | 同上 | 同上 | 用户态 AEON 复位 2/2、DRAM 跨复位保留、5 页存活 | 2026-11-27 06:0x |
| `mt76wdt` | — | 树 `85b6b4462` | `m7642-735-wifi-mod.config` | mt76 硬挂后 **WDT 自动复位回 Android 2/2**（+44 s/+53 s） | 2026-11-27 09:1x |

### ★ 2026-11-27 23:1x：新基线 `emmc1`（eMMC 读写完整）

| 判据 | 实测 |
|---|---|
| `Run /init as init process` | ✅（`RETURNED +27 s`，report magic `34 36 37 4d`，dmesg 32 KB）|
| 分区解析 | ✅ `mstar: 26 partitions from the mboot table` + `mmcblk0: p1 … p26` |
| 写 + 落盘 | ✅ `kernel_write -> 4096`、`fsync -> 0`、`kernel_read -> 4096`、`diff=1`（读回 0 字节不同）|
| 介质侧（厂内核读 `by-name/dtb` 64 KiB 处） | ✅ `40 41 42 … 7f`（正是写入的 `0x40+(i&0x3f)`）|
| 不伤原有内容（`dtb[0:32 KiB]`） | ✅ md5 `d47f1ef1…` 与基线指纹一致 |
| USB（沿用 up7 的栈） | ✅ `ehci-mstar … USB 2.0 started` + `idVendor=0e8d, idProduct=7663` |

关键点：`CONFIG_MMC_BLOCK_MINORS` 必须是 **32**（8 时只有 `p1..p7` 存在，`p8` 以上一律 `ENXIO`——
我们的解析器会打印 26 个，但块层只注册 7 个；`emmc1` 之前那发 `open 179:12 failed: -6` 就是这个）。
`mk-config.sh` 现在会自动带上这两项（解析器 + MINORS=32）。

### 未通过 / 未验证（**不是基线，不许用来做判断**）

| 名称 | 症状 | 结论 |
|---|---|---|
| `base2`（树 HEAD + 内核侧装狗 60 s） | 无任何 dump、功率恒定 82 W | 早于用户态死；内核侧装狗与"跨复位副本"两个改动**嫌疑**，已隔离 |
| `bt1`/`bt2`（usbfs 打 bulk 端点） | 同上症状 | 未验证 |
| `wifi1`（`has_tt=1`） | 从未跑通 | 未验证 |
| `base1` 在 12:4x 重跑 | NO RETURN（同一 md5！） | ⚠ **说明问题可能在"从 recovery 槽启动 + 交接"这条路，而不是内核改动** ⟹ 必须先按 §五 阶梯回退确认 |

### 回退操作（一条命令）

```sh
tools/host/ladder-down.sh      # bl1 → up7，逐级核对文档里的"应看到"标记
```

- `bl1` 不过 ⟹ **跑镜像这条路本身坏了**，停止一切实验，先修这条路；
- `bl1` 过、`up7` 不过 ⟹ 问题在 USB 栈那一层，与 WiFi 实验无关；
- 两级都过 ⟹ 才能往上做新实验，且新镜像必须先登记到本节"已通过"里。

## 一·补五、2026-11-27 20:1x 收工状态（下次从这里开始）

### 现在机器是什么状态

- **Android 正常**、BCB 已清（`clear-bcb.sh`）、recovery 槽里是**原厂 recovery**（Android 的
  `install-recovery.sh` 每次启动都会把槽刷回厂值，这是文档记过的行为，不是异常）；
- **env 已按 `mboot-env.md` §4/§7 写好**（两份 md5 一致）：
  ~~`recoverycmd = mmc erase.p misc; mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 recovery 0x02000000; run stagecmd; bootm 0x25000000`~~
  🔴 **这一条已在 2026-11-27 20:4x 被推翻**：里面的 `dtb` 读会把厂方 DTB 搬进 0x23000000（内核先吃它 ⟹
  拿到厂方 bootargs ⟹ `/init` 不 dump、不复位 ⟹ 静默挂住），`0x25000000` 又踩 mboot 的 logo/LDM 缓冲。
  **正确值见 §一·补七**（无 dtb 读、装载 `0x45000000`）。下面这段文字只作历史保留、
  `stagecmd = mmc read.p 0x30000000 boot 0x2000000`、`verify=n`、`upgrade_mode=null`；
  ⟹ **实验失败不再锁死**：断电重开自动回 Android（当天验证 4 次）。
- **U 盘**：根目录 `V8-T652T03-LF1V147.bin`（`rescue-fast.bin`，md5 `7e8ef7a7…`）已由用户改回正确名字，
  没有被移动/删除。

### 唯一还开着的坑：我们的镜像仍然起不来

当天下午起，`bl1` / `base1` / `chan1` / `hov2` 全部同一症状：**无任何 dump、停在约 77–82 W**。

已排除（每一条都有实测）：

| 假设 | 怎么排除的 |
|---|---|
| 我今天的内核改动 | `bl1`（最老、最简单基线）同样失败 |
| env 少 `run stagecmd` / 少 `mmc erase.p misc` | 按文档写对后仍然失败（`env-map-check.sh` 可复核） |
| `verify` / `upgrade_mode` / `mboot_default_env` | 实测 `n` / `null` / `0` |
| `dtb` 分区被救援包改写 | `CONFIG_MSTAR_M7642_BUILTIN_DTB=y`，内核用自带 DTB |
| 写没落盘 | `check-medium.sh`：写 → `drop_caches` → 读回 3/3 一致 |
| 只是 `/init` 的问题 | 换成"AEON 复位、不依赖 tramp"的方案（`chan1`）也没跑到 `/init` |
| mboot 的 recovery 路径坏了 | 原厂 recovery 镜像从该槽能起（今天多次），路径本身通 |

### 下次的第一件事（已经准备好的工具）

1. `tools/host/env-map-check.sh` —— 确认 env 两份与 mboot 读的是同一块；
2. `tools/host/mk-reset-container.py probes/resetstub/handover.bin out.img` ——
   **最小容器测试**：内核换成一个 104 字节的桩（写 `M764/BOOT` 到 `0x23080000`，
   再把暂存厂内核 `0x30000800 → 0x20280000` 拷过去、跳 `0x21220000`）。
   - 桩必须放在容器 `Image+0x1400000`（PA `0x21680000`，在拷贝区之外）；
   - **能回 Android** ⟹ mboot 进入了我们的容器且 staging 正常 ⟹ 故障在内核早期引导；
   - **回不去** ⟹ staging 或 `bootm` 这一步有问题。
   （当天最后一次 `hov2` 用的就是这个布局，结果仍是 NO RETURN，但还没在正确位置复核桩字节，下次先核对。）3. 已知回归台阶：`bl1`（`618c4cda…`）、`up7`（`45525a45…`），`tools/host/ladder-down.sh` 一条命令跑。

## 一·补七、★ 2026-11-27 20:4x：**故障已定位并修复，三级基线全部复活**

**根因（实测，两发证明）**：`recoverycmd` 里的
`mmc read.p 0x23000000 dtb 0x00100000` 把**厂方 DTB 搬到 0x23000000**，而内核的
`early_map_kernel()` 会**先**解析 x0 的 FDT、之后 `setup_arch()` 才换成内建树
（`probes/handoff/tramp-postmmu.S` 的 `_start_fdt` 注释早写明）。于是内核拿到
**厂方 bootargs**（没有任何 `m7642_*` 开关）⟹ `/init` 不 dump、不复位、不交接 ⟹ **静默挂住**，
和"镜像坏了"完全同形。所以 14:0x 起"所有镜像都起不来"**不是镜像问题，是 env 问题**，
也解释了"同样 md5 昨天能起今天不能"。

**修法**（已写进 `tools/host/set-env-rec.sh`）：

```
recoverycmd = mmc erase.p misc; mmc read.p 0x45000000 recovery 0x02000000; run stagecmd; bootm 0x45000000
```
（去掉 dtb 读；装载地址 `0x45000000`，因为 `0x25000000` 会踩 `MI_BOOTLOGO_BUF`/`MI_DISP_AUTO_DOWNLOAD`
⟹ 面板"logo + 下半屏花屏"）。

**同时修掉的仪器 bug**：`run-image.sh` 原来把 `adb reboot recovery` 的失败吞掉
（现场抓到 `exit=1`、uptime 一直在涨、盒子根本没重启），当天早些时候的 NO RETURN 因此无证据价值。
现在它做三重验证，并且**每发都把当时的 `recoverycmd` 打进日志**——这条变量曾经没被记录，
是当天所有"数据互相矛盾"的根源。

**复活验证（同一晚，全部带读回）**：

| 镜像 | 结果 | 判据 |
|---|---|---|
| `rp6` | ✅ RETURNED +20 s | magic `34 36 37 4d`、dmesg 10,445 B、`Run /init as init process` |
| `bl1` | ✅ RETURNED +27 s | magic `34 36 37 4d`、dmesg 26,973 B、`Run /init as init process` |
| **`up7`** | ✅ **RETURNED +27 s** | dmesg 28,369 B + `ehci-mstar … USB 2.0 started` + **`idVendor=0e8d, idProduct=7663`** + `Product: Wireless_Device` |

⟹ **`up7` 重新成为可用基线**（BASELINES §一 表第 1 行仍然有效）。

## 一·补六、2026-11-27 14:5x 现状（收工时盒子不在正常状态）

- 14:1x 收工时盒子已恢复 Android（`boot_completed=1`）、BCB 已清；**14:4x 再看时变成 81 W 无 ping**，
  两次断电（12 s / 30 s）都回不来。
- 此时 BCB 为空、`bootcmd` 指向厂值 `boot` 槽 ⟹ 走的是**正常 Android 启动**，不是我们镜像。
- 最可能的原因：今天约 10 次硬断电（RULES §2 明写会伤 `/data`，且会自我强化）。
  下次在现场的处理顺序：断电重开 → 仍不行则原厂 recovery 的 wipe data / U 盘 `rescue-fast.bin`
  （后者会清 `/data`）。
- 记录这条是为了避免下次把它误判成"内核/镜像问题"：**判据先看 `tvstate.sh`，它现在会告诉你
  BCB、env、分区指纹三件事；Android 自己起不来时这三项都可能是对的。**

## 一·补八、★ 2026-11-29：有线网基线 `net75`（RJ45 ping 通、RX 纯中断，两跑一致）

> 目标 4（网络）的有线部分在这一级达标。**它与 up7/emmc1 不是同一棵树**：
> `linux-735-net` 是独立的 out-of-tree 构建树，profile 由 `mk-config.sh --with-net` 生成。

### 1. 身份三件套

| 项 | 值 |
|---|---|
| 镜像 | `out/m7642-net75.img`，通过时 md5 **`f70e7de5bf4c52a09da5be60c9119549`**；同一提交重建得 `ab329e75…` ⟹ **镜像 md5 含构建时间戳、不可复现**，身份以 (commit, config) + 判据为准 |
| 内核 | 树 `~/coding/m7642-build/kernel/linux-735-net`，源 `kernel/linux-git` @ **`afe895e31`** |
| 配置 | `tools/host/mk-config.sh --with-net` ⟹ `.config` md5 **`8e89616bf683e87662c73bc93f1bb196`**（`CONFIG_MSTAR_EMAC=y`、NET/INET/PACKET/UNIX/MII、`INITRAMFS_SOURCE=…/initramfs-mt76`） |
| `/init` | `~/coding/m7642-build/initramfs-mt76/init.c`（镜像源，另存一份在 `probes/initramfs-init.c`） |

> ✅ **当前状态：2 跑通过**（boot 188、189，均 `RETURNED`，各 8 条 `icmp type 0`）。
> 之前"运行末尾偶发挂死"的根因是**仪器**（`bb_dump_dmesg()` 逐条 fsync，164 条 ≈ 5 s 密集
> eMMC 写），已改为批量转储 + DRAM 报告页先行，转储耗时降到 0.06 s（N 文 §44）。

### 2. 判据（缺一不算通过）

```sh
tools/host/build-image.sh linux-735-net net75      # 建镜像
tools/host/preflight.sh                            # 必须 PASS（设备 up + 镜像 md5）
tools/host/run-image.sh net75                      # 交接后自动回 Android
tools/host/bb-read.sh                              # ★ 收尾失败时手工补读，并按 boot 号挑记录
```

介质里应当出现（boot 号比上一发 **+1**）：

```
ping[pl=32] → 192.168.10.1     →  reply 40 bytes, icmp type 0
ping[pl=32] → 192.168.10.100   →  reply 40 bytes, icmp type 0
stats[after-host]: … rx_b=10215 …          ← rx_bytes 必须比 before-ping 大
arp: 192.168.10.1 / 192.168.10.100  0x2 …   ← 两条都 resolved
```

### 3. 这一级包含什么 / 不包含什么

**包含**（都是这一级验证过的）：
- 链路：`carrier=1`、100 Mbps、SoC **内部 PHY**（`-DCONFIG_ETHERNET_ALBANY=1`）；
- MAC/IP：`2c:e0:32:54:eb:a8`、`192.168.10.61/24`、`ip: eth0 address …`；
- **ARP 双向**、**IPv4 双向**（UDP 单播实测到达主机）、**ICMP Echo Reply 双向**；
- RX：线性映射描述符区 + 显式 cache 维护 + 5 ms 定时器轮询（`rx_b` 稳定增长）；
- TX：bounce buffer + `dcache_clean_poc`（`Chip_Flush_Memory_Range` 真实现）。

**不包含 / 未验证**：
- **中断路径已就位**：GIC SPI 9（INTC 解屏蔽）→ 厂商 handler 每次中断排空整个环；**没有轮询**
  （`net74` 关掉定时器仍通，N 文 §45）。仍未用上 `ISR` 的 RX 位（本机没观察到，handler 里留作兜底）；
- `speed`/`duplex` 未通过 ethtool 暴露；DHCP 未测；IPv6 未测；
- 与 `--with-wifi` 的联合 profile **没做过**；
- 长时间稳定性：**已改善但未做长跑**——"运行末尾挂死"已定位为仪器（见上），修好后两发都正常返回；
  仍未做 >10 min 连续收发测试。

### 4. 回退

```sh
tools/host/run-image.sh emmc1     # 有线网这一级之前的最新基线（eMMC 读写完整）
```

有线网的改动全部落在 `drivers/net/ethernet/mstar/emac/`、DTS 的 `emac` 节点与 `mk-config.sh --with-net`，
不影响 `emmc1`/`up7` 的任何判据。

### 5. 从零重建这一级（10 步改动的顺序）

1. `drivers/net/ethernet/Makefile` 加 `obj-$(CONFIG_MSTAR_EMAC) += mstar/`；
2. DTS `emac@1f204000`（IRQ `GIC_SPI 9`）+ `local-mac-address`；
3. 描述符区改**线性映射页**（`__get_free_pages` + `virt_to_phys`），**不用** `dma_alloc_coherent`；
4. `Chip_Flush_Memory_Range` 实现为 `dcache_clean_poc`，TX 前冲刷 bounce buffer；
5. RX 描述符/帧数据前 `dcache_inval_poc`，回写后 `clean`；
6. RX 环按厂商布局读（`RAM_PA_BASE` + 缓冲 `+0x100 + i*0x800`）；环指针用 **XIU32 `0x1F3A4200+0x30`** 核对；
7. emac Makefile 加 `-DCONFIG_ETHERNET_ALBANY=1`；
8. **不要加轮询**：RX 由中断 handler 排空整个环（前提是 3/5 两步的映射与 cache 维护到位）；
9. 不广播 `NETIF_F_IP_CSUM`/`IPV6_CSUM`，并清掉 MAC 的 `TX_CHECKSUM_ENABLE`；
10. `/init`：SIOCSIFADDR 之后**先打开 `ping_group_range`**，再用内核 ICMP（`SOCK_DGRAM,IPPROTO_ICMP`）；
11. `/init` 的 dmesg 转储走**批量模式**（不逐条 fsync、每 32 块留进度标记），且**先写 DRAM 报告页再碰介质**
    —— 否则末尾会偶发整机挂死（N 文 §44）。

> 细节与每一发的判据见 [static/N-wifi-miu.md](static/N-wifi-miu.md) §36–§43。

## 2026-12-01  WiFi 线的最新台阶（里程碑 1–3 达成）

| 镜像 | md5 | 说明 |
|---|---|---|
| **`wifi227`** | `019ca10032968ef4fc0a9776094f0746` | **当前最好台阶**：真 MAC（efuse）+ 工厂校准 + 厂方 2023 固件对 + regdb 已修 + `.sta_state` 已修 |
| `wifi228` | `3609d812be9e10731ce8ca6a8c2e8de9` | 同 `wifi227` + `txpower_sku`/`sku[0..15]` 打印（**已构建，未刷**，用来验证"功率表是否解成最小功率"）|

共同配置（`initramfs/etc/load-wifi.sh`）：

```
mt7615-common: skip_set_pm=1 skip_protection=1 legacy_scan=0 prefer_offload_fw=0 no_qos=0 wtbl_valid_bits=1
mt76-usb     : m7642_mcu_dbg=0 all_hcca=0
mt7663u      : mstar_hif_reset_in_probe=1
```

固件（`initramfs-mt76/lib/firmware/mediatek/`，与 Android 的 `/vendor/firmware/` 逐字节一致）：
`mt7663_n9_rebb.bin`（445800, `4fdb777b…`）、`mt7663pr2h_rebb.bin`（278558, `05756a5a…`）、
另加 `regulatory.db` + `regulatory.db.p7s`（**upstream 签名那两份**）。

**用它能到哪一步**：`wlan0` up ✓、扫描 10 个 BSS ✓、关联 + 4 次握手 + 链路保持 ✓（`COMPLETED`、-28 dBm）；
**ping 不通**（数据帧不上空口，见 TODO §1.2）。

## 2026-12-01 17:0x  WiFi：`wifi231` 成为干净基线（并修掉"开机就死"）

| 镜像 | md5 | 说明 |
|---|---|---|
| `wifi229` | `712a9fb3d8a6d790953384ce415a22d1` | `fix_rate` 改成真正生效；开机死在 MCU 端点（下面那条 bug） |
| `wifi230` | `669fb21c7751f390117d7730358ad366` | + `tx_vendor` 四个厂方位（`tx_vendor=1/2/4/8` 全阴性） |
| **`wifi231`** | `e99cb201c9b434017c34984ce09c2904` | **当前干净基线**：`mstar_hif_reset_after_dl` 默认 0 + 上面两个开关默认 0 |

`wifi231` 实测：开机 `HIF reset after firmware load SKIPPED`、`ordered send timeout` 0 条；
`ip link set wlan0 up` + `wpa_supplicant` 后 **5 s** `wpa_state=COMPLETED`（BSSID `68:dd:b7:0c:83:3b`，2412 MHz）；
`iw dev wlan0 info` = `width 40 MHz`、`txpower 19.00 dBm`；`wifi-airtest.sh` = 来自我们 MAC 的 ARP **0**，同抓包其它设备 **6**（方法有效）。

```sh
# 干净基线的复现步骤（板子在 Android 时）
FAST=1 WAIT_S=170 tools/host/run-image.sh wifi231     # 结束是 NO RETURN：这一版 switch_root 进 Debian，属正常
ssh root@192.168.10.61 'ip link set wlan0 up; iw reg set CN; wpa_supplicant -B -i wlan0 -c /root/wpa.conf -Dnl80211'
tools/host/wifi-airtest.sh
```

**新开关（都在 `mt7615-common` / `mt7663u`，sysfs 可在线改）**

| 开关 | 默认 | 作用 |
|---|---|---|
| `mstar_hif_reset_after_dl`（`mt7663u`） | **0** | 固件下载后是否 reset 所有 HIF 端点。**=1 时在本机会打死 MCU 端点**（3 次开机验证）|
| `tx_vendor`（`mt7615-common`） | 0 | bitmask：1=TXD0 `ETHER_TYPE_OFFSET`、2=TXD2 `MAX_TX_TIME`、4=TXD5 TX 状态给 MCU、8=TXD3 `REM_TX_COUNT=30` |
| `fix_rate`（`mt7615-common`） | 0 | 1=CCK 1M、2=OFDM 6M、3=TXWI 不带速率（固件用 WTBL 表）|

> 注意：这三个参数**只有 `fix_rate`/`tx_vendor` 能在线改**（每帧都读）；`mstar_hif_reset_after_dl` 只在固件下载时读一次，改它必须重启。

## 2026-12-01 17:1x–17:5x  WiFi：`wifi232`（可用）/ `wifi233`（offload 路径，不可用）

| 镜像 | md5 | 说明 |
|---|---|---|
| `wifi232` | `97b2fd84c47c189d8641ee4f357aa177` | `wifi231` + `bmc_fix` 开关与 `add_bss`/`set_key` 仪器。开机正常、关联 5 s、airtest 0/13 ✓ |
| `wifi233` | `c3bf37a966f608f776cfa336f55a0218` | `prefer_offload_fw=1`（厂方那套 offload 分工）。**开机正常，但 `ip link set wlan0 up` → EIO，随后整机失联** ✗ |

`wifi232` 的关键读数（用来判"我们在哪条路径上"）：

```
mstar: add_bss … omac=1 wcid_idx=127 wtbl_size=128 bmc_fix=…
mstar: set_key … wcid_idx=1 sta=1 keyidx=0 flags=0x8      ← PTK
```

`wtbl_size=128` ⟹ `mt7615_firmware_offload()` = false ⟹ **非 offload 路径**（`fw_ver` V2、`sta_update_ops`）。
厂方/Android 是 offload（`_rebb` 固件对、WTLB 32 项、`uni_update_ops`）。见 confirmed-facts 最后一节。

> ⚠ **收工时恢复槽里放的是 `wifi233`（坏的）**。下次开工先从 Android 刷 `wifi232`。
> `initramfs/etc/load-wifi.sh` 已改回 `prefer_offload_fw=0`（构建默认值可用）。

## 2026-12-01 20:0x  ★ 从 userdata 文件启动（新的迭代基线）

`recoverycmd` 已改成从 **p26 的 ext4 文件**读镜像（`bootcmd` 未动）：

```
mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/boot/our.img; run stagecmd; bootm 0x45000000
```

一轮迭代 = `tools/host/build-image.sh`（10 s）+ `tools/host/boot-file.sh <tag>`（放文件 + 打 BCB + 切插座 + 等 Debian，2–3 min）。
**recovery 槽不再是我们的镜像**；镜像坏了最坏代价 = 再切一次插座。

| 镜像 | md5 | 说明 |
|---|---|---|
| `wifi237` | `0bd330fb753525674f95eff42b26885d` | 带 `m7642_wtbl_poke`；第一张用 ext4load 启动成功的镜像（实测 178 s 进 Debian）|
| **`wifi238`** | `295aa3e3b2d2271d2318c5990fded4e5` | + `wtbl_w0_mask`（默认 `0x12000000`）；**当前 `/local/boot/our.img`**，实测 130 s 起来 ✓ |

### 2026-12-01 20:2x 补：镜像路径 `/boot/our.img`（自测通过）

* Debian 里就是 `/boot/our.img`（换内核 = `cp`，**不用挂 p26**）；
* mboot 视角 `/local/root/boot/our.img`（`recoverycmd` 的 `ext4load` 参数）；
* Android 视角 `/data/local/root/boot/our.img`；
* 自测：`tools/host/test-file-boot.sh all` → 6 项 preflight + 好镜像起得来 + 坏镜像回落 + 恢复，**全绿**；
* 实测安全边界：4 KiB 随机文件当内核 + 打 BCB ⟹ **同一次上电回 Android**（`misc` 被清 = `recoverycmd` 跑过的证人）⟹
  **坏镜像不需要额外上电**。

### wifi248（2026-12-02 00:2x）数据面窄化基线

- 内核 `ae0616a39`；镜像/模块经 `push-kmods.sh` 推送。
- 开关默认：`force_wcid=-1`、`force_ep_idx=-1`、`unlink_ms=0`、`wmm_parms=0`、`retry1=1`。
- 状态：关联 4 s、`wpa_state=COMPLETED`、BSSID `68:dd:b7:0c:83:3b`、-29 dBm；
  `ping -I wlan0` 不通（`ip neigh` INCOMPLETE）。
- 已排除：端点 0..5、WTBL 表项（1/31/127/0）、速率/带宽、TX 状态目标、TXWI 队列号、
  FRAME_TYPE 编码。
- 结论：固件不消费单播数据帧；管理帧同路径正常。

## 2026-12-02 13:4x —— 会话末状态（第 37 轮）

### 已经确证的能力

| 能力 | 状态 | 关键证据 |
|---|---|---|
| 设备启动（Debian / Android 双系统）| ✅ | 冷启动进 Debian；`boot-recovery` 写 misc 可进我们的内核 |
| 厂方固件加载（`7663mp1827`, 2023-04-21）| ✅ | `N9 Firmware Version: 7663mp1827` |
| 关联 + 4 次握手（PTK/GTK = CCMP）| ✅ | `Associated with…` + `Key negotiation completed`（多次）|
| **TX（广播 + 单播）** | ✅ | 路由器 `InEchos/OutEchoReps` 计数上涨；ARP 表学到我们的 MAC |
| **RX（数据帧）** | ❌ | netdev 累计 2 包；稳定链路上路由器 ping `.250` 为 0/6 |
| 稳定性 | ⚠️ | 打印降噪后连续 30 ping 不卡；但**关联失败几次后固件必卡**（`ordered send timeout`）|

### 当前的环境约束（本轮实测）

- AP 对**同一 2.4G BSS 的关联请求反复返回 `status_code=1`**（`zzz` 与 `zzz_24G` 都是），
  换新 MAC 也只在第 35 轮成功过一次；
- 每次关联尝试失败后，固件很快进入 `ordered send timeout ep0x4 cmd=0x8ed` →
  扫描 0 个 BSS → `SCAN-FAILED ret=-16`，只能**冷启动**恢复；
- 主机不在家（只有 WireGuard），**没有空口抓包能力**。

### 因此：RX 的最后一层（固件为什么不把数据帧交上来）在本环境下无法继续推进

需要的三选一（都是外部输入）：
1. 厂方 `nic_rx.c` / HAL RX 实现（源码包只给了头文件）；
2. 厂方驱动"带载荷"的命令抓包（`dbgLevel` 只给 id/len）；
3. 主机（或一台小机器）回到家里 2.4G 覆盖内做空口抓包，判定 AP 到底有没有把帧发给我们。
