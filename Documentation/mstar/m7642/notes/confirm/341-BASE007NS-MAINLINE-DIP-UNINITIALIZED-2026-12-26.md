# 341 · mainline DIP 状态：相关寄存器仍为 0

## 1. mainline 读取

mainline #290，`de=1`，HDMI3 源连接：

```text
0x1f266c04 = 0
0x1f267604 = 0
0x1f267804 = 0
0x1f261f5c = 0
0x1f242c30 = 0
0x1f242c50 = 0
0x1f242c70 = 0
0x1f242c90 = 0
0x1f667038 = 0
0x1f66703c = 0
0x1f667098 = 0
0x1f66709c = 0
0x1f2e20c0 = 0x24   (DE 稳定，bit5=1)
0x1f2e262c = 0
0x1f6a7d44 = 0
0x1f6c3d44 = 0
```

## 2. Android active 对比

已有 DIP active 快照中：

```text
0x1f242c30 = 0x7f8
0x1f242c50 = 0x7f8
0x1f242c70 = 0x7f8
0x1f242c90 = 0x7f8
0x1f266c04 = 0
0x1f267604 = 0
0x1f267804 = 0
0x1f667038/03c/098/09c = 0
```

（`0x1f261f5c`、`0x1f2e20c0`、`0x1f2e262c`、`0x1f6a7d44` 不在当前
DIP active 文件中，不能由快照比较。）

## 3. 结论

- mainline DIP 状态几乎全 0，只有 DE 稳定寄存器 `0x1f2e20c0=0x24`；
- Android active 的 `0x1f242c30..c90=0x7f8` 在 mainline 未出现；
- mainline 目前没有 DIP 初始化/时钟使能，或 DIP 硬件未被 mstar-drm 打开；
- 因此仅写 HDMI/SC mux 或 0x1f667 缓冲区寄存器不能得到 DIP 帧；
- 下一步必须补 DIP 的初始化/时钟并使能 DIP 捕获路径，同时继续解决
  MMA/MPool 或 DMA 缓冲区映射。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
