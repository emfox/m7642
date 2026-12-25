# 223 · 发现并修复 vendor PM 写入是两阶段 RMW

vendor `init_registers`/`power_on` 反汇编显示 PM 寄存器不是单次 RMW：

```text
clear phase: read; v &= ~clear; write
set phase:   read; v |= set; write
```

`mstar_gpu_write` 本身也表现为：

```text
read old; write 0; read; write val
```

即 `rmw(clear=0xffff, set=val)`。

另外：

```text
power_on:
  0x627184 clear x2
  0x206680 clear x2
  0x22110c clear x2
  0x221000 clear x2
  0x2c207c clear x2, set
  0x2c247c clear x2, set
init_registers:
  0x2c1e0c clear x2
  0x2c1e10 clear + set
```

当前 C 原先只做单次 read-modify-write，已改成两阶段实现并补上重复
clear。

结果：GPU reset IRQ 仍失败，GIC pending 仍为 0：

```text
Reset interrupt didn't reach CPU
Late backend initialization failed
```

但这是实质性的源码/二进制行为差异，已修复。

TV 已恢复正常 mainline，Panfrost/DRM 正常。目标 active。
