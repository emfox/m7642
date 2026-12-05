# WiFi 2.4G 存档 —— 2026-12-05 02:3x

## 这一版能做什么

| 项 | 结果 |
|---|---|
| `ip link set wlan0 up` | ✅ 退出码 0 |
| `iw dev wlan0 scan` | ✅ 8 个 BSS |
| 关联 + 四次握手 | ⚠️ **时好时坏** —— 成功过 `COMPLETED`（5 秒、`freq=2412`、`ssid=zzz`、随机 MAC），也出现过 `Reason: 15=4WAY_HANDSHAKE_TIMEOUT` |
| RX 路径 | ✅ `rx urb census: ok=400 eproto=0 timeout=0 other=0` |
| SLAAC | ✅ 拿到 `fd88:d2e4:6221:0:...` |

## 驱动层的关键修复（**这是本存档的核心**）

`drivers/net/wireless/mediatek/mt76/mt7615/mcu.c`，MT7663 的 `dev->mcu_ops` 必须是**非 UNI**那套：

```c
if (selected_rom == MT7663_OFFLOAD_ROM_PATCH) {
	dev->fw_ver  = MT7615_FIRMWARE_V3;
	dev->mcu_ops = &sta_update_ops;   /* 原来是 &uni_update_ops */
}
```

- 用 `uni_update_ops` ⟹ 发 `0x20001` ⟹ **这颗 2023-04 固件永不回** ⟹ 20 秒超时 ⟹ `wlan0` DOWN ✗
- 用 `sta_update_ops` ⟹ 发 **`0x2aed`** ⟹ 固件应答 ✓ ⟹ `wlan0` UP ✓

**依据**：`out/m7642-wifi243.img`（唯一能用的镜像）的 dmesg 里就是 `mcu send cmd=0x2aed from mt7615_mcu_add_dev` ✓

## 还需要：MAC 随机化写三处

AP 拒绝电视自己的 MAC `b8:ab:62:09:23:7c`。只写 `mac_addr=1` **不够** ✗：

```
mac_addr=1                    # 全局
preassoc_mac_addr=1           # 全局
network={ ... mac_addr=1 }    # network 块里（必须多行格式）
```

## 已知未解

**四次握手超时** = 上游固件级 bug：
[openwrt/mt76 #1015 TX Queue Tail Pointer Freeze Causing WPA2 4-Way Handshake Timeout](https://github.com/openwrt/mt76/issues/1015)
⟹ **固件级 TX 队列尾指针冻结，EAPOL 帧发不出去** ✗ —— 无已发布解法 ✓

## 本目录的存档内容

- `config.used` —— 这一版用的完整 `.config`（**必须和镜像一起留** ✓，这是 `wifi243` 的教训 ✓）
- `System.map` —— 对应符号表
- `init.c` —— 当时的 `/init` 源码

## 复现步骤

见 `Documentation/mstar/m7642/notes/02-wifi-mt76.md` 与
`tools/tv/debian/wifi-24g`（SSID/PSK 可用环境变量覆盖）。

## 代码在哪

* **驱动补丁**：`mt7615-non-uni-mcu-ops.patch`（本目录）—— 从 `linux-git` 的
  `78eccc501 mt76: mt7615 -- use the non-UNI mcu_ops for the 2023-04 MT7663 firmware`
  导出 ✓；应用：`git apply` 在 `linux-git` 里 ✓
* **在此之前**的 mt76 厂商对齐修复已在 `linux-git` 里提交 ✓：
  `2d074cb18`、`79fec383d`、`9305f5349`、`16dfc504f`、`3b51a0583`、`b961b2c03`
* 本目录的其余文件是**配置与现场**（`config.used`、`System.map`、`init.c`），不是代码 ✓
