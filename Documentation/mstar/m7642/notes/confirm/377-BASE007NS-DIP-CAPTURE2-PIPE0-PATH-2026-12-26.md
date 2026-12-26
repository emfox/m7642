# 377 · HAL_XC_DIP_CpatureOneFrame2 pipe0 路径与写点

## 1. pipe0 分发链

反汇编 `HAL_XC_DIP_CpatureOneFrame2`（0x203550）：

```text
w20 = w1 = pipe

if pipe == 0:
  x0 = [204250] = .data+d0d80
  w2 = [x0] = 4
  cmp w2,#0xf -> <=
  203704: 读 .rodata+1f6c4 字节跳转表
  对应目标：0x203718
  w22 = 0
  203718: cmp w2,#5 ; b.ne 2038f0
  w2=4 -> 2038f0
  w2-3=1; cmp #1; not > -> 继续
  cbnz w20 (pipe0 -> 不跳)
  x19 = [204268] (.bss+424b68)
  [x19+0x18+248] &= 0xffff8000  (软件状态)
  cmp w2,#4 -> 相等 -> 203f48
```

即 pipe0 主路径：

```text
0x2038f0 -> 0x203f48
```

## 2. 203f48 分支

```text
203f48: w0 = [x19+808]
         w3 = 0xffff8000
         [x19+0x18+248] = w3
         if w0 == 1 -> 203f5c: w1=0x8000 -> 203d84(SC helper 0x1334f8)
         else        -> 203928
```

203928：

```text
x0 = [204280] = g_bSWDSGenScenario
if g_bSWDSGenScenario != 0:
    goto 2035bc (公共块)
else:
    x0 = [204278] = _XC_Device_Offset
    w1 = [x0+4]
    if w1 > 0x34:
        goto 20403c (SC helper/另一个写路径)
    else:
        w0 = 0x8000
        w2 = (w2==4) ? 0x8000 : 0
        x0 = [_XC_RIU_BASE] + 0x266000
        [x0+2544] = ([x0+2544] & 0x7fff) | w2
        -> 0x1f2669f0 |= 0x8000
        goto 2035bc
```

`203d84` 路径则通过 SC 辅助写：

```text
w0 = (DeviceOffset<<8) + 0x1334f8
w1 = 0x8000
w2 = 0xffff8000
w3 = 0
```

## 3. 公共块 2035bc 的写点

```text
2035bc:
  [x19+0x18+220] = old & 0x800
  if [x19+854] != 0:
      [x19+0x18+220] = 0x800
      if [x19+0x328+pipe] == 1:
          goto 203a28 / 203c...
      else:
          检查 g_bSWDSGenScenario / DeviceOffset
          若 DeviceOffset<=0x34:
              0x1f2669b8 &= 0xf7ff
              0x1f2669b8 |= 0x800
```

随后公共路径在 `203638`：

```text
203638:
  [x2+4] = ([x2+4] & 0x700) | (w22<<8)
  [x19+0x118+4] = ...
  if [x19+808] == 1 -> 203c98
  else -> 20382c 或 203668
```

`20382c` 路径（DeviceOffset<=0x36）：

```text
x0 = _XC_RIU_BASE + 0x266000
w22 = [x0+3080] = 0x1f266c08
w22 &= 0xfffff8ff
w1 = w1 | w22
[x0+3080] = w1
-> 0x1f266c08 的 bits8-10 被清零（不是保持 0x700）
```

后续根据字段 `[x19+808]`、`[x19+854]`、DeviceOffset 分支：

```text
0x1f266c0c |= 0x100
0x1f266c0c |= 0x200
0x1f2669b8 |= 0x800
0x1f2669fc |= 0x8000（来自 SetOutputCapture）
```

## 4. 实测背景

前面 mainline 测试曾设置：

```text
0x1f2669f0 = 0x8000
0x1f266c08 = 0x700
0x1f2669b8 = 0x800
0x1f266c0c = 0x310
0x1f26780c = 0x110
0x1f261f5c = 0x800
0x1f2669fc = 0xa004
```

执行 SWReset/EnableIntr/ClearIntr/触发/100×轮询后仍：

```text
0x1f240664 轮询 = 0
CMA nz32 = 0
1f266c0c 读回 0x110
de_stable = 1
```

这次反汇编解释了为什么简单写位不可靠：`CpatureOneFrame2` 在公共块会按
软件字段条件清零/设置 `0x1f266c08`、`0x1f266c0c`、`0x1f2669b8`，
且还依赖 `[x19+808]`、`[x19+854]`、`[x19+0x328+pipe]`、
`g_bSWDSGenScenario`、`_XC_Device_Offset` 等 utpa2k 软件状态选择路径。

## 5. 当前状态与下一步

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- 下一步需要继续按 pipe0 的完整分支链提取 `2035bc -> 203638 -> 2036xx/20382c/2038e0`
  的最终写序列，并把 utpa2k 软件状态条件等价映射为 mainline 寄存器状态，
  而不是单独设置几个静态位。
