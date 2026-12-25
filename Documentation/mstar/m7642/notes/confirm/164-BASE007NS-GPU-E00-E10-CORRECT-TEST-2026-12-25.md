# 164 · 0xE00/0xE10 正确写入后仍 SHADER_PWRACTIVE=0

上一轮 #103 的 `JOB_POWER_FAULT` 是因为源码还残留 #100 的“跳过 Panfrost
PWRON”，不能归因于 0xE00/0xE10。已先恢复 Panfrost PWRON 写，再做正确对照：

```c
/* MStar power_on 完成 PWRON/READY 后 */
gpu_write(pfdev, 0xE00, 0x1);
gpu_write(pfdev, 0xE10, 0x1);
```

内核提交 `780be2a0e562`，镜像 md5
`13b0e40df6221a766f8aac0a7cab9c50`。上机后读回：

```text
0x1f340e00 = 1
0x1f340e10 = 1
0x1f340e20 = 0
0x1f340e40 = 0
```

与 Android 实测的：

```text
0x1f340e00 = 1
0x1f340e10 = 1
0x1f340e20 = 0
0x1f340e40 = 0
```

一致。但 GPU 测试仍是：

```text
gpu sched timeout, status=0x8
gpu dbg: GPU_INT raw=0x200 stat=0
         JOB raw=0 stat=0 jsstate=0 JS_CMD=0
         pwr sh=0/0 tr=0/0 l2=1/0
```

结论：

- 0xE00/0xE10 的 core-power 状态已成功写入且与 Android 一致；
- 这组寄存器不是 shader 未 active 的根源；
- #103 的 JOB_POWER_FAULT 是恢复 PWRON 前的前一版残留，不能作为结论。

TV 当前 mainline 候选，p8 stock；目标 active。
