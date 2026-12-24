# 29 · 2026-12-24 mstar-drm 对齐 Mode1（0x1F26216C=0xC2）

> 状态：**驱动在 GOP init 时置 `0x1F26216C` 的 GOP0/mux1 Mode1 使能位
> bits[7:6]（0xC0），同时保留 VOP path 低 2 位=2，读回 `0x00C2`，与 Android
> normal 运行态一致。** recovery/GOP0 与 normal/GOP2 两条路径
> 显示均正常。镜像 `33d58c6222137bde95f3c06ca6abd09a`，kernel HEAD `34d0646f6094`。

## 1. 内核改动（提交 `34d0646f6094`）

`mstar_gop_pipe_init()` 在 OSD enable 后读改写：

```c
mode1 = readw(riu + 0x6216c);
mode1 |= BIT(7) | BIT(6);
writew(mode1, riu + 0x6216c);
dev_info(dev, "Mode1 0x1f26216c=0x%04x", mode1);
```

- 低 2 位 `0x2` 是 VOP path，保持不动。
- bits[7:6] 是 HAL_GOP_SetGOPEnable2Mode1 为 GOP0/mux1 写的 Mode1 enable
  （Android normal 最终值 0xC2）。
- 此前驱动只读不写，Linux recovery 为 0x0002；note 28 中先手工验证过写
  0xC2 不影响 recovery 显示，本轮正式纳入 driver。

## 2. 双路径验证

镜像 `out/m7642-disp-gop0win.img` md5
`33d58c6222137bde95f3c06ca6abd09a`（clean kernel `34d0646f6094`）。

recovery / GOP0：

```text
mstar-drm: GOP instance 0 (2 GWIN)
mstar-drm: Mode1 0x1f26216c=0x00c2
Mode1=0x00C2
GOP_MUX=0x0081
OSD=0xF800
```

相机帧 `logs/camera/mode1-recovery-20261224-0917.jpg`。

normal / GOP2（一次性 bootcmd 冷启）：

```text
mstar-drm: GOP instance 2 (1 GWIN)
mstar-drm: Mode1 0x1f26216c=0x00c2
Mode1=0x00C2
GOP_MUX=0x0081
```

相机帧 `logs/camera/mode1-normal-20261224-0918.jpg`，fbcon 正常。
测后写回 `tv-before-normal-736/752.bin` 并 powercycle，stock Android
`sys.boot_completed=1`。

## 3. 当前对齐状态

| 项 | Linux 当前 | Android normal |
|---|---|---|
| GOP_MUX 0x1F2405F8 | 0x0081 | 0x0081 |
| OSD enable 0x1F260018 | 0xF800 | 0xF800 |
| Mode1 0x1F26216C | 0x00C2 | 0x00C2 |
| VOP path (Mode1 low2) | 2 | 2 |
| 0x1F26208C bit5 | 0 (0x0C80) | 0 |
| 0x1F261EAC bit6 | 1 (0x0040) | 1 |
| 0x1F260014 | 0x0808 | 0x0808 |

剩余 vendor Ioctl_GOP_Init 项：RegDMA/PerClientInit、DRAM 地址初始化、
窗口/图层创建动态路径与 MI_OSD/HWC/AOSP 显示栈。
