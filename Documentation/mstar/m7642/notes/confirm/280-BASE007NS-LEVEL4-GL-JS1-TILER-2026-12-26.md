# 280 · 4 级页表后真实 GL 仍卡 JS1 tiler；已排除项

## 当前已确认

- Panfrost 原先 3 级页表（ias=35）与 vendor 4 级页表不匹配；强制
  `va_bits=48` 后，4 级页表-only (#256) 下：
  - null JS0 job 10ms 完成；
  - null JS1 job 15ms 完成；
- 当前 #264 上 null job 仍 10ms 完成（rc=0）；
- Weston GL 初始化成功（Mesa 25.0.7，`Mali-G52 r1 (Panfrost)`，
  `Using GL renderer`），但 dmesg 中真实 GL 只有 `js=1` timeout，
  `js=0` fragment 没有 timeout；JS1 是 tiler/vertex job；
- 超时 dump 中 `JS_STATUS=0x8 ACTIVE`、`JOB raw=0`、`fault=0`，
  `MMU_INT_MASK=0x00FF00FF` 已启用，`MMU_INT_RAWSTAT=0`。

## 本轮阴性对照（都没有修复 JS1 tiler timeout）

1. 4 级页表-only (#256)：null 成功，GL 仍 JS1 timeout；
2. 恢复 Android JS_CONFIG `0x7b00`/chain flag (#258)：GL 仍 timeout；
3. 禁 2MB block 只用 4K (#260)：GL 仍 timeout，且出现 unmap warnings；
4. 每 job 重新 MStar `panfrost_gpu_power_on()` (#262)：GL 仍 timeout
   （且 `gpu_status` 一度出现 `0x9`）；
5. 去除 `0xE00/E10/E20` corestate 调试写入和 power replay (#264)：
   null job 正常，GL 仍 JS1 timeout；
6. MMU 中断启用的上游线索已检查：`MMU_INT_MASK` 不是 0。

## 下一步方向

- 聚焦 JS1 tiler/vertex payload，而不是 MMU 页表级数或 JS0 fragment；
- 对照 vendor Android 活跃 tiler job 的 JS_CONFIG/JS_AFFINITY/PM 状态；
- 检查 tiler 专用电源/时钟或 tiler heap/fault 路径；
- 用 fragment-only GL 或最小真实 shader 任务验证 JS0 是否真正完成；
- 需要继续时保持 4 级页表修复，不要再启用错误的 bit62/全局 PTE quirk。

TV 当前 mainline #264，SSH 可用，Weston 已停止；Android full-cap su 保留。
