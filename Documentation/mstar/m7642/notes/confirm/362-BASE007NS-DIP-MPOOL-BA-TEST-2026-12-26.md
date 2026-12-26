# 362 · DIP MPool BA 假设测试（BA=PA+0x20000000）仍无帧

## 1. 假设

MPool 的 PA→BA 映射为：

```text
BA = PA + 0x20000000
```

此前 mainline CMA 测试写的是 CMA 物理地址 `0x9c100000`；如果 DIP
需要 BA，则应写：

```text
BA = 0xbc100000
BA / 0x20 = 0x5e08000
low16 = 0x8000, high16 = 0x05e0
```

## 2. 实测

mainline #290，`cma_probe` 加载，CMA：

```text
PA = 0x9c100000
nz32 = 0
```

用完整 DIP idle/active + HDMI3 DVI/SC + DIP clock 脚本，将以下目标写入
BA/0x20 值：

```text
0x1f667038 = 0x8000, 0x1f66703c = 0x05e0
0x1f667098 = 0x8000, 0x1f66709c = 0x05e0
0x1f266c40 = 0x8000, 0x1f266c44 = 0x05e0
0x1f266e40 = 0x8000, 0x1f266e44 = 0x05e0
0x1f267040 = 0x8000, 0x1f267044 = 0x05e0
```

然后触发 `0x1f267c14=0x2` 并读 CMA。

结果：

```text
CMA_BEFORE nz32 = 0
CMA_AFTER  nz32 = 0
0x1f242c30..c90 = 0
0x1f2669b8 = 0x800
0x1f266c0c = 0x110
0x1f26780c = 0x110
0x1f267c14 = 0
de_stable = 1
```

恢复后 `de=1`，无 hang。

## 3. 结论

- 写入 BA=PA+0x20000000 的候选值仍无帧；
- 这不支持“简单 BA=PA+0x20000000 + 这些候选寄存器 + 单个触发位”
  就足够的假设；
- 可能：
  1. MPool 的 BA 不是简单 PA+0x20000000（表中可能记录 IOVA/非连续映射）；
  2. 目标寄存器不是 SetBase0/0x667 这些候选；
  3. DIP 仍需要完整 `SetWindow` 和 `CpatureOneFrame2` 内部寄存器序列；
  4. 还需确认 DIP 输出 capture 的基址寄存器，而不是输入窗口 base。

## 4. 当前状态

- TV mainline #290，`de=1`；
- `cma_probe` 已加载，CMA PA `0x9c100000`，`nz32=0`；
- 无 DIP 帧。

下一步应使用 Android 模块直接读取 MPool/IOMMU 表与更多 DIP 寄存器窗口，
或调用/模拟 `HAL_XC_DIP_SetWindow` 完整序列，确认真正的输出捕获地址寄存器。
