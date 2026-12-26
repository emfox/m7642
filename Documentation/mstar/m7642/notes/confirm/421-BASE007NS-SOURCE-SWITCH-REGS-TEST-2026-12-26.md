# 421 · 源切换寄存器差异与 HDMI3 测试

## 1. HDMI1 vs HDMI3 硬件差异

在 Android 上切到 HDMI1、HDMI3 后分别读取：

```text
0x1f260000 (SCIP) : 52 处差异
0x1f2e0000 (VOP)  : 0 处差异
0x1f000000 (HDMI RX): 2 处差异
```

HDMI RX 差异：

```text
0x1f000210: HDMI1=0x62e -> HDMI3=0x23ee
0x1f001830: HDMI1=0x11  -> HDMI3=0x10
```

SCIP 代表性差异：

```text
0x1f260208: 0x787 -> 0x707
0x1f260290: 0x0 -> 0xc00
0x1f26050c: 0x60c -> 0x8e67
0x1f2605d0: 0xc7c -> 0xc21d
```

## 2. HDMI3 源寄存器测试

在已有 SCIP HDMI3 快照的基础上，再写：

```text
0x1f000210 = 0x23ee
0x1f001830 = 0x10
0x1f201764 = 0x123
```

然后跑完整 DIP 函数流：

```text
dip_capture: 0 0
0x1f242c30 = 0
0x1f240664 = 0
CMA 0x9c100000 first 8 words = 0
de=1
```

恢复后 `de2=1`。

## 3. 结论

源切换的 SCIP/HDMI RX 寄存器已定位并写入，但仍无 DIP 状态/帧。
因此源选择是驱动缺口，但不是当前唯一的阻塞点；仍需 VOP/DIP 引擎
启动路径（或完整 MVOP 上下文）。

TV mainline #304，`de=1`；goal active（revision 11）。
