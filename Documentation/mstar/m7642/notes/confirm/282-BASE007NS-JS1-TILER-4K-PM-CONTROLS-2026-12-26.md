# 282 · 真 4K 映射 / START_MMU / PM 全状态仍不能修复 JS1 tiler

## 新一轮阴性对照

- **真正的 4K 页映射** (#268)：之前的 `pgsize_bitmap=SZ_4K` 并未绕过
  `get_pgsize()` 的 2MB block；本轮在 `get_pgsize()` 中对 MStar 强制返回
  SZ_4K（并同步 map/unmap 调用），仍：
  ```text
  gpu sched timeout, js=1, config=0x7b00, status=0x8
  ```
- **JS_CONFIG_START_MMU** (#266)：仍 JS1 timeout；
- **vendor PM 0x201/0x221 全部差异**（47+8 个寄存器）在 4 级 MMU 之后重新写入：
  `0x1f20104c=0x3004, 0x1f201210=0x5200, 0x1f221000=0x101`，仍 JS1 timeout；
- **MMU 中断**已确认启用：`MMU_INT_MASK=0x00FF00FF`、`MMU_INT_RAWSTAT=0`；
- **vendor Kbase r16 `kbase_job_hw_submit`** 与 Panfrost 对照：
  JS_HEAD_NEXT、affinity、JS_CONFIG（start/end flush、flush reduction、
  START_MMU issue 条件、thread pri、job chain flag）、GO 写入顺序一致；
- vendor Kbase `kbase_pm_hw_issues_apply()` 的 TILER_CONFIG 初始化也是
  read-modify-write（T76X issue 时仅加 TC_CLOCK_GATE_OVERRIDE），MStar G52
  没有额外 tiler config 缺失证据。

## 当前状态

- TV 当前 mainline #268（4 级页表 + no-cache + upstream JS_CONFIG + 强制 4K），
  SSH 可用，Weston 已停止；
- 4 级页表修复保留，null JS0/JS1 job 均能完成；
- 真实 Weston GL 仍在 JS1 tiler/vertex job 超时，JS0 fragment 无 timeout；
- 目标尚未完成。

## 下一步

- 从 Android vendor 活跃 tiler job 读取 JS_STATUS/JS_CONFIG/JS_AFFINITY 与
  SHADER/TILER PM 状态，找 Panfrost 与 vendor 的 tiler 专用差异；
- 尝试 fragment-only GL 或最小 JS0 任务确认 JS0 路径；
- 检查 MStar tiler 专用 clock/power/PM 初始化，保持 4 级页表。
