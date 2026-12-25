# 162 · vendor kbase PM helper 只写 0x28/0x30，未找到 0x180；与 PWRON 必需性形成矛盾

继续展开 `kbase_pm_update_state` 调用的 helper 区段
`0x3d808..0x3e120`，得到：

```text
3d808:
  kbase_reg_write(0x30, 1)    # GPU_CMD
  kbase_reg_write(0x28, 0x100)
  read 0x20 bit8
  ... hrtimer/poll ...
  kbase_reg_write(0x30, 2)
  read 0x20 bit8
3d9c4: 只 queue_work
3da28: kbase_reg_write(0x30, 8)
3dae0: 读写 core state 地址（0xE00/0xE10/...）
```

仍 **没有** `0x180`（SHADER_PWRON）写。

但 note 160 已证：跳过 Panfrost 的 PWRON 写会直接
`JOB_POWER_FAULT`。因此当前明确矛盾：

- 若 vendor kbase 真的不写 PWRON，则 platform MStar 电源必须负责它；
- 但跳过 Panfrost PWRON 时 MStar 电源仍在，仍无法上电。

结论：core-power 写入一定在 **尚未识别的 vendor 路径或其他回调**，不是
`mstar_pm_on` 和当前 helper 简单覆盖的。下一步应：

1. 在完整 vendor `mali_kbase` 反汇编中搜索所有 `kbase_reg_write`
   调用点（不靠立即数搜索），列出寄存器号/值；
2. 找出哪个路径写 `0x180`/core mask；
3. 或直接对照 vendor `kbase` 的 `pwr` 状态机执行轨迹（如果可运行）。

当前不能继续靠单个 MStar 寄存器猜测。
