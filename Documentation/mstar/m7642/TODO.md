## ★★★ 2026-12-03 18:4x —— **数据面已打通（本文件以下的历史内容全部过时）**

```
ping -I wlan0 192.168.10.1     → 6/8 收到（RTT 2.7~109 ms）
ping -I wlan0 192.168.10.100   → 3/4 收到
TCP 到 192.168.10.100:3080     → TCP-OK
ip -s link: RX 149496 字节 / 685 包；TX 9042 字节 / 81 包
m7642_txstat: submit 87 done 87（零滞留）
```

**根因（两个寄存器组与厂方不同，靠 `m7642_reg_rd` ↔ 厂方 `get_mcr` 逐地址对比找出）**：

| 寄存器 | 厂方 | 上游 |
|---|---|---|
| `MT_DMASHDL_Q_MAP(0/1)` | `0x44443210` / `0x44444444` | `0x42104210` / `0x42104210` |
| `MT_DMASHDL_REFILL` | `0xffe0000c` | `0xffe00006` |
| `MT_DMASHDL_PKT_MAX_SIZE` | `0x00100001` | `0x00080001` |
| **`UDMA_WLCFG_1.RX_AGG_PKT_LMT`** | **30** | **1** |

关键开关：`dmas_vendor=1`（默认）。详见 `SUCCESS-2026-12-03.md`。

**遗留优化**：丢包率 25~40%、RTT 抖动大 ⟹ 值得调速率/聚合；不影响连通。

## 2026-12-03 07:4x —— ★ 恢复工作从这里开始

### 已确认
1. **卡死是我们在 AUTHORIZE 连发的 4 条命令造成**：
   `flat_sta_rec=0 feature_to_fw=0 pm_profile=0 keep_full_pwr=0` → 关联稳定、不卡死；
2. 稳定链路上 **RX 仍为 0**（`rx` 不涨、带数据的 URB = 0、ARP INCOMPLETE）；
3. 设备有 **4 个 IN 端点**（0x81 中断 / 0x82 bulk / 0x84 / 0x85），**mt76 只用 0x84+0x85**，
   厂方 HAL 的 `halRxUSBReceiveData` 用的是 "pipe 3" ⟹ **0x82 是未读端点，重点怀疑**。

### 下一步（按此顺序）
1. 用 debugfs `m7642_ep_probe`（写 `"2 2048"` / `"4 2048"`）在**稳定关联**下探 0x82；
2. 逐条加回那 4 条命令，找出卡死元凶，改成错开/只发一次；
3. 每次 ssh 先 `mount -t debugfs none /sys/kernel/debug`。

### 常用命令
- 推模块：`tools/host/push-kmods.sh`（自动判断 Debian/Android，并重启到新模块）
- 进 Debian：`tools/host/boot-file.sh wifi240`（Android 状态下也能跑）
- 冷启动：`tools/host/powercycle`（断电 10s→上电→3s→一次红外）
- 关联：`wpa_supplicant -B -i wlan0 -c /root/wpa43.conf -Dnl80211`（`zzz`，scan_freq=2412）

## 2026-12-02 22:2x —— ★★ 最新状态（覆盖下面所有旧版本）

### 已修好并验证（TX 完全正常）

| 提交 | 修复 | 验证 |
|---|---|---|
| `17f20fc94` | 组播帧不再要求 `MT_TXD5_TX_STATUS_HOST`（上游补丁）| 队列不再被组播帧永久堵死 |
| `3b51a0583` | `0x1d` 的 `buf[41]` = **SSID 长度**（厂方反汇编）| 10 单播+5 广播 → submit 13 done 13，队列全空 |

### 当前最佳配置

```
/local/m7642-extra-opts = vendor_uni=0 prefer_offload_fw=0 mixed_uni=0 wmm_early=0
```
- `wmm_early=0`：只在关联时发 `0x1d`（`sta_add` 时 SSID 还没设好，`buf[41]` 会是 0 → 又卡）；
- **必须冷启动**才能清掉卡死的 URB（重新关联不会清）。

### 关联环境（重要）

- **Omada 那套 AP 会拒绝我们**（`ASSOC-REJECT status 1`，换 MAC/关 HT/关智能漫游都无效）；
- **手机热点 `Xiaomi15`（ch11, WPA2）可以稳定关联**，`scan_freq=2462` 下 0 超时；
- 用热点时：板子设静态 IP `10.164.71.50/24`，网关 `10.164.71.56`（电话的 MAC = BSSID）。

