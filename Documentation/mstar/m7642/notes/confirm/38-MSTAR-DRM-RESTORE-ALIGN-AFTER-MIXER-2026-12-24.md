# 38 · 2026-12-24 alpha 根因确认后恢复被隔离的 GOP 对齐功能

> 状态：note36/37 确认 alpha 根因是 GOP MIXER 空桩，不是 OSD/Mode1/inactive
> init/VOPNBL；之前为定位 alpha 临时关闭的这些对齐功能已恢复，双路径重新
> 视觉确认文字可见。当前镜像 md5 `d6dfb4814735a8cfbd6aab49e0d735a3`，
> kernel HEAD `9de7651b9205`；测试后 TV 已回 stock Android。

## 1. 恢复内容

revert 以下三个“alpha 隔离”提交（代码恢复到 `e910261c24f5` 的对齐状态）：

- `c568789090f5` disable inactive GOP init
- `668cfc656584` restore 3-mux OSD / bootloader Mode1
- `c5685ad35e4f` drop VOPNBL writes

合并为提交：

```text
9de7651b9205 drm: mstar: restore alignment features after alpha root cause (MIXER stub)
```

恢复后保留的安全边界：

- `DISP_EN` 置位（`afb0d557`）
- 保留 bootloader `GOP_MUX`（`f241295e`）
- active extra 对齐删除（`b7da07b5`，避免 GOP0 R/B 通道交换）
- primary blending 关闭（`e910261c`）
- inactive GOP init 仅在 recovery/GOP0 路径执行

## 2. 视觉验证

镜像：`out/m7642-disp-gop0win.img` md5
`d6dfb4814735a8cfbd6aab49e0d735a3`，clean HEAD `9de7651b9205`。

- recovery/GOP0：`logs/camera/restore-align-recovery-20261224-1141.jpg`，
  fbcon 文字可见；日志恢复 inactive GOP 初始化、OSD 五 mux 位、Mode1 0xC2、
  VOPNBL 写入。
- normal/GOP2：`logs/camera/restore-align-normal-20261224-1142.jpg`，
  fbcon 文字可见。
- 测试后恢复 `tv-before-normal-736/752.bin` Env 并 powercold powercycle；
  stock Android `sys.boot_completed=1`。

## 3. alpha 限制仍然存在

- `W_ALPHA` 只改变 overlay 对黑/OSD 背景的亮度；同 GOP window0/window1
  不做 alpha 合成。
- 根因是 `HAL_GOP_MIXER_EnableOldBlendMode` 等 GOP MIXER 在本 build 为
  返回 9 的空桩，详见 note37；不是本轮恢复的 OSD/Mode1/VOPNBL/init 功能。
- 当前 DRM overlay 仍可用于不透明全屏/局部替换与淡入淡出，不可依赖与 primary
  半透明合成；后续需 SC/OCMIXER、多 GOP 路由或用户态合成。
