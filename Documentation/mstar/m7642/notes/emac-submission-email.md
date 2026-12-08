# 提交邮件草稿（发 netdev 前先补实测结果）

**收件人**：`netdev@vger.kernel.org`
**抄送**：`Daniel Palmer <daniel@0x0f.com>`（linux-chenxing，维护 MStar macb 补丁）、
`Nicolas Ferre`/`Claudiu Beznea`（cadence macb）、`davem@davemloft.net`、`kuba@kernel.org`
**主题**：`[PATCH net-next 0/2] net: macb: add MStar/MediaTek M7642 EMAC support`

正文用 `out/emac-patches/0000-cover-letter.patch` 里那份，**发之前需要补三段**：

---

## 一、实测结果（现在还是空的）

```
Tested on a TCL/FFALCON 65S535D (MStar M7642 / MediaTek MT9652), arm64, Debian 13:

  - probe, register access and MAC address read back: OK
  - RX: OK — frames received, descriptors consumed, ARP/IPv4 read correctly
  - TX: 不发帧（见 notes/emac-tx-question.md）；同一寄存器状态下厂方驱动可发
      - tx_packets 增长、TSR 变为 0x30001f90（与厂方成功时同值）、线上无帧
  - 阻塞：TX 未解决前不要发这个系列
  - 吞吐：<填 iperf3 / dd 结果，若测了>
```

如果 RX 仍然不通，就**不要发这个系列**，改成先发 RFC（`[RFC PATCH]`）并说明卡在哪。

## 二、需要主动交代的三件事

1. **本系列不含板级 DTS**：我们的板子是 TCL 65S535D，DTS 里有大量未上游的 MStar 节点，
   等 SoC 级 dtsi 上游化之后再单独提。
2. **内部 PHY 是内存映射的**，不在 MDIO 上；驱动里直接写 `0x1f006400 + reg*4`。
   评审可能会问能不能走 phylib —— 需要解释这颗 PHY 没有 MDIO 通路。
3. **模拟上电序列（54 条字节写）是厂方值**，我们只是把它们从闭源 HAL 里搬进驱动并回读验证过。
   评审如果要求出处，回答：取自厂方 GPL 驱动 `mhal_emac_v3.c` 的 `MHal_EMAC_Power_On_Clk()`。

## 三、发送命令

```sh
cd ~/coding/m7642-build/out/emac-patches
git send-email \
  --to=netdev@vger.kernel.org \
  --cc="Daniel Palmer <daniel@0x0f.com>" \
  --cc="Nicolas Ferre <nicolas.ferre@microchip.com>" \
  --cc="Claudiu Beznea <claudiu.beznea@tuxon.dev>" \
  0000-cover-letter.patch 0001-*.patch 0002-*.patch
```

（先 `git send-email --dry-run` 自查一遍收件人与编码。）
