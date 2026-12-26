# 406 · HAL_XC_DIP_SetWinProperty 执行后状态与 mainline 对照

## 1. Android 上调用 HAL_XC_DIP_SetWinProperty

在 Android 通过 perf 取得 `HAL_XC_DIP_SetWinProperty` 入口参数：

```text
x0(instance) = 0xffffffc03cb13400
x1=1, x2=0x1e0, x3=0x1e0, x4=0x10e, x5=0x1fa40, x6=6, x7=0
```

用已有 `xc_callwin` 模块调用，栈参数 0/0；`g_done=1`。

调用后与 Android active 快照对比：

```text
0x1f266000 窗口: 47 处不同
0x1f242000 窗口: 21 处不同
0x1f260000 窗口: 22 处不同
```

代表性值：

```text
266810=1 266814=0x8004 266820=1 266824=0x8002
266980=3 266984=1
2669fc=0x6004
266c08=0x488 266c0c=0x800 266c20=0xfe
242c30=0x7fc（Android active 捕获后为 0x7f8）
```

（after 状态中的 `266c40/44`、`266cc0/cc4` 是 Android 的内存基址，未移植到
mainline；mainline 使用自己的 CMA。）

## 2. mainline 写入 after 状态

将上述 3 个窗口的全部 86 个 after 差异写入 mainline（跳过 4 个 Android
内存基址），读：

```text
0x1f242c30 = 0
0x1f240664 = 0
0x1f266980 = 0x0003
de=1
```

恢复后 `de2=1`。

## 3. 结论

- `HAL_XC_DIP_SetWinProperty` 执行可在 Android 上使 `0x242c30` 出现
  `0x7fc`，但把同一配置值写入 mainline 后 `0x242c30` 仍为 0；
- 这说明 `0x242c30` 是 DIP 硬件状态/运行结果，不是可写的配置寄存器；
- DIP 引擎还缺一个**硬件启动/显示输入路径**，不是更多 DIP forward 寄存器；
- 仍需 VOP/SC 显示输入或 `HAL_XC_DIP_Init`/Enable 的完整函数级启动。

当前 TV mainline #302，`de=1`；goal active（revision 11）。
