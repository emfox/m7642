# 238 · TCL mt9653 源码与 vendor GPU 活动态 PM 对比

## 1. TCL mt9653 5.4 源码

稀疏克隆 `TCLOpenSource/mt9653`（5.4.190）：

- `drivers/irqchip/irq-mst-intc.c` 是 MStar 层级中断控制器，只有 MASK/EOI；
- `arch/arm64/boot/dts/mediatek/mt5870.dtsi` 的 M7332 GPU 节点：

```dts
gpu: gpu0@1f340000 {
    compatible = "mtk,mali-m7332";
    interrupts = <0x0 0x35 0x4>, ...;   // GIC SPI 53 直连
};
```

- `mt5896_gpu.dtsi`/`mt5897_gpu.dtsi` 才使用 `mtk_intc1_irq_high`（child 0x1a）；
  这与 M7642 不同。

## 2. vendor M7642 实际

- `/proc/interrupts`：

```text
85: 4522 0 0 0 GICv2 85 Level mali.0, mali.0, mali.0
```

GPU 是 GICv2 85 直连；`/proc/device-tree` 没有名为 gpu/mali 的节点。
所以“GPU 走 MStar 层级 intc”假说不成立。

## 3. vendor GPU 活动态 PM

触发 Home 后读 0x1f221000 0x200，与 idle 对比：

```text
0x1f221000  idle=0x101   active=0x100
0x1f221030  idle=0x0     active=0x7
0x1f22110c  idle=0x8     active=0x0
0x1f221130  idle=0xf00b  active=0xfb3a
0x1f221134  idle=0x7a64  active=0x3139
0x1f221178  idle=0x1     active=0x11
0x1f2211ac  idle=0x2f40  active=0x2fe0
0x1f2211b0  idle=0x37    active=0x34
0x1f2211b4  idle=0xfab   active=0x4fbb
0x1f2211b8  idle=0x17    active=0x37
0x1f2211c4  idle=0x7814  active=0x2814
0x1f2211c8  idle=0x500   active=0x560
0x1f2211cc  idle=0x1e0   active=0xa0
```

这些仍是 PM/clock 状态；0x221030 从 0 变 7，但没有 route 语义。mainline
之前试写过该组值，reset IRQ 仍失败。

结论：GPU 是 GIC 直连，问题不在 MStar 层级 intc；route/mux 仍未知。
TV Android，full-cap su 可用。