### RX 仍不通（最后一块）

在 TX 完全正常的前提下：`rx ok=0 / FILL-FAIL=0`（ping 期间固件什么都不交），
EAPOL 能收、IP 数据收不到 ⟹ 固件内部的端口授权/数据提交逻辑，主机侧已无手段。

### 危险的 instrument（勿用）

- `0xCD CMD_ID_WLAN_INFO` 查询 → **MCU 卡死**；
- `regidx`/`regval` 读未确认寄存器 → 同样会卡死。

## 2026-12-02 13:2x —— ★ 当前正确做法（覆盖下面 12:4x 那一版）

### 结论先行
- **`no_5g` 必须关闭**（默认就是关）。它是之前 `ASSOC-REJECT status_code=1` 的真凶：
  去掉 5 GHz 频段后驱动生成的关联请求被 AP 判为无效。已实测对照（见 confirmed-facts 13:1x）。
- `/local/m7642-extra-opts` 应是：`vendor_uni=0 prefer_offload_fw=0 mixed_uni=0`（**不含 no_5g**）。
- 用户新建的 `zzz_24G`（独立 2.4G SSID）在正常驱动下**可以稳定关联**（已验证一次 COMPLETED）。
- RX 仍然是死的：稳定链路上 路由器 ping .250 依旧 0/6、板子 rx 不增长。
- `vendor_bss=1`（即发 `0x11`）**疑似会破坏关联/扫描**（第 36 轮出现 SCAN-FAILED -16 与连不上），
  需要干净复现再判定。

### 每轮的标准流程
1. `ping 192.168.10.61`；22=Debian / 5555=Android（Android 需写 BCB 再冷启动）。
2. 关联：`pkill wpa_supplicant; ip link set wlan0 up; sleep 3; ip addr replace 192.168.10.250/24 dev wlan0;
   wpa_supplicant -B -i wlan0 -c /root/wpa24g.conf -Dnl80211 -f /tmp/x.log` → 等 `Key negotiation completed`。
3. 判据 A：路由器 `ip neigh del 192.168.10.250 dev br-lan` 后 `ping -c4 .250`；板子 `rx` 前后对比。
4. 判据 B：`m7642_mib`（SDR3/SDR36 有效；SDR37 恒 0 不可用；注意 mac_work 会周期性清零）。
5. 单变量：一次只改一个 param，改完**必须重新关联**（很多 param 在关联时才读）。

## 2026-12-02 12:4x —— ★ 板子一上线就照这个顺序跑（用户已建好 2.4G-only SSID `zzz_24G`）

### 背景
- 用户新建了**只开 2.4 GHz** 的 SSID `zzz_24G`，用来绕开双频合一 `zzz` 的 band steering
  （那台 AP 会主动拒绝我们的 2.4G 关联：`AUTH-REJECT status_code=1 / auth_failures=2`）。
- 驱动侧已加 **`no_5g`** 开关（提交 `7f8f5ef16`）：在 `mt76_register_device()` 之前
  把 `phy.cap.has_5ghz` 清零，wiphy 里干脆不出现 5 GHz 频段，让 AP 只看到 2.4G 客户端。
- 当前 `/local/m7642-extra-opts` = `vendor_uni=0 prefer_offload_fw=0 mixed_uni=0 no_5g=1`。

### 步骤（每步都要留存证据）

1. **等板子上线**：`ping 192.168.10.61`；22 端口开 = Debian，5555 开 = Android（需写 BCB 再冷启动）。
2. **确认 5G 已隐藏**：`iw phy phy0 info | grep -c "Band 2"` 应为 0；
   `cat /sys/module/mt7615_common/parameters/no_5g` 应为 `Y`。
3. **建 `zzz_24G` 的 wpa 配置**（PSK 待确认；若与 `zzz` 相同则用 `zcbm2576`）
   → `/root/wpa24g.conf`，**不要**写 `bssid=`（独立 SSID 无需 pin）。
4a. **先试 `activate_bmc=127`**（本轮新增，见 confirmed-facts 2026-12-02 12:5x）：
   `echo 127 > /sys/module/mt7615_common/parameters/activate_bmc`，再关联；
   这是 `0x11` 的 `ucBMCWlanIndex`，固件靠它找组播/BMC 的 WTBL 表项（GTK 所在）。
4. **关联**：`wpa_supplicant -B -i wlan0 -c /root/wpa24g.conf -Dnl80211 -f /tmp/g.log`，
   等 `Key negotiation completed`；记 `wpa_state`。
