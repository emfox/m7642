# 100 · base007-ns：GPU_STATUS 与 mali_kbase 互锁点（静态）

## 1. GPU_STATUS 位定义与现场值

公开的 Panfrost/Panthor 寄存器定义：

```text
GPU_STATUS 0x34:
  bit0 GPU_ACTIVE
  bit1 PWR_ACTIVE
  bit4 PAGE_FAULT
  bit7 PROTM_ACTIVE
  bit8 DBG_ENABLED
```

Android 活动态读 `0x1f340034 = 0x00000009`：bit0=1（GPU active），
bit1=0（PWR_ACTIVE 不是 1），bit3=1（MStar 未在公开定义中标注）。
mainline 在上一轮 timeout/reset 后 dumped 为 0；不能用 reset 后的 0 与
Android 活动态 9 直接当 init 差异。Android 活动态 `GPU_STATUS` 的
bit1 PWR_ACTIVE=0，说明它也不是简单的“GPU 电源已开”标记。

## 2. mali_kbase 中 GPU_STATUS 的读取位置

反汇编 `mali_kbase.ko` 搜索 `0x34` 读：

- `kbase_mmu_interrupt`（3c208 附近）读 GPU_STATUS，测试 **bit8
  DBG_ENABLED** 后走异常/调试路径；
- `kbase_pm_init_hw`（3f0cc）读 GPU_STATUS，测试 `bit7 PROTM_ACTIVE`，
  置位会执行 `brk #0x800`（调试断言）；
- 另外 296bc/37e28 是调试/错误打印路径，不是 job 启动等待。

**没有发现 job submit 前等待 GPU_STATUS bit0/bit1、或轮询
PWR_ACTIVE 的循环**；因此 `SHADER_PWRACTIVE=0` 不应简单解释为
kbase 少了一个 GPU_STATUS PWR_ACTIVE 等待。

## 3. mali_kbase 电源路径中的互锁/时序

已确认：

- `mstar_platform_init -> init_registers`
- `mstar_pm_resume -> init_registers + power_on`
- `power_on` 只有 PM 写/RMW/`__const_udelay`，无状态回读轮询；
- `kbase_pm_wait_for_poweroff_complete` 是 waitqueue，不是 shader
  power-on 互锁；
- `kbase_pm_update_state` 是主要核心电源状态机，仍需逐分支反汇编它
  对 `kbase_pm_*` 状态和 present/ready 寄存器的处理。

## 4. 实测反证（组合）

- 把 MStar `GPU_PWR_OVERRIDE1` 从 0x00200fff 改成 Android 的 0 的 #76/#78
  都在启动后失联；
- 把 `GPU_INT_MASK=0x10581` 真正写进 MStar quirk（#76）更直接触发
  POWER_CHANGED_ALL bit10 问题；
- 保持 override1 的 #72/#74 稳定，但 GPU job 仍 ACTIVE，说明“照抄
  Android 的 override1=0 + INT_MASK”不是解法，必须先补上对应的
  时序/互锁。

## 5. 结论

mboot 中未发现 Mali GPU 时钟/PLL 初始化；`mali_kbase` 的 job submit
路径没有明显 GPU_STATUS 等待，主要待查点是 `kbase_pm_update_state`
状态机与 MStar PM/clock 表之间的时序。下一步应逐函数反汇编
`kbase_pm_update_state`、`kbase_pm_clock_on`、`kbase_pm_init_hw`
与 `mstar_pm_on/off/resume`，找出在 `power_on` 之后是否还需要
状态机轮询或特定寄存器顺序；不再直接照抄活动态数值。
