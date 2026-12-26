# 432 · 剩余 clock 边的 vendor 证据核对

## 1. GOP clock source mux

- vendor 头 `mhal_gflip_reg.h` 只给出：
  - GOP0/GOP1 source bits `[4:2]` / `[12:10]`；
  - 值 0=ODCLK、1=IDCLK2、2=IDCLK1；
  - 没有 ODCLK/IDCLK1/IDCLK2 的父时钟/provider 或速率。
- `utpa2k.ko` 字符串只有 ODCLK/IDCLK 函数名，没有频率/父时钟表。
- 因此当前 CLKGEN0 GOP gate 只能绑定 `xtal` 父时钟，source 位保持 bootloader
  选择；未伪造 mux。

## 2. UART / IR / RTC

- 本地 vendor 运行态 DTB（`logs/vendor-runtime-fdt.dtb`）反编译后没有 `clocks`
  属性，只有 timer 的 `clock-frequency` 和 `mstar-rtc@0` 节点；
- 原厂 Android `clk_summary` 为空、`clk_dump` 为 `{}`；
- `utpa2k.ko` 没有 UART/IR/RTC gate 的 rate/provider 信息；
- 当前 mainline DTS 中 UART/IR/RTC 也没有 `clocks`，因此不凭空添加。

## 3. 其它

- CLKGEN2 `FCIE_SYN` parent/rate、CLKGEN1 per-clock 表没有新证据；
- GOP reset/power-domain 没有 vendor 资料；
- panel timing replay 仍本地 pnl patch；
- 已补 GOP gates、COMMON_CLK 依赖、MAINTAINERS clock/driver 路径；
- disp7 实机通过（GOP0/fb0/connector，`/proc/iomem` 三窗口独占）。

## 4. 结论

上述剩余边需要 M7642 CKG/CLKGEN2/power-domain 资料，不能用猜测定 DTS。
当前可确认的 clock/display upstream 边已完成；goal 保持 active，等待更多
vendor 证据后继续。
