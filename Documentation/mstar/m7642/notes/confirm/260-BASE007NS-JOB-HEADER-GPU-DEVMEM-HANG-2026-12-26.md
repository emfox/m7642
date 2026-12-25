# 260 · job header 格式排除；GPU 断电时 devmem 读导致挂死

## job descriptor 格式

在 mainline Panfrost 测试：

```text
job_descriptor_size=0, job_index=1
job_descriptor_size=1, job_index=0
job_descriptor_size=0, job_index=0
```

全部 JS start 后 timeout：

```text
JS_STATUS=0x8 ACTIVE
SHADER_READY=1
JOB_INT_RAWSTAT=0
```

因此不是 32/64 位 header 或 job_index 格式问题。

## 重要安全边界

在 mainline 直接读 GPU `0x1f340034` 时 TV 挂起。原因：job timeout 后 Panfrost
runtime PM 已经把 GPU 断电，读取 GPU 寄存器会挂总线。已 powercycle 恢复。

后续 GPU 命令/cycle counter 测试必须：

- 先通过 `/sys/bus/platform/devices/1f340000.gpu/power/control=on` 或驱动
  pm_runtime 固定 GPU 活动；
- 或先在 vendor Android GPU 活动态建立基线再测；
- 不能在 idle/timeout 后直接 devmem 读 0x1f34xxxx。

当前 TV 已恢复到 Android，full-cap su 保留。
