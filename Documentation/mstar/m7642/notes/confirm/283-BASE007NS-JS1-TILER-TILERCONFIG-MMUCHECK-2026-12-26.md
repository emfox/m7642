# 283 · TILER_CONFIG / MMU 中断 / null job 回收核对；JS1 tiler 仍卡

## 本轮核对

- Panfrost 读 `GPU_TILER_CONFIG`（0x1f340f08）为 0；
- 运行时写入 `TC_CLOCK_GATE_OVERRIDE` bit0（值 1）后，Weston GL 仍出现：
  ```text
  gpu sched timeout, js=1, config=0x7b00, status=0x8
  ```
- vendor Kbase r16 `kbase_pm_hw_issues_apply()` 对 TILER_CONFIG 也是
  read-modify-write；只有 `BASE_HW_ISSUE_T76X_3953` 才加 TC_CLOCK_GATE_OVERRIDE，
  MStar G52 没有额外 tiler config 初始化证据；
- `MMU_INT_MASK=0x00FF00FF`，`MMU_INT_RAWSTAT=0`，`MMU_INT_STAT=0`；
- null job 完成后等待 1.2s，内核没有 timeout，说明 job 完成被 driver 回收；
  `/proc/interrupts` panfrost 计数仍为 0，但轮询路径足够。

## 当前状态

- TV 当前 mainline #268（4 级页表 + no-cache + upstream JS_CONFIG + 强制 4K），
  SSH 可用，Weston 已停止；
- 4 级页表修复保留；null JS0/JS1 完成；
- 真实 GL 仍卡在 JS1 tiler/vertex job，JS0 fragment 无 timeout；
- 目标尚未完成。

## 下一步

- 从 Android vendor 活跃 tiler job 读取 JS 状态/配置；
- 尝试 fragment-only GL/最小 shader job；
- 检查 tiler 专用 clock/power/PM 初始化。
