# 35 · 2026-12-24 活跃 GOP 额外对齐导致 R/B 通道交换（overlay 红色变蓝）与删除

> 状态：**发现并删除 `mstar_gop_align_active_extra()`**。该函数把 Android GOP0
> dump 的 `0x0A0/0x0EC/0x0FC` 值写到 Linux GOP0，导致红色 overlay buffer 显示为
> 蓝色（R/B 通道交换）；fbcon 白字无法暴露此问题。删除后 overlay 红色恢复。
> 最终镜像 md5 `de23f42b15d1a05b463e5d1c63ae2f45`，kernel HEAD
> `b7da07b5b4af`；测试后 TV 已回 stock Android 在线。

## 1. 现象与定位

- 在 note34 的最终镜像（`6eae8f55...`，此时 active-extra 仍仅 GOP0 生效）上做
  overlay 回归：`kms-overlay 8 0xff 3 0xffff 200 100 640 360`。
- 预期：左上角 640x360 红色矩形。实际相机帧：
  `logs/camera/regress-overlay-on-20261224-1101.jpg` 中矩形为蓝白色，
  中心区域平均 RGB ≈ `169.6 / 189.8 / 255.0`。
- fbcon 文字仍可见，因此“文字可见”回归不会发现该色通道问题；白字 R=G=B 掩盖
  通道交换。
- 根因：`mstar_gop_align_active_extra()` 把 Android GOP0 dump 的
  `base+0x0A0 = 0x4000`、`base+0x0EC |= 0x3`、`base+0x0FC = 0x0BFF` 写到
  Linux GOP0。该组值是在 Android 的 CSC/OSD 配置下观察到的运行态，和 Linux
  固定 `C_CSC=0x000D`、线性 ARGB 路径组合时，`0x0A0` 等位改变了通道处理，
  红色 buffer `0xffff0000` 被当作蓝色输出。

## 2. 修复（提交 `b7da07b5b4af`）

- 删除 `mstar_gop_align_active_extra()` 及其调用；活跃 GOP 不再写这组 GOP0
  Android 运行态值。
- 保留此前经视觉确认的安全限制：
  - `DISP_EN` 保持置位（`afb0d557`）
  - 保留 bootloader `GOP_MUX`（`f241295e`）
  - inactive GOP init 仅 GOP0（`cd9c4cc4`）
  - active vendor-extra 不再全实例写（`cd9c4cc4`/`56206dab`）
  - primary blending 仅 GOP0 开启（`49a86e5d`）
- 注意：`0x1F2404EC` 等旧对齐只对 GOP0 有效，且其中 `0x4A0/4FC` 的
  Android GOP0 运行态值不能直接用于 Linux 的 RGB/CSC 路径。

## 3. 修复后视觉验证

镜像：`out/m7642-disp-gop0win.img` md5
`de23f42b15d1a05b463e5d1c63ae2f45`（clean HEAD `b7da07b5b4af`）。

- recovery/GOP0 + overlay 红色矩形：
  `logs/camera/final2-overlay-red-20261224-1104.jpg`：
  - fbcon 文字可见
  - 640x360+200+100 矩形为红色/粉红
  - 矩形中心平均 RGB ≈ `255.0 / 128.1 / 130.3`（修复前为蓝 `169.6/189.8/255.0`）
- recovery 基线：`logs/camera/final2-recovery-20261224-1104.jpg`
- normal/GOP2：`logs/camera/final2-normal-20261224-1105.jpg`，fbcon 文字可见
- 测试后恢复 `tv-before-normal-736/752.bin` 两份 Env 并 cold powercycle；
  stock Android `sys.boot_completed=1`

## 4. 回归规则补充

1. 显示成功的判据不仅是“出现文字”，还要检查 **纯色/彩色内容** 的 R/G/B
   是否与写入值一致（至少红/绿/蓝三色）；白字不能发现 CSC/通道交换。
2. 禁止再恢复 note31/32/33 中已被 note34/本节否定的 GOP0 运行态额外对齐
   （0x0A0/0x0EC/0x0FC）；如将来要使用，必须在 Linux `C_CSC` 配置下用红色
   与蓝色分别做视觉验证。
3. overlay 红块测试应保留为每次驱动的固定回归项：`kms-overlay` 第四参数前
   的 `src/dst` 测试与 RGB 检查见 `logs/final2-overlay-red-20261224-1104.jpg`。
