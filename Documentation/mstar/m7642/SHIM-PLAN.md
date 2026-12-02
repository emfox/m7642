# 厂方一致性（shim）总表 —— 基于完整通读 `MT766x_Wi-Fi_Driver_Guide_v2.8`

> 目标：把厂方驱动与固件交互的**全部**要素列出来，逐条标出我们的实现状态，
> 剩下的按优先级补上。参数原文见 `guide28-params.txt`（73 条，全部已抽取）。

## 一、厂方向固件发的命令（从 `.ko` 全量枚举，70+ 条）

| id | 长度 | 厂方函数 | 我们 | 说明 |
|---|---|---|---|---|
| 0x05 | 4 | `nicConfigPowerSaveProfile` | ✅ 已加 | PM 模式，`Param_PowerModeCAM=0` |
| 0x07 | 64 | `secCmdSendAddRemoveKey` | ✅ | 密钥 |
| 0x09 | 0 | `wlanoidSetInfrastructureMode` | ✅ | infra 模式 |
| 0x0a | 68 | `wlanoidSetPacketFilter` | ✅ | RX filter（NDIS 位 0x0b）|
| 0x11 | 12 | `nicActivateNetwork` | ⚠️ 关（有害）| BSS 激活 |
| 0x12 | 116 | `nicUpdateBss` | ✅ | BSS_INFO |
| 0x13 | 136 | `cnmStaSendUpdateCmd` | ✅ | 扁平 STA 记录（`ucStaState=2`）|
| 0x16 | 12 | `nicPmIndicateBssConnected` | ✅ | BSS connected |
| 0x1c | 24 | `cnmChMngrRequestPrivilege` | ✅ | 信道特权 |
| 0x1d | 44 | `nicQmUpdateWmmParms` | ✅ | WMM 参数（`buf[41]`=SSID len）|
| 0x1e | 4 | `wmmCalculateUapsdSetting` | ⬜ 待加 | U-APSD |
| 0x1f | 4 | `wlanoidSetTxAmpdu` | ⬜ 待加 | TX AMPDU |
| 0x20 | 4 | `wlanoidSetAddbaReject` | ⬜ 待加 | ADDBA 拒绝 |
| 0x2a | 4 | `wlanKeepFullPwr` | ✅ 已加 | 保持全功率（指南默认 1）|
| 0x58 | 68 | `wlanoidNotifyFwSuspend` | ⬜ 待加 | 通知固件挂起/唤醒 |
| 0x70 | 284 | `wlanCfgParse`/`wlanFeatureToFw` | ⬜ 待加 | **整份 wifi.cfg 推给固件** |
| 0x0f | 56 | `rlmDomainSendDomainInfoCmd` | ⬜ 待加 | 域信息 |
| 0xc1 | 200 | `wlanoidSetMulticastList` | ⬜ 待加 | 组播地址表 |
| 0xfe | 116 | `wlanAdvCtrl` | ⬜ ? | 高级控制 |

## 二、指南里的 73 个参数（`guide28-params.txt` 全表）

**与 RX 相关、且必须由主机推给固件的**（固件侧能力位）：

| 参数 | 默认 | 含义 | 状态 |
|---|---|---|---|
| `AmpduRx` | 1 | RX AMPDU | 固件默认应为 1，**需 0x70 确认** |
| `AmsduInAmpduRx` | 1 | RX A-MSDU in AMPDU | 同上 |
| `VhtAmsduInAmpduRx` | 1 | VHT RX A-MSDU | 同上 |
| `HtAmsduInAmpduRx` | 0 | HT RX A-MSDU | 同上 |
| `SgiRx`/`LdpcRx`/`StbcRx`/`GfRx` | 1 | RX 能力 | 同上 |
| `Sta2gBw` | 0 | 2.4G 最大带宽 20MHz | 同上 |
| `Qos` | 1 | WMM | 同上 |
| `KeepFullPwr` | **1** | 不休眠 | ✅ 已用 `0x2a` |

**主机侧行为参数**（不影响固件命令，但影响我们驱动的能力上报）：
`StaHT/StaVHT/StaBw/Nss/MacOverride/MacAddr/...`

## 三、指南第 3 章的 iwpriv 调试命令（我们已有等价物）

| 厂方 | 我们的等价物 |
|---|---|
| `get_mcr/set_mcr` | `m7642_wtbl_poke` + 寄存器读写（**注意：读未确认寄存器会卡死**）|
| `stat` | `m7642_txstat` / `m7642_mib` |
| `get/set cfg` | 内核模块参数（`/sys/module/mt7615_common/parameters/`）|
| `Download FW/patch version` | `dmesg` 的 `N9 Firmware Version` |

## 四、按优先级要补的 shim

1. **`0x70`（284B，整份配置）** —— 最可能影响 RX 能力位；
2. **`0x1e`（U-APSD）** —— 若固件以为启用了 U-APSD 而主机没做，帧会滞留；
3. `0x1f`/`0x20`（AMPDU/ADDBA）、`0xc1`（组播表）、`0x58`（挂起通知）。

> 每加一条都要**单独关联一次**并判 `rx` / ARP，保持单变量。
