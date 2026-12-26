# 385 · SC IP 窗口实测、SetBase0 双基址与精确 Cpature2 顺序测试

## 1. Android 0x1f260000 窗口测量

用已有 `probeRW.ko` 在 Android 抓取 `0x1f260000 len=0x800 op=r32`：

```text
logs/scip_home.txt
logs/scip_hdmi3.txt
logs/scip_active.txt
```

差异：

```text
home -> HDMI3 : 74 个 32 位字变化
HDMI3 -> active: 3 个变化 (0x1f26032c/330/3a0)
0x1f260608 在 home/HDMI3 不变，active 为 0
0x1f2e20c0 = 0x1d24 (Android HDMI3 DE-stable)
```

## 2. mainline 基线到 Android active 的差异

读取 mainline 基线窗口后比较：

```text
0x1f266000 (8KB) : 133 差
0x1f242000 (8KB) :  55 差
0x1f260000 (2KB) :  91 差
合计              : 279 差
```

另外：

```text
0x1f133000 / 0x1f607000 / 0x1f067000 active 全 0
0x1f667000 active 有 10 个非零值:
  667004=0x4000, 667008=0xbfa, 667014=0x3ff,
  66701c=0xaa, 667048=0x4020, 667050=0x8,
  6670a8=0x4020, 6670b4=0xff, 6670b8=0x36, 66710c=0xff
```

## 3. SetBase0 双基址

`HAL_XC_DIP_SetBase0`（0x208ff8）反汇编：

```text
x1 / 0x20 -> 0x1f266c40 (low16), 0x1f266c44 (high16)
x2 / 0x20 -> 0x1f266cc0 (low16), 0x1f266cc4 (high16 | 0x8000)
```

Android active 快照中这四个寄存器都是 0（捕获完成后被清）。

为 CMA 计算：

```text
x1 = CMA PA 0x9c100000
x1/0x20 = 0x4e08000
0x1f266c40 = 0x8000, 0x1f266c44 = 0x04e0

x2 = CMA PA + 0x7e900 = 0x9c17e900   (沿用 Android x2-x1 偏移)
x2/0x20 = 0x4e0bf48
0x1f266cc0 = 0xbf48, 0x1f266cc4 = 0x84e0
```

## 4. CpatureOneFrame2 pipe0 顺序

`HAL_XC_DIP_CpatureOneFrame2`（0x203550）pipe0 实际写点（按反汇编分支）：

```text
SWReset (0x1f2669fc bit0 脉冲)
0x1f2669f0 |= 0x8000
0x1f2669b8 |= 0x800
0x1f266c0c |= 0x100
0x1f266c0c |= 0x200
0x1f266ca4 |= 0xff
```

之前测试遗漏 `0x266ca4`，且把 stream 位写在 SWReset 之前。
本轮测试先对齐 active 配置，写两组 CMA 基址，再按正确顺序 SWReset 后执行
这些写，最后轮询 `0x1f240664`：

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0 (PA=0x9c100000)
0x1f242c30..cf0 = 0
0x1f240664 = 0
0x1f2669b8 = 0x800
0x1f2669f0 = 0x8000
0x1f266c0c = 0x110   (写入 0x310 后 bit0x200 被清)
0x1f266ca4 = 0       (写入 0xff 后被清)
0x1f267c14 = 0
de_stable = 1
```

所有旧值已恢复，`de=1`，CMA `nz32=0`，无 hang。

## 5. 结论

- 已修正 SWReset/Cpature2 顺序，并补齐 SetBase0 两组基址和所有已识别的
  Cpature2 pipe0 写点；
- 精确执行后仍未出现 DIP 状态/中断/CMA 帧；
- 下一步若继续，需要：

  1. 按 `HAL_XC_DIP_SetWindow`/`SetWinProperty`/`SetOutputCapture`/
     `EnableCaptureStream` 的完整有序函数路径逐条执行（而不仅是 active 值）；
  2. 验证 DIP 输出到显示/VOP 的链路是否工作；
  3. 确认 mainline 下 DIP 所需的 DMA/MPool/IOMMU 或 BA 映射是否缺失。

## 6. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧。
