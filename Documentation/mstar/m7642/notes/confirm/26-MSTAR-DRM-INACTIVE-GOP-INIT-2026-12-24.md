# 26 · 2026-12-24 mstar-drm 初始化非可见 GOP 实例（MI_OSD 批量 init 的硬件子集）

> 状态：**已按 Android `MI_OSD_Init` 的批量初始化方向，初始化除当前可见实例外的
> 全部 GOP 实例（GOP0/1/2）。** 只做硬件级 GOP 初始化（clock/CTRL/global init），
> 未启用窗口、未改 GOP_MUX/OSD enable、未接入 MI_OSD/HWC 多层。recovery 与 normal
> 两条启动路径都已验证显示不受影响。

## 1. 内核改动（提交 `9530dc8e9768`）

`mstar_gop_pipe_init()` 在初始化活跃 GOP 后调用 `mstar_gop_init_inactive()`：

```text
for i in 0..2:
    if i == active GOP: continue
    tmp = active gop with bank_global=3*i, bank_window=3*i+1, bank_csc=3*i+2
    mstar_gop_init(&tmp)          # CTRL0/CTRL1/RATE/BW/OLDADDR
    mstar_gop_set_dst_op0(&tmp)
    mstar_gop_init_gop_part(&tmp) # CTRL0 DISP_EN、VDE/MULTI_ALPHA、pixel-base、GOP 时钟打开
```

这与 Android `MI_OSD_Init` 遍历非 bootlogo GOP 调 `MApi_GOP_InitByGOP()` 的
结构对应，但只是其硬件初始化的简化子集：没有做 vendor `Ioctl_GOP_Init` 的
PerClientInit/RegDMA、SetVOPNBL、DRAM 地址、Mode1/SC 路由等，也没有 enable
窗口或写 GOP_MUX/OSD 位。活跃 GOP 仍用原逻辑，visible mux 不变。

## 2. 板级验证

镜像：`out/m7642-disp-gop0win.img` md5
`57b903d7123ebde368a9fa078bfbace9`（clean kernel `9530dc8e9768`，workspace
`disp-gop0win`）。

### recovery / GOP0

dmesg：

```text
mstar-drm: GOP instance 0 (2 GWIN)
DRM CRTC enable: GOP0
InitGopPart: gop0 ...
InitGopPart: gop1 ...
GOP1 inactive instance initialised
InitGopPart: gop2 ...
GOP2 inactive instance initialised
GOP0 window1 overlay available above window0
```

读回：

```text
0x1F240400 (GOP0 global CTRL0) = 0xC018   (active)
0x1F240A00 (GOP1 global CTRL0) = 0xC008   (inactive, clock/init done)
0x1F241000 (GOP2 global CTRL0) = 0xC008
0x1F260018 (OSD enable)        = 0xD800   (unchanged)
0x1F2405F8 (GOP_MUX)           = 0x0042   (unchanged)
```

相机帧 `logs/camera/allgop-recovery-20261224-0854.jpg` 仍是正常 fbcon/显示，
没有因为初始化非可见 GOP 而改变 mux/OSD。

### normal / GOP2

用 note24 的一次性 bootcmd 环境冷启：

```text
mstar-drm: GOP instance 2 (1 GWIN)
DRM CRTC enable: GOP2
GOP0 inactive instance initialised
GOP1 inactive instance initialised
```

GOP2 primary 正常显示 fbcon：`logs/camera/allgop-normal-20261224-0901.jpg`。
随后从测试镜像 `insmod mstar-fcie.ko` 写回 `tv-before-normal-736/752.bin` 并
powercycle，stock Android 恢复（`sys.boot_completed=1`）。

> 注意：测试镜像每次冷启不会自动加载 `mstar-fcie.ko`；不 `insmod` 时
> `/dev/mmcblk0p2` 不存在，env 写入会静默失败（本轮第一次 normal 测试因此仍启动
> 了 Android）。之后先 `insmod + sleep 2` 再写 mmcblk0p2，读回 md5 成功。

## 3. 下一步

- 在多 GOP init 基础上，下一阶段要补 vendor `Ioctl_GOP_Init` 的完整子序列
  （RegDMA/DRAM/SetVOPNBL/Mode1/SC/OSD enable）并在安全路径验证 GOP_MUX/OSD
  与 Android normal（0x81/0xF800）一致；
- 最终才接入 MI_OSD/HWC 的窗口/图层创建与 AOSP 显示栈；
- 当前 Linux DRM 的可见显示仍使用 bootloader 可见 GOP（recovery=GOP0，
  normal=GOP2）的 primary/overlay，不受该 inactive init 影响。
