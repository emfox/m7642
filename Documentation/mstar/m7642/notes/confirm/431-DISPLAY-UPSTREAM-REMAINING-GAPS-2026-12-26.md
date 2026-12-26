# 431 · Display/clock 上游化剩余缺口审计

## 已补完

- GOP reg 拆成 gop/osd/stgen 三个独占窗口；
- GOP0/GOP1/GOP2 gate 注册进 CLKGEN0，GOP binding/DTS clocks 接入，
  driver 用 `devm_clk_get_enabled()`；
- DRM_MSTAR Kconfig 增加 `COMMON_CLK` 依赖；
- MAINTAINERS 增加 `drivers/clk/mstar/`、`drivers/gpu/drm/mstar/` 和
  `mstar,m7642-clkgen0.yaml`；
- disp7 实机验证：GOP0、fb0 mstar-drmdrmfb、connector connected/enabled，
  `/proc/iomem` 显示 GOP 三个窗口与 UART/CLKGEN0 不重叠；
- 本地 gflip/pnl/AOSP 保持本地 patch，不进上游 series。

## 仍有证据缺口的边（不能编造）

1. **GOP clock source mux**
   - GOP0/GOP1 的 source 字段 bits[4:2]/[12:10]，GOP2 bits[4:2]；
   - 取值 0=ODCLK、1=IDCLK2、2=IDCLK1；
   - 没有 ODCLK/IDCLK1/IDCLK2 的父时钟/速率证据，未建 mux；
   - 当前 gate 的 parent 用 xtal 描述，bootloader 选择的 source 保持不变。
2. **UART/IR/RTC clocks**
   - 当前 DTS 未写 clocks；
   - vendor `clkgen-registers.md` 只有 MST786 同族的 FUART0 source mux 记录，
     没有 M7642 UART gate 证据；IR/RTC 也没有 gate 证据；
   - 原厂 Android `clk_summary` 空、`clk_dump` 为 `{}`，vendor CKG 不在 CCF；
   - 因此不凭空添加 clocks。
3. **CLKGEN2 FCIE_SYN / CLKGEN1**
   - 已有记录显示 FCIE_SYN 的 parent 名称/速率未确定；
   - CLKGEN1 per-clock 表未解；不属于当前 display 路径，暂不建模。
4. **reset/power-domain**
   - GOP driver 目前没有 reset 控制器/电源域描述；vendor 证据不足，
     未添加虚构的 resets/power-domains。
5. **Panel/timing**
   - display-timings 已描述固定 mode；vendor timing replay 仍本地 pnl patch；
   - 没有可上游的 panel 型号/timing binding 证据。

## 结论

能由现有 vendor 证据确定的 clock/GOP 边已经补完并实机验证；剩余边需要
M7642 CKG/CLKGEN2/电源域资料或 vendor 寄存器表，不能靠猜测定 DTS。