5. **判据 A（RX 是否活）**：`awk '/wlan0/{print $3}' /proc/net/dev` 前后对比，
   同时在路由器侧 `ip neigh del 192.168.10.250 dev br-lan` 后 `ping -c3 192.168.10.250`。
6. **判据 B（MIB）**：`cat /sys/kernel/debug/ieee80211/phy0/mt76/m7642_mib` 前后对比
   （`SDR3 fcs_err`、`SDR36 txtime` 有效；**`SDR37 rxtime` 已证实恒为 0，不可用**）。
7. **若 RX 通了**：`ping -I wlan0 192.168.10.1` → 目标达成，立刻更新 BASELINES 并标记 goal complete。

### 坑（已踩过）
- 红外 POWER 是**开关**，连按会把电视关掉；断电重开要"插头 off ≥12 s → on → **一次** IR"。
- 若电视没开，远程无法可靠点亮 —— 需要用户按一下遥控/机身键。
- `wifi-reboot` 热重启不一定能恢复 USB 设备；设备从总线上消失时只能**冷启动**。

## 2026-12-02 08:1x —— 工作方式变化：**主机已不在家（无嗅探能力）**

用户已上班，从单位远程连回家（主机经 WireGuard 到家里 LAN）。实测：
- 板子 `192.168.10.61` 可达（~17 ms）、路由器 `192.168.10.1` 可达（~15 ms）；
- 主机 WiFi 在单位网（172.21.23.162），**不在家里 2.4 GHz 信道上** ⟹ `aircap.sh` / `unicast-cap.sh`
  这类空口抓包**暂时无法使用**；
- 电源（`powercycle`）与红外（`ir_power`）都走云端，远程可用；Android 的 adb（`:5555`，走 eth0）也可用。

⟹ 之后的实验必须**不依赖空口**：一切判据来自板子自身、路由器侧计数、以及厂方二进制静态分析。

## 2026-12-02 07:3x —— 暂停（用户上班）· 从这里继续

### 现在的状态（板子已处于干净可用状态）

- 板子：Debian 已启动，厂方固件 `7663mp1827 (2023-04-21)`，wlan0 存在但**未关联**；
  开机约 2 分钟，负载正常。
- 配置：`/local/m7642-extra-opts` = `vendor_uni=0 prefer_offload_fw=0 mixed_uni=0 vendor_bss=1 flat_sta_rec=1`。
- 本次会话最终结论：**TX 已通**（路由器 ICMP 计数器证明单播到达局域网并收到回包）；
  **RX 仍然全死**（netdev 累计 2 个包，任何来源都收不到）。
- 稳定性：所有每帧打印已挂到 `mt7615_common.dbg`（默认关）；30 个 ping 不卡。

### 一上班就能做的三件事（按价值排序）

1. **请用户在 AP 上关掉 band steering，或建一个只开 2.4 GHz 的 SSID**（如 `zzz24`）。
   现在的 `zzz` 是双频合一，AP 会拒绝我们（`AUTH-REJECT status_code=1`）；
   临时绕过办法已验证：关联前换 MAC（`ip link set wlan0 address b8:ab:62:09:23:7a`）。
2. 有了稳定的 2.4 GHz BSS 后，**把主机和板子放到同一台 AP**，用 `aircap.sh` 抓空口，
   看 AP 到底有没有把单播帧发给电视（判据：FromDS 帧 addr1 = 我们的 MAC）。
   这是区分"固件不交上来"与"AP 根本没发"的最后一个判据。
3. 若确认 AP 有发、我们没收到：继续查固件的 RX 路径（重点：legacy `0x0A SET_RX_FILTER` 的**真实掩码值**
   —— 厂方稳态流里它在反复重发，说明它随状态更新）。

### 已知坑（别重复踩）

- **不要用 `regidx`/`regval` 读未确认的寄存器地址**：本轮我用它读 MIB（0x820fd014）直接把板子读卡死，
  只能电源循环恢复。
- 板子卡死的表现是"eth0 能 ping、22 端口 open，但 ssh 无响应"；恢复流程见 confirmed-facts 的 "设备恢复记录"。
- 反复 `pkill wpa_supplicant` 会让关联不可靠：一个配置只关联一次，必要时重启。


## 2026-12-02 00:3x 当前状态（下一步就接这里）

**数据面唯一的闸门已定位到"固件拒绝单播数据帧"**，驱动侧全部排除：

