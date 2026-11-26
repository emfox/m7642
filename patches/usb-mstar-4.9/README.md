# 厂方 MStar USB 改动集（从官方 4.9.118 干净剥离）

基线：**官方 `linux v4.9.118`**（`git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git`，
`?h=v4.9.118` 的 plain 文件），厂方树：`~/coding/m7642-build/kernel/mstar-4.9`。

## 内容与验证

| 文件 | 补丁行数 | 说明 |
|---|---|---|
| `drivers_usb_host_ehci-hcd.c.patch` | 473 | 25 处 `#if (MP_USB_MSTAR==1)` 块（含 `#include "ehci-mstar.c"`） |
| `drivers_usb_host_ehci-hub.c.patch` | 95 | 7 处（suspend/resume、hub_control 的 PORT_CONNECT） |
| `drivers_usb_host_ehci.h.patch` | 215 | 15 处（`struct usb_hcd` 扩展、`ehci_readl/writel` 分裂访问、bmcs 端口速度） |
| `drivers_usb_host_ehci-timer.c.patch` | 79 | 5 处（PA2BUS 地址平移、SITD 看门狗） |
| `drivers_usb_core_hcd.c.patch` | 165 | 11 处（**URB DMA 的 PA↔BUS 平移：phys + 0x20000000**） |
| `drivers_usb_core_hub.c.patch` | 2074 | 63 处（端口复位/断开/重连、`usb_power_saving_enable` 调用点等） |
| `drivers_usb_core_message.c.patch` | 267 | 11 处（`mstar_usb_port_fast_connect`） |
| `drivers_usb_core_urb.c.patch` | 56 | 3 处 |

**回放验证**：把 8 个补丁全部打回官方 4.9.118 的副本，`cmp` 与厂方树**逐字节一致** ✓
（脚本见提交信息；这是"剥离干净"的判据）。

## 对 7.3.5 的可移植性（实测）

`patch -p1` 直接打 7.3.5 源树：

| 文件 | 结果 |
|---|---|
| `ehci.h` / `ehci-hub.c` / `ehci-timer.c` / `core/urb.c` | **干净** |
| `ehci-hcd.c` | 5 处 .rej |
| `core/hcd.c` | 4 处 |
| `core/message.c` | 3 处 |
| `core/hub.c` | 20 处 |

⟹ 总计 **32 处**需要人工适配，规模可控。

## 用法

```bash
cd ~/coding/m7642-build/kernel/linux-git
for p in ~/coding/m7642/patches/usb-mstar-4.9/*.patch; do patch -p1 -i "$p"; done
# 然后逐个处理 *.rej
```
