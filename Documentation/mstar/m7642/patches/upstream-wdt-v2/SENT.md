# watchdog v2 — 发送记录

- **发出时间**：2026-12-10 19:52 (+0800)
- **主题**：`[PATCH v2 0/2] watchdog: mstar: msc313e: add the M7642`
- **新线程**（不用 `--in-reply-to`）；v1 靠 cover 里的 `Link:` 指回
- **Message-ID**：
  - cover：`<20261210115236.7-1-emfox@debian.org>`
  - 1/2：  `<20261210115236.7-2-emfox@debian.org>`
  - 2/2：  `<20261210115236.7-3-emfox@debian.org>`
- **v1**：`<20261210085155.7-1-emfox@debian.org>`（独立驱动版，已被 v2 取代）
- **base-commit**：`36727e33dc6a7655d52370afb22696a0b418d70c`（v7.4-rc6-3）
- **主送**：Wim Van Sebroeck、Guenter Roeck
- **Cc**：Daniel Palmer、Romain Perier、Rob Herring、Krzysztof Kozlowski、
  Conor Dooley、linux-watchdog、linux-arm-kernel、devicetree、linux-kernel

## 硬件实测（本机）

```
wdctl          →  Timeout: 30 seconds（MSC313E_WDT_DEFAULT_TIMEOUT）
echo 1 > /dev/watchdog 后不喂  →  约 30 秒后板子复位，落到 Android
```

## v2 与 v1 的关系

v1 是独立的 `drivers/watchdog/mstar_wdt.c`（197 行）。Daniel 指出与
`msc313e_wdt.c` 是同一块 IP，v2 改为在后者上加一个 compatible，共 11 行。

## 刷机环境注意

板子回家重刷后 mboot 的 `recoverycmd` 被恢复成原厂值，导致
`boot-file.sh` 刷的镜像从未被加载（表现为"进原厂 recovery，显示没有指令"）。
修法：`tools/host/boot-file.sh --env`。**刷之前先 `--env-check`**。
回滚块：`~/coding/m7642-build/logs/boot-file/rollback-185404.bin`
