# AOSP / MI_OSD 兼容层技术说明

本补丁是可选层：它只做 Android TV / MI_OSD 风格的 GOP 对齐初始化，不包含
AOSP HWC2 用户态实现，也不改变基础 DRM 的 alpha/plane 能力。
Debian/Wayland 路径使用基础 `display-series` 的 0001-0004，不使用本补丁。

## 1. 为什么需要单独一层

基础驱动需要保持标准 DRM/KMS 行为，而 AOSP 的厂商 MI_OSD 在启动时会额外：

- 遍历除 bootloader 可见 GOP 之外的实例，把 GOP 时钟/寄存器准备好；
- 写 vendor 的 HAL_GOP_Init / MDrv_GOP_Init 额外寄存器；
- 打开该 GOP 映射到的所有 OSD mux 位；
- 写 Mode1、VOPNBL、GOP_INT 等 Android normal 状态；
- 为后续 multi-GOP/HWC 工作准备硬件。

这些写不是标准 DRM 必需，混进基础驱动会改变 Debian 路径状态；因此作为
独立 patch 叠加到 base 上，保证 base 与 AOSP 版本都可重现。

## 2. 具体对齐内容

- **inactive GOP 初始化**（`mstar_gop_init_inactive`）：
  循环其他 GOP 实例，执行基础 GOP init、目的 OP0、GOP part 初始化、
  vendor-extra 写和 OSD mux enable。只在 active 实例为 GOP0 时执行；
  GOP2 normal 路径不做 inactive init，避免影响 bootloader 可见 GOP 的路由。
- **vendor extra 写**：按厂方 HAL_GOP_Init 21 写和 MDrv_GOP_Init 17 写的
  寄存器清单，写 GOP 全局/DMA/旧地址等。
- **OSD 5-mux**：基础驱动只处理 3 个 mux；AOSP 层按 vendor 处理 5 个 mux，
  根据 `G_GOP_MUX` 映射打开对应位。
- **Mode1**：`0x1F26216C` 的 GOP0/mux1 enable bits[7:6]；normal 运行时该值
  可为 `0xC2`，低 2 位属于 VOP path，不能动。
- **VOPNBL**：清 `0x1F26208C` bit5，置 `0x1F261EAC` bit6，匹配 Android normal。
- **GOP_INT**：Android normal 为 `0xBA`，VS1 mask (bit1) 置位、VS0 mask
  (bit0) 清零；基础驱动只保持 bit1。

## 3. 应用方式与顺序

```sh
cd m7642-build/kernel/display-phase1
git checkout base006-ns
while read -r p; do git apply ../../patches/display-series/"$p"; done \
  < ../../patches/display-series/series
```

`display-series/0005` 或本目录的
`0001-drm-mstar-aosp-mi_osd-compat.patch` 是同一个补丁。

## 4. 关键坑

- 不要强制 GOP_MUX 为 Android normal 的 `0x81`：会破坏 bootloader 可见路径，
  normal 可能黑屏。OSD mux 位应从读出的 `G_GOP_MUX` 推导。
- `DISP_EN`（`G_CTRL0` bit15）必须保持置位；清掉会黑屏。
- 不要把 inactive GOP 初始化无条件加到所有路径：在 GOP2 normal 路径上它会
  影响 boot 可见 GOP；当前为 instance==0 才做。
- active GOP 的 vendor extra 对齐曾导致 GOP0 的 R/B 通道交换；基础驱动已经
  去掉 active extra，只在 inactive 实例上做 vendor-extra。
- 不要在本层尝试解决 window alpha 合成：GOP MIXER 是空桩，属于硬件/固件
  限制，不是 AOSP 初始化能修复的。
- Mode1 的低 2 位、VOPNBL 的相邻位、GOP_INT 的 bit0/1 含义不同，必须按厂商
  语义做读改写，不能整字节覆盖。
- AOSP 层不是 HWC：没有实现 Android HWC2 的 layer composition、fence 调度、
  vendor HWC service；这些仍需独立用户态工作。

## 5. 验证

- 编译 tag：`display-aosp-full = f72aad79146a`
- 镜像：`m7642-build/out/m7642-disp-aosp.img`，md5 `8a2b10198c3e894e7d47aa20d0dfdda4`
- recovery/GOP0 安装后 fbcon 正常：
  `logs/camera/aospstack-recovery-20261224-1332.jpg`
- 补丁从 `display-base` 应用后与 `display-aosp-full` 文件一致。
