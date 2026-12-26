# 373 · DIP GetIntrStatus/ClearIntr/EnableIntr 反汇编要点

## 1. GetIntrStatus（0x2033b8，0x174）

pipe0（w1=0）路径：

```text
x1 = [global 0x203530]
if [x1 + 852] != 0:
    return cached status
else:
    x0 = [global 0x203540]
    x0 = [x0 + 16]
    x2 = [_XC_RIU_BASE] (global 0x203538)
    x0 = (x0 + x0)            // 2*offset
    w0 = [x0 + x2]            // 读硬件状态 16 位
    [x1 + 852] = w0           // 缓存低 16 位
    return w0 & 0xff
```

- 状态读取的真实寄存器地址依赖全局 `[203540]` 的字段及 `_XC_RIU_BASE`；
  不能直接用固定 `0x1f266...` 猜测；
- `x1+852` 是 utpa2k 内部状态缓存；
- pipe1/2 分别走 `0x267`/`0x133` 窗口。

`ClearIntr`（0x203210）同样按 pipe 分支，处理缓存状态/硬件清除。

## 2. EnableIntr（0x203090，0x160）

`EnableIntr` 通过辅助写寄存器：

```text
w0 = 0x3610 / 0x3b10 / 0x3c10 等
bl  MDrv_SC_...  (0x1fe300 / 0x1fd978)
```

并对 pipe0 涉及：

```text
[global  0x1fe? / 0x2031f8]
w0 = ([global] << 8) + 0x133000 + 0x610
w2 = 0xff / w1=pipe / w3=pipe
```

即它不只是一个简单控制位，而是通过 SC 寄存器/中断控制函数配置 DIP
中断使能。

## 3. 完整捕获链条

由 372+373 确认，Android MI_CAP 的 DIP 捕获链路至少包含：

```text
SWReset(pipe0)

CpatureOneFrame2(pipe0)   // 大量 DIP 窗口 RMW/延时

最多 100 次:
  GetIntrStatus(pipe0)    // 先查 utpa2k 缓存 [x1+852]，否则读硬件
  如果非0:
     ClearIntr(pipe0)
     返回成功
  MsOS_DelayTask(1)
返回失败
```

另外在 CaptureOneFrame 之前/开启 stream 时还需要：
- `EnableCaptureStream`（阶段使能）；
- `EnableIntr` / `ClearIntr`；
- 具体捕获窗口与 buffer 设置。

## 4. mainline 之前的缺口

- 只写了部分 DIP 寄存器/控制位和一次 `0x1f267c14` 触发；
- 没有实现 `GetIntrStatus` 的真实硬件读地址（依赖 utpa2k 全局状态）；
- 没有实现 `EnableIntr`/`ClearIntr` 的 SC 中断控制序列；
- 没有完整的 `CpatureOneFrame2` 写序列和 100×轮询。

这解释了即使 SetBase0 地址正确、CMA 缓冲区安全，仍然没有帧。

## 5. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 未加载；
- 无 DIP 帧；
- 已确认 SetBase0(x1=0x26b3a000) 写 `0x1f266c40/44` 为
  `0x26b3a000/0x20` 低/高 16 位；地址算法无问题。

## 6. 下一步

1. 继续反汇编 `EnableIntr`/`ClearIntr` 和 `GetIntrStatus` 的全局字段，
   确定 pipe0 实际状态/清除/使能寄存器；
2. 从 `CpatureOneFrame2` 提取 pipe0 的写寄存器序列和延时；
3. 按 `SWReset → 配置 → Cpature2 → 轮询/清中断` 组成 mainline 序列，
   再加载 CMA 验证帧。
