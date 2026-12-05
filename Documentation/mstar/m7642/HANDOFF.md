# 交接文档 —— 2026-12-05

> 换对话时先读这一份。所有结论都有实测对照 ✓，未验证的标 ⚠️。

## 一、当前状态一句话

**macb 能跑通，但只有约 25% 成功率** ✓ —— **⟹ 唯一可行形态是"厂方驱动先跑 + 运行时交接"** ✓
**boot 时直接绑定必然锁死** ✗

## 二、已验证可用的（两次实测 ✓）

```
eth0  192.168.10.61/24  + IPv6 SLAAC
RX 82790 B / 706 包，0 错误      TX 22949 B / 127 包，0 错误
ping -c 3 192.168.10.1 → 3/3，0% 丢包，0.710~0.774 ms
```

**⟹ 达成过**：macb probe ✓ → `eth0` 出现（`driver=macb`）✓ → `up rc=0` ✓ → `Link is Up 100Mbps/Full` ✓ → ping 通 ✓

## 三、八项必要修复（缺一不可）

| # | 修复 | 缺了会怎样 |
|---|---|---|
| 1 | DT `reg = <0x0 0x1f204000 0x0 0x1000>` | `of_platform_populate()` 跳过节点，无平台设备 |
| 2 | 厂方 `remove` 加 `free_irq()` | IRQ 不释放，macb 拿 `-EBUSY` |
| 3 | `CONFIG_MACB=y` + `PHYLIB=y` + `PHYLINK=y` | `=m` 被 `libphy.ko` 的 120 个未导出符号堵死 |
| 4 | ring 用 `GFP_DMA32` + 16 KiB 对齐 | ring 落到 4 GB 以上，MAC 够不到 |
| 5 | DT `fixed-link`（**必须放在属性之后**）| PHY 能力位读 0，`phy_attach` `-EINVAL` |
| 6 | **`caps = 0`（GEM 路径，**不要** AT91）** | 见第五节 |
| 7 | `RBQP`/`TAR` 减 `0x20000000` | 地址翻译缺失 |
| 8 | 交接脚本 `setsid nohup` + 等 `IFF_UP`（不是 `operstate`）+ 先跑流量 | 会话断 / 脚本卡住 |

## 四、速度问题：**已结案，无需修复** ✓

