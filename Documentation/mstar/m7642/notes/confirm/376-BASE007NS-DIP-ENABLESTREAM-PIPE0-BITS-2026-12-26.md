# 376 · EnableCaptureStream pipe0 写点与 stream 位实测

## 1. 参数与分支

`MDrv_XC_DIP_EnableCaptureStream`（0x172970）：

```text
w22 = uxtb w1    // enable 标志
w20 = w2         // pipe
```

- w22==0 路径：HAL(enable=0, pipe=w20)，随后 GetIntrStatus/ClearIntr/SWReset；
- w22!=0 路径：SWReset(pipe=w20)，HAL(enable=w22, pipe=w20)。

`HAL_XC_DIP_EnableCaptureStream`（0x2135a8）：

- 全局 `.data+d0d80` 首字 = 4；
- pipe0 走全局索引 4，跳转表 `.rodata+1f6c4[4]` -> `0x21363c`；
- w24=enable，w25=3；
- enable=1 -> `0x2137b4`；
- w22=0 -> `0x213c90`；
- `cmp w20,#4` 相等 -> `0x21404c`。

## 2. pipe0 enable 路径发现的写点

在 `0x21404c`/`0x213954`/`0x2139d0` 分支：

```text
0x1f2669f0 |= 0x8000   (w2=0x8000，条件 w20==4，DeviceOffset<=0x34)
0x1f2669b8 |= 0x800    (stream/test bit)
0x1f266c08 bits 8..10 = 3 (0x300; 保留 bit0x400 -> 0x700)
```

另外还会走不同分支：
- `[x19+808]`、`[x19+328]`、`[x19+854]` 等 utpa2k 软件状态判断；
- `g_bSWDSGenScenario`、`_XC_Device_Offset` 条件；
- 可能调用 SC 辅助函数写 0x1334f8/0x133604 等寄存器；
- 对 0x133/0x267 窗口 RMW。

## 3. mainline 实测

在之前 SetOutputCapture/stream 候选测试基础上，新增：

```text
0x1f2669f0 = 0x8000
0x1f266c08 = 0x700   (原 0x400, 置 bits8..10=0x300)
```

并执行完整 EnableIntr 0x1f266c20=0xff、ClearIntr 0x1f266c24=0xff、
SWReset 0x1f2669fc=0xa005->0xa004、触发 0x1f267c14=2、100 次轮询
0x1f240664。

结果：

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0
1f2669b8 = 0x800
1f266c0c = 0x110
1f26780c = 0x110
de_stable = 1
```

已恢复全部旧值，CMA 仍无帧，无 hang。

## 4. 结论

- 已从 EnableCaptureStream pipe0 路径找出新硬件位：
  - `0x1f2669f0 bit0x8000`；
  - `0x1f266c08 bits8..10=0x300`；
- 补上仍不能让 DIP 状态非 0或产生帧；
- 说明真正启动捕获还需要 `HAL_XC_DIP_CpatureOneFrame2` 内部 pipe0 的完整
  有序写序列/触发位，不是静态配置位；
- 不应继续逐个猜位，下一步直接反汇编 CpatureOneFrame2 的 pipe0 分支，
  提取启动写序列并在同一条 mainline 流程中按顺序执行。

## 5. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧。
