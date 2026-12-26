# 381 · SetIP1SignalSource HDMI 分组的 SC 输入源候选实测

## 1. 分支参数

`MDrv_XC_SetIP1SignalSource`（0x18fca8）中 source 分支：

```text
0x10..0x13 -> 18ff48   // ADC/SC IP 设置路径，不直接调用 ip_set_input_source
0x17..0x1b -> 190070   // HDMI 专用路径
0x1d..0x21 -> 1901fc   // 默认/另一 HDMI 分支
0x28       -> 190140
0x29/0x2a/0 -> 18fe44
```

### 0x17..0x1b 分支

- 调用 `MDrv_XC_GetHdmiSyncMode`；
- 调用 `MDrv_XC_Mux_GetHDMIPort`、`MDrv_HDMI_GetSourceVersion`；
- 调用 `Hal_SC_ip_set_DE_Mode_Glitch`、`Hal_SC_ip_set_input_sync_reference_edge`、`Hal_SC_ip_set_de_only_mode`、`Hal_SC_ip_set_post_glitch_removal`；
- 最终经公共块 `0x18fec0` 调用：

```text
Hal_SC_ip_set_input_source(instance,
    w1=w27, w2=w26, w3=w25, w4=w24, w5=index)
```

其中：

```text
sync mode != 0: w27=4, w25=1
sync mode == 0: w27=7, w25=7
```

但该分支中 `w24/w26` 在反汇编里没有显式初始化（这两个值可能来自
未显示的前置/调用状态），因此无法仅凭静态代码确定完整 5 参数。

### 0x1d..0x21 分支

1901fc 调用：

```text
Hal_SC_ip_set_input_source(instance,
    w1=5, w2=0, w3=0, w4=0, w5=index)
```

普通路径值 `0x5`。

## 2. mainline 实测

均在已有完整 DIP/SC/DVI/EXT 序列上，对物理寄存器
`0x1f260608` 做 mask 0xf888 的 RMW，测试了：

| 写入值 | 来源 | 结果 |
|---|---|---|
| `0x470` | source 非 0x10..0x13 通用路径 | poll 全 0、CMA nz32=0 |
| `0x5` | source 0x1d..0x21 默认分支 | poll 全 0、CMA nz32=0 |
| `0x104` | 0x17..0x1b HDMI sync mode!=0（w24/w26=0 假设） | poll 全 0、CMA nz32=0 |
| `0x707` | 0x17..0x1b HDMI sync mode==0（w24/w26=0 假设） | poll 全 0、CMA nz32=0 |

每次配合：

```text
DVI mux + EXT 0x1f67be60=0x0f
SC 0x205c04/08、0x201754/64
DIP 0x2669f0 / 0x266c08 / 0x2669b8 / 0x261f5c / 0x2669fc
EnableIntr 0x1f266c20、ClearIntr 0x1f266c24
SWReset
0x1f267c14=2
100 次轮询 0x1f240664
```

结果始终是：

```text
poll 全 0
CMA_AFTER nz32=0
0x1f242c30..c90=0
de_stable=1
```

所有寄存器已恢复，`de=1`，无 hang。

## 3. 结论

- 已定位 HDMI 专用 `SetIP1SignalSource` 分支和 SC 输入源寄存器的多个候选值；
- 仅写 SC 输入源寄存器 `0x1f260608` 无论是 0x5/0x470/0x104/0x707，都不能让
  DIP 启动或产生帧；
- 还缺少完整的 `SetIP1SignalSource` 其余 SC IP 设置（DE_Mode_Glitch、
  post_glitch 等）、`FSSSource` 设置或 VOP/XC 输入路径；
- 该 HDMI 分支的 `w24/w26` 参数来源也需继续确认，不能仅凭静态路径
  假定为 0；
- mainline 仍没有 VOP/SC/XC 显示输入驱动，单靠个别寄存器写无法完成
  HDMI3 视频输入到 DIP 的通路。

## 4. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- HDMI RX `DE-stable=1`。
