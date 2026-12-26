# 386 · Android 分支字段实测与精确 pipe0 Cpature2 序列

## 1. 读取 utpa2k 软件分支字段

使用已有 `xc_memread.ko` 读取 Android utpa2k：

```text
base = 0xffffff800112e000
literal 0x204268 -> x19 = 0xffffff8002702b68
```

读取：

```text
[x19+0x320 .. 0x33f] : 0 0 0 0
  -> [x19+0x328] (assembly #808) = 0

[x19+0x350 .. 0x36f] :
  v0 = 0
  v1 = 0x1000000000000
  v2 = 0
  v3 = 0
  -> [x19+0x356] (assembly #854) = 0

literal 0x204280 -> 0xffffff8002701348
g_bSWDSGenScenario = 0
```

因此 `[x19+808]=0`、`[x19+854]=0`、`g_bSWDSGenScenario=0`，
`[x19+0x328+pipe]`（pipe0）也是 0。

## 2. 由字段确定的 pipe0 分支

按 `HAL_XC_DIP_CpatureOneFrame2`（0x203550）反汇编：

```text
field808=0 -> 203f48 走 !=1 分支 -> 203928
scenario=0 -> 设置 0x1f2669f0 |= 0x8000
-> 2035bc: field854=0 -> 203770; array[pipe0]=0 -> 2035ec
scenario=0 -> 203608, w1=0 -> csel w3=0，0x2669b8 不置 0x800
-> 203634 pipe0 -> 203638
field808=0 -> 20365c; scenario=0 -> 20382c
  清 0x1f266c08 bits8..10
  (0x1f266c0c |= 0x100)
  scenario=0 -> 2036d4
  (0x1f266c0c |= 0x200)
-> 2037b8: array[0]=0 -> 2037dc
scenario=0 且 DeviceOffset<=0x36 -> 203980
  (0x1f266ca4 |= 0x00ff)
return
```

因此该分支的实际硬件写点只有：

```text
0x1f2669f0 |= 0x8000
0x1f266c08 &= ~0x700
0x1f266c0c |= 0x100
0x1f266c0c |= 0x200
0x1f266ca4 |= 0x00ff
```

**不写** 0x2669b8 bit0x800、0x267808、0x26780c、0x267c14。

## 3. SetBase0 双基址与 SetMiuSel

`HAL_XC_DIP_SetBase0` 反汇编：

```text
x1 -> 0x1f266c40/44
x2 -> 0x1f266cc0/cc4 (高16位 | 0x8000)
```

`HAL_XC_DIP_SetMiuSel`（0x209ea8）还会：

```text
0x1f26fe44 |= 0x800
0x1f266c08 clear bit0x2000
0x1f266c1c clear bit0x8000
```

该 0x1f26fe44 窗口此前完全未写。

## 4. mainline 精确测试

配置步骤：

1. 时钟、DVI/SC mux、EXT port `0x1f67be60 low6=0x0f`；
2. 对齐 `0x1f266000`/`0x1f242000`/`0x1f260000` 到 Android active
   (278 项，另含 0x1f667000 的 10 个 active 值)；
3. 设置 SetBase0 双 CMA 基址：

```text
0x1f266c40 = 0x8000, 0x1f266c44 = 0x04e0
0x1f266cc0 = 0xbf48, 0x1f266cc4 = 0x84e0
```

4. 设置 `0x1f26fe44 bit0x800`；
5. `0x1f261f5c=0x800`、EnableIntr 0x1f266c20=0xff、ClearIntr 0x1f266c24=0xff；
6. SWReset 脉冲；
7. 按实际分支写：

```text
0x1f2669f0=0x8000
0x1f266c08=0x400
0x1f266c0c=0x110 -> 0x310
0x1f266ca4=0xff
```

8. 100 次轮询 0x1f240664，读状态/CMA，再恢复。

结果：

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0 (PA=0x9c100000)
0x1f242c30..cf0 = 0
0x1f240664 = 0
0x1f2669b8 = 0
0x1f2669f0 = 0x8000
0x1f266c0c = 0x110   (写入 0x310 后 bit0x200 被清)
0x1f266ca4 = 0       (写入 0xff 后被清)
de_stable = 1
```

所有旧值已恢复，`de=1`，CMA `nz32=0`，无 hang。

## 5. 下一步

Android trace 的完整调用顺序：

```text
MApi_XC_DIP_InitByDIP
EnableIntr
SetOutputCapture
SetWinProperty:
  SetMiuSel -> SetBase0 -> MuxDispatch(SetMux) ->
  SetWinProperty -> Write_ReqNum -> SetWinProperty1 -> IMI_ENABLE
ClearIntr
EnableIntr
CapOneFrame:
  SWReset -> CpatureOneFrame2 -> poll GetIntrStatus
```

下一步应按这个顺序执行完整的 `SetWinProperty` 系列（不仅是写 active
snapshot），包括 SetMiuSel/SetBase0/MuxDispatch/SetMux/Write_ReqNum/
SetWinProperty1 的逐条写点和顺序；然后再执行 Cpature2。

## 6. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- goal 保持 active。
