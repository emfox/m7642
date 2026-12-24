# 23 · 2026-12-24 GOP 缩放能力结论与 DRM 1:1 overlay 限制验证

> 状态：**GOP 只有 per-GOP 的全局 scaler，没有 per-window scaler。**
> DRM overlay/primary 的 1:1 约束是硬件限制，不是驱动偷懒；用户态合成器需先把
> 内容缩放到 plane buffer，再交给 GOP 窗口。本轮驱动无需改动，测试工具增加源/
> 目的尺寸分离以验证缩放请求被拒绝。

## 1. 厂商代码证据

- `mt9653/mt5870/gop/drv/drvGOP.c`：
  - `MDrv_GOP_GWIN_SetStretchWin(pGOPCtx, u8GOP, x, y, width, height)` — stretch
    window 参数只有 `u8GOP`（GOP 实例），没有窗口参数；对应寄存器是
    `GOP_4G_STRCH_HSZ/VSZ/HSTR/VSTR` 组。
  - `MDrv_GOP_GWIN_Set_HSCALE(pGOPCtx, u8GOP, bEnable, src, dst)` /
    `Set_VSCALE(...)` — 每 GOP 一个缩放比例；内部调用
    `KDrv_HW_GOP_GWIN_Set_HSCALE(u8GOP, 0, ratio)`（窗口参数固定为 0）。
  - `GOP_SetGopGwinHVPixel()` 只写窗口的目的 H/V 起止（`HAL_GOP_SetGopGwinHVPixel`），
    不写独立源/目的缩放比例。
- 窗口信息结构 `DRV_GOP_GWIN_INFO` 有源 buffer 地址/宽度/高度与目的 H/V 区域，
  但缩放能力来自 GOP 全局 stretch 控制；每窗口只有位置/裁剪/alpha/格式。
- 结论与当前 Linux 模型一致：DRM CRTC 1920x1080 是 GOP canvas，窗口是 canvas 内
  1:1 区域；GOP 全局 scaler 再把整个 canvas 放大到面板 3840x2160。overlay 不能
  在 GOP 内独立做不同比例的 1D/2D 缩放，必须由用户态 GPU/软件先缩放。

## 2. 板级验证（拒绝缩放）

`m7642-build/display-tools/kms-overlay.c` 增加可选 `src-w src-h`（第 11/12 参数），
在保持目的 `320x180+200+100` 的情况下：

- 1:1：`src=320x180` → `SETPLANE_ON` 成功，dmesg 输出
  `plane1: dst 320x180+200+100 src 320x180+0+0`；日志
  `logs/kms-overlay-scale-1to1.log`。
- 2:1：`src=640x360` → `SETPLANE(on): Numerical result out of range`（-ERANGE），
  进程 rc=1，驱动 `plane1` 无新更新；日志
  `logs/kms-overlay-scale-2to1.log`。

这说明 `DRM_PLANE_NO_SCALING` 的检查生效，硬件不支持每窗口独立缩放时不会静默
产生错误画面。

## 3. 当前状态与下一步

- kernel 无新提交；测试镜像仍为 `out/m7642-disp-gop0win.img` md5
  `db53777b1b949910a1cccafd122bae38`（kernel `93d23067f6a8`）。
- 测试后已用 `tools/host/powercycle` 回到 stock Android，`sys.boot_completed=1`；
  p26 仍为该镜像，MPOOL Env 原厂。
- 局部 go2rtc 已在本机（办公室 IP `172.21.23.222`）重新启动，抓帧走
  `http://127.0.0.1:1984`。
- 显示主线下一块：**多 GOP/HWC/MI_OSD 路径**，或先验证正常 p8/GOP2 路径在本驱动下
  的完整启动；缩放结论已闭合，不再尝试 per-window scaler。
