# 112 · base007-ns：AEON 电源域 bit 运行态测试无效

在稳定 #72 mainline 上，按 vendor `MDrv_SYS_PD_AEON` 的控制位，运行时写：

```text
0x1f203c4c bit6 (0x40)
```

写前 0，写后 0x40，读回成功。随后立即运行 gpu-test3：

```text
gpu sched timeout, config=0x3b00/0x3300, status=0x8 ACTIVE
GPU_INT raw=0x600
SHADER_PWRACTIVE=0
L2_PWRACTIVE=1
GPU_STATUS=0
```

job 仍 ACTIVE。随后已把 `0x1f203c4c` 清回 0。

结论：AEON 电源域不是缺失的 Mali GPU 上电条件，和 note 111 的
“AEON 是 MStar AEON/co-processor 而非 Mali”一致。当前 TV 仍运行 #72，
p8 stock，摄像头/go2rtc fallback 可用。
