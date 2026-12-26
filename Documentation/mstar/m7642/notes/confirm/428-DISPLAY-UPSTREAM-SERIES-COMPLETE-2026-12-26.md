# 428 · Display 上游系列收尾与最终验证

> **Correction (note 429):** the shared `devm_ioremap` workaround was only a
> bring-up stopgap and is not upstream.  The final driver uses three exclusive
> GOP/OSD/STGEN reg windows and does not touch the CLKGEN0 clock gates.


## 1. 最终产物

Display 独立 series：`patches/10-display-drm-kms/`

- GOP binding；
- GOP DTS/timing；
- `drivers/gpu/drm/mstar` GOP KMS driver；
- MAINTAINERS。

Clean upstream DTS series：`patches/09-dts-v5/`

- 基于 v4，去掉 display memory/simple-framebuffer；
- 加入 GOP binding、GOP+display-timings 节点；
- 更新 MAINTAINERS。

本地 fallback：`patches/03-display` 中的 mstar-gflip/mstar-pnl，
以及 `patches/08-display-aosp`；见 note 427。

## 2. 最终验证证据

- `disp4` 镜像：md5 `bd4bd46b315b84559e17ed89449ad0a2`，
  source `aa2d3e7545d1`（后续仅 commit message 和对齐空白变化）；
- 启动成功：GOP0/2 GWIN、GOP0 INIT、scaler 1920x1080->3840x2160；
- `mstar-drm` 初始化，fb0 `mstar-drmdrmfb`，1920x1080；
- connector connected/enabled；
- 无 display error；本地 gflip/pnl 未加载；
- 共享 ioremap 回归：`devm_platform_ioremap_resource` 会与本地 gflip
  争用 RIU，已改用 `platform_get_resource` + `devm_ioremap`；
- 当前 TV 运行 disp4 新 DRM/KMS。
- v5 DTS：DTB build PASS，dt-doc-validate PASS，dt-validate 无
  display/GOP/timing error（v5 去掉了 bring-up EMAC/USB，不能直接网络实机测试）。

## 3. checkpatch 状态

- display series：仅剩 Signed-off-by（AI 不能代签）、逐 patch 的
  MAINTAINERS 提示、cover diffstat 长文件名提示；
- v5 DTS series：仅剩 Signed-off-by 和逐 patch 的 new file/MAINTAINERS 提示。

## 4. 结论

display 子系统已形成可提交的上游 DRM/KMS 栈，GOP 功能在新 driver 中，
局部 panel timing/gflip fbdev/AOSP 保留本地 patch，硬件验证通过。
