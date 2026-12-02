# `wlan_lib.c` 全部操作 vs 我们的实现（逐条比对）

来源：`ref/vendor-wifi/.../common/wlan_lib.c`（11720 行，159 个函数）。
命令号取自 `include/nic_cmd_event.h` 的枚举值；长度取自各函数里 `wlanSendSetQueryCmd` 的实参。

## 一、发命令的 19 个点

| 厂方函数 | 命令 | id | 长度 | 我们的实现 | 备注 |
|---|---|---|---|---|---|
| `wlanProcessCommandQueue` | ADD_REMOVE_KEY | `0x07` | 64 | ✅ | 四次握手依赖它 |
| `wlanUpdateBasicConfig` | BASIC_CONFIG | `0x02` | 12 | ❌ | `CMD_BASIC_CONFIG`（CSUM offload / native80211 / dbg level）|
| `wlanFeatureToFw` | GET_SET_CUSTOMER_CFG | `0x70` | 284 | ✅ | 键值对；布局编译期验证 |
| `wlanCfgParse` | GET_SET_CUSTOMER_CFG | `0x70` | 284 | ✅ | 同上 |
| `wlanLoadManufactureData` | **SET_PHY_PARAM** | **`0x31`** | **144** | ✅ | 原始 efuse；**命令号刚修正（原误发 0x48）** |
| `wlanLoadManufactureData` | SET_NVRAM_SETTINGS | `0x48` | **512** | ❌ | 数据来自 NVRAM 文件，**包里没有**该文件 |
| `wlanLoadManufactureData` | SET_PATH_COMPASATION | `0x43` | 2 | ❌ | 路径补偿，需 efuse 值 |
| `wlanLoadManufactureData` | SET_CHANNEL_PWR_OFFSET | `0x41` | 12 | ❌ | 分信道功率偏移，需 efuse |
| `wlanLoadManufactureData` | SET_EDGE_TXPWR_LIMIT | `0x36` | 4 | ❌ | 边带功率限制（2.4G）|
| `wlanLoadManufactureData_5G` | SET_EDGE_TXPWR_LIMIT_5G | `0x40` | 4 | ❌ | 5G 专用 |
| `wlanLoadManufactureData` | SET_80211AC_TX_PWR | `0x42` | 12 | ❌ | 各 AC 功率 |
| `wlanKeepFullPwr` | KEEP_FULL_PWR | `0x2a` | 4 | ✅ | 指南默认 1 |
| `wlanSendNicPowerCtrlCmd` | NIC_POWER_CTRL | `0x04` | 4 | ❌ | 芯片上下电控制 |
| `wlanQueryNicCapability` | GET_NIC_CAPABILITY | `0x80` | 0 | ❌ | 查询；mt76 用 UNI 版 |
| `wlanQueryNicCapabilityV2` | GET_NIC_CAPABILITY_V2 | `0x8a` | 0 | ❌ | 同上 |
| `wlanAccessRegister` / `wlanQueryPdMcr` | ACCESS_REG | `0xc0` | 8 | ❌ | 寄存器读写（我们有 debugfs 等价物）|
| `wlanDumpAllBssStatistics` | GET_STA_STATISTICS | `0x85` | 28 | ❌ | 统计 |
| `wlanCr4CorDumpTimeOut` | GET_LTE_CHN | `0x87` | 20 | ❌ | LTE 共存 |
| `wlanSendDummyCmd` / `wlanRxSetBroadcast` | DUMMY | `0x00` | – | ❌ | 开机握手用 |

**统计：19 条里我们实现了 5 条（`0x07` `0x2a` `0x31` `0x70` ×2），另在别处实现了 `0x05`/`0x09`/`0x0a`/`0x12`/`0x13`/`0x16`/`0x1c`/`0x1d`。**

## 二、`wlanAdapterStart` 的初始化顺序（159 个函数里的关键路径）

