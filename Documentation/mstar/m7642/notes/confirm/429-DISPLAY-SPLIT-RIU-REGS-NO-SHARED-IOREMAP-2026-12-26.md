# 429 · Display 拆分 GOP 子窗口 reg，去掉共享 RIU ioremap

## 1. 结论

`devm_ioremap` 共享整个 RIU 只是 bring-up 权宜，不应上游；它掩盖了
GOP binding 把整个 RIU 当成自己的 reg 的错误。

根因：

- GOP 的 `reg = 0x1f200000 0x80000` 覆盖整个 RIU；
- RIU 内已有 UART `0x1f201300+0x100`、CLKGEN0 `0x1f201600+0x200`、
  clock-controller `0x1f247e00+0x200` 等子设备；
- `devm_platform_ioremap_resource()` 申请整段 RIU 时，这些子区间已经占用，
  所以返回 `-EBUSY`，与 UART 描述无关，而是 GOP reg 过大；
- 禁用本地 gflip 后仍然 EBUSY，证明不是 gflip 造成的。

正确模型：

- GOP banks：`0x1f240000-0x1f242fff`；
- OSD mixer：`0x1f260000-0x1f260fff`；
- STGEN/scaler：`0x1f262000-0x1f262fff`；
- 三个 reg 窗口用 `reg-names = "gop", "osd", "stgen"`，驱动用
  `devm_platform_ioremap_resource_byname()` 独占映射；
- GOP clock gate 在 CLKGEN0 的 `0x1f201700/0x1f201704`，不在 GOP 窗口中；
  驱动不再直接写这些 gate（后续如需动态管理，应由 CLKGEN0 clock provider
  提供时钟）。

## 2. 实机结果

disp6（gflip=n，无 gflip 模块，source 的最终内容与 cleanup commit 一致）：

- image md5 `bcf597f9b30f891037ffccf6d45e22a1`；
- `/proc/iomem`：
  - `1f240000-1f242fff : 1f240000.display gop`
  - `1f260000-1f260fff : 1f240000.display osd`
  - `1f262000-1f262fff : 1f240000.display stgen`
  - UART 与 CLKGEN0 子区间保持不变；
- `mstar-drm 1f240000.display` 正常 probe，GOP0/2 GWIN，fb0
  `mstar-drmdrmfb`，connector connected/enabled 1920x1080；
- 无 display error，无 gflip/pnl 加载。

## 3. 最终代码/文档

- display branch：commit `41b23ce8ee90` (binding)、`aba1761929dc` (DTS)、
  `2f35706d5e66` (driver)、`ca9b1466bb4a` (MAINTAINERS)；
- v5 DTS branch：三个子窗口的 binding/DTS 已同步；
- `patches/10-display-drm-kms`、`patches/09-dts-v5` 已按新模型重新生成；
- 当前 TV 运行 disp6。

Checkpatch 仍只有 Signed-off-by（AI 不能代签）、逐 patch MAINTAINERS/
new-file 提示，以及 cover diffstat 长文件名提示。
