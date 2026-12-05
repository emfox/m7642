# TODO —— 当前任务与下一步

> 历史记录（2026-12-03 及以前）已移到 [`TODO-history.md`](TODO-history.md)。
> 本文只讲**现在**。规范见 [`WORKFLOW.md`](WORKFLOW.md)，基线见 [`baseline.md`](baseline.md)。

---

## 0. 一句话状态（2026-12-04 18:3x）

**可复现、可启动的基线已经有了（`exact1`）；macb 以模块形式编进来并能启动；DT 已改成 `cdns,macb`，
但 macb 还没真正 probe 成功。厂方 emac 已关，eth0 随之消失，所以现在**上机取证只能靠 WiFi 兜底**。**

---

## 1. 已完成（本轮）

| 事项 | 结论 |
|---|---|
| 基线可复现 | `exact1`：全新目录 + 189 补丁 + 归档 initramfs → Debian 13.8 ✓ |
| eMMC 挂载 | **必须 `MS_RDONLY` + `noload`** 先试；rw 会触发 ext4 日志重放，卡死控制器 |
| `MACB=m` 能否启动 | **能** ✓（9 个模块自动编出并进 initramfs）。之前"`=m` 起不来"全是 initramfs 被污染造成的假结论 |
| DT 节点 | 已改 `cdns,macb` + `reg` + `fixed-clock` 的 `pclk`/`hclk` + `phy-mode = "mii"` + `fixed-link` |
| 工作流 | `tools/host/ws.sh`（init/set/build/image/verify/status/rm），基线只读 |
| 两个文档 | `BASELINE-STANDARD.md`、`WORKFLOW.md` |

## 2. 现在卡在哪

**macb 还没绑定。** DT 改完之后的状态需要一次上机确认：看 `ip -br link` 有没有第二个 netdev、
`dmesg | grep macb` 里 probe 走到哪一步。

**拦路的问题**：`MSTAR_EMAC` 关掉后 `eth0` 没了，`/init` 的 ssh 通路只剩 WiFi；而基线里
`wlan0` 一直是 DOWN —— **得先确认 `/init` 会把 2.4G WiFi 带起来**，否则上机后无法取证。

## 3. 下一步（按顺序）

### 3.1 先确认 WiFi 兜底（阻塞项）

- [ ] 上机一次，确认 `wlan0` 是否被 `/init` 拉起、能否 ssh
- [ ] 若不能：查 `/init` 里 `load-wifi.sh` 的调用条件，以及 `etc/wpa_supplicant.conf` 是否指向 2.4G SSID
- [ ] **在 WiFi 可用之前，不要关 `MSTAR_EMAC`** —— 否则上机就失联

### 3.2 让 macb 真正 probe

- [ ] 在 `/init` 的模块表里加 `phylink.ko` + `macb.ko`（在工作区里改，不动基线）
- [ ] 上机看 `dmesg | grep -i macb`：`cdns_macb 1f204000.ethernet` 是否出现、失败在哪一步
- [ ] 可能的坑：`fixed-clock` 频率不对导致 `CLK` 分频错；`fixed-link` 与真实 PHY 不符；
      `reg` 窗口大小（现在写 `0x1000`）与实际不符

### 3.3 通了之后

- [ ] `ip link set <macb netdev> up` + 配 IP + `ping`
- [ ] **必须验证 eth0 UP 不会把机器搞挂**（这是整个目标的原始风险）；用 WiFi 作兜底取证
- [ ] 把 DT 改动、`/init` 改动整理成**最小补丁集**（去掉所有调试面包屑）
- [ ] 登记成新基线（`exact1` 之后的下一个 tag）

## 4. 已知的坑（别再踩）

| 坑 | 后果 |
|---|---|
| `INITRAMFS_SOURCE` 指向构建目录 | 结论全部不可信；用 `ws.sh` 强制指向工作区副本 |
| 手工 `cp` `.ko` 进 initramfs | 输入变了没登记，无法复现；交给 `ws.sh build` |
| `make` 不察觉 initramfs 变化 | 加了模块但 Image md5 不变；必须删 `usr/initramfs_data.o` |
| `modules` 在 `vmlinux` 之前编 | `modpost` 报未解析符号；顺序：vmlinux → modules → 拷进 initramfs → Image |
| 空目录丢失 | git 不存空目录，`/dev` 没了 → `/init` 第一步就失败 |
| 整块替换 `drivers/mmc/` | 曾删掉 839 行，把 12-01 的 eMMC 修复一起回退，两天白干 |
| 一次改多个开关 | 2026-12-04 多次因此得出错误结论；一次一个变量 |
| 用 `ping` 判断启动 | Android 可能占同一 IP；只认 ssh / adb |


