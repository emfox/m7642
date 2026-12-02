# `wlan_lib.c` 是怎么实现的（机制剖析）

## 一、命令通道：`WIFI_CMD` 信封 + 队列 + 序号

厂方所有"驱动 → 固件"的命令都走同一个信封（`include/nic_cmd_event.h:1123`）：

```c
struct WIFI_CMD {
	uint16_t u2TxByteCount;      /* 总长 */
	uint16_t u2PQ_ID;            /* 必须 0x8000 = Port 1, Queue 0 */
	uint8_t  ucWlanIdx;          /* 这条命令作用于哪个 wlan index */
	uint8_t  ucHeaderFormat;     /* 0: 802.11 头; 1: 802.3 头 */
	uint8_t  ucHeaderPadding;
	uint8_t  ucPktFt:2;          /* 包类型 */
	uint8_t  ucOwnMAC:6;
	uint32_t au4Reserved1[6];
	/* 其后是 aucBuffer[]：32 字节 TXD 扩展 + 命令体 */
	/* 命令体开头: {u2TxByteCount(命令体长), u2PQ_ID(0x8000), ...}
	 *             ucCID, ucSetQuery, ucSeqNum, aucBuffer[命令载荷] */
};
#define CMD_PQ_ID           (0x8000)   /* Port 1, Queue 0 */
#define CMD_PACKET_TYPE_ID  (0xA0)
```

关键点：**命令固定走 Port 1 / Queue 0**（`0x8000`），与数据通道（按 AC 的 TX port）**物理分开**。

## 二、发送流程（`wlanProcessCommandQueue`，`common/wlan_lib.c:1146`）

```
上层 (OID / 内部逻辑)
   → cmdBufAllocateCmdInfo()           分配 CMD_INFO
   → 填 WIFI_CMD 头 + 载荷 + ucCID/Seq
   → 入队 rCmdQue
   → wlanProcessCommandQueue()          按 CMD 类型做特殊处理
        · COMMAND_TYPE_NETWORK_IOCTL：例如密钥命令需要先拿到 BSS/STA 状态
        · 合并/插队（merge/stand-in 队列）
   → HIF 层发出 → 固件
   → 固件回包经 RX 路径 → 按 ucSeqNum 匹配 → pfCmdDoneHandler / pfCmdTimeoutHandler
```

- 每条命令都有 **done/timeout 回调**、**序号**、以及 OID 与否（`fgIsOid`）的区分；
- 多线程变体：`wlanSendCommandMthread` / `wlanTxCmdMthread` / `wlanTxCmdDoneMthread`；
- 清理路径：`wlanClearTxCommandQueue` / `wlanReleaseCommand` / `wlanReleasePendingOID`。

## 三、数据通道是另一套（本包里没有）

| 方向 | 机制 | 源码 |
|---|---|---|
| 命令 | `WIFI_CMD` + Port1/Queue0 + 序号 | ✅ `wlan_lib.c`（本包）|
| 数据 TX | `MSDU_INFO` → 每 AC 一个 TX port（`TX_PORT_NUM`）| ❌ `nic_tx.c`/`hif/`（缺）|
| 数据 RX | HIF RX → `nicRxProcessDataPacket` → 上送 | ❌ `nic_rx.c`（缺）|

## 四、和 mt76 的对应关系

| 概念 | 厂方 | mt76 |
|---|---|---|
| 命令信封 | `WIFI_CMD`（Port1/Queue0）| `mt76_connac_mcu_txd` / `__mt76_mcu_msg_alloc` |
| 命令队列 | `rCmdQue` + `wlanProcessCommandQueue` | `dev->mcu` 的 `mt76_mcu_skb_send_msg` |
| 序号与匹配 | `ucSeqNum` + done/timeout 回调 | `seq` + `mt76_mcu_rx_event` |
| 数据 TX | `MSDU_INFO` + 每 AC 的 TX port | `ieee80211_txq` + `qid`/`hw queue` |
| 数据 RX | `nicRxProcessDataPacket` | `mt7615_mac_fill_rx` |

**我们的 13 条命令全被固件接受**（`-> 0`）⟹ 命令通道的机制与厂方等价 ✓。
RX 的差异不在这套机制里，而在固件的 RX 交付逻辑（`nic_rx.c`，缺失）。
