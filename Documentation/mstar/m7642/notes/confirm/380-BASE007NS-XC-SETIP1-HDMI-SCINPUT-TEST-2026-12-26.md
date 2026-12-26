# 380 · SetIP1SignalSource HDMI 路径与 SC 输入源值 0x5

## 1. SetInputSource_U2 调用

`MApi_XC_SetInputSource_U2` 在 `0x1c1a50` 调用：

```text
MDrv_XC_SetIP1SignalSource(
    instance = x19,
    w1 = source (w20),
    w2 = index ([x29,#92]),
    w3 = 0)
```

随后根据 source 和返回值继续执行 SC IP 设置、ADC 切换等。

## 2. SetIP1SignalSource 的 HDMI 分支

`MDrv_XC_SetIP1SignalSource`（0x18fca8）：

```text
w21 = w1 (source)
w20 = w2 (index)
w23 = w3
```

分支判定：

```text
source 0x29/0x2a/0 -> 18fe44
source 0x10..0x13 -> 18ff48
source 0x17..0x1b -> 190070
source 0x14..0x16 或 0x01..0x0f -> 18ffb0
source 0x1c, 0x22, 0x24..0x27 -> 18fff4
source 0x28 -> 190140
source 0x2b -> 18fda4
其他（包括 HDMI 组 0x1d..0x21）-> 1901fc
```

在 1901fc 默认/HDMI 分支：

```text
Hal_SC_ip_set_input_source(instance,
    w1=5, w2=0, w3=0, w4=0, w5=index)
```

组合值（w5=0 普通路径）：

```text
w21 = 5
```

写入：

```text
物理寄存器 0x1f260608
mask = 0xf888
value = 0x5
```

而此前 `1c2088` 路径（非 HDMI 特殊源类）会调用：

```text
Hal_SC_ip_set_input_source(instance,
    w1=0, w2=7, w3=0, w4=1, w5=2)
= 0x470
```

## 3. mainline 实测

在已经写有：

```text
DVI mux + EXT 0x1f67be60 = 0x0f
SC 0x205c04/08、0x201754/64
DIP 0x2669f0/0x266c08/0x2669b8/0x261f5c/0x2669fc
EnableIntr 0x1f266c20、ClearIntr 0x1f266c24
SWReset、触发 0x1f267c14=2
```

的完整脚本中，对 `0x1f260608` 做：

```text
old = devmem 0x1f260608 16
new = (old & 0x0777) | 0x5
devmem 0x1f260608 16 new
```

然后执行 100 次轮询 `0x1f240664` 并读 CMA：

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0
0x1f242c30..c90 = 0
0x1f2669b8 = 0x800
0x1f266c0c = 0x110
0x1f26780c = 0x110
de_stable = 1
```

恢复 `0x1f260608` 及所有旧值后 `de=1`，无 hang。

## 4. 结论

- SC 输入源寄存器 `0x1f260608` 的 HDMI 路径值应为 `0x5`，不是 0x470；
- 写 `0x5` 后仍不能让 DIP 启动/出帧；
- 还缺少：
  1. `MDrv_XC_SetIP1SignalSource` 后续的 SC IP 设置（`Hal_SC_ip_set_*`、`DE_Mode_Glitch`、`post_glitch_removal` 等）；
  2. `MDrv_XC_SetFSSSource` / `MHal_XC_SetFSSSource`；
  3. 完整 `MApi_XC_SetInputSource_U2` 的 VOP/XC 输入路径；
  4. DIP pipe/clock/stream 初始化；
- 需要按 `MApi_XC_SetInputSource_U2` 的顺序逐项执行，而不是只写 SC 输入源寄存器。

## 5. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- HDMI RX `DE-stable=1`。
