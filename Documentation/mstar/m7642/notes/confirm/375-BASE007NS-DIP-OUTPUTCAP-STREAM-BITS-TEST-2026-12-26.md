# 375 · SetOutputCapture 与 EnableCaptureStream 候选位实测

## 1. SetOutputCapture 新增写点

`HAL_XC_DIP_SetOutputCapture`（0x20c118）pipe0、w1=1、w2=0、w3=0 路径：

```text
0x1f261f5c |= 0x800
0x1f2669fc |= 0x8000
```

之前 mainline 测试只覆盖 0x1f2669fc，未覆盖 0x1f261f5c。

## 2. EnableCaptureStream 候选位

`HAL_XC_DIP_EnableCaptureStream`（0x2135a8）反汇编包含大量
0x266/267/242/133/261 窗口 RMW 和 SWReset/GetIntrStatus/ClearIntr 调用。
在 mainline 追加的候选位：

```text
0x1f267808 = 0x700   (bits 8..10)
0x1f266c0c = 0x310   (bits 0x100/0x200/0x10)
0x1f26780c = 0x110
0x1f261f5c = 0x800
0x1f2669b8 = 0x800
```

并执行：

```text
0x1f266c20 = 0xff             // EnableIntr pipe0
0x1f266c24 = 0xff             // ClearIntr
0x1f2669fc = 0xa005 -> 0xa004  // SWReset 脉冲
0x1f267c14 = 0x2              // 触发候选
100 次轮询 0x1f240664
```

## 3. 实测结果

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0
1f2669b8 = 0x800
1f266c0c = 0x110      // 写 0x310 后读回 0x110，bit0x200 被清
1f26780c = 0x110
de_stable = 1
```

所有寄存器已恢复，CMA `nz32=0`，`de=1`，无 hang。

## 4. 结论

- SetOutputCapture 的 0x1f261f5c 位和 EnableCaptureStream 候选位
  仍不能使 DIP 状态变为非 0或产生帧；
- `EnableCaptureStream` 内部还有更多有序 RMW/条件分支/函数调用
  （SetDIMode、SetPDNRMode 等），不是简单几个静态位；
- 下一步必须从 `HAL_XC_DIP_EnableCaptureStream` 和
  `HAL_XC_DIP_Init` 的 pipe0 分支提取完整写序列，而不是继续猜位。

## 5. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- 已确认状态/中断/清中断/SetOutputCapture 的 pipe0 寄存器。
