# 359 · Android 无法通过 /dev/mem 或 kcore 读取模块 BSS

## 1. Android 检查

```text
/dev/mem: No such file or directory
CONFIG_PROC_KCORE is not set
CONFIG_STRICT_DEVMEM is not set
```

`/proc/kallsyms` 中目标地址显示为 0（kptr_restrict 限制），
`/sys/module/utpa2k/sections/.bss` 仍给出 VA
`0xffffff80022dc000`，但没有 `/dev/mem`、`/proc/kcore` 或可用的
内核内存接口，无法读取 `_XC_Device_Offset` 的运行时值。

尝试读取物理地址 `0x22dc000`（仅作为模块 VA 线性假设）无输出，
该假设不可行。

## 2. 结论

- 无法通过 Android 用户态直接读取模块 BSS/全局变量；
- 可行的运行时信息获取方式只剩：
  1. 构建 Android 4.9 内核模块读取 `_XC_Device_Offset`；
  2. 使用 perf hardware breakpoint 在 `HAL_XC_DIP_SetBase0` 等
     函数入口抓取寄存器参数；
  3. 通过 ftrace 追踪 MPool/MMA/IOMMU 调用路径；
  4. 继续从 `utpa2k.ko` 反汇编推导常量/寄存器。

## 3. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已重新加载，CMA PA `0x9c100000`，`nz32=0`；
- 仍未获得 DIP 帧；
- 未完成 HDMI RX 视频捕获通路。

下一步选择 perf breakpoint 或 Android 内核模块读取 `_XC_Device_Offset`，
以确定 `SetBase0` 的真实 0x133xxx 窗口，再继续 mainline DIP 窗口配置。
