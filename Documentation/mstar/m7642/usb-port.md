# USB / EHCI / PHY 移植：实测阶梯（2026-11-26 11:53–12:10）

> 全部在新基线上做：`linux-735-base` + `tools/host/build-image.sh` / `run-image.sh`。
> 每级一次上机，判定靠读回报告页 + dmesg（挂住则 = 不回来，无日志）。

## 阶梯与结果

| 镜像 | 变量（只改一个） | 结果 | 关键证据 |
|---|---|---|---|
| `base0` | 未加 USB | RAN | dmesg 11971 B |
| `usba` | `USB_SUPPORT`+`USB_EHCI_HCD_PLATFORM`+`PHY_MSTAR_M7642_USB2` 编入，`ehci3` disabled，序列关 | **RAN** | `usbcore: registered new interface driver hub`；PHY 驱动 probe 无输出（未仪表前） |
| `usbb` | `ehci3` = okay（PHY 仍关序列） | **RAN** | `ehci-platform 1f202600.usb: error -16: can't request region for resource [mem 0x1f202600-0x1f2027ff]` |
| `usbc` | 修掉 `-EBUSY`（`uhc` 改为 `devm_ioremap`），EHCI 真的去碰控制器 | **挂**（+123 s，报告页非 M764） | — |
| `usbd` | **只**在 probe 里跑厂方 PHY 序列，`ehci3` disabled | **挂**（+223 s） | — |

`d2713cdb`（usbd）、`01fb367f`（usbc）、`88e275d9`（usbb）、`6e96d34e`（usba）。

## 两条确定的根因

1. **`uhc` 窗口被 PHY 独占** ⟹ `ehci-platform` 探针 `-EBUSY`。
   `m7642.dtsi` 里 `usb_phy3` 的第三个 `reg` 就是 EHCI 自己的寄存器块
   `0x1f202600`，`devm_platform_ioremap_resource_byname("uhc")` 会把它登记成独占资源。
   已改为 `devm_ioremap()`：**只用不占**。
   —— 上一轮"EHCI 不工作/挂住"很大一部分就是这个，而不是 PHY 序列。
2. **挂点在厂方上电序列内部**（`Titania3_series_start_ehc`）。
   `usbc`（碰控制器但 PHY 没上电）也挂，`usbd`（只跑序列、控制器关）也挂 ⟹ 两条路都停在这段
   寄存器序列上。`MIU_select_setting_ehc` 由 `do_miu`（默认 false）挡住，**没有**参与。

## 观测能力的边界（重要）

- 跨越 Android 启动**没有任何 DRAM 区能存活**：实测写 `0x41900000`、`0x23080000` 后正常重启，
  前者被 Android 自己的 ramoops 重写成 `DBGC`，后者被清零。
- 所以"挂住"只能靠**不回来**判（1-bit）。要让挂住也可读，唯一办法是让内核在挂之前
  主动 handover（例如在序列里插里程碑 + `panic()`），下一轮就用这个办法二分。

## 下一轮（已定）

在 `m7642-usb-seq.c` 的 ~95 个寄存器访问之间插里程碑（`MSTAMP()`），用 `-DM7642_MS=<n>`
选择"走到第 n 个里程碑就 panic" ⟹ panic 被 tramp 截住 ⟹ 盒子回来 = 该里程碑到了；
不回来 = 挂在该里程碑之前。二分 8~10 次即可定位到具体寄存器。
