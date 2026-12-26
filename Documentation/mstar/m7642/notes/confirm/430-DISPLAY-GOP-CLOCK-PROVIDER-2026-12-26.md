# 430 · GOP clock gates 接入 CLKGEN0 CCF

## 1. 实现

- `include/dt-bindings/clock/mstar-m7642-clkgen0.h` 新增：
  - `MSTAR_M7642_CLKGEN0_GOP0` 1
  - `MSTAR_M7642_CLKGEN0_GOP1` 2
  - `MSTAR_M7642_CLKGEN0_GOP2` 3
- `clk-m7642-clkgen0.c` 注册 GOP0/GOP1/GOP2 gate：
  - GOP0/GOP1：`0x1f201700` bit0/bit8；
  - GOP2：`0x1f201704` bit0；
  - `CLK_GATE_SET_TO_DISABLE`，当前门控源 mux 位保持 bootloader 选择；
- `mstar,m7642-gop` binding/DTS 增加 `clocks`/`clock-names`（gop0/gop1/gop2）；
- `mstar_drm` 在 GOP 探测前用 `devm_clk_get_enabled()` 启用三个 gate；
- 没有共享 RIU ioremap，GOP reg 仍为 gop/osd/stgen 三个独占子窗口。

## 2. 验证

disp7（`CONFIG_FB_MSTAR_GFLIP=n`）：

- image md5 `21a5a97847cc2ea2adbb675e83d625e2`；
- `mstar-drm 1f240000.display` 正常 probe；
- GOP0/2 GWIN、scaler 1920x1080 -> 3840x2160；
- fb0 `mstar-drmdrmfb`、connector connected/enabled；
- 无 GOP clock/display error；`/proc/iomem` 三个窗口独占且 UART/CLKGEN0 子区间不变。

## 3. 边界

- GOP clock source mux bits `[4:2]` 仍未精细建模；当前 gate 的 parent 使用
  `xtal` 描述，bootloader 选择的 source 保持不变；
- UART/IR/RTC 仍没有 mainline `clocks` 属性；是否各自有 gate 尚需按 vendor
  CKG 表逐项核对，未凭空添加；
- 原厂 Android `clk_summary` 为空、`clk_dump` 为 `{}`，因为 vendor CKG 未走
  CCF；`/dev/mem` 不存在；
- checkpatch 仅剩 Signed-off-by（AI 不能代签）、逐 patch MAINTAINERS/new-file
  提示和 cover diffstat 长文件名提示。
