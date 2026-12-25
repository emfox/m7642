# 281 · 4 级页表后 JS1 tiler 仍卡；PM/JS_CONFIG/START_MMU 阴性对照

## 已确认

- 4 级页表修复后，null job 在 #256/#264/#266 上都能完成：
  - JS0 null 10ms；
  - JS1 null 15ms；
  - 客户端看到 `exception_status=1`；
- 在 #266 上跑完 null job 后再等 1.2s，内核没有 timeout，说明
  job 完成确实被 driver 看到，不是“硬件完成但 fence 未回收”；
- 真实 Weston GL 能初始化（Mesa 25.0.7，`Mali-G52 r1 (Panfrost)`，
  `Using GL renderer`），但 JS1 tiler/vertex job 持续
  `gpu sched timeout`，JS0 fragment 没有 timeout。

## 本轮额外阴性对照

1. `JS_CONFIG_START_MMU` (#266)：JS1 tiler 仍 timeout；
2. vendor PM 0x201/0x221 的 47+8 个差异在当前 4 级 kernel 上重新写入：
   - `0x1f20104c` 变为 `0x3004`；
   - `0x1f201210` 变为 `0x5200`；
   - `0x1f221000` 保持 `0x101`；
   - JS1 tiler 仍 timeout；
3. `MMU_INT_MASK=0x00FF00FF`、`MMU_INT_RAWSTAT=0`，MMU 中断没有被禁用；
4. vendor Kbase r16 `kbase_job_hw_submit` 与 Panfrost job 提交路径逐项比较：
   JS_HEAD_NEXT、JS_CONFIG_NEXT、flush、MMU、job chain、affinity 没有发现新的
   缺失字段；START_MMU 也已测试无效。

## 当前判断

4 级页表解决了 MMU walk 与 null job；剩余卡点在 **JS1 tiler job 的真实执行**
（tiler 电源/时钟、tiler job 描述符/chain，或 MStar PM 固件状态），而不是：
- PTE 属性；
- MMU 中断；
- null job/fence 回收；
- JS_CONFIG 常规位。

TV 当前 mainline #266，SSH 可用，Weston 已停止；PM 差异写入在重启后恢复。

## 下一步

- 读取 vendor Android 活跃 tiler job 的完整状态（JS_STATUS/JS_CONFIG/
  JS_AFFINITY/PM/tiler/shader PWRACTIVE）；
- 尝试 fragment-only GL/最小 shader job，区分 JS0 与 JS1；
- 检查 tiler 专用电源/时钟及 MStar PM 初始化；
- 保持 4 级页表修复，不再启用全局 PTE quirk。
