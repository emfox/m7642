# USB WiFi（MT7663）移植状态

> 目标：mainline Linux 7.3.5 上让 USB 口的 MT7663（`0e8d:7663`）工作（枚举 → mt76 → wpa_supplicant）。
> 工作分支：`~/coding/m7642-build/kernel/linux-git` 的 **`m7642-usb-mstar`**（基线 `m7642-7.3.5` 保持干净）。
> 路线：**整体移植厂方 EHCI 栈**（用户选定）。

## 一、当前状态（最后更新 2026-11-26 17:0x）

**能编译、能链接、能刷机；首次上机未回来，待双跑判定。**

- vmlinux 8,074,032 B，`Mstar_ehc_init` 字符串在镜像内 ⟹ 厂方驱动真正参与编译并注册
- 镜像 `out/m7642-usm4.img`（`e4156a72c99ecd2a4599be4f377b2dd8`）：刷写/槽校验通过，启动流程走完，
  **204 s 未回来**（单次不算证据）
- 基线镜像仍可用：`out/m7642-klog.img`（`1a26bcfeb433…`），`run-image.sh klog` 4/4 通过

## 二、移植做法（可复现）

1. **干净剥离**：以官方 `v4.9.118`（`git.kernel.org` plain 文件）为基准，与厂方树
   `~/coding/m7642-build/kernel/mstar-4.9` 逐文件 diff → `patches/usb-mstar-4.9/*.patch`
   （9 个文件，含 `include/linux/usb/hcd.h`）。**判据**：补丁回放到官方 4.9 副本后与厂方树逐字节一致 ✓
2. **对 7.3.5 可移植性**：`ehci.h`、`ehci-hub.c`、`ehci-timer.c`、`core/urb.c` 干净应用；其余 32 处冲突。
3. **已采纳的适配**（都在 `m7642-usb-mstar` 分支）：
   | 位置 | 处理 |
   |---|---|
   | `CONFIG_MP_USB_MSTAR` | 新增 Kconfig 并启用（**否则厂方代码全被 `#if` 编译掉**） |
   | `include/linux/usb/hcd.h` | 打上厂方字段补丁（`utmi_base/ehc_base/bc_base/port_index/ms_flag`） |
   | `ehci_hcd_init` | 7.3.5 无平台驱动注册点 → 显式注册 `third_ehci_hcd_mstar_driver` + `ehci_init_driver(&ehci_mstar_hc_driver)` |
   | `ehci.h` | 厂方的 `bmcs` 寄存器不存在于任何树 → 端口速度改用 PORTSC 位 |
   | `ehci-hcd.c` | `hcmisc` 那块 ECO 门控掉（在握手之后，不影响超时）；`Chip_Read_Memory` 注释掉 |
   | `ehci-mstar.c` | `.remove` 改 void（5.0 签名） |
   | `core/hcd.c` | `hcd_readb/hcd_writeb` 厂方只有声明 → 按语义实现 |
   | `core/hub.c`、`core/message.c` | **回退基线**（其厂方补丁只关乎快连日志/省电/断连，枚举不需要） |
   | `drivers/phy/mstar/*` | 关闭（`PHY_MSTAR_M7642_USB2=n`），与厂方驱动符号冲突；厂方驱动自己跑序列 |
   | DT | 新增 `/ { Mstar-ehci-3 { compatible="Mstar-ehci-3"; interrupts=<GIC_SPI 36 …>; }; };` |
   | `mstar_pm_base` | 新增 `postcore_initcall` 提前 `ioremap(0x1f000000, 0xa00000)`（本地只有 MMC/EMAC 会设它，可能太晚） |

## 三、已确证的事实（实测，可作前提）

1. `Mstar-ehci-3` 就是 WiFi 那颗：解绑它 `0e8d:7663` 消失，重绑回来；IRQ 68（GIC SPI 36）。
2. 厂方 `mstar_pm_base = 0xffffff800a000000`（两条独立证据：镜像内 PA `0x21558048` 的全局值 +
   `/proc/vmallocinfo` 的 `phys=1f000000` 条目）；port 3 = `pm + 0x22600` = **PA `0x1f222600`**
   （UTMI `0x222900`、USBC `0x222400`、BC `0x222000`）。
3. 布局是**分裂式**，`split-registers` 正确：透过厂方 VA 读得 `caps=0x01000010`、`HCSPARAMS=1`、
   `HCCPARAMS=6`。
4. 厂方 probe 顺序：`set_utmi_param` → `Titania3_series_start_ehc`（414 行，含 MIU）→
   `usb_bc_enable(hcd,false)` → `usb_add_hcd`。
5. `ehci_reset()` 与主线 7.3.5 逐行相同（厂方只多两个 `#if`，其一在握手之后）⟹ `-110` 不是缺补丁。

## 四、已排除（不要再试）

时钟/PM（`clkgen 0x1f201000` 两内核逐字节相同；`clk_ignore_unused` 无效）、DT 解析、OTG 分支
（`_USB_ENABLE_OTG_P2` 未定义）、probeRW 读宽（`r32` 与字节读一致）、RIU bank-select（厂方树无实现）、
TrustZone 编程（厂方树无代码）、厂方 DTB 的 USB 属性（只有 `compatible`）、
`DYNAMIC_MIU_SIZE_MAPPING`/`USB_MSTAR_BDMA`（均未定义，不编译）。

## 五、未定 / 待查

- **为什么首次上机未回来**：未定位。可能是厂方驱动 probe 卡住、EHCI 启动卡住，或单纯的 flaky。
  ⇒ 下一轮先双跑 `usm4`。
- `core/hcd.c` 的 4 处厂方 hunk **仍未打上**（含 URB 的 **PA↔BUS 平移 `phys+0x20000000`**）。
  枚举前不影响 probe，一旦要真正传输就必须补。
- `core/hub.c` 的 20 处厂方 hunk 未采纳（端口断开/PE 清理/省电调用点）。

## 六、工具

| 工具 | 用途 |
|---|---|
| `tools/host/run-image.sh <tag>` | 刷写+启动+读回+判定（pidfile 串行化 adb） |
| `tools/host/build-image.sh linux-735-base <tag>` | 构建+容器化（DTB 陈旧防护） |
| `probes/probeRW` | 物理内存读写：`op=r32`（32 位）、`op=wt`（写后读回）；**rmmod 必须用 toybox** |
| `probes/pmbase` | 读厂内核 `mstar_pm_base` 并透过其 VA 读窗口（厂内核无 `CONFIG_KALLSYMS_ALL`，数据符号查不到） |

## 七、血账（方法学）

1. **同一镜像会时通时挂** ⟹ 每个结论至少两跑。
2. **诊断代码必须参数门控**：probe 里一段未门控的 RIU 扫描曾造成一整天的假"挂死"。
3. **`make` 失败仍会用旧 `.dtb`**，`| tail` 又会吞掉退出码 ⟹ 三次改的是空气。
4. `probeRW` 逐字节读对本 SoC 的 RIU 不可靠，用 `r32`。
5. 后台任务输出接 `tail` 会缓冲到结束，用 `tee`。
