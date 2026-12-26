# 357 · DIP SetBase0 候选窗口测试（仍无帧）

## 1. 测试内容

在 mainline #290、CMA PA `0x9c100000`（`cma_probe` 已加载）下，在
完整 DIP idle/active + HDMI3 DVI/SC + DIP clock 设置脚本中追加候选
SetBase0 窗口：

```text
offset=0: 0x1f266c40 = 0x8000, 0x1f266c44 = 0x04e0
offset=1: 0x1f266e40 = 0x8000, 0x1f266e44 = 0x04e0
offset=2: 0x1f267040 = 0x8000, 0x1f267044 = 0x04e0
```

（均为 `CMA_PA / 0x20 = 0x4e08000` 的低/高 16 位）

同时保留原 `0x1f667038/3c/98/9c` 地址写入，随后触发
`0x1f267c14=0x2` 并读 CMA。

## 2. 结果

```text
0x1f667038 = 0x8000
0x1f66703c = 0x04e0
0x1f667098 = 0x8000
0x1f66709c = 0x04e0
0x1f2669b8 = 0x800
0x1f266c0c = 0x110
0x1f26780c = 0x110
0x1f267c14 = 0
0x1f242c30..c90 = 0
CMA_BEFORE nz32 = 0
CMA_AFTER  nz32 = 0
de_stable = 1
```

全部寄存器已按旧值恢复，恢复后 CMA `nz32=0`，`de=1`，无 hang。

## 3. 结论

- 写入 `0x1f266c40/44`、`0x1f266e40/e44`、`0x1f267040/44` 候选窗口
  仍不能让 CMA 得到帧；
- `_XC_Device_Offset` 不一定是 0/1/2，或这些地址不是 DIP 捕获目标；
- 也再次说明仅设置控制位 + `0x1f267c14=2` 不等于调用完整的
  `CpatureOneFrame2` 序列；
- 当前需要：
  1. 获得运行时 `_XC_Device_Offset` 或修改 Android 内核/模块以打印它；
  2. 追踪 MPool/MMA 如何把 `0x26b3a000` 映射为 DIP 写入地址；
  3. 完整模拟 `CpatureOneFrame2` 及其状态轮询，而不是只写触发位。

当前 TV mainline #290，`de=1`；cma_probe 已加载；mainline 视频捕获仍未
实现。