- 端点：0..5 全试（含 MCU 的 ep4、管理的 ep9）⟹ 无关；
- WTBL 表项：站点/BSS/0 全试（`force_wcid`）⟹ 无关；
- 速率/带宽/TX 状态/队列号：`fix_rate` 1/2/3、`tx_vendor` 1/4/8、`q0`、`retry1` ⟹ 无关；
- TXWI 的 FRAME_TYPE 编码与厂方一致（DW2 低字节 0x28）⟹ 无关；
- 管理帧走同端点同格式**正常** ⟹ USB/TXWI 路径本身没问题。

**下一步（按价值排序）**

1. 把 `0x1d (CMD_UPDATE_WMM_PARMS)` 的 44 字节布局**从反汇编解出来**（厂方是
   `BSS_INFO+0xfc` 起 43 字节整块拷贝），不要再猜——猜错会把固件搞挂。
2. 把厂方 STA 相关命令逐条对照完：`0x25`/`0x28` 等（我们只发了 0x13 扁平记录）。
3. 若两者都不动，再回到空口观测，但**必须把嗅探器放到电视那台 AP 旁边**
   （`aircap.sh` 会用"电视 AP 的 beacon 数"自检仪器是否有效）。

**已知陷阱（都踩过）**

- `q->ep` 是 `out_ep[]` 的**索引**不是端点号；本机 `out_ep=[4 5 6 7 8 9]`。
- TX 队列**严格按序**回收：一个 URB 不完成 = 整条队列死锁（`tail` 冻结）。
- `unlink_ms` 能救活队列，但中途 unlink 会把固件带进坏状态（`ordered send timeout`）。
- 板子 `eth0` 与 `wlan0` 同网段：`ping -I <地址>` 会走 eth0，必须 `-I wlan0`；
  wlan0 地址用 `.250`（DHCP 池 `.100-.249`，`.62` 是别的设备）。

# TODO — 唯一入口：现状 + 下一步 + 未完成清单

> **本文件是交接入口**（2026-11-30 19:xx 汇总）。原来的 `HANDOFF.md` / `HANDOFF-NEXT.md` /
> `NEXT-SESSION.md` / `PROGRESS-REVIEW.md` 已**清理**：还有用的并到这里，其余删除
> （旧文本在 git 历史里：`git log --diff-filter=D -- Documentation/mstar/m7642/`）。
>
> 规则 [RULES.md](RULES.md)（**§10 是 WiFi 专项，动手前必看**）｜事实 [confirmed-facts.md](confirmed-facts.md)
> ｜镜像台账 [BASELINES.md](BASELINES.md)｜逐轮记录 [UPSTREAM.md](UPSTREAM.md)
> （**§136–§143 = 当前任务线**）｜路径与工具 [paths.md](paths.md)｜文档索引 [index.md](index.md)

## 0 现在在这里（2026-12-01 19:0x）

> ### ★ 迭代方式已经变了（2026-12-01 20:0x，别再刷 recovery 槽）
> **从文件启动跑通了**：`mboot` 是 U-Boot 同族（有 `ext4load`/`setenv`/`saveenv`/`itest`/`bootm`），
> `recoverycmd` 已改成从 **userdata 的 `/local/boot/our.img`** 读镜像启动。
>
> ```sh
> tools/host/build-image.sh linux-735-net wifiNNN     # 10 s
> tools/host/boot-file.sh wifiNNN                     # 放进 userdata + 打 BCB + 切插座，约 2–3 min
> ```
>
> * recovery 槽**永远是原厂**了；换内核只是 `cp` 一个文件；
> * 镜像坏了**代价 0**：同一次上电就回 Android（实测，见下；`mmc erase.p misc` 在 `ext4load` 之前执行）；
> * 唯一不可恢复的是把 **env** 写坏（mboot 会回落到内置默认 env，起不来）⟹ 只用
>   `tools/host/boot-file.sh --env` 写（它先备份回滚块），并留着 U 盘救援包。
>
> 镜像路径已改成 **`/boot/our.img`**（Debian 视角；mboot 视角是 `/local/root/boot/our.img`）。
>
> **只改 `.ko` 时不要重编镜像**：`tools/host/push-kmods.sh`（装进 `/data/local/kmods` + 重启，约 2 min）。
> `--live` 在线重载**不可用**（接口起不来：`txpower 0.00 dBm` / `Failed to initialize driver interface`）。
>
> **自测（每次动过 env / 启动链之后都跑一遍）**
> ```sh
> tools/host/test-file-boot.sh all      # preflight + 好镜像起得来 + 坏镜像回落 + 恢复现场
> ```
> 实测结论（2026-12-01 20:5x）：装一个 4 KiB 随机文件当内核、打 BCB、切插座 ⟹ **同一次上电就回到 Android**，
> 且 `misc` 被清（证明 `recoverycmd` 跑过、`ext4load`/`bootm` 失败后 mboot 自己回落 `bootcmd`）。
> ⟹ **坏镜像的代价 = 0 次额外上电**。
>
> 两个工具（`boot-file.sh` / `test-file-boot.sh`）**Debian 和 Android 两种状态都能用**。
> 注意：统一用仓库自带的 adb，且每次调用前要 `adb connect`（两个 adb 会互相杀 server）。
> `--env-factory` 可以把 `recoverycmd` 换回原厂写法。

