# 199 · GPU IRQ mask 读取受 runtime PM 影响，TV 已恢复

为确认 MStar GPU IRQ 是否被 mask，尝试在 mainline 上读：

```text
0x1f340020..2c  GPU_IRQ
0x1f341008      JOB_INT_MASK
0x1f342008      MMU_INT_MASK
```

远端命令 30s 超时，TV 无响应；powercycle 后 Android 恢复。原因很可能是 GPU
idle 后 runtime PM 已 suspend，直接读 GPU 寄存器卡住。

此前关键事实：

- MStar kbase 加载/probe 能走到：
  ```text
  GPU identified as 0x2 arch 7.4.0 r1p0 status 0
  Reset interrupt didn't reach CPU
  ```
- mainline `/proc/interrupts`：
  ```text
  14: 0 0 0 0 GICv2 85 Level panfrost-gpu, panfrost-mmu, panfrost-job
  ```
- 厂商 Android：
  ```text
  85: 648 0 0 0 GICv2 85 Level mali.0, mali.0, mali.0
  ```
- vendor r16 `kbase_pm_enable_interrupts()` 写：
  ```text
  GPU_IRQ_MASK = GPU_IRQ_REG_ALL
  JOB_IRQ_MASK = 0xffffffff
  MMU_IRQ_MASK = 0xffffffff
  ```

下一步安全做法：不要 idle 时 `devmem` 读 GPU；改用 kernel 内 debug print（在
Panfrost probe/power_on 时打印 mask），或先 `power/control=on` 并确认
runtime_status=active 再读。

TV 当前 Android，目标 active。
