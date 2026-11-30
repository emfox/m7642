# TODO — 唯一入口：现状 + 下一步 + 未完成清单

> **本文件是交接入口**（2026-11-30 19:xx 汇总）。原来的 `HANDOFF.md` / `HANDOFF-NEXT.md` /
> `NEXT-SESSION.md` / `PROGRESS-REVIEW.md` 已**清理**：还有用的并到这里，其余删除
> （旧文本在 git 历史里：`git log --diff-filter=D -- Documentation/mstar/m7642/`）。
>
> 规则 [RULES.md](RULES.md)（**不改**）｜事实 [confirmed-facts.md](confirmed-facts.md)
> ｜镜像台账 [BASELINES.md](BASELINES.md)｜逐轮记录 [UPSTREAM.md](UPSTREAM.md)
> （**§136–§143 = 当前任务线**）｜路径与工具 [paths.md](paths.md)｜文档索引 [index.md](index.md)

## 0 现在在这里（2026-11-30 20:0x 实测）

| 项 | 状态 |
|---|---|
| 板子 | ✅ 活着，跑 `m7642-wifi118.img`，shell 在 **2323**（2324 也在） |
| 板子 IP | `192.168.10.61`；主机 `192.168.10.100` |
| `preflight.sh` | ✅ 全 PASS（`OK -- safe to flash`） |
| env（`recoverycmd`/`stagecmd`） | ✅ 已恢复；`tvstate` 0 MISMATCH |
| BCB | ✅ 干净；**`wifi118` 起 `/init` 每次开机自动清**（先等 30×1 s 等分区节点）∴ 不会再锁死 |
| `/data/local/root` | ✅ **Debian ▪ trixie 13.8 / arm64**（212 MB），`/init` 探针出 `CHROOT_OK` + `13.8`；`iw 6.9`、`wpa_supplicant`、`sshd`、`sysvinit`、`nc`、`socat` 全在 ⟹ **阶梯第 5、6 步成立** |
| 缺的 | `/sbin/init` 现在是 **sysvinit 二进制**，没有我们的"挂 proc/sys/dev + 起 shell"逻辑 ⟹ 阶梯第 7 步 |

> 探针门槛（`initramfs/init.c`）：**`/data/local/root/bin/sh` 存在即触发**，不需要 `m7642_debian_root=1`。
> 探针在子进程 `chroot` 跑几条命令写 `/trace-debian`；**PID 1 始终是 busybox init**。
> ⚠️ **要进我们的内核，必须先 `dd` 镜像进 recovery 槽**（Android 起来后 recovery 槽会被恢复成原厂）。

## 1 ★ 下一步（阶梯第 7 步）：给这棵树一个能跑的 `/sbin/init`

目标：**手动 `chroot` 跑它不崩**，且它能（a）挂好 `/proc /sys /dev /dev/pts /run /tmp`、
（b）在 **2323/2324** 上开出 Debian 的 shell、（c）可选起 `sshd`。第 8 步才让 `/init` 真 `switch_root`。

```sh
# 树里的 netcat-openbsd 不支持 -e，用 socat（已装）——这是最省事的两条监听
R=/data/local/root
su -c "cat > $R/sbin/init.debian <<'EOS'
#!/bin/sh
mount -t proc     proc     /proc
mount -t sysfs    sys      /sys
mount -t devtmpfs dev      /dev 2>/dev/null
mkdir -p /dev/pts /dev/shm /run /tmp
mount -t devpts devpts /dev/pts
mount -t tmpfs  tmpfs  /dev/shm
mount -t tmpfs  tmpfs  /run
hostname m7642-debian 2>/dev/null
for p in 2323 2324; do
  socat TCP-LISTEN:\$p,fork,reuseaddr EXEC:/bin/sh,pty,setsid,stderr &
done
[ -x /usr/sbin/sshd ] && /usr/sbin/sshd
exec /bin/sh -c 'while :; do sleep 3600; done'
EOS
chmod +x $R/sbin/init.debian"
```

**验证顺序（每步都不许跳）**：
1. `sh -n` 语法：`chroot $R /bin/sh -n /sbin/init.debian`
2. Android 里**直接跑它**（`chroot $R /sbin/init.debian`，会占 2323）⟹ 板子仍响应、`nc 192.168.10.61 2323` 给的是 **Debian 的 shell**（`cat /etc/debian_version` = 13.8）
3. 才谈第 8 步：`/init` 里真的 `switch_root`（**单独一次改动 + 单独验证**，`RULES §7`）

**已知要素**：我们的 `/init` 已经把 `eth0` 配好（`192.168.10.61/24` + 默认路由），
所以 `switch_root` 之后网络仍在（内核侧状态），不用在 Debian 里重新配 DHCP。