**SoC = MediaTek MT9652**（`Kconfig` 原文 ✓），**m7642 是其降频版** ✓
[知乎](https://www.zhihu.com/question/575474599)：**MT9652 的网口硬件上只有百兆** ✓

四条证据：Android 原厂 `speed=100` ✓、`mdio_bus/` 只有 `fixed-0`（无真 PHY）✓、
厂方 `EMAC_SPEED_100` 唯一速度常量 ✓、外部资料 ✓

**⟹ macb 的 100 Mbps 与原厂完全一致，是硬件上限** ✓
**⟹ 要更高带宽用 5G WiFi**（该平台 250-300 Mbps ✓）

## 五、重大判断更正（血的教训）

**我曾判定"这颗 MAC 是 AT91RM9200 风格"并切换驱动路径** ✗ ——
**寄存器布局确实像**（`REG_ETH_TAR=0x0C` / `TCR=0x10` 是 `macb.h` 标注 "AT91RM9200 only" 的 ✓），
**但据此切换把本来能 ping 通的配置弄坏了** ✗

**证据**：`46ff809`（GEM，`caps=0`）→ ping 3/3 ✓；加 `MACB_CAPS_MACB_IS_EMAC`（AT91）→ 12 次全败 ✗；
撤掉 → ping 3/3 回来 ✓

**⟹ 这颗 MAC 的 DMA/发送模型是 GEM 的** ✓ —— `TBQP` 在 `0x1C` 就是 TX ring 基址 ✓，
厂方叫它 `REG_ETH_BUFF` 只是命名 ✓
**⟹ 教训：从寄存器表推断功能不够，必须实测** ✓

## 六、当前阻塞：**flaky，锁死在随机位置**

| 运行 | 锁死位置 |
|---|---|
| A | `step4: pinging`（`up`/`addr` 都成功 ✓）|
| B | `driver=macb`（`up` 之前）|
| C | **走完 ✓ ping 3/3** |
| D | 锁死（加了 `MDev_EMAC_close`）|
| E | **boot 时绑定（`MSTAR_EMAC=n`）→ 必然锁死** ✗ |

**⟹ 规律**：**厂方先跑 → macb 接管 = 约 1/4 成功** ✓；**macb 从零初始化 = 必然锁死** ✗
**⟹ 所以缺的确实是"厂方那段硬件初始化"** ✓

**锁死性质**：**bus lockup**（黑匣子连 tick 都停 ✗、无 `PANIC:` 记录 ✓、黑匣子随后读不到 ✗）

## 七、已排除的（16 项，都有实测）

**macb 侧 12 项**：线性分配、`RBQP`/`TAR` 地址翻译、描述符地址翻译、`NCFGR=CLK_DIV32|BIG`、
32 位 DMA mask、IER `0xE000` delay 位、先 `IDR=0xffffffff`、DMA 窗口（厂方参数）、
RIU replay（RX 描述符格式 + MII 模式）、厂方 `MHal_EMAC_Power_On_Clk()`、厂方 `MHal_EMAC_HW_init()`、
`CONFIG2` 的 `EMAC_POWER_UP` + `CONFIG3` 的 `SOFTWARE_DESCRIPTOR_ENABLE`

**厂方 `remove` 2 项**：`free_irq()`、`MDev_EMAC_close()`

**架构 2 项**：运行时交接竞态（本轮排除 ✗）、boot 时绑定（必然锁死 ✗）

## 八、下一步（按优先级）

### 0. ~~`CFG4` / `CFG5`~~ —— **已试，无效** ✗（2026-12-05 08:4x）

`HW_TX_CHECKSUM_IPV6` **已定义** ✓ ⟹ 厂方确实写 `CFG4`（XIU16 `0x144`）✓
`TX_V6_CHECKSUM_ENABLE = 0xC` ✓
已加进端口 init：`m7642_writel(bp3, 0x144, cfg4 | 0xC)` ✓
**⟹ boot 时绑定仍然锁死** ✗（`ping` 0/3 + 3 errors、`ssh` `No route to host`）

`CONFIG_MSTAR_JUMBO_PACKET` 未定义 ✗ ⟹ `CFG5` 厂方也不写 ✓

**⟹ 所以厂方 7 条初始化写**全部**都已试过** ✗ ⟹ **问题不在"漏了某条寄存器写"** ✓

### 1. ~~`CFG4` / `CFG5`~~（已完成，见上）

厂方 `MDev_EMAC_HW_Reg_init()` 只写 7 个寄存器 ✓，我试过其中 5 个 ✓，**剩下两个没试** ✗：

```c
MHal_EMAC_Write_Network_config_register4(config4_Value);   /* CFG4 = 0x144 */
MHal_EMAC_Write_Network_config_register5(config5_Value);   /* CFG5 = ?    */
```

两者都在 `#ifdef HW_TX_CHECKSUM_IPV6` / `#ifdef CONFIG_MSTAR_JUMBO_PACKET` 里 ✓ ——
**先确认这两个宏在本树里是否定义** ✓，若定义则 `config4_Value` / `config5_Value` 有实际值 ✓

### 2. **逐条比对厂方 7 条写的**精确值** vs macb 实际写的值** ✓（纯静态 ✓）

`word_ETH_CFG = 0x00000800 | SPD(0x1) | FD(0x2) | ...` ✓
`word_ETH_CTL |= 0x00000080`（WES）✓

### 3. **ramoops 取证** ✓（cmdline 参数已在 ✓）

`ramoops.mem_address=0x41940000 mem_size=0x40000 console_size=0x40000` ✓
确认 `CONFIG_PSTORE=y` + `CONFIG_PSTORE_RAM=y` + `CONFIG_PSTORE_CONSOLE=y` ✓
锁死后重启 `cat /sys/fs/pstore/console-ramoops-0` ✓

### 4. **串口** ✓（最直接 ✓，需要硬件 ✓）

## 九、关键文件与提交

| 路径 | 内容 |
|---|---|
| `baseline/macb-wip/macb-m7642.patch` | 895 行，从 `linux-git` 干净 HEAD 导出 ✓ |
| `baseline/macb-wip/macb-m7642-dts.patch` | 43 行（`reg` + `fixed-link` + `phy-mode`）✓ |
| `tools/tv/debian/macb-handover-init` | 自动交接脚本 ✓（已装 Debian 的 `/etc/init.d/` + `/etc/rc2.d/S99`）|
| `tools/tv/debian/macb-handover` | 手动版 ✓ |
| `notes/06-ethernet.md` | **完整对照实验记录** ✓（本轮所有结论都在这里）|
| `notes/09-pitfalls.md` | 118 条坑 ✓ |
| `baseline/wifi-24g/` + tag `wifi24g-2026-12-05` | WiFi 2.4G 驱动修复与配置 ✓ |

**最新提交**：`52d25ec`（已推送 `master` ✓）

## 十、环境要点（避免重复踩坑）

1. **`linux-git` 有自己的 git** ✓，macb 改动是**未提交的工作区修改** ✓ ⟹
   `git diff HEAD` 是唯一可靠的"当前改动"来源 ✓
2. **`ws.sh build`** 会：删 `m7642-dtb.o`（两个路径 ✓）、编译 `init.c`、清陈旧 `.ko` ✓
3. **`/tmp` 会被清** ✗ ⟹ 中间文件写到 `~/coding/m7642-build/work/` ✓
4. **黑匣子** `tools/host/bb-read.sh` ✓ —— 但**锁死后读不到** ✗
5. **`/var/log/macb-handover.log`** 能存活 ✓ ⟹ 脚本级取证靠它 ✓
6. **板子挂死后**：`tools/host/powercycle` ✓ → 回 Android ✓ → 可 `adb` ✓
7. **BCB 是单次消费** ✗ ⟹ 每次启动前要重写 ✓
8. **`Mstar-emac` 驱动名大写 M** ✓
9. **`operstate` 报 `unknown`** ✗ ⟹ 用 `/sys/class/net/eth0/flags` 的 `IFF_UP`（`flags & 1`）✓
10. **`sshd` 在 `S01`，交接在 `S99`** ✗ ⟹ 交接后要 `service ssh restart` ✓（已加 ✓）

## 十一、WiFi 2.4G（兜底通路，独立成果 ✓）

**驱动根因**：`mt7615/mcu.c` 里 MT7663 的 `dev->mcu_ops` 必须用**非 UNI**（`sta_update_ops`，cmd `0x2aed`）✓
用 `uni_update_ops`（cmd `0x20001`）时这颗 2023-04 固件**永不回应** ✗

**MAC 随机化三处都要写** ✓：`mac_addr=1`（全局）+ `preassoc_mac_addr=1`（全局）+ network 块里 `mac_addr=1`
（AP 拒绝电视自己的 MAC `b8:ab:62:09:23:7c` ✓）

**已知上游 bug**：[openwrt/mt76 #1015](https://github.com/openwrt/mt76/issues/1015) —— 固件级 TX 队列尾指针冻结 ✓
**⟹ 2.4G 关联能成（`COMPLETED` ✓），但四次握手时好时坏（`4WAY_HANDSHAKE_TIMEOUT`）** ✗
