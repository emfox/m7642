# 117 · GPU POWER_CHANGED_ALL 未处理假设（待测）

## 1. 新假设

`panfrost_gpu_power_on()` 依次写 L2/SHADER/TILER PWRON 并等待 READY，
但从未清 `GPU_INT_RAWSTAT` 中的 power-changed 位。

现场观测：

```text
Android GPU_INT_RAWSTAT = 0x00000200
mainline GPU_INT_RAWSTAT = 0x00000600
```

差值正是 **bit10 = GPU_IRQ_POWER_CHANGED_ALL**。GPU IRQ handler 只处理
fault/perfcnt/clean-cache 并 clear `GPU_INT_STAT`，没有专门清理 power
changed 状态。vendor kbase 的 `kbase_pm_update_state` 则有电源状态机。

假设：pending POWER_CHANGED_ALL / 未清 power-changed raw 位会让 GPU power
state machine 卡在 ACTIVE，导致 job slot 不启动。

## 2. 测试状态

本轮想做的运行态测试：

```text
read GPU_INT_RAWSTAT
write GPU_INT_CLEAR=0x400 (bit10)
read raw/mask
run gpu-test3
```

但 powercycle 后 TV 只短暂 ping up，随后再次不可达；串口无输出、摄像头
无有效帧、IR power 也未能唤醒。该 NEXT 测试未执行，不能给出结论。
TV 当前不可达，p8 仍为 stock；不再重复 powercycle。

## 3. 下一步

TV 恢复后优先做：

1. 读 raw，清 bit10（以及 bit9），确认是否能保持 0；
2. 在 `panfrost_gpu_power_on()` 的 L2/SHADER/TILER 上电后增加
   `GPU_INT_CLEAR` power-changed 清理，或检查 vendor
   `kbase_pm_update_state` 中 power-changed 的处理顺序；
3. 若需要，增加 MStar `GPU_INT_MASK` bit10 并正确实现 IRQ clear，而不是
   直接照抄 Android `0x10581`（此前直接启用 bit10 曾导致挂死/冻结）。
