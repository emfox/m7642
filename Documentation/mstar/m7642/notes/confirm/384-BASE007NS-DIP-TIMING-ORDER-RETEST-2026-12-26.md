# 384 · DIP 捕获时序复核：SWReset 后才是 CpatureOneFrame2 写序列

## 1. 用户指出的关键点

不是把寄存器和内存对齐就够了，厂商函数有严格的写时序。此前
`dip_align_max2_test.sh` 把所谓 Cpature2/stream 位写在 SWReset **之前**，
这不符合 `MDrv_XC_DIP_CaptureOneFrame` 的调用顺序，SWReset 很可能把这些
位清掉。

## 2. 反汇编确认的顺序

`MDrv_XC_DIP_CaptureOneFrame`（0x172a38）：

```text
HAL_XC_DIP_SWReset(instance, pipe)
HAL_XC_DIP_CpatureOneFrame2(instance, pipe)

循环最多 100 次:
  status = HAL_XC_DIP_GetIntrStatus(instance, pipe) & 0xffff
  if status != 0:
      HAL_XC_DIP_ClearIntr(instance, pipe)
      return 1
  MsOS_DelayTask(1)
  w19--
return 0
```

时序关键：

1. 必须是 **先 SWReset，再 CpatureOneFrame2 写序列**；
2. 成功/每次轮询之间是 `MsOS_DelayTask(1)`；
3. 状态非 0 时 `ClearIntr`；
4. `HAL_XC_DIP_CpatureOneFrame2` 不是静态位设置，而是按 pipe0 分支
   执行大量 RMW/条件写/函数调用；
5. 之前写读回时 `0x1f266c08`、`0x1f266c0c`、`0x1f267808` 高位被清，
   与 SWReset/硬件状态机对顺序敏感一致。

## 3. 修正顺序后的实测

基于已有 max2 脚本，把 extra 位从 SWReset 之前移到 SWReset 之后，并加入
1ms 延时：

```text
1. 写时钟/DVI/SC mux/EXT 端口
2. 对齐 Android active 窗口 (0x1f266000/0x1f242000/0x1f260000/0x1f667000)
3. SWReset: 0x1f2669fc bit0 设置 -> 1ms -> 清除
4. 写候选 Cpature2/stream/中断位:
   0x1f261f5c=0x800, 0x1f2669b8=0x800, 0x1f2669f0=0x8000,
   0x1f266c08=0x700, 0x1f266c0c=0x310, 0x1f267808=0x700,
   0x1f26780c=0x110, 0x1f266c20=0xff, 0x1f266c24=0xff
5. 最后写 0x1f267c14=2
6. 100 次轮询 0x1f240664，每次 usleep 1ms
7. 读取 DIP 状态和 CMA
8. 恢复所有旧值
```

结果仍为：

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0 (PA=0x9c100000)
0x1f242c30..cf0 = 0
0x1f240664 = 0
0x1f2669b8 = 0x800
0x1f2669f0 = 0x8000
0x1f266c08 = 0x400   (写入 0x700 后 bits8-10 被清)
0x1f266c0c = 0x110   (写入 0x310 后 bit0x200 被清)
0x1f267808 = 0x400   (写入 0x700 后 bits8-9 被清)
0x1f26780c = 0x110
0x1f267c14 = 0
de_stable = 1
```

恢复后 `de=1`，CMA 无帧，无 hang。

## 4. 结论

- 已确认并修正了 SWReset / Cpature2 的顺序问题；
- 但仅用候选位仍不能替代 `HAL_XC_DIP_CpatureOneFrame2` 的完整 pipe0
  写序列：该函数在 pipe0 分支内有多段顺序相关 RMW/条件写；
- 下一步必须按反汇编逐条执行 `HAL_XC_DIP_CpatureOneFrame2` 的 pipe0
  路径（包括所有中间写、分支、ClearIntr/Status 时序），而不是只写最终
  snapshot 或几个位；
- 此外仍需验证该捕获是否依赖显示输入/MPool/XDMA 的完整链路。

## 5. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- 目标保持 active，下一步继续做 Cpature2 顺序执行。