## 6. 待处理的雷（记着，别忘）

| # | 雷 | 状态 | 怎么处理 |
|---|---|---|---|
| **L1** | **两个大日志的归属未定**：`notes/confirmed-facts.md`（930 KB，408 节）与 `notes/UPSTREAM.md`（396 KB，141 节）是不可再生的原始记录，但没有任何人会在日常里读它们 | ⚠️ **未处理** | 决策：**留档到 `notes/logs/`**（不读但保命）✓ 还是**删掉** ✗。倾向留档 ✓ —— 它们是"某天到底测出了什么"的唯一出处 |
| **L2** | `0x23090000` 被 **4 处共用**：交接桩 FDT 记录、`M7642_KEEP_PA`、`WTEST_PA`、`MSTAR_STUB_PA`（SMP spin table）| ⚠️ 未修 | 给 SMP spin table 单独一页 ✓（覆盖它会让次核起不来 ✓）|
| **L3** | `HANDOVER_PA` 的硬编码默认值（`0x21680200`）与桩实际落点 `max(len(kern), 0x1400000)` 分歧 | ⚠️ 未修 | 镜像 >20.97 MB 时桩入口变野地址 ✓；改成从 `_end` 算 ✓ |
| **L4** | **initramfs 大 1 MB 就起不来**（`0x1010000` 起 ✓ / `0x1110000` 不起 ✗），机制未明 | ⚠️ 未解 | 已排除：对齐/边界 ✗、PA 冲突 ✗、`free_initmem` 的 `vunmap_range` ✗、异步解包 ✗。**死在 `late_initcall` 之前** ⟹ 只能靠 **UART/earlycon** ✓。当前用 `ws.sh` 的 `0x1080000` 守卫兜住 ✓ |
| **L5** | 文档归并（`notes/` 49 → 9 个主题文件）进行中 | 🔄 子代理在跑 | 完成后按映射表删原件 ✓，并处理 L1 ✓ |
| **L6** | **`init.c` 的挂载修复只活在临时工作区里**：devtmpfs 只挂一次（`ensure_pseudo_fs()`）、补 `devpts`、`/run` 用 tmpfs 0755 + `/run/lock` `/run/udev`、`/tmp` 建 1777，并开了 `CONFIG_TMPFS=y`。**已同步进仓**：`probes/initramfs-init.c` 现在就是这一版 ✓（2026-12-05 从 `macb-phy2` 工作区拷回 ✓）；工作区里的同名副本与两个工作区的 `ws.conf` 也随之保留 ✓ —— **`baseline/*/initramfs/init.c` 还是旧版**（会重复挂 devtmpfs，第二次挂载把 `/dev/mmcblk0p12` 藏掉）| ⚠️ **未并入基线** | 下个基线包（`exact2` 或 `net1`）里：① 把修好的 `init.c` 落进 `baseline/<tag>/initramfs/init.c` 并重编 `init` ✓；② `config.used` 加 `CONFIG_TMPFS=y` ✓；③ `ws.sh build` 复验 `image_size` 仍在 `0x1080000` 以内 ✓（现在**正好顶到 `0x1080000`** ⚠️，离 L4 的悬崖只差 1 MB）；④ **效果仍未验证** ⚠️：用户态黑匣子照样不写（boot 631 起一直没有 `/init` 记录），所以并入前先确认它真的修好了什么 ✓ |

## 5. 常用命令

```sh
cd ~/coding/m7642

tools/host/ws.sh init exact1 <ws>              # 新工作区（复制归档 initramfs + config）
tools/host/ws.sh set  <ws> CONFIG_X=y ...      # 声明变更
tools/host/ws.sh build <ws>                    # 配置→dtbs→vmlinux→modules→initramfs→Image→meta
tools/host/ws.sh image <ws>                    # 打包成 .img
tools/host/ws.sh verify <ws>                   # 装机+上电+等 Debian+记录到 runs/
tools/host/ws.sh status <ws>                   # 相对基线改了什么
tools/host/ws.sh rm <ws>                       # 删工作区（基线不动）
```
