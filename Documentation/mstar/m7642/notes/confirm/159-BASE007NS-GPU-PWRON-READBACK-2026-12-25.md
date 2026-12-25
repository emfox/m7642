# 159 · GPU PWRON 寄存器读回与 vendor kbase 不写 PWRON 的对照

mainline 运行态读：

```text
0x1f340100 SHADER_PRESENT_LO = 0x1
0x1f340120 L2_PRESENT_LO     = 0x1
0x1f340140 SHADER_READY_LO   = 0x1
0x1f340160 L2_READY_LO       = 0x1
0x1f340180 SHADER_PWRON_LO   = 0x0
0x1f3401a0 L2_PWRON_LO       = 0x0
0x1f340240 SHADER_PWRACTIVE  = 0x0
0x1f340260 L2_PWRACTIVE      = 0x0
```

注意：`SHADER_PWRON_LO`/`L2_PWRON_LO` 是 WO 寄存器，读回 0 不能证明
`panfrost_gpu_power_on` 没有写 1；`PWRACTIVE` 空闲为 0 也不等于 job 现场
为 0（job 超时现场曾见 `l2=1`、`sh=0`）。

结合 note 158：

- vendor `kbase` 本身没有写 `0x180`（SHADER_PWRON）的指令；
- MStar 平台的 `mstar_pm_on -> power_on` 负责电源/时钟；
- mainline 的 Panfrost 还额外写 L2/SHADER/TILER PWRON 并 poll READY；
- 因此下一步应测试/确认：能否按 vendor 流程只依赖 MStar power_on
  不写 Panfrost 的 PWRON，或者 vendor kbase 的 core power 是由另一条
  未展开的 helper/平台回调完成。

这轮没有新的根因；不能根据 PWRON 读回为 0 得出 `core_mask=0`。
TV mainline，p8 stock；目标 active。
