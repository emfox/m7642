# TODO — 全仓未完成/未测/待整理清单

> 2026-11-28 汇总。**只列还没做完的**；已完成的不在这里（结论见 [HANDOFF.md](HANDOFF.md)）。
> 每项都标了出处，动手前先读那一节。标 ⚠ 的是"看起来还没做、其实已经做完"的陈旧项，别重做。

## A. 目标层（roadmap 五项里还差的两个半）

- [ ] **目标 4 网络：WiFi 关联未通** —— 驱动层已通（`wlan0` + MAC），卡在"基线 + `CONFIG_NET` 就进不了 `/init`"。
      三发计划见 [static/N-wifi-miu.md](static/N-wifi-miu.md) §16.14–16.15、[HANDOFF.md](HANDOFF.md) §二
- [ ] **目标 2 长时运行** —— 观测通道（dmesg + 介质黑匣子）已就绪，正式的"跑 N 小时"没做过
- [ ] 目标 1 的收尾：`vendor`/`tvservice` 等分区是否也 ext4、有没有加密段，只抽查过一部分（`scan` 记录在 `confirmed-facts.md`）

## B. 内核/驱动层未测与未处理

### eMMC（`emmc.md`、`static/L-ext4-path.md`）

- [ ] 读路径缺厂方的 `if (dmalen >= 0x200)` 保护（写路径已补）——`dmalen<512` 时 `JOB_BL_CNT=0`，控制器"零块完成、不报错"
- [ ] 四行 `while(1)` 的有界化补丁在 `probes/pending/m7642-fcie-stuck-bound.patch`，**还没合进树**
      （`bbf2` 证明它能把"死"变成"panic → 交接 → 能读回"；注意复位循环要用独立 `u32` 计数器）
- [ ] ADMA / 中断 / 异步 IO 三个开关现在是 0（厂方生产是 1）：**要不要回到厂方配置**没有结论，
      只是"线性 DMA 能跑通 4 KiB～512 KiB 读写"（`static/L-ext4-path.md` §6）
- [ ] 关写缓存（`CONFIG_M7642_DISABLE_CACHE`）只在 `--with-fs` 里开；要不要进基线没定
- [ ] 写压力没测：多块/跨页/非对齐/大量小文件；`fsync` 4 KiB ≈ 1 s 的量级在真实负载下可接受与否未知

### ext4

- [ ] `system` 分区上 `open("/mnt/build.prop")` 返回 `ENOENT`（`bbf11`）——路径/`noload` 哪个原因没查
- [ ] 只验过 `p26`（userdata）的 rw；`system`/`vendor`/`cache` 的挂载与文件浏览没做
- [ ] 崩溃一致性：异常断电后 ext4 能不能干净起来（现在每次都是硬复位）

### SMP（`static/M-smp-psci.md`）

- [ ] 热插拔（`cpu_off`/`cpu_on`）没测
- [ ] 4 核下的稳定性/功耗/EMMC 并发没测（`smp2` 只证明"起来了"）
- [ ] ⚠ `smp.md` §七 那三条（扩大 dump 找 `0xbabe`、照 `mstarv7.c` 改写、从 mboot 确认轮询）**已被 M 文取代**：厂方根本不走邮箱

### USB / WiFi（`USB-WIFI-HANDOFF.md`、`static/N-wifi-miu.md`）

- [ ] WiFi 关联（同 A 组第一条）
- [ ] `hcd->has_tt`、MIU write-wait ECO、`ehci_mstar_drain_writes()` 三处改动**都已 A/B 证明不是原因**，
      要不要保留/回退没有结论
- [ ] `m7642_xiu`（XIU 超时→panic→交接）**从没真正触发过**，等于未验证
- [ ] 厂商内核有 **4 个 EHCI 实例**，我们 DTS 只描述 1 个；是否需要多实例没评估
- [ ] mt7663 固件只有厂方 blobs 改名版（`_rebb`），mt76 格式的 `mt7663pr2h.bin` 缺失；换固件的行为未知

## C. 工程/构建层

- [ ] `patches/kernel-series/` 与当前树**已漂移**：bootargs、`ehci-mstar.c`、mt76 里的 `pr_info`/开关都在树里但不在 patch 里。
      需要重新生成补丁系列，否则"补丁 = 权威"这条承诺不成立（`patches/README.md`）
- [ ] `preflight.sh` 只校验 `linux-735-base` 与 `linux-735-wifi`；**新树 `linux-735-wifi2` / `linux-735-fs` 没纳入**，
      而 `linux-735-wifi` 已弃用
- [ ] `tools/host/wifi-round.sh` 仍指向旧 wifi 树
- [ ] `probes/configs/` 有 20+ 份配置，多数是历史；应挑出正式四份
      （`m7642-735-emmc` / `-fs` / `-wifi2` / `-wifiusb`）并给其余标注"历史"
- [ ] `logs/*.log`（几百个未跟踪文件）要不要归档/清理，没有定论

## D. 文档自身需要修的地方

- [ ] ⚠ `NEXT-SESSION.md`（591 行，11-20 写的）已整体过时，应删除或移到 `static/` 归档，避免误导
- [ ] `smp.md` 顶部缺一句"§三/§七/§八 的邮箱结论已被 [static/M-smp-psci.md](static/M-smp-psci.md) 取代"
- [ ] `emmc.md` 的 mount 一节已加更正抬头，但**正文里的旧结论没删**，读者容易只读正文
- [ ] `wdt-beacon.md` 已被 [vendor-wdt-xiu.md](vendor-wdt-xiu.md) 取代，缺指针
- [ ] `index.md` / 各篇索引没同步新增的 `static/L|M|N|O`
- [ ] `discipline.md` 只剩指针（正常），但 `paths.md` 里"仓库收什么"与现状有出入（`probes/` 里有 `.o`）
- [ ] `ramoops.md`、`usb.md`、`usb-port.md` 各有一处"未…"需要确认是否仍然成立

## E. 老文档里还开着的探索项（与当前目标无关，按需再做）

出处 | 项 | 状态
---|---|---
`hdmi.md` §七 | 探针加字宽读、找 `0x2E7000` 时钟、判定 RX/TX | 未做（显示已由 simplefb 顶上）
`pm51-standby.md` §七 | `/proc/mstar_lp_standby` 进出待机、唤醒键表、上电即待机的原因 | 未做
`mboot-bootmode.md` §九 | U 盘自动刷机验证、Env 分区名、`get_boot_status_from_mtd0` | 部分未做；⚠ "写 eMMC 最小写路径"**已完成**（目标 5）
`recovery-stick.md` §七 | A 盘/B 盘验证、mboot 认的文件名 | 未做（救援走官方包已验证，不紧急）
`ir-and-recovery.md` §八 | mboot 反汇编定位 `get_boot_mode_from_mtd0`、U-Boot env 偏移、TFTP 附加文件、`panel_data.ini` 归档 | 未做
`mboot-bootmode.md` §九 | ⚠ `tools/device/set-bcb.sh` —— 已有 `tools/host/clear-bcb.sh`，等价 | 已完成

## F. 每次接手前的三件套

```sh
tools/host/preflight.sh    # 必须 OK
tools/host/tvstate.sh      # 必须 "matches the baseline"
tools/host/tvpower.sh status   # 每发之前必须是 android: up
```
