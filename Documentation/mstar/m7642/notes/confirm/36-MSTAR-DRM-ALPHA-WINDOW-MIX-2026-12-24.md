# 36 · 2026-12-24 overlay alpha 只淡化自身、不与 primary 合成

> **补充（2026-12-24 11:45）：** `utpa2k` 的 GOP MIXER 在本 build 是空桩
> （`HAL_GOP_MIXER_EnableOldBlendMode` 返回 9），所以同 GOP 两个 GWIN 无法做
> window0/window1 真 alpha 合成；见
> [37-MSTAR-DRM-GOP-MIXER-STUB-2026-12-24.md](37-MSTAR-DRM-GOP-MIXER-STUB-2026-12-24.md)。


> 状态：**用户指出“两张透明度图里文字没透出来，但颜色变淡了”后重新做了可见
> fbcon 背景上的 alpha 扫描，确认：`W_ALPHA` 会改变 overlay 的亮度，但 overlay
> 没有与 primary/window0 做半透明合成，文字始终不透出。**
> 之前 note19/21 的“plane alpha 已完成”结论不成立（那组照片是黑屏/黑背景）。
> 该问题当前仍是显示的未完成项。

## 1. 可控 alpha 扫描（stable 镜像，recovery/GOP0）

在可见 fbcon 文字的主屏上，同一机位按 plane alpha 扫 5 档；每档 hold 8s、
在第 4s 取帧；overlay 为全屏红色 ARGB8888，pixel alpha=0xff：

| plane alpha | 中间区域平均 R/G/B | fbcon 文字是否透出 |
|---|---|---|
| 0x0000 | 99.4 / 92.2 / 98.9 | 是（overlay 不可见） |
| 0x4000 | 197.1 / 70.5 / 106.4 | **否**，只是颜色变淡 |
| 0x8000 | 253.1 / 45.6 / 90.6 | **否** |
| 0xc000 | 254.9 / 69.8 / 86.6 | **否** |
| 0xffff | 254.8 / 80.7 / 93.1 | **否** |

帧：`logs/camera/stable2-alpha-0x{4000,8000,c000,ffff}.jpg`，基线
`stable-alpha-base.jpg`。这印证了用户观察：颜色有明暗变化，但文字没有透出来。

## 2. 对旧结论的纠正

- note21 §2.1 的 plane alpha 表（0x0000/0x4000/0x8000/0xc000/0xffff）是在
  控制台为空白/黑屏时拍的：
  - `logs/camera/plane-alpha-0x0000-20261224-0736.jpg` 本身就没有 fbcon 文字；
  - 该表变化只能说明“叠加色亮度随 alpha 变化”，不能证明 overlay 与 primary
    窗口做了半透明混合。
- 因此 note19 “alpha=0x80 仍偏不透明”的疑问和 note21 “plane alpha 已闭合”
  都需要按本节修正：**目前 alpha 是 overlay 对底层/黑色背景的淡入淡出，
  不是 window1 与 window0 的窗口间 alpha 合成。**
- 先前为定位 alpha 而做的保守简化（inactive GOP init 关闭、OSD 只 3 mux、
  Mode1 写移除、VOPNBL 写移除）都不是本问题的根因；它们保留在 stable
  镜像中，后续修 alpha 时可逐项恢复并重新做视觉回归。
- 另有尝试：清 W_ALPHA bit15、主窗口 blending 开关、priority 0x0000/0x0011、
  关闭 inactive GOP 等，均未让文字透出，暂不把这些当根因；下一轮应重点核对
  vendor `MDrv_GOP_GWIN_EnableMultiAlpha`/`_HAL_GOP_SetBlending` 与
  window priority 的完整组合，而不是继续 tweak 单个 W_ALPHA 位。

## 3. 当前 stable 镜像

- 镜像：`out/m7642-disp-gop0win.img` md5
  `f2fa55b498c1850cadcd2a810e887794`
- kernel HEAD `c5685ad35e4f`（clean 构建）
- 双路径文字视觉确认：
  - recovery：`logs/camera/stable-recovery-20261224-1135.jpg` 文字清晰
  - normal：`logs/camera/stable-normal-20261224-1140.jpg` 文字清晰
- 测试后恢复 `tv-before-normal-736/752.bin` Env 并 powercycle；stock Android
  `sys.boot_completed=1`

## 4. 下一步（针对 alpha 的真正问题）

1. 以可见 fbcon 文字作背景，不再用黑屏照片；验收必须同时看“颜色变化”和
   “文字是否透出”。
2. 逐项核对 GOP 双 window 合成路径：
   - `GOP_4G_MULTI_ALPHA`（0x1790）各 bit 的真实含义；
   - `G_WIN_PRIO` 两个 rank 相同/不同时是否允许 window 间混合；
   - vendor `_HAL_GOP_SetBlending` 只写 W_CTRL0 bit14 + W_ALPHA 低字节，
     与本驱动额外写 bit15/new-alpha-mode、以及 `GOP_MULTI_ALPHA` bit7 的组合；
   - 是否需要 window0 也参与 multi-alpha / blend，才能让 window1 叠在 window0 上。
3. 修复后重新验证 `kms-overlay` 的 0x4000/0x8000/0xc000 与文字透出，再把
   incoherent 的 alpha 属性标记为真正闭合。
