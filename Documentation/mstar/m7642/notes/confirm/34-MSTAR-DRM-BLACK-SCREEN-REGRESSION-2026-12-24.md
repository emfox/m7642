# 34 · 2026-12-24 黑屏回归纠正与最终修复（子代理审计 + 视觉回归）

> 状态：**经独立子代理审计和逐版本视觉回归，定位并修复了本轮引入的正常路径
> 黑屏；recovery/GOP0 与 normal/GOP2 两条路径现均显示 fbcon 文字。**
> 最终镜像 md5 `6eae8f552b75d2d5f3fb9eaca2f90b50`，kernel HEAD
> `49a86e5d07b3`；测试后 TV 已回 stock Android 在线。

## 1. 纠错（先读）

- 2026-12-24 之前 note31/32/33 中“CTRL0=0x4018 与 Android 对齐后双路径正常”
  是**错误结论**：当时只看了相机平均亮度（环境反射会把黑屏拍成灰色），没有
  看到 fbcon 文字。真实情况是：清 `DISP_EN` 后两条路径都黑屏，相机“灰色”是
  环境反光。
- 判据必须是**画面出现可辨识的 fbcon 文字/图形**（用 read_image 看图），
  不能用平均亮度或相机的过曝/反射。
- note31 的活跃 GOP 额外寄存器对齐（`ef30a3924bc3`）把 Android **GOP0** dump
  的值写到了任意 active 实例；normal/GOP2 上写入这些值导致正常路径黑屏。
- note33 中“0x1F262424 bit1 是只读状态位”仍成立；GOP_INT 掩码 0xBA 的结论
  仍成立，但“CTRL0 bit15 可清”被本轮实验否定，必须保持置位。

## 2. 子代理审计结果

独立子代理逐帧核对旧照片和 `git diff 93d230..HEAD`，给出：

- 真正最后一次 normal 正常版本是 `20bc96a25f7b`：
  - `logs/camera/vendorextra-normal-20261224-0925.jpg` 有 fbcon 文字；
  - `vendorextra-recovery-20261224-0924.jpg` 有 fbcon 文字。
- `18743356f1c0`（清 `DISP_EN`）让两条路径都黑屏：
  - `align2-recovery-0934.jpg`、`align2-normal-0936.jpg` 实为黑屏；
  - `afb0d557effc` 恢复置 `DISP_EN` 后 recovery 文字出现，normal 仍黑
    （`disp-en-fixed-1006.jpg` 可见，`disp-en-fixed-normal-1008.jpg` 黑）。
- 在保留 `20bc96a` 兼容行为的前提下，剩下的 normal 专用差异中可信度最高的是
  `mstar_gop_align_active_extra()`（`ef30a3924bc3`）写入的 GOP0 状态被应用到 GOP2；
  其次为 primary 强制 blending。`G_INT` 掩码为低概率。
- 另外确认之前手工 devmem 复原有两个问题：若干地址写的是 GOP0 地址而非 GOP2；
  fbdev client 也会在热路径重写寄存器，因此必须用镜像级回归而不是跑着系统时
  poke 后断言。

## 3. 修复提交（按顺序）

- `afb0d557effc` `drm: mstar: keep DISP_EN set; clearing it blacks the panel`
  - `G_CTRL0.DISP_EN`（bit15）必须保持置位；清掉会黑屏，与 Android normal
    的 `0x4018` 差异是硬件路径差异（Android 有完整 MI_OSD/SC 启动链路）。
- `f241295e3b40` `drm: mstar: keep bootloader GOP_MUX mapping (0x81 blacks normal path)`
  - 不强制 `GOP_MUX=0x81`，保留 bootloader 的 0x42；OSD enable 从实际 map
    推导（仍得 0xF800）。
- `cd9c4cc41c45` `drm: mstar: skip inactive GOP init on normal GOP2 path (black screen)`
  - 非可见 GOP 的 `mstar_gop_init_inactive()` 仅在 active instance==0（recovery）
    执行；normal/GOP2 保留单实例路径。
- `533da73f3959` `drm: mstar: do not force primary blending (normal path black)`
  - 取消 primary 无条件 `blend=true`。
- `56206dabccd8` `drm: mstar: restrict active extra alignment to GOP0 (GOP2 black)`
  - `mstar_gop_align_active_extra()` 仅 active instance==0（GOP0）执行。
- `49a86e5d07b3` `drm: mstar: enable primary blending only on GOP0 (recovery)`
  - 恢复 GOP0 的 primary blending（GOP0 需要 bit14=1 才能显示 fbcon），
    GOP2 保持 blending off；即 instance 相关。
  - 最终两路径行为：GOP0 recovery `W_CTRL0=0x4051`，GOP2 normal `W_CTRL0=0x0051`。

## 4. 最终视觉回归（本机相机 + read_image）

镜像 `out/m7642-disp-gop0win.img` md5
`6eae8f552b75d2d5f3fb9eaca2f90b50`（clean HEAD `49a86e5d07b3`）。

1. recovery / GOP0（BCB recoverycmd）：

```text
GOP instance 0 (2 GWIN)
InitGopPart: gop0 HS_PIPE=0x11c, DISP_EN set
W_CTRL0 = 0x4051
```

帧 `logs/camera/blend-gop0-recovery-20261224-1053.jpg`：**fbcon 文字清晰可见**。

2. normal / GOP2（一次性 bootcmd）：

```text
GOP instance 2 (1 GWIN)
InitGopPart: gop2 HS_PIPE=0x120, DISP_EN set
W_CTRL0 = 0x0051
```

帧 `logs/camera/blend-gop0-normal-20261224-1054.jpg`：**fbcon 文字清晰可见**。

3. 最终镜像 recovery 上再跑双平面 atomic 合成测试（`kms-atomic2`）：

```text
ATOMIC_ON primary blue + overlay red alpha=0x8000
ATOMIC_OFF primary restored orig_fb=47
```

相机中央区域平均 RGB：

| 阶段 | R/G/B |
|---|---|
| atomic on（蓝底 + 50% 红色 overlay） | 152.5 / 154.5 / 255.0 |
| atomic after（恢复原 primary） | 98.8 / 94.3 / 98.3 |

帧 `logs/camera/final-atomic-{before,on,after}-20261224-1058.jpg`。

测试后从测试镜像恢复 `tv-before-normal-736/752.bin` 两份 Env 并 cold
powercycle，stock Android `sys.boot_completed=1`。

## 5. 当前结论

- 两条路径都重新达到“可见 fbcon 文字”的硬判据；不再使用亮度/颜色均值作为
  显示成功判据。
- 之前 note31/32/33 的“全对齐且正常”按本节纠错；寄存器 diff 分析中的
  G_INT/0x424 只读结论文档见 note33，但 `CTRL0 bit15=0x4018` 不可用，最终
  GOP0 CTRL0=0xC018。
- 后续任何显示改动必须先做本镜像级视觉回归（recovery+normal 分开拍帧），
  不能只凭亮度或单个寄存器读回。

## 补记（2026-12-24 11:08）

note34 的镜像 `6eae8f55...` 上，overlay 红色 buffer 实为蓝色（R/B 通道交换）；
根因是 active GOP 的 Android GOP0 额外对齐 `0x4A0/0x4EC/0x4FC`。已删除
`mstar_gop_align_active_extra()`（提交 `b7da07b5b4af`），红色恢复；详见
[35-MSTAR-DRM-ACTIVE-EXTRA-COLOR-2026-12-24.md](35-MSTAR-DRM-ACTIVE-EXTRA-COLOR-2026-12-24.md)。