<details><summary>已完成的第 5、6 步（留作复现）</summary>

```sh
# 主机（forky）：suite 是位置参数；arm64 需要 qemu binfmt（重启会丢，见 confirmed-facts）
mmdebstrap --arch=arm64 --variant=minbase --skip=check/qemu \
  --include="sysvinit-core,openssh-server,iw,wpasupplicant,netcat-traditional,socat,iproute2,iputils-ping,ca-certificates,bash" \
  trixie rootfs-trixie.tar                     # 206,589,440 B / 445 s
adb push rootfs-trixie.tar /data/local/tmp/     # 19.7 s @ 10 MB/s
# 板上（Android, root）——**先 umount 三个挂载点再 rm -rf**（不然会删掉 Android 自己的 /dev）
su -c 'R=/data/local/root; BB=/vendor/bin/busybox
  $BB umount $R/dev; $BB umount $R/sys; $BB umount $R/proc
  $BB rm -rf $R; $BB mkdir -p $R
  $BB tar -xf /data/local/tmp/rootfs-trixie.tar -C $R; $BB sync'   # 11 s, 212 MB
FAST=1 WAIT_S=180 tools/host/run-image.sh wifi118
printf 'cat /trace-debian\n' | nc -q 20 192.168.10.61 2323      # CHROOT_OK / 13.8 / aarch64 / arm64
```

</details>

## 2 阶梯总表（每步都有判据）

| 步 | 做法 | 判据 | 状态 |
|---|---|---|---|
| 5 | rootfs 上板 + `/init` 探针 | `/trace-debian` 出 `CHROOT_OK` + 版本号 + `arm64` | ✅ 19:1x（bookworm）/ 20:0x（trixie 13.8） |
| 6 | 装 `sysvinit-core openssh-server iw wpasupplicant netcat-traditional socat`（**主机 `--include` 打进 rootfs**，板上零网络） | `iw 6.9`/`wpa_supplicant`/`nc`/`init`/`sshd` 可见 | ✅ 20:0x |
| 7 | 写 `/data/local/root/sbin/init`（挂 proc/sys/dev + 起 2323/2324 shell） | 手动 `chroot` 跑它不崩 | ⏳ §1 |
| 8 | 才考虑让 `/init` 真的 `switch_root` | 单独一次改动 + 单独验证 | ⬜ |
| 9 | WiFi：`iw dev wlan0 scan`（那时才有真 `iw`） | 扫到 AP | ⬜（先解 §4 的超时） |

## 3 电源/刷机的硬规矩（今天一整天换来的；`RULES §2/§6` 之外的补充实测）

1. **`tvpower.sh` 只发红外** ✗ `off` 与 `on --force` 完全同动作 ✗ **不会断电** ⟹ 用 `tools/host/powercycle`（插座 off → 12 s → on → 5 s → IR POWER）。
2. **recovery 状态下单发红外不响应** ✗ 必须切**插座**。
3. `prop-get siid=2 piid=1` 读的是**插座带电**，不是电视电源状态。
4. **写到 `/data` 后必须 `sync` + 回读尺寸**，否则断电后文件变 **0 字节**（两次 194 MB 白传的根因，不是 Android 清理）。
5. `/init` 在 **0.72 s** 跑，分区节点 **1.83 s** 才出现 ⟹ 碰分区前自己等（`wifi116` 就是这么废掉的）。
6. 判"起不来"必须有**介质读数**（`bb-read.sh` 的 boot 号 / `M764` 魔数），不拿 `NO RETURN` 当结论。
7. **不要再提串口**（`RULES §7`）；**不要改 `RULES.md`**（事实写 `confirmed-facts.md`）。

## 4 WiFi 现状（调了一整夜，只剩一个超时）

* ✅ USB 栈：端点不再 halt（异步有序发送，来自厂方 `glUsbSubmitURb`）、不需要 `usb_clear_halt`
* ✅ 固件下载：`FW_SCATTER` 必须走 **ep4**（走 AC_BE 会吞两块后卡死）
* ✅ `up` 不再挂死：`flush_work` → 有界轮询；worker 不再卡死：`usb_kill_urb` → `usb_unlink_urb`
* ✅ 扫描命令被固件接受：厂方 **1188 字节、legacy CID 3**（信道表 @0xA0 每项 2 B、数量 @0xE0）
* ❌ **剩下一个**：`MT_VEND_READ_EXT/0x63` 读 `0x9830` 永远超时 ⟹ `up rc=1`
  —— 已排除：请求参数（与厂方逐字节相同）、超时（1000 ms 更慢）、PHY、寄存器映射、
  ack 请求、PSE/ASE。下一步：**`usbmon` 对比**（`CONFIG_USB_MON`/`DEBUG_FS` 已编进 `wifi118`，
  但自测脚本的 usbmon 抓包还没验证过）

