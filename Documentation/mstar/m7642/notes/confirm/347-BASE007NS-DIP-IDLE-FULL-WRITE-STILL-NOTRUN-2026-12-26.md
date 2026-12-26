# 347 · 完整 DIP idle 状态写入仍不能让 DIP 运行

## 1. 实验

保存 mainline 原值后，写入：

- DIP clock：`0x1f201764 = 0x11f`（保留 dipwin 0x11c 并置 DIP clock
  bit0/1；此前单独写 0x123 不带 dipwin 字段）；
- HDMI3 DVI/SC 路由值：
  `0x1f2e7204=0x3040`、`0x1f2e7324=0xE505`、`0x1f2e7220=0x820`、
  `0x1f2e73a0=0x8400`、`0x1f205c04=0x610`、`0x1f205c08=0x77`、
  `0x1f201754=0x4`、`0x1f201764=0x11f`；
- `dip-idle-1f266000` + `dip-idle-0x1f242000` 中全部 **343 个非零**
  寄存器（先保存 mainline 旧值，后写入）。

## 2. 结果

写入后：

```text
0x1f242c30 = 0
0x1f242c50 = 0
0x1f242c70 = 0
0x1f242c90 = 0
0x1f242cb0 = 0
0x1f242cd0 = 0
0x1f242cf0 = 0
0x1f266c04 = 0
0x1f266c08 = 0x400
0x1f267608 = 0x400
0x1f267808 = 0x400
0x1f201764 = 0x11f
de_stable = 1
```

无 hang/reboot。随后按保存值恢复：

```text
0x1f201764 = 0x121
0x1f2e7204 = 0x3000
0x1f2e7324 = 0xC004
0x1f205c04 = 0
0x1f242c30 = 0
de=1
```

## 3. 结论

- 仅复制 Android DIP idle 的初始化寄存器值（343 个非零）仍不能使
  `0x1f242c30` 从 0 进入 0x7fc/0x7f8；
- 这说明 DIP 还缺少**复位释放/捕获流使能/触发**，而不是缺少初始化数据；
- 下一步应反汇编：
  - `HAL_XC_DIP_SWReset`
  - `HAL_XC_DIP_EnableCaptureStream`
  - `MDrv_XC_DIP_EnableCaptureStream`
  - `DIPIoctl` 的复位/使能命令顺序
- 如能写出正确 SWReset + stream enable 序列，再结合 DIP 缓冲区/DMA
  映射才可能得到帧。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
