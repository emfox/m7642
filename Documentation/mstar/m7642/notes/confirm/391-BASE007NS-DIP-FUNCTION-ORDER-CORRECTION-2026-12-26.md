# 391 · DIP 函数执行顺序修正（SetOutputCapture/Intr/SWReset/Cpature2）

## 1. 方向修正

之前多轮测试在 active 快照上零散补寄存器，并把部分写点插入到了 SWReset
之后，既没有按厂商函数执行流，时序也不正确。本轮改为按 trace 的函数调用
顺序和反汇编重排。

## 2. 已完整展开的函数（pipe0）

### HAL_XC_DIP_SetOutputCapture

`HAL_XC_DIP_Init` 调用参数：enable=1, outcap=0, pipe=0。

pipe0/outcap=0 路径硬件写：

```text
0x1f261f5c |= 0x800
0x1f2669fc = (old & 0x3fff) | 0x8000
```

原函数的 `0x1f261f5c` 是 RMW，之前脚本整字写 `0x800`，本轮改为 RMW。

### HAL_XC_DIP_EnableIntr

helper 0x1fe300（pipe0 参数 0x3610）读取 `0x1f266c20`，随后

```text
old = read(0x1f266c20)
new = enable ? (old | mask) : (old & ~mask)
write(0x1f266c20, (old & 0xff00) | (new & 0xff))
```

### HAL_XC_DIP_ClearIntr

pipe0、DeviceOffset 分支下：

```text
write(0x1f266c24, (old & 0xff00) | (mask & 0xff))
```

### HAL_XC_DIP_CaptureOneFrame

按函数实际流程：

```text
SWReset(pipe)
CpatureOneFrame2(pipe)
for 100:
  status = GetIntrStatus(pipe)  (pipe0: 0x1f240664)
  if status != 0:
     ClearIntr(instance, status, pipe)
     return 1
  DelayTask(1)
return 0
```

发现 `MDrv_CaptureOneFrame` 成功时传给 `ClearIntr` 的 mask 是
`GetIntrStatus` 的返回值，不是固定 0xff。

### HAL_XC_DIP_SWReset

pipe0 路径没有 `DelayTask`：

```text
0x1f2669fc set bit0
0x1f2669fc clear bit0
```

之前脚本在 set/clear 之间插了 1ms，是错误时序。

## 3. 函数调用顺序修正

Android trace 顺序：

```text
SetMiuSel → SetBase0 → MuxDispatch(SetMux) → SetWinProperty
  → WriteReqNum(480,0)
  → SetWinProperty1
  → IMI_ENABLE
→ SetOutputCapture → EnableIntr → ClearIntr/EnableIntr
→ CapOneFrame:
    SWReset → CpatureOneFrame2 → GetIntrStatus 轮询
```

本轮把原先误放到 SWReset 之后的写重新移到前面：

```text
SetBase0 双基址
0x1f26fe44 |= 0x800        (SetMiuSel)
0x1f261f5c |= 0x800        (SetOutputCapture)
0x1f2669fc = (old&0x3fff)|0x8000
WriteReqNum: 0x2660df8=0x0e, 0x2660dbc=0x3c
SetWinProperty1: 0x2660d80=0x1e0, 0x2660d84=0
EnableIntr/ClearIntr
SWReset(pipe0, 无延时置/清 bit0)
CpatureOneFrame2:
  0x2669f0 |= 0x8000
  0x266c08 &= ~0x700
  0x266c0c |= 0x100, 0x200
  0x266ca4 |= 0xff
轮询 0x1f240664 x100
```

不再写 `0x1f267c14=2`（没有任何厂商函数写该寄存器，只是捕获后状态）。

## 4. 测试结果

按上述函数顺序重测：

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0 (PA=0x9c100000)
0x1f242c30..cf0 = 0
0x1f240664 = 0
0x1f2669f0 = 0x8000
0x1f266c0c = 0x110
0x1f266ca4 = 0
0x1f2669b8 = 0
0x1f267c14 = 0
de_stable = 1
```

全部旧值已恢复，无 hang。当前 mainline #290，cma_probe 已加载。

## 5. 剩余

`HAL_XC_DIP_Init`、`HAL_XC_DIP_SetWindow`、`HAL_XC_DIP_SetWinProperty` 本身
的完整路径尚未逐函数实现；下一步要把这些函数按反汇编参数/分支接入 mainline
驱动，再串完整总流程验证。
