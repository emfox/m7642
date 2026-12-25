# 143 · #142 late power_on + override1 串口复测：仍 ACTIVE，无冻结

镜像 md5 `4fbbd8bd8b967c33fc332ed0690e8d57`，内核
`8a42386876bd`（late power_on、保留 override1、HDMI built-in initcall）。
本轮通过 `ws.sh verify` 安装并同时抓串口，GPU 测试命令返回 0，未再出现
“测试命令 255/失联”。

串口证据：

```text
[   33.0] watchdog disarmed (ssh is reachable)
[   50.0] panfrost: gpu sched timeout, js=1, status=0x8
[   50.0] gpu dbg: JOB_MASK=0x70007 GPU_INT raw=0x600 ...
         JOB raw=0x0 stat=0x0 jsstate=0x0 JS_CMD=0x0
         pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
... 连续多个 job timeout ...
[    0.731] mstar_hdmi_snapshot: 3072 HDMI RX regs restored
```

结论：

- #142 的 GPU job 仍为 `0x8 ACTIVE`，`SHADER_PWRACTIVE=0`；
- TV 没有 panic/冻结；此前 #142 的失联是网络/SSH 路径问题；
- late PM power_on + override1 不能启动 GPU job；
- HDMI built-in snapshot initcall 在同一镜像中仍正确执行。

当前 TV mainline #?（本次候选），p8 stock；串口/摄像头可用。
