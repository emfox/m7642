# 351 · 使用 CMA 安全缓冲区进行 DIP 捕获测试（未得到帧）

## 1. CMA 分配模块

编译并加载外部模块 `cma_probe.ko`（platform device +
`dma_alloc_coherent`，1MB CMA）：

```text
cma_probe: buf=ffffffc081ce5000 pa=0x9c100000 len=1048576
CmaFree 从约 23644 kB 降到 22620 kB
```

sysfs：

```text
/sys/devices/platform/cma_probe/nonzero
```

当前保持模块加载，CMA 缓冲区地址 `0x9c100000`，用于安全 DIP 测试。

## 2. DIP 缓冲区寄存器换算

`HAL_XC_DIP_SetBuffer` 先调用辅助函数（0x1fdd88），对 pipe 1..3 返回
对齐因子 `0x20`；然后：

```text
x0 = buffer_addr / 0x20
0x1f667038 = x0 & 0xffff
0x1f66703c = x0 >> 16
0x1f667098 = x0 & 0xffff
0x1f66709c = x0 >> 16
```

对 CMA PA `0x9c100000`：

```text
0x9c100000 / 0x20 = 0x4e08000
写入 0x1f667038=0x8000, 0x1f66703c=0x04e0
     0x1f667098=0x8000, 0x1f66709c=0x04e0
回读一致
```

## 3. 完整捕获测试

保存 mainline 旧值后写入：

- DIP clock `0x1f201764=0x11f`
- HDMI3 DVI/SC 路由：`0x1f2e7204=0x3040`、`0x1f2e7324=0xE505`、
  `0x1f2e7220=0x820`、`0x1f2e73a0=0x8400`、`0x1f205c04=0x610`、
  `0x1f205c08=0x77`、`0x1f201754=0x4`
- DIP idle 全部 343 个非零寄存器
- DIP active 9 个差异控制
- stream 候选位：`0x1f2669b8=0x800`、`0x1f266c0c=0x110`、
  `0x1f26780c=0x110`
- 缓冲区寄存器 `0x1f667038/3c/98/9c`
- 触发候选 `0x1f267c14=0x2`

读取结果：

```text
CMA_BEFORE: nz32=0
CMA_AFTER:  nz32=0
0x1f242c30..c90 = 0
0x1f267c14 = 0 (自动清零)
0x1f2669b8 = 0x800
0x1f266c0c = 0x110
0x1f26780c = 0x110
de_stable = 1
```

没有从 DIP 得到帧，系统无 hang；随后全部恢复旧值：

```text
CMA_RESTORE: nz32=0
de2=1
```

## 4. 结论

- 已建立安全 CMA 缓冲区和 DIP buffer 地址写入格式；
- 但仍未得到 DIP 帧，说明触发 `0x1f267c14=0x2` 不足以启动
  `HAL_XC_DIP_CpatureOneFrame2` 的完整序列；
- DIP 状态 `0x1f242c30` 仍为 0，不能作为唯一成功判据；
- 下一步必须完整反汇编/模拟 `HAL_XC_DIP_CpatureOneFrame2` 的寄存器写
  序列（含中断清除/状态等待/pipe 分支），或正确进入 `DIPIoctl` 的
  cap 命令路径；
- 同时确认 DIP 所需的 window/format/source 及 `0x1f667...` 缓冲区的
  完整配置，而不是只写地址。

当前 TV mainline #290，`de=1`；cma_probe 模块保持加载；mainline 视频
捕获仍未实现。