**WiFi 里程碑 1–3 全达成**（`wlan0` up ✓ / 扫描 ✓ / 关联+4 次握手+链路保持 ✓），
**第 4 步（拿 IP / ping）卡在"固件把数据帧交给 MAC 后空口上没有出现可接收的帧"** ✗
—— 细节与判据见下面 §1，规则见 [RULES.md](RULES.md) §10，事实见 [confirmed-facts.md](confirmed-facts.md)（最后一节 **18:2x–19:0x 是最近的**）。

> 上一轮（16:10–17:05）三件事：
> 1. ★ 修掉"开机就死"的真 bug：**固件下载后的 `usb_reset_endpoint()` 会打死 MCU 端点** ⟹ 新开关 `mstar_hif_reset_after_dl`，默认 0。
>    这一轮因此白烧 3 发（症状看起来像"内核起不来"）。
> 2. 修掉两个**插桩假阴性**：旧 `fix_rate` 被 `txwi[6]=0` 清掉（"固定 1 Mbps 已排除"无效）、mt7663 的 SKU 打印在提前 return 之后（从没跑过）。
> 3. 反汇编厂方 `.ko` 拿到**完整 TXD 布局**，把四处"只在数据帧上不同"的字段做成 `tx_vendor` 位 —— **六档 A/B 全部阴性**。
>    其中 `fix_rate=1` 让数据帧 PHY 与"能通的管理帧"完全一致仍不上空口 ⟹ **速率/PHY/带宽/WTBL 速率表都不是门**。
>
> 当前干净基线：**`wifi238`**（md5 `295aa3e3b2d2271d2318c5990fded4e5`），就是 `/boot/our.img` 里那一张
> （从文件启动、开机正常、关联 5 s、airtest 0）；`wifi231`/`wifi237` 是同一条线的前几级。

> 历史：08:20 那次"刷完起不来"**已查明**是 `/init` 没配默认路由（远程主机跨网段回不来），
> 已在 Debian 的 `init.m7642` 里补 `ip route add default via 192.168.10.1` 修好 ✓
> （早先"板子起不来/介质坏了"的判断全部作废）

## 1 ★ 现状与下一步（2026-12-01 17:0x 最终验证）

### 1.0 本轮之后**不要再做**的实验（都有实测对照）

速率 / PHY 类型 / 带宽 / WTBL 速率表（`fix_rate=1/2/3`）· TXD0 `ETHER_TYPE_OFFSET` · TXD2 `MAX_TX_TIME` ·
TXD5 TX 状态给 MCU · TXD3 `REM_TX_COUNT=30`（`tx_vendor=1/2/4/8`）· 固件下载后的 HIF reset（那是 bug，已关掉）。
判据与对照见 [confirmed-facts.md](confirmed-facts.md) 最后一节 §4 的表。


### 1.1 已验证成立（`wifi227`，板子当前状态）

```
0. MAC               : b8:ab:62:09:23:7c（efuse 真值，已删掉假 eeprom 文件）✓
1. wlan0 up          : flags=0x1003 ✓
2. 扫描              : 10 个 BSS / 7 个 SSID ✓（含 2437 MHz 的，说明换信道有效 ✓）
3. 关联 + 4 次握手   : wpa_state=COMPLETED，Connected to 68:dd:b7:0c:83:3b，freq 2412，RX 1432B/12pkts ✓
4. ping / 拿 IP      : ping 192.168.10.1 → 2 sent, 0 received ✗
```

### 1.2 第 4 步的**确切性质**（用 eth0 抓包证明，见 `tools/host/wifi-airtest.sh`）

