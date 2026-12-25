# 234 · full-cap su 下读取 vendor GIC/PM 寄存器

使用 Android full-cap su + probeRW 读取。

## vendor GIC

```text
GICD_ISENABLER2 (0x16001108) = 0x4a300016
GICD_ISPENDR2   (0x16001208) = 0x00000000
GICD_ICFGR3     (0x16001c0c) = 0x55555555
GICD_ITARGETSR  (0x16001834) = 0x01010101
```

与 mainline 对比：

```text
mainline ISENABLER2 = 0x00200010
vendor   ISENABLER2 = 0x4a300016
```

两侧 bit21（hwirq85）都置位，ICFGR/ITARGET 一致；vendor 额外使能了若干 GIC IRQ，
但当前运行时 ISPENDR2 仍为 0（GPU idle）。vendor 的 ISENABLER 额外位可能是其他
设备，不直接证明是 GPU route。

## vendor MStar PM 窗口

```text
0x1f203000 len 0x100: 全 0
0x1f201000 len 0x100:
  0x00: 00000180  0x04: 00001498  0x08: 00000110  0x0c: 00000000
  0x10: 000023cc  0x14: 00000001  0x18: 0000ff00  0x1c: 0000000b
  0x40: 00009375  0x44: 00000018  0x48: 00000000  0x4c: 00003003
```

这些窗口没有显示明显的 GPU IRQ route。下一步仍需找到 MStar GPU IRQ route/mux
寄存器，或从 vendor 源码/进一步操作 RMW 恢复寄存器确认。
