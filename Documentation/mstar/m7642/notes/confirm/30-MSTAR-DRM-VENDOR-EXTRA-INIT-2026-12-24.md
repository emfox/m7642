# 30 · 2026-12-24 非活跃 GOP 叠加 vendor 额外初始化写

> 状态：**对非活跃 GOP 实例增加 utpa2k `HAL_GOP_Init`/`MDrv_GOP_Init` 的
> per-GOP 额外写与 SetRegDMA 零分支；活跃 GOP 仍使用已验证的简化 init。**
> recovery/normal 两条路径显示均正常；`Mode1=0xC2`、`GOP_MUX=0x81`、
> `OSD=0xF800` 保持对齐。镜像 md5
> `dc200278fca89898112e0a39fcded344`，kernel HEAD `20bc96a25f7b`。

## 1. 内核改动（提交 `20bc96a25f7b`）

新增 `mstar_riu_set16()` 和 `mstar_gop_vendor_extra_init()`，在
`mstar_gop_init_inactive()` 对每个非活跃 GOP 的简化 init 之后调用：

- 按 note117 的 `HAL_GOP_Init` per-GOP 物理写（writes #1-5,9,13,14）补：
  - `base+0x00` bit9 清、`base+0x64` bits[31:14] 置 1、`base+0x70`
    bit14/bit12/mask0x3000、`base+0x100` bit0 清、`base+0xF0` bit10(0x400)
    与 bit12(0x1000)、`base+0xA4` bit15
- 按 note118 的 `MDrv_GOP_Init` 额外 per-GOP 写（writes #1-13,16）补：
  - CTRL0 reset/clear/bit14/clear bit10、CTRL1 0x4100/0x18、`base+0x64`
    0x1f00/0xd0、`base+0x70` bit15、`base+0xD4/0xD8/0xCC`、`base+0xEC`
    bits[1:0] 清、`base+0x140` bit7
  - `base+0x07C` bits[5:4] 清（SetRegDMA 零分支）
- 在活跃 GOP init 中显式执行 `HAL SetVOPNBL(0)`：
  - `0x1F26208C` bit5 清
  - `0x1F261EAC` bit6 置
  （此前读回已经满足，显式化以免依赖 bootloader 残留）

仍未纳入：`0x21f60`/`0x11f1c` 等高 16 位参数分支、完整 RegDMA 地址/长度写、
PerClientInit 的 GFLIP/中断/UpdateReg、完整 DRAM 地址初始化。活跃 GOP 暂不
叠加这些额外写，保持当前已验证显示路径稳定。

## 2. 板级验证

镜像：`out/m7642-disp-gop0win.img` md5
`dc200278fca89898112e0a39fcded344`（clean kernel `20bc96a25f7b`）。

recovery / GOP0（GOP1 为 inactive 示例）：

```text
GOP instance 0 (2 GWIN)
Mode1 0x1f26216c=0x00c2
GOP1 inactive instance initialised
GOP2 inactive instance initialised
GOP1 base+0x70  = 0xD0FD
GOP1 base+0x100 = 0x0000
GOP1 base+0xD4  = 0x1000
GOP1 base+0xF0  = 0x1790   (MULTI_ALPHA, 与 Android normal 对齐)
Mode1=0x00C2  OSD=0xF800  GOP_MUX=0x0081
```

相机帧 `logs/camera/vendorextra-recovery-20261224-0924.jpg`，fbcon 文字正常。

normal / GOP2（一次性 bootcmd）：

```text
GOP instance 2 (1 GWIN)
Mode1 0x1f26216c=0x00c2
GOP0 inactive instance initialised
GOP1 inactive instance initialised
Mode1=0x00C2  OSD=0xF800  GOP_MUX=0x0081
```

相机帧 `logs/camera/vendorextra-normal-20261224-0925.jpg`，fbcon 正常。
测试后从测试镜像写回 `tv-before-normal-736/752.bin`，powercycle 回 stock
Android，`sys.boot_completed=1`。

## 3. 下一步

- 继续补齐剩余 vendor init 项（高参数分支、完整 PerClientInit/RegDMA/DRAM）；
- 在确认稳定后考虑把同一套 vendor init 也用于活跃 GOP；
- 之后进入窗口/图层动态创建和 MI_OSD/HWC/AOSP 显示栈。
