# Surface Pro 8 / Linux：USB-C(雷电4) 插 HDMI 转接卡无显示 —— 问题交接单

> 用途：把这个问题完整交给另一个会话继续调驱动。以下全部为实测，不是推测（未标注者除外）。

## 1. 背景（为什么在意这个）

原本的目的是：通过 **HDMI 口的 DDC/I²C 总线** 去访问一台 MStar m7642 电视的 ISP 端口
（地址 `0x49`），用于硬件抢救。这需要 Linux 主机能在外接 HDMI 口上跑 I²C 扫描。
在家用 USB-C→HDMI 转接卡时，**显示器完全无输出**，因此这条路径不可用；先把驱动问题解决。

## 2. 环境

| 项 | 值 |
|---|---|
| 机型 | **Microsoft Surface Pro 8**（Tiger Lake），机身两个 **雷电 4（USB-C）** 口 |
| 系统 | Linux，内核 **`7.4.0-rc4-vd55g0+`**（`i915 1.6.0`，非发行版原版内核）|
| 显卡 | `card0` = Intel i915（`eDP-1` connected = 内屏）；`card1` = **NVIDIA eGPU（雷电外接）**，其 HDMI 上接了一台显示器 |
| 已有外设 | 雷电设备 `Intel Tamales Module 2`（`thunderbolt 0-3`，t=196s 枚举），即那台 eGPU |
| 是否装 linux-surface | **否**（`dpkg -l | grep -c surface` = 0）|

## 3. 症状

- 把 **USB-C→HDMI 转接卡**（芯片：VIA Labs，USB 描述符 `2109:8818 USB Billboard Device`）
  **直插机身雷电 4 口**，HDMI 端接显示器（或电视）**完全无画面**；
- 系统侧无任何新增显示连接器：`card0-DP-1` / `DP-2` / `DP-3` 始终 `disconnected`；
- **同一个转接卡 + 同一台显示器在 Windows 下正常出画面**（所以硬件、线材、显示器都没问题）；
- 插在普通 USB 集线器上时只出现 Billboard 设备（这是正常现象，DP-alt 不能过 hub）。

## 4. 已采集的证据

### 4.1 Type-C 子系统没有端口对象（最关键的线索）
```
$ ls /sys/class/typec/          # 空
$ lsmod | grep -E "typec|ucsi"  # 无
```
`/sys/class/typec/` 下没有任何 `port*`/`partner`/`cable` 对象 ⟹
内核没有把 USB-C 端口接管起来，DP-alt-mode 无从协商。

### 4.2 内核**编译了** Type-C/UCSI，但没生效
```
CONFIG_TYPEC=m
CONFIG_TYPEC_TCPM=m
CONFIG_TYPEC_UCSI=m
CONFIG_UCSI_ACPI=m
CONFIG_USB4_NET=m
```
但：
```
$ modinfo -n ucsi_acpi   → (无此模块)
$ modinfo -n typec_ucsi  → (无此模块)
```
即：配置里有，运行时 `/lib/modules/$(uname -r)` 里找不到（或该内核的模块未安装）。

### 4.3 ACPI 里没有 UCSI 设备节点
```
$ ls /sys/bus/acpi/devices | grep -iE "ucsi|usbc|tcss"   # 空
$ ls /sys/bus/platform/drivers | grep -iE "ucsi|typec|pmc_mux"  # 空
```

### 4.4 dmesg 无任何 Type-C/UCSI/TCSS 协商日志
```
$ dmesg | grep -iE "ucsi|tcpm|typec|tcss"     # 无
$ dmesg | grep -i thunderbolt                 # 只有："ACPI: bus type thunderbolt registered"
                                              #      "thunderbolt 0-3: new device found ... Intel Tamales Module 2"
```
i915 本身初始化正常（DMC 固件已加载、fb0 起来）。

### 4.5 i915 的 DDC/AUX i2c 适配器是存在的
```
i2c-8..13  : i915 gmbus tc1..tc6     （Type-C 的 gmbus 通道）
i2c-14     : AUX A/DDI A/PHY A       （能读 EDID）
i2c-15..17 : AUX USBC1/2/4           （Type-C 的 AUX 通道）
i2c-18     : NVIDIA i2c adapter 3    （eGPU 的 HDMI DDC，能读 EDID）
```
逐个扫 `0x50`（EDID）：只有 `i2c-14` 与 `i2c-18` 有应答；`i2c-15..17`（USB-C 的 AUX）无应答。

### 4.6 其它
```
$ xrandr --listproviders     # 无输出（可能跑在 Wayland，或没 X 权限）
```

## 5. 假设与验证顺序（建议在新会话按序做）

1. **模块到底在不在**
   ```
   ls /lib/modules/$(uname -r)/kernel/drivers/usb/typec/ 2>/dev/null
   sudo modprobe typec typec_ucsi ucsi_acpi
   sudo dmesg | tail -30; ls /sys/class/typec/
   ```
   - 若模块缺失 ⟹ 内核与 `/lib/modules` 不匹配（自定义内核常见），需要装 `linux-modules-$(uname -r)` 或重新编译；
   - 若能加载但 `/sys/class/typec/` 仍空 ⟹ 没有 ACPI UCSI 设备可绑（见 3）。

2. **ACPI 是否提供 UCSI**
   ```
   grep -ri ucsi /sys/firmware/acpi/tables/ 2>/dev/null   # 或在 root 下 acpidump -b
   ls /sys/bus/acpi/devices/ | head -40
   ```
   Surface 系列有些型号走 **Surface Aggregator / EC** 而不是标准 UCSI，需要
   **`linux-surface` 的内核补丁**（github.com/linux-surface/linux-surface）才能让
   TCSS/DP-alt 工作 —— 这是目前最可能的方向。

3. **TCSS / PMC mux**
   ```
   CONFIG_INTEL_PMC_MUX / CONFIG_TYPEC_MUX_INTEL_PMC 是否启用？（本机配置里未出现）
   ```
   Tiger Lake 的 USB-C 出图需要 combo-PHY 的 mux 驱动把 PHY 切到 DP 模式；
   缺它就只会当数据口用。

4. **对照实验**
   - 换用 **DP 转接**（USB-C→DP）而不是 HDMI；
   - 或用一个 **雷电 Dock** 的 HDMI/DP 输出；
   - 或双系统进 Windows 验证同一口（已知 Windows 可用）。

5. **临时绕过**（若只想做 DDC 实验）
   - 用那台 **eGPU 的 HDMI**（Linux 下 `i2c-18` 能读 EDID，已验证可用），
     它不依赖 Surface 的 Type-C 子系统。

## 6. 已排除的

- 不是转接卡/线材/显示器（Windows 同一套正常）；
- 不是挂在 USB hub 上导致（直插雷电口仍无连接器）；
- 不是 i915 整体故障（内屏 `eDP-1` 正常、DRI 正常）。

## 7. 备注：这件事与电视救砖的关系

DDC 探测只是"能否绕过拆机去访问电视 SoC 的 ISP 端口(0x49)"的**低概率尝试**；
即便 USB-C 出图修好，那条开源协议透传的是 **SPI 帧**，对 **eMMC** 大概率仍无效。
电视的修复仍以"售后/维修店用 ISP_Tool 或 RT809H 只刷引导"或"换主板"为准。
