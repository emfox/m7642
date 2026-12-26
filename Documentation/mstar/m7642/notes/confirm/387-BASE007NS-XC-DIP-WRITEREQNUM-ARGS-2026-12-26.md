# 387 · `_HAL_XC_DIP_Write_ReqNum` 实际调用参数（perf 实测）

## 1. HAL_XC_DIP_SetWinProperty 的 6 个 WriteReqNum 调用点

反汇编 `HAL_XC_DIP_SetWinProperty` 发现 `_HAL_XC_DIP_Write_ReqNum`
（0x1fe540）有 6 个调用点；根据 `HAL_XC_DIP_SetWinProperty` 入口参数
`w27=480, w26=270`，各调用点传入：

```text
0x2145e8: w1=w27(480), w2=2
0x214c28: w1=w27(480), w2=0   <-- 实际调用
0x214f28: w1=w26(270), w2=0
0x2151a8: w1=w27(480), w2=1
0x217bac: w1=w26(270), w2=1
0x218110: w1=w26(270), w2=2
```

## 2. perf 实测参数

在 Android 用已有 `perf_bp` 在 `_HAL_XC_DIP_Write_ReqNum`
（utpa2k+0x1fe540）入口设 system-wide 断点，运行 MI_CAP：

```text
x0 = 0xffffffc017cef780  (instance)
x1 = 0x1e0 (480)
x2 = 0
x3 = 0
x4 = 0x8004
x5 = 0x1fa40  (129600)
x6 = 0xffffff8001ac9d80
x7 = 0
样本数 = 16（同一组参数）
```

结合调用点，实际调用是：

```text
_HAL_XC_DIP_Write_ReqNum(instance, w1=480, w2=0)
```

对应 `HAL_XC_DIP_SetWinProperty` 的 **0x214c28** 调用点；
不是 0x2145e8 的 `(480,2)`。

## 3. WriteReqNum 内部

反汇编 `_HAL_XC_DIP_Write_ReqNum`：

- 入口 `w23=w1`（宽 480），`w20=w2`（0）；
- 通过 `[x21+840]` 查表取 `w22`，随后 `w20==0` 分支到 0x1fe638；
- 按宽度/16 计算请求数，读写多个 `0x266xxx`/`0x267xxx` 字段；
- 同时写软件状态 `[x21+502]`、`[x21+532]` 等；
- 具体分支取决于 `[x21+840]` 的表值和多个除法/余数条件，目前尚未映射
  每条写点和执行顺序。

## 4. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧。

## 5. 下一步

沿 0x214c28 路径完整映射 `_HAL_XC_DIP_Write_ReqNum(480,0)` 的所有
`0x266/267` 写，并在 mainline 按顺序执行；之后执行 `SetMiuSel/SetBase0/
SetWinProperty1` 的完整顺序及 SWReset/Cpature2，再验证状态和 CMA。