| 序 | 厂方步骤 | 我们的对应 |
|---|---|---|
| 1 | `nicpmSetDriverOwn` | mt76 的 `mt7615_init_hardware` |
| 2 | `nicInitializeAdapter` | `mt7615_init_device` |
| 3 | `nicInitSystemService` | 同上 |
| 4 | **`wlanInitFeatureOption`**（读 wifi.cfg）| ❌ 我们只在关联时发 `0x70` |
| 5 | `wlanCfgSetDebugLevel` | `m7642_mcu_dbg_setup` |
| 6 | `nicTxInitialize` / `nicRxInitialize` | mt76 的 tx/rx 初始化 |
| 7 | `halHifSwInfoInit` | – |
| 8 | **`wlanWakeUpWiFi`** | `mt7615_mcu_set_drv_own` |
| 9 | `wlanSetChipEcoInfo` | `mt7615_mcu_set_sku`? |
| 10 | `nicDisableInterrupt` / `nicTxInitResetResource` | – |
| 11 | **`wlanDownloadFW`** | `mt7615_load_n9` |
| 12 | `wlanCheckWifiFunc` | – |
| 13 | **`wlanQueryNicResourceInformation`** | ❓ |
| 14 | **`wlanSendDummyCmd`** | ❌ |
| 15 | **`wlanQueryNicCapability`** | mt76 用 UNI 0x16/0x17 |
| 16 | `wlanUpdateNicResourceInformation` | ❓ |
| 17 | `wlanPrintVersion` | dmesg 版本行 |
| 18 | **`wlanUpdateBasicConfig` (`0x02`)** | ❌ |
| 19 | `wlanUpdateNetworkAddress` / `nicApplyNetworkAddress` | `mt7615_mac_set_default_filter` |
| 20 | **`wlanLoadManufactureData`**（`0x31` `0x48` `0x41` `0x42` `0x43` `0x36`）| 部分（`0x31`）|

## 三、结论（下一步的方向）

**我们缺的是"初始化期的一整组功率/校准参数"**：`0x48`(512B NVRAM) `0x41` `0x42` `0x43` `0x36`，
以及 `0x02` basic config、`0x00` dummy 握手、`0x04` 电源控制。

其中最值得补的两条：
1. **`0x31`（已改对号）** —— 原始 efuse，144 字节；之前发错成 `0x48`，等于固件从未收到校准；
2. **`0x48`（512B NVRAM）** —— 数据源是 `prNvramSettings`，包里没给文件，但**可能可以从 efuse 推导**
   （`WIFI_CFG_PARAM_STRUCT` 的头部是版本号 + 功率表，mt76 的 `eeprom.data` 里可能已有一份）。

## 四、`0x48`/`0x41`/`0x42`/`0x36`/`0x43` 的数据来源（重要）

`struct REG_INFO`（`include/wlan_lib.h:825`）里写着：

```c
struct NEW_EFUSE_MAPPING2NVRAM *prOldEfuseMapping;   /* 由 NVRAM 数据映射而来 */
uint8_t aucNvram[512];                               /* 512 字节 NVRAM 原始块 */
struct WIFI_CFG_PARAM_STRUCT *prNvramSettings;       /* 它的解析视图 */
```

而 `wlanLoadManufactureData()` 里所有功率/校准命令都从 `prRegInfo->prOldEfuseMapping` 取值：

```c
kalMemCopy(&rCmdNvramSettings.rNvramSettings,
           &prRegInfo->prNvramSettings->u2Part1OwnVersion,
           sizeof(struct WIFI_CFG_PARAM_STRUCT));
ASSERT(sizeof(struct WIFI_CFG_PARAM_STRUCT) == 512);
```

⟹ **这 5 条命令的数据全部来自「NVRAM 文件」（厂方的 `EEPROM_MT7663.bin` 一类），而包里没有这个文件**
   （`FW/` 只有 `WIFI_MT7663_RAM_CODE` 和 `mt7663_patch_e2_hdr.bin`）。

### 所以能做的和不能做的

| 命令 | 数据来源 | 能否忠实实现 |
|---|---|---|
| `0x31` SET_PHY_PARAM (144B) | **芯片 efuse**（`prRegInfo->aucEFUSE`）| ✅ 能 —— 我们有 `dev->mt76.eeprom.data` |
| `0x48` SET_NVRAM_SETTINGS (512B) | NVRAM 文件 | ❌ 文件缺失 |
| `0x41`/`0x42`/`0x36`/`0x43` | NVRAM 文件（映射后的功率表）| ❌ 文件缺失 |

**结论**：`0x31` 是唯一能忠实实现、且恰好就是"射频校准"的那条 —— 而它之前**从未真正送达**
（命令号错发成 `0x48`）。其余 5 条要等拿到 NVRAM 文件才能做对，否则就是瞎填（不做）。
