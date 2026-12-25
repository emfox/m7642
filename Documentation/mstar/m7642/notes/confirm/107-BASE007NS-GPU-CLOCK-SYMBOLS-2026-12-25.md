# 107 · base007-ns：Mali 平台时钟符号检查与稳定分支恢复

本轮检查 `mali_kbase.ko` 的 MStar/clock 相关符号：

```text
mstar_platform_init / mstar_platform_term
mstar_pm_off / mstar_pm_on / mstar_pm_suspend / mstar_pm_resume
power_on / power_off
mali_gpu_clock (data, 0x328)
kbase_pm_clock_off / kbase_pm_clock_on
```

没有发现额外的 MStar PLL/时钟设置函数；`mali_gpu_clock` 只是平台数据
变量，实际 `power_on` 仍只有 PM 写/延迟，没有新的时钟寄存器序列。
mboot 侧也没有 Mali GPU/PM 地址或字符串。因此当前缺失的仍是 GPU 上电后
的 state machine/coherency/cache 顺序，而不是一个未发现的 clock setter。

内核实验分支已恢复到稳定 `7d370976eec2`（#72 底）作为后续试验基线；
TV 当前为 Android，p8 保持 stock；go2rtc 持久服务继续提供摄像头
console fallback。之前 #84/#86 的 coherency NONE 真值冻结结论见 note 106。
