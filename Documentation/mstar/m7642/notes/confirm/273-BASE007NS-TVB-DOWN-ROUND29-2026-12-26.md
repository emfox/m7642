# 273 · TV 再次不可达；single-bit 计划尚未执行

Round 28/29 检查结果均为：

```text
ping 192.168.10.61: 100% packet loss
ADB: No route to host
SSH: No route to host
串口: 0 字节
```

此前 Round 27 的 bit54 quirk（允许掩码修复后首次真正生效）导致 verify 超时、
TV 进入 U-Boot `Power Down`；quirk 和允许掩码已回退，clean 无 cache 镜像已重建。
由于 TV 持续不可达，note 272 中的单 bit 矩阵尚未执行：

- no-cache；
- +bit54；
- +clear nG；
- +clear SH；
- 以及 `IOMMU_NOEXEC` 条件。

TV 需要手动恢复 Android/串口后才能继续。