## 5 速查：东西在哪

| 东西 | 位置 |
|---|---|
| 最新镜像 | `~/coding/m7642-build/out/m7642-wifi118.img`（ext4+quota、安全 `/init`、自动清 BCB、usbmon） |
| 已验证基线 | `m7642-net75.img`（md5 `ab329e75…`，preflight 只认它） |
| initramfs 源 | 仓库 `initramfs/init.c` + `initramfs/etc/*.sh`；**改了必须手工 `aarch64-buildroot-linux-gnu-gcc -static -O2 -o init init.c`**（`build-image.sh` 不编它） |
| 电源脚本 | `tools/host/{poweroff,poweron,ir-switch,powercycle,_mihome.sh}` |
| 上游补丁 | `Documentation/mstar/m7642/upstream/`（eMMC 分区表解析器已就绪；USB/PHY/mt76 按用户决定**暂缓**，等 WiFi 通了再复核） |
| 救援包 | `~/coding/m7642-build/backups/fix/rescue-fast.bin`（47,263,776 B，md5 `7e8ef7a7…` ✓ 与 `RULES §6` 一致） |
| 被锁死时 | U 盘救援：改名 `V8-T652T03-LF1V147.bin` 放 U 盘根，**关机状态按住机身电源键**插电 10–15 s |
| 构建树怎么选 | `linux-735-base`=基线（`--check`）／`linux-735-fs`=文件系统实验（`--with-fs`）／`linux-735-wifi2`=WiFi（`--with-wifi`）／`linux-735-wifi`、`linux-735-net`=旧，弃用或仅作基线 |

## 6 未完成/未测/待整理清单

> 每项都标了出处，动手前先读那一节。标 ⚠ 的是陈旧项，别重做。

### A. 目标层（roadmap 五项里还差的两个半）

- [ ] **目标 4 网络：WiFi 关联未通** —— 见 §4；有线网（RJ45）已通（基线 `net75`）
- [ ] **目标 2 长时运行** —— 观测通道（dmesg + 介质黑匣子）已就绪，正式的"跑 N 小时"没做过
- [ ] 目标 1 的收尾：`vendor`/`tvservice` 等分区是否也 ext4、有没有加密段，只抽查过一部分

### B. 内核/驱动层未测与未处理

**eMMC**（[emmc.md](emmc.md)、[static/L-ext4-path.md](static/L-ext4-path.md)）

- [ ] 读路径缺厂方的 `if (dmalen >= 0x200)` 保护（写路径已补）——`dmalen<512` 时 `JOB_BL_CNT=0`，控制器"零块完成、不报错"
- [ ] 四行 `while(1)` 有界化补丁在 `probes/pending/m7642-fcie-stuck-bound.patch`，**还没合进树**
- [ ] ADMA / 中断 / 异步 IO 三个开关现在是 0（厂方生产是 1）：要不要回到厂方配置没有结论
- [ ] 关写缓存（`CONFIG_M7642_DISABLE_CACHE`）只在 `--with-fs` 里开；要不要进基线没定
- [ ] 写压力没测：多块/跨页/非对齐/大量小文件；`fsync` 4 KiB ≈ 1 s 的量级在真实负载下可接受与否未知

**ext4**

- [ ] `system` 分区上 `open("/mnt/build.prop")` 返回 `ENOENT`（`bbf11`）——路径/`noload` 哪个原因没查
- [ ] 只验过 `p26`（userdata）的 rw；`system`/`vendor`/`cache` 的挂载与文件浏览没做
- [ ] 崩溃一致性：异常断电后 ext4 能不能干净起来（现在每次都是硬复位）
- [ ] `MMCDBG: __mmc_switch` 每 5 s 刷屏（驱动调试打印）—— 应关掉

**SMP**（[static/M-smp-psci.md](static/M-smp-psci.md)）

- [ ] 热插拔（`cpu_off`/`cpu_on`）没测
- [ ] 4 核下的稳定性/功耗/EMMC 并发没测（`smp2` 只证明"起来了"）
- [ ] ⚠ `smp.md` §七 那三条（邮箱路线）已被 M 文取代：厂方根本不走邮箱

**USB / WiFi**（[static/N-wifi-miu.md](static/N-wifi-miu.md)、[USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md)）

