# 363 · Android 模块 ftrace_ops 回调未触发

## 1. 背景

已经能在 Android 上：
- 设置 `kptr_restrict=0`；
- 从 `/proc/modules` 取得 `utpa2k` 运行时 base（随启动变化）；
- 用模块参数/trigger 读取模块 literal、XC 全局；
- 用 tracefs function tracer + `*DIP*` filter 记录 MI_CAP DIP 调用链。

## 2. ftrace_ops 尝试

构建模块 `xc_ftrace` / `xc_ftrace2`：

- 通过 `kallsyms_lookup_name` 解析未导出的
  `register_ftrace_function` / `ftrace_set_filter_ip`；
- `struct ftrace_ops` 设置：
  ```text
  ops.func = callback
  ops.flags = FTRACE_OPS_FL_SAVE_REGS | FTRACE_OPS_FL_RECURSION_SAFE
  ```
- filter 地址：
  - `HAL_XC_DIP_SetBase0` = base + 0x208ff8；
  - `HAL_XC_DIP_CpatureOneFrame2` = base + 0x203550。

结果：

```text
g_err = 0
g_count = 0
g_x1/x2/x3 = 0
```

即使：
- `ftrace_enabled=1`；
- `current_tracer=function`；
- MI_CAP 成功捕获（frame 0x26b3a000）；
两个 hook 仍 count=0。

## 3. 结论

- `ftrace_ops` 注册调用返回成功，但回调没有触发；
- 可能：
  1. `ftrace_set_filter_ip` 的地址/调用约定在该内核上未生效；
  2. ftrace_ops 过滤需要额外 flag 或不同注册顺序；
  3. 两个目标函数在此次 MI_CAP 路径未被调用（但
     `CpatureOneFrame2` 理论上必须被调用，因此更像机制问题）；
- 目前不能通过模块 ftrace_ops 获取 `HAL_XC_DIP_SetBase0` 的 x1/x2/x3
  参数。

## 4. 当前状态

- TV 已恢复 mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- Android ftrace function tracer 仍可用；
- 尚未获得 DIP 帧。

## 5. 后续

可继续：
1. 用 tracefs function tracer 的 `set_ftrace_filter` 单独确认
   `HAL_XC_DIP_CpatureOneFrame2` 是否在本次 MI_CAP 中被调用；
2. 使用 perf hardware breakpoint 在函数入口抓寄存器；
3. 或直接继续从 `utpa2k` 反汇编推导 SetWindow/CpatureOneFrame2 的
   完整寄存器序列。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