**我们的 WiFi 数据帧从来没有上过空口**：
* 时刻保持关联、从 wlan0 ping 时，eth0 上能抓到其它设备的 ARP，**抓不到我们 MAC 的** ✓
* 同一时刻 `tx_packets` 在涨、USB URB 以 `status 0` 完成 ⟹ 帧交给了固件，**固件没发** ✓
* 管理帧（探针/关联/扫描）能发 ✓ ⟹ 只有"数据帧"这条路径不通 ✓
* 对照：**Android（厂方驱动 + 同一固件 + 同一芯片）2.4 GHz 正常上网**（`192.168.10.60`）✓

### 1.3 已排除（都有实测对照，别再重复）

端点(`all_hcca` 0/1) · 硬件队列号 · 加密(**`sw_crypto=1` 明文帧也不发**) · QoS(**`no_qos=1` 非 QoS 帧也不发**) ·
WTBL 密钥字节/cipher/PN/`RV`/`WPI_FLAG`(bit25/28 补过) · 速率表(`set_rates` 正常, HT MCS0) · 带宽(HT20) ·
MAC/校准(efuse 与 eeprom 文件都试过) · 固件三件套(与 Android 逐字节一致) · 监管域(已修 regdb，5G 可调谐) ·
`.sta_state`/AUTHORIZE 钩子(**已修**：mt7615 原来收不到 AUTHORIZED) · PMF · FT-PSK · 省电 ·
TXWI frame type/subtype(`word2=0x28` = QoS Data ✓) · 速率(固定 1 Mbps) · `URB_ZERO_PACKET`

### 1.4 新的参照物（本轮最大收获）

厂方驱动暴露了 WTBL 查询接口，**能在"能用的系统"上逐字段读表项**：

```sh
adb shell su -c '/vendor/bin/iwpriv wlan0 driver "get_wtbl 5"'
```

厂方 2.4 GHz 工作状态下：BSS 表项 idx4（`MUAR_Idx=14`、`KID:1 RKV:1 RV:1 WPI:1`）、
站点表项 idx5（`KID:0`、`BA Enable:0x81`、`QoS Enable:1`、`cipher_suit:4`、`NSS2_MCS15 BW40`）
完整输出存档在 [refs/vendor-wtbl-2g.txt](refs/vendor-wtbl-2g.txt) ✓
（另：把 Android 切到 2.4 GHz 的方法——`wpa_cli -p /data/vendor/wifi/wpa/sockets -i wlan0`
 + `set_network … scan_freq 2412` + `select_network`，eth0 全程在线不影响远程访问 ✓）

### 1.5 下一步候选（按信息量，2026-12-01 17:0x 重排）

0. **【已做，作废】TX 功率 SKU 表**：`wifi228` 那次实验**从没跑过** —— 打印在 `mt7663_set_txpower_sku()` 末尾，
   而 mt7663 在 `is_mt7663()` 分支里提前 `return`。现在打印在分支里（`wifi230` 起）：首次（init 早期、未定信道）
   算出 `tx_power=-6`，而工作状态 `iw dev wlan0 info` = `txpower 19.00 dBm` ⟹ **不能据此说功率表解成最低值**。
   如果还要查，就在**关联之后**再触发一次（`mac_work` 会周期性下发 SKU）并打印，不要用 init 早期那次的值 ✓
1. **【下一步第一件事】厂方 WTBL 的原始字**：`iwpriv wlan0 driver "get_mcr 0x820e0000"`（表项 +0x100，字 +4），
   在 **Android 关联成功时**读 idx 4/5，与我们的 `mt76_rr_copy` 同索引表项**逐字**对照 ⟹ 拿到位定义。
   （厂方 `get_wtbl` 是**固件解码**过的：`wlanoidQueryWlanInfo` → MCU `CMD_ID_WLAN_INFO 0xCD`，
   `.ko` 里没有任何 WTBL 位定义，所以之前"按字段名推位"的路走不通 —— 详见
   `~/coding/m7642-build/ref/vendor-wifi/analysis/vendor-wtbl-bits.md`）
2. **【已做】反汇编 `halTxUSBSendData` / `nicTxComposeDesc`**：报告在
   `~/coding/m7642-build/ref/vendor-wifi/analysis/vendor-tx-desc.md`，四处差异已做成 `tx_vendor` 位，**全部阴性** ✓