- [ ] WiFi 关联（同 A 组第一条）
- [ ] `hcd->has_tt`、MIU write-wait ECO、`ehci_mstar_drain_writes()` 三处改动**都已 A/B 证明不是原因**，要不要保留/回退没有结论
- [ ] `m7642_xiu`（XIU 超时→panic→交接）**从没真正触发过**，等于未验证
- [ ] 厂商内核有 **4 个 EHCI 实例**，我们 DTS 只描述 1 个；是否需要多实例没评估
- [ ] mt7663 固件只有厂方 blobs 改名版（`_rebb`），mt76 格式的 `mt7663pr2h.bin` 缺失；换固件的行为未知

### C. Debian 用户空间这条线（当前主线）

- [ ] 阶梯第 6–9 步（§1–§2）
- [ ] rootfs 的长期位置：`/data/local/root` 与 Android 共用 userdata；`/data/local` 不会被清理（已确认），但**单独分区/U 盘**更稳 —— 没有结论
- [ ] `build-essential`（≈250 MB）在 Arch 上装过一次成功，但**没进台账**；需要 gcc 时再装，别一次全装
- [ ] 在**我们的内核**里跑 `apt` 仍需先 `date -u -s`（开机是 1970）；在 **Android 里 `chroot`** 则不用（系统时钟是 NTP 准的）—— 19:0x 已按后者做，见 §1

### D. 工程/构建层

- [ ] `patches/kernel-series/` 与当前树**已漂移**：bootargs、`ehci-mstar.c`、mt76 里的 `pr_info`/开关都在树里但不在 patch 里（`patches/README.md`）
- [ ] `preflight.sh` 只校验 `linux-735-base` 与 `linux-735-wifi`；**新树 `linux-735-wifi2` / `linux-735-fs` 没纳入**，而 `linux-735-wifi` 已弃用
- [ ] `tools/host/wifi-round.sh` 仍指向旧 wifi 树
- [ ] `probes/configs/` 有 20+ 份配置，多数是历史；应挑出正式四份并给其余标注"历史"
- [ ] `logs/*.log`（几百个未跟踪文件）要不要归档/清理，没有定论
- [ ] `tvpower.sh status` 里 ping 的是 `192.168.10.60`（旧地址），应改 `${TV%:*}`

### E. 文档自身需要修的地方

- [ ] `smp.md` 顶部缺一句"§三/§七/§八 的邮箱结论已被 [static/M-smp-psci.md](static/M-smp-psci.md) 取代"
- [ ] `emmc.md` 的 mount 一节已加更正抬头，但**正文里的旧结论没删**
- [ ] `wdt-beacon.md` 已被 [vendor-wdt-xiu.md](vendor-wdt-xiu.md) 取代，缺指针
- [ ] `index.md` 的"必读四件"与"当前主线"仍停在 11 月中的目标（已顺手改到本文件，但"可背下来的几条"未复核）
- [ ] `discipline.md` 只剩指针（正常）；`paths.md` 里"仓库收什么"与现状有出入（`probes/` 里有 `.o`）
- [ ] `ramoops.md`、`usb.md`、`usb-port.md` 各有一处"未…"需要确认是否仍然成立
- [ ] 历史文档里对已删除 `HANDOFF.md` 的引用（`static/C-recovery.md`、`static/A-container-audit.md`、
      `static/L-ext4-path.md`、`confirmed-facts.md:9338`）别追着修，语义是"当时那份交接单"，
      原文见 `git log --diff-filter=D -- Documentation/mstar/m7642/HANDOFF.md`

### F. 老文档里还开着的探索项（与当前目标无关，按需再做）

出处 | 项 | 状态
---|---|---
`hdmi.md` §七 | 探针加字宽读、找 `0x2E7000` 时钟、判定 RX/TX | 未做（显示已由 simplefb 顶上）
`pm51-standby.md` §七 | `/proc/mstar_lp_standby` 进出待机、唤醒键表、上电即待机的原因 | 未做
`mboot-bootmode.md` §九 | U 盘自动刷机验证、Env 分区名、`get_boot_status_from_mtd0` | 部分未做
`recovery-stick.md` §七 | A 盘/B 盘验证、mboot 认的文件名 | 未做（救援走官方包已验证，不紧急）
`ir-and-recovery.md` §八 | mboot 反汇编定位 `get_boot_mode_from_mtd0`、U-Boot env 偏移、TFTP 附加文件 | 未做

## 7 每次接手前的三件套

```sh
tools/host/preflight.sh        # 必须 OK（Android 在跑时）
tools/host/tvstate.sh          # 必须 "matches the baseline"
tools/host/tvpower.sh status   # 每发之前必须是 android: up（我们在自己内核里时必为 not reachable，属正常）
```
