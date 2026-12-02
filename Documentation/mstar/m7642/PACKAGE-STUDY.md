# 那份付费包的整体研究：它是什么、代码怎么组织、缺了什么

## 一、包里到底有什么

```
MT7663_AARCH/
├── wlan_driver_f06ba7a_original/     WiFi 驱动 —— **被裁剪过**
│   ├── chips/        10 文件  412K   ✅ 有
│   ├── common/       12 文件  1.5M   ✅ 有
│   ├── include/      95 文件  1.8M   ✅ 有
│   ├── Makefile / Android.mk / Makefile.aarch
│   └── (mgmt/ nic/ os/ hif/ …… **全缺**)
├── bt_driver/        26 文件  744K   ✅ **完整**（含 MStar u-boot 集成）
├── FW/
│   ├── WIFI_RAM_CODE_MT7663.bin   (448K, 加密)
│   └── mt7663_patch_e2_hdr.bin    (278K)
├── wifi_mt7663.cfg                   ✅ 厂方真实配置（60+ 项）
├── MT766x_Wi-Fi_Driver_Guide_v2.8-无水印.pdf
└── README.md / PROJECT_INFO.md / run_analysis.sh
```

**注意**：卖家自己的 `PROJECT_INFO.md` 里列的目录树**包含 `mgmt/`、`nic/`、`os/linux/`**，
但实际发的只有 `chips/`、`common/`、`include/` —— 文档与实际不符。

## 二、WiFi 驱动的分层（从 Makefile 的 103 个对象反推）

| 层 | 对象数 | 代表文件 | 职责 | 我们有？ |
|---|---|---|---|---|
| `os/linux`（KAL 适配层）| 19 | `gl_cfg80211` `gl_kal` `gl_init` `arm` | 与内核对接：netdev、cfg80211、ioctl、内存/锁 | ❌ |
| `nic`（核心状态机）| 34 | `ais_fsm` `aaa_fsm` `assoc` `auth` `bss` `cnm*` `scn` | 连接/扫描/认证/关联/站点管理 | ❌ |
| `mgmt`（协议）| 8 | `rsn` `privacy` `rate` `wmm` `wnm` `tdls` `mib` `stats` | 安全、速率、QoS、11k/v | ❌ |
| `chips`（HAL）| 9 | `mt7663` `mt7668` `connac` `hal_pdma` `fw_dl` | 芯片相关：寄存器、DMA、固件下载 | ✅ |
| `common`（通用）| 7 | `wlan_lib` `wlan_oid` `cmd_buf` `debug` `dump` `wlan_bow` `wlan_p2p` | 命令组包、OID、调试 | ✅ |
| 其它 | 26 | `pcie` `axi` `platform` `hem_mbox` `prealloc` | 总线/平台胶水 | ❌ |

**我们只有 16/103 个对象**（chips 9 + common 7），其余 87 个全部缺失。

## 三、代码是怎么运作的（跨层数据流）

```
                    ┌──────────── os/linux (KAL) ────────────┐
  用户/内核  ←──→   gl_cfg80211 / gl_kal / netdev / ioctl      │
                    └───────────────┬────────────────────────┘
                                    │
                    ┌──────────── nic (核心) ────────────────┐
                    │ ais_fsm(连接) aaa_fsm(认证) assoc/bss   │
                    │ cnm*(站点/BSS 管理) scn(扫描) nicTx/nicRx│
                    └───────────────┬────────────────────────┘
                                    │
                    ┌─────────── common (通用) ──────────────┐
                    │ wlan_lib(命令队列)  wlan_oid(OID)       │
                    │ cmd_buf(命令缓冲)   debug/dump          │
                    └───────────────┬────────────────────────┘
                                    │
                    ┌─────────── chips (HAL) ────────────────┐
                    │ mt7663(寄存器/USB) connac(HAL 公共)     │
                    │ hal_pdma(DMA) fw_dl(固件下载)           │
                    └───────────────┬────────────────────────┘
                                    │
                          hif/ (USB/SDIO/PCIe 传输)  ❌缺
                                    │
                                  固件
```

**三条通路**（对应我们踩过的坑）：
1. **命令**：`os/linux(ioctl)` → `nic` → `wlan_lib` 组 `WIFI_CMD`（Port1/Queue0）→ hif → 固件；
2. **数据 TX**：`os/linux(ndis)` → `nic(nicTx)` → 每 AC 一个 TX port → hif → 固件；
3. **数据 RX**：固件 → hif → **`nicRxProcessDataPacket`（nic_rx.c，缺）** → `os/linux(kalProcessRxPacket)` → 内核。

## 四、我们手上的 22 个文件都用来做了什么

| 文件 | 我们用它得到了什么 |
|---|---|
| `common/wlan_lib.c` | **初始化时序**（`wlanAdapterStart`）；`0x70` 键值对格式；`0x31`/`0x48`/`0x02` 的规格；命令队列机制 |
| `common/wlan_oid.c` | NDIS 滤镜位（`0x0b`）、各 OID 行为 |
| `common/wlan_bow/p2p`、`debug.c`、`dump.c` | 次要（P2P/调试）|
| `chips/mt7663/mt7663.c` | 寄存器映射（`MT_WF_RFCR=0x820f5000`）、HAL 初始化 |
| `chips/common/fw_dl.c` | 固件下载：tailer 格式、`TCFG`、压缩/加密标志 |
| `chips/connac*`、`cmm_asic_connac.c` | HAL 公共部分 |
| `include/*.h`（95 个）| **全部命令/结构体定义**（`CMD_HEADER`、`CMD_FORMAT_V1`、`CMD_PHY_PARAM`、`WIFI_CMD`…）|

## 五、这个包针对的是 MStar 平台

`bt_driver/uboot/` 下有 **`MStar/`** 目录（`uboot/MStar/src/mtk-bt/LD_btmtk_usb.c`），
和 `MTK/` 并列 —— 说明这包原本就是为 **MStar SoC**（也就是我们这台电视的 m7642）适配的。

## 六、结论

1. **包的设计是"完整驱动 + 固件 + 配置 + 文档"**，但卖家裁剪后只剩 **HAL + 通用层**；
2. 这恰好是**能读懂协议、但无法编译**的最小集合 —— 对逆向很有用，对运行没用；
3. **缺的 87 个对象里，正好包含 `nic_rx.c`（数据帧上送）**，而我们的实测结论就是"关联后固件零交付"；
4. BT 驱动是完整的（7587 行、308 个函数，含 `btmtk_usb_bulk_in_complete` 这类 RX 回调），
   可作为"MTK USB 设备如何收数据"的参考实现，但它是 BT 不是 WiFi。