3. **【已排除】** 速率 / PHY 类型 / 带宽 / WTBL 速率表：`fix_rate=1`（1 Mbps CCK、BW20、非 AMPDU，与能通的管理帧同 PHY）仍不上空口 ✓
4. **【已做】** MAC 就是 efuse 真值 `b8:ab:62:09:23:7c` ✓
5. **剩下的方向**（本轮把 PHY 层整段排除之后）：**加密层**（WTBL 密钥的"有效/提交"语义、cipher 模式）与
   **STA 表项 / wcid 归属**。注意：`sw_crypto=1`（明文）那条对照**不能证伪加密**——AP 对明文数据帧本来就不转发，
   所以"明文也不通"只说明"AP 丢了它"，不说明"没上过空口"。

### 1.6 一句话现状（给下次的自己）

**里程碑 1–3 全部达成**（wlan0 up ✓ / 扫描 10 个 BSS ✓ / 关联+4 次握手 ✓）；
**第 4 步卡在"固件把数据帧交给 MAC 后空口上没有出现可接收的帧"**
（eth0 抓包证明广播帧没上桥、单播帧只发一次不被 ACK、URB 全部 status 0 完成），
而驱动↔固件交接面（STA 记录 / WTBL 密钥与 cipher / BSS cipher / 速率表 / 端点 / 队列号 /
TXWI 各字段 / 带宽 / 监管域 / MAC / 校准 / 固件版本）已全部核对且与厂方/上游一致 ✓



## 2 阶梯总表（每步都有判据）

| 步 | 做法 | 判据 | 状态 |
|---|---|---|---|
| 5 | rootfs 上板 + `/init` 探针 | `/trace-debian` 出 `CHROOT_OK` + 版本号 + `arm64` | ✅ 19:1x（bookworm）/ 20:0x（trixie 13.8） |
| 6 | 装 `sysvinit-core openssh-server iw wpasupplicant netcat-traditional socat`（**主机 `--include` 打进 rootfs**，板上零网络） | `iw 6.9`/`wpa_supplicant`/`nc`/`init`/`sshd` 可见 | ✅ 20:0x |
| 7 | `/data/local/root/sbin/init.m7642`（挂 proc/sys/dev/pts/run + socat 开 shell） | 试跑后 2325 上是 Debian shell（`13.8`/`iw 6.9`/`apt`） | ✅ 20:1x |
| 8 | `/init` 标记文件门 → `switch_root` 进 `/data/local/root` | PID 1 = Debian init、`/` = `mmcblk0p26`、2323 是 Debian shell | ✅ 20:3x（`wifi120`） |
| 9 | WiFi：`iw dev wlan0 scan` | 扫到 AP | ⬜ `wlan0` 仍 DOWN：ep0 在 `0x3eed` 超时后整条死掉（§1·B） |

## 3 电源/刷机的硬规矩（今天一整天换来的；`RULES §2/§6` 之外的补充实测）

1. **`tvpower.sh` 只发红外** ✗ `off` 与 `on --force` 完全同动作 ✗ **不会断电** ⟹ 用 `tools/host/powercycle`（插座 off → 12 s → on → 5 s → IR POWER）。
2. **recovery 状态下单发红外不响应** ✗ 必须切**插座**。
3. `prop-get siid=2 piid=1` 读的是**插座带电**，不是电视电源状态。
4. **写到 `/data` 后必须 `sync` + 回读尺寸**，否则断电后文件变 **0 字节**（两次 194 MB 白传的根因，不是 Android 清理）。
5. `/init` 在 **0.72 s** 跑，分区节点 **1.83 s** 才出现 ⟹ 碰分区前自己等（`wifi116` 就是这么废掉的）。
6. 判"起不来"必须有**独立读数**：现在 = ssh 进得去 + debugfs 里有 `m7642_wtbl_poke`（证明是我们这张镜像）；
   拿不到就用插座功率（logo ≈ 11.5 W）区分"卡在 logo"与"跑着但失联"。旧的 DRAM `M764` 报告页判据属于存档流程。
