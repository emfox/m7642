# 355 · 纠正 DIP 捕获缓冲区地址路径：0x1f667038 不是 MI_CAP 目标

## 1. ftrace 证据

MI_CAP 成功捕获的 `*DIP*` ftrace 中没有：

```text
HAL_XC_DIP_SetBuffer
MDrv_XC_DIP_SetBuffer
```

完整 trace 里实际出现的相关调用是：

```text
MApi_XC_DIP_SetWindow
 -> MDrv_XC_DIP_SetWindow
 -> MDrv_XC_DIP_SetWinProperty
    -> HAL_XC_DIP_SetBase0
    -> HAL_XC_DIP_SetMiuSel
    -> HAL_XC_DIP_MuxDispatch -> HAL_XC_DIP_SetMux
    -> HAL_XC_DIP_SetWinProperty / SetWinProperty1
    -> HAL_XC_DIP_IMI_ENABLE
```

以及收尾的：

```text
MApi_XC_DIP_SetDIPRProperty_EX
 -> HAL_XC_DIP_SetDIPRMiuSel
 -> HAL_XC_DIP_SetDIPRProperty
 -> HAL_XC_DIP_SetDIPRProperty_MFDEC/DI
```

## 2. Android 快照证据

`dip-idle-0x1f667000` 和 `dip-active-0x1f667000` 中：

```text
0x1f667038 = 0
0x1f66703c = 0
0x1f667098 = 0
0x1f66709c = 0
```

两快照完全相同；`0x1f667000` 仅 10 个配置字非零，未包含帧物理地址。
`0x1f133000`、`0x1f607000`、`0x1f067000` 的 idle/active 也全 0。
在 DIP 快照中搜索 `0x26b3a000`、`0x1359d00`、`0x4d67`、`0x26b3a`
等目标帧地址/对齐形式，只命中 `0x1f267618=0xa000`（字段片段，
不是完整地址）。

## 3. 结论

- 此前 `cma_probe` 的 CMA PA 写到 `0x1f667038/3c/98/9c`，该路径不在
  MI_CAP 捕获链中；微测无帧不能证明 CMA/DIP 组合失败，只能证明目标
  寄存器写错了；
- DIP 捕获的输出目标实际由 `SetWindow`/`SetWinProperty` →
  `SetBase0` 或 `SetDIPRProperty`（以及可能的 MPool/MMA/IOMMU 映射）
  设置；
- `HAL_XC_DIP_SetBase0` 把窗口基址/0x20 写向 `0x133xxx` 窗口；
  `HAL_XC_DIP_SetMux` 写 `0x205c08`/`0x201764` 的 DIP 窗口 mux；
- 需找 `SetBase0` 的实际 RIU 地址和 `SetDIPRProperty` 的捕获地址寄存器，
  而不是继续写 `0x667038`。

## 4. 当前状态

- TV mainline #290，`de=1`；
- `cma_probe.ko` 已加载，CMA PA `0x9c100000`，`nz32=0`；
- 无 DIP 帧。

下一步：解析 `HAL_XC_DIP_SetBase0` 的实际 0x133xxx 窗口/全局
`_XC_Device_Offset`，或追踪 `SetDIPRProperty` 写点；然后在 mainline
把 CMA PA 写到正确 DIP window base 寄存器，再执行
`CpatureOneFrame2`/中断轮询。
