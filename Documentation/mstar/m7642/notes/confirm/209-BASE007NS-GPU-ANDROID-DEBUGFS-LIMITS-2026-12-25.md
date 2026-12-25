# 209 · VPN 恢复，Android vendor debugfs 可用但仍读不到 IRQ/PM

WireGuard 恢复（192.168.250.3），TV/ESP32 可达。Android 是当前系统。

Android 调试信息：

```text
/sys/kernel/debug/mali:
  ctx gpu_clock gpu_memory job_fault regs_history regs_history_enabled
  regs_history_size quirks_jm quirks_mmu quirks_sc quirks_tiler ...
```

读取结果：

```text
gpu_clock = 552
quirks_jm = 0xF0000
quirks_mmu = 0
regs_history = 默认 disabled
```

启用 `regs_history_enabled=Y` 后仍为：

```text
Last 0 register accesses of 0 total
```

（Android GUI 当前 GPU 空闲，没有访问记录。）

读 vendor 寄存器的其他路径都失败：

```text
/factory/su: uid=0 但 context=shell
setenforce 0 -> Permissive
insmod probeRW.ko -> Operation not permitted
/dev/mem 不存在；mknod /dev/mem -> Operation not permitted
```

因此仍无法从 Android 读 vendor 的 GPU_IRQ/MStar PM 寄存器。已恢复 normal
`base007ns` mainline 镜像，Panfrost/DRM 正常，GL IRQ 计数仍为 0。
目标 active。