7. **不要再提串口**（`RULES §7`）；规则改在 `RULES.md`（它现在也随流程更新），事实写 `confirmed-facts.md`。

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
| 最新镜像（干净基线） | `~/coding/m7642-build/out/m7642-wifi238.img`（md5 `295aa3e3…`），同时就是板上的 `/boot/our.img` |
| **上机 / 回归** | `tools/host/boot-file.sh <tag>`（放 `/boot/our.img` + 打 BCB + 切插座，2–3 min）／`tools/host/test-file-boot.sh all`（启动链自测，必须全绿） |
| 旧流程（存档） | [static/OLD-recovery-slot.md](static/OLD-recovery-slot.md)：`run-image.sh` 刷 recovery 槽 + `M764`/probeRW 读回 |
| **快速迭代（不刷机）** | 编模块 → 推到 **p26 的 `/local/kmods`** → `tools/host/wifi-reboot.sh`（~2.5 min）。Debian 里 `findmnt /` = `mmcblk0p26[/local/root]`，所以要先 `mount /dev/mmcblk0p26 /mnt/p26` 再写 `/mnt/p26/local/kmods/`（**直接写 `/data/local/kmods` 会写进 Debian 自己的根，静默无效**）。用完必须删掉，否则一直盖住镜像里的模块 |
| 厂方反汇编报告 | `~/coding/m7642-build/ref/vendor-wifi/analysis/{vendor-tx-desc,vendor-wtbl-bits}.md` |
| 已验证基线 | `m7642-net75.img`（md5 `ab329e75…`，preflight 只认它） |
| initramfs 源 | 仓库 `initramfs/init.c` + `initramfs/etc/*.sh`；**改了必须手工 `aarch64-buildroot-linux-gnu-gcc -static -O2 -o init init.c`**（`build-image.sh` 不编它） |
| 电源脚本 | `tools/host/{poweroff,poweron,ir-switch,powercycle,_mihome.sh}` |
| 上游补丁 | `Documentation/mstar/m7642/upstream/`（eMMC 分区表解析器已就绪；USB/PHY/mt76 按用户决定**暂缓**，等 WiFi 通了再复核） |
| 救援包 | `~/coding/m7642-build/backups/fix/rescue-fast.bin`（47,263,776 B，md5 `7e8ef7a7…` ✓ 与 `RULES §6` 一致） |
| 被锁死时 | U 盘救援：改名 `V8-T652T03-LF1V147.bin` 放 U 盘根，**关机状态按住机身电源键**插电 10–15 s |
| 构建树怎么选 | **WiFi 线当前用 `linux-735-net`**（`wifi227`–`wifi231` 都是它；`--with-net` 配置）／`linux-735-base`=基线（`--check`）／`linux-735-fs`=文件系统实验（`--with-fs`）／`linux-735-wifi2`（`--with-wifi`）、`linux-735-wifi`=旧，未纳入 preflight |

## 6 未完成/未测/待整理清单

> 每项都标了出处，动手前先读那一节。标 ⚠ 的是陈旧项，别重做。

### A. 目标层（roadmap 五项里还差的两个半）

- [ ] **目标 4 网络：WiFi 关联未通** —— 见 §4；有线网（RJ45）已通（基线 `net75`）
- [ ] **目标 2 长时运行** —— 观测通道（dmesg + 介质黑匣子）已就绪，正式的"跑 N 小时"没做过
- [ ] 目标 1 的收尾：`vendor`/`tvservice` 等分区是否也 ext4、有没有加密段，只抽查过一部分

### B. 内核/驱动层未测与未处理

**eMMC**（[emmc.md](emmc.md)、[static/L-ext4-path.md](static/L-ext4-path.md)）

- [x] ★ **`max_segs=32` 但非 ADMA 只搬 `sg[0]`** —— 多段请求越界 DMA（32 MiB 写直接把整机打死、
      Debian 里 apt "半死"的真因）。已修（`max_segs=1`/`max_seg_size=64 KiB`，`wifi124` 验证：
      32/64 MiB 回读 md5 一致、100×4 KiB fsync 0 失败）⟹ 现在**正确**，但只有 ≈2 MB/s
- [x] ★ 验证：**Debian 里 `apt-get update` 现在 7 s 完成**（修复前 >10 min 后整机半死）✓
- [ ] **性能**：≈2 MB/s（厂方 >32 MB/s）。`ENABLE_FCIE_ADMA 1` 已试（`wifi125`/`#345`）✗
      —— 第一次 32 MiB 写就整机死，已回退；要么调通 ADMA 描述符路径，要么试
      `max_seg_size` 调大（仍保持 `max_segs=1`）+ `ENABLE_eMMC_INTERRUPT_MODE`。对照档 = `wifi124`/`wifi126`
- [ ] 板上**时钟**：Debian 起来是 1970 ⟹ 装包前要 `date -u -s`（或给 init 补一个时间源）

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
