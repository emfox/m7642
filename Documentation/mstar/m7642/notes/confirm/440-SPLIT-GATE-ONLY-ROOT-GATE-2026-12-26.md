# 440 · 拆分 + gate-only/root gate 落地

## 方案

按上游评审要求拆分：

- `09-dts-v5`：14 patch，bindings + DTS + MAINTAINERS；
- `10-display-drm-kms`：2 patch，只含 CLKGEN0 GOP gate driver 和 drm/mstar driver。

GOP gate 改为 **root/unparented gate**：

- `devm_clk_hw_register_gate(..., parent_name = NULL, ...)`；
- 不再声称 `xtal` 是 GOP gate parent；
- GOP source mux 不建模，保留 bootloader 选择的 source；
- display driver 只通过 CCF enable gate，不改 source bits。

## 验证

- `disp8` 构建并安装（root gate）：
  - `mstar-drm 1f240000.display` probe；
  - GOP0/GOP1/GOP2 gate 正常；
  - scaler 1920x1080 -> 3840x2160；
  - fb0 `mstar-drmdrmfb`；
  - connector connected 1920x1080；
- `dtbs_check`：
  - 只有既存的 `serial@1f201300: reg-shift 3` 警告；
  - 无 GOP/CLKGEN0/timing 错误；
- `dt-doc-validate`：CLKGEN0/GOP bindings PASS。
- TV 已恢复 `disp7`。

## 产物

- `patches/09-dts-v5/`：14 patch，cover/series/README 更新；
- `patches/10-display-drm-kms/`：2 patch，cover/series/README 更新；
- display worktree 分支：
  - `display-drm-kms`：6 commits，含 root gate；
  - `display-drivers`：2 commits，driver-only；
- 当前 TV：`disp7`。
