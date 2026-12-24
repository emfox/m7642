# 37 · 2026-12-24 GOP window alpha 为何不与 primary 合成：MIXER 是空桩

> 状态：**结合 note36 的可见背景 alpha 扫描和 `utpa2k.ko` 反汇编，确认本 build
> 的 GOP MIXER 没有编入（`HAL_GOP_MIXER_EnableOldBlendMode` 等是返回 9 的空桩）。
> 同 GOP 的两个 GWIN 通过 `G_WIN_PRIO` 排序显示，但本 build 没有 window0/window1
> 之间的 alpha 混合器；`W_ALPHA` 的效果只是 overlay 对 OSD/黑色背景的淡入淡出。**
> 因此当前 DRM overlay 的 `alpha` 不能当作 primary 之上的半透明合成使用；
> 真正的窗口间合成需要 SC/OCMIXER 或 vendor MI_OSD 的多层路径。
> 当前稳定镜像仍是 `f2fa55b498c1850cadcd2a810e887794`（HEAD `c5685ad35e4f`）。

## 1. 硬件 API 证据

从 `ref/hal-dumps/utpa2k.ko` 反汇编：

- `MDrv_GOP_GWIN_EnableMultiAlpha`（0x3763c0）：
  - 写 `HAL_GOP_Write16Reg(..., mask=0x80)`，目标寄存器换算为 GOP
    `G_MULTI_ALPHA`（物理 0x1F2404F0）的 **bit7**。
  - 本驱动已写 `0x1790`（bit7 + bit10 + ...），与 vendor 一致。
- `MDrv_GOP_GWIN_Set_BGWIN_Alpha`（0x379d08）：
  - 写 `mask=0x1f00` 的 bits[12:8]，值由两个 8-bit 参数构成；名字是
    “BG window alpha”，只能说明 vendor 有一个“背景窗口 alpha”概念，不是
    window0/window1 的相互合成。
- `HAL_GOP_MIXER_EnableOldBlendMode`（0x387564）：
  ```asm
  mov w0, #0x9
  ret
  ```
  **纯空桩，返回 9**。同组 `HAL_GOP_MIXER_SetGOPEnable2Mixer` / `SetMux` 也是
  空桩（gop-enable-protocol.md §7 已记录），说明该 build 没编入 GOP MIXER
  （`SUPPORT_GOP_MIXER` 未开）。
- 因而 `G_WIN_PRIO`（0x1F240480）目前只是窗口选择/排序，无法提供 window0 与
  window1 之间的真 alpha 合成；这与 note36 实验一致：
  `alpha=0x4000/0x8000/0xc000` 会改变 overlay 亮度，但 fbcon 文字始终不透出。
- 这同时解释了为什么对 `W_ALPHA` 位、primary blending、priority 值、
  inactive GOP 做了多种组合仍无文字透出：缺的是 MIXER，不是某个 alpha 位。

## 2. 对驱动/文档的影响

- note19/21 的 alpha “完成”结论需再次修正：当前 `alpha` property 可以用于
  **overlay 淡入/淡出到黑背景**，不能声称可做 **window 间合成**。
- note36 的两个更正横幅与本节一致；后续不要再把单个 W_ALPHA 位当作根因反复
  poke。
- 对当前 Linux DRM 用户态，能保证的行为是：
  - primary 正常显示（fbcon/任意 DRM fb）；
  - overlay window1 可全屏/局部替换显示，alpha=0 不可见，alpha 非 0 时按
    OSD/黑背景亮度衰减；
  - 不可依赖 overlay 与 primary 的半透明叠加。
- 如需真正的 HWC 两层半透明合成，路线是：
  1. 使用 SC/OCMIXER（`GOP_SC_OCMIXER_ALPHA` 0x1F205EA0 一带；早期尝试过但
     当时发现写不进去，需要在完整 SC 时钟/路径初始化后重试）；或
  2. 使用多个 GOP 实例 + full SC routing（multi-GOP MI_OSD 方案）；或
  3. 用户态先做合成，再提交一个最终 framebuffer（当前最实际的 AOSP/HWC 方案）。

## 3. 当前状态

- 稳定镜像 `out/m7642-disp-gop0win.img` md5
  `f2fa55b498c1850cadcd2a810e887794`，kernel HEAD `c5685ad35e4f`。
- recovery/normal 双路径均已视觉确认 fbcon 文字：
  `stable-recovery-20261224-1135.jpg`、`stable-normal-20261224-1140.jpg`。
- overlay 红/蓝纯色检查通过；同 GOP window alpha 的“真合成”仍未完成，
  但已定位到原因（MIXER 空桩），不是 driver 调参问题。
- 当前测试后 TV 已回 stock Android 在线；未再改动 Env。

## 4. 下一步

1. 先在 Linux 里尝试完整初始化 SC/OCMIXER（不是只写一个 alpha 寄存器）：
   核对 `GOP_SC_GOPEN`、`VOP2BLENDING_L/H`、`OCMIXER_ALPHA`、`OCBANKSEL` 的
   时钟/源选择条件，确认能否让 GOP0 window0/window1 在 SC 层合成。
2. 若 SC/OCMIXER 路由仍不可达，则把 overlay alpha 的 DRM 语义降级为
   “overlay opacity against background”，并在文档/驱动属性说明中避免误导
   HWC；或优先走“用户态合成一个 framebuffer”方案完成 AOSP 显示。
