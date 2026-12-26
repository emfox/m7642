# 365 · perf 抓取 DIP 窗口/捕获函数参数（x0-x7）

## 1. 方法

扩展 `perf_bp`：
- system-wide per-CPU hardware execute breakpoint；
- `PERF_SAMPLE_REGS_INTR` 采样 x0-x7；
- 运行 MI_CAP 后解析 ring buffer。

## 2. 抓到的参数

### HAL_XC_DIP_SetBase0（0x208ff8）

```text
x0 = 0xffffffc04aaf3800  (instance)
x1 = 0x26b3a000          (帧物理地址)
x2 = 0x26bb8900
x3 = 0
```

### HAL_XC_DIP_SetWinProperty（0x214288）

多次样本一致：

```text
x0 = 0xffffffc0037f4580
x1 = 1
x2 = 0x1e0      (480)
x3 = 0x1e0      (480)
x4 = 0x10e      (270)
x5 = 0x1fa40    (129600 = 480 * 270)
x6 = 6
x7 = 0
```

说明 MI_CAP 的 DIP 捕获窗口为 480x270，且确实通过 SetWinProperty
传递几何参数。

### HAL_XC_DIP_SetOutputCapture（0x20c118）

```text
x0 = 0xffffffc0037f4580
x1 = 1          (enable)
x2 = 0
x3 = 0
x4 = 0xffffff8002701348  (g_bSWDSGenScenario? XC 全局字面量)
x5 = 0xffffffc0aa59e090
x6 = 0xffffffc01be473a0
x7 = 0
```

### MDrv_XC_DIP_SetWindow（0x1720f0）

```text
x0 = 0xffffffc0037f4580
x1 = 0xffffffc064052804  (窗口结构指针)
x2 = 0x3d                (窗口/类型字段)
x3 = 0
x4 = 0
x5 = 0
x6 = 0xffffffc064052841
x7 = 0
```

### HAL_XC_DIP_SetMux（0x206850）

本次尾部输出被截断，未拿到 SetMux 的 x1/x2/x3，需要单独再抓一次。

## 3. 结论

- DIP 捕获窗口参数已确认是 480x270；
- DIP 窗口结构指针出现在 `MDrv_XC_DIP_SetWindow` 的 x1
  (`0xffffffc064052804`)，x2=0x3d；
- 可通过 Android 模块读取该窗口结构（需在同一次 boot 中 perf 抓指针后
  立即读），还原完整 window/format 配置；
- `SetMux` 的 source/dest 仍未知，需下一步单独 hook 获取。

## 4. 当前状态

- TV mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 无 DIP 帧。

下一步：
1. 单独用 perf 断点抓 `HAL_XC_DIP_SetMux` 的 x0-x3；
2. 在同一次 boot 中用模块读取 `MDrv_XC_DIP_SetWindow` 的 x1 结构；
3. 还原 mainline 的 DIP 窗口/路由写序列。
