# 126 · POWER_CHANGED_ALL 清理候选（#121）疑似 job 启动后冻结

在 FCIE 模块解锁 p8/Android 后，TV 通过 `ws.sh verify` 安装了候选
`93f8dd40c72a`（power_on 后清 `GPU_IRQ_POWER_CHANGED_ALL`，镜像 md5
`4339bc47140fb0ee06d975496265639b`）。

现场：

- 安装/启动成功，SSH 曾可用一次；
- 摄像头抓帧（`camera-round66.jpg`，10:56）显示 console 最后输出在
  SSH 公钥认证后的 54.7s 附近，之后 m7642w 停止；
- 串口当时无输出；
- TV ping/SSH 不可用；
- powercycle 后恢复 Android（`sys.boot_completed=1`）。

这与稳定 #72（GPU job ACTIVE 但 TV 持续运行、之前可到 460s）不同，
提示 #121 在 GPU job 实际启动（或 SSH 后 GPU 测试脚本执行）时可能触发了
系统冻结。候选没有成功；但若冻结确实发生在 job 启动时刻，说明清掉
POWER_CHANGED_ALL 已改变 GPU 状态机行为，需要进一步验证。

下一步：

1. 再次安装 #121 但不跑 GPU 测试，仅 SSH 读取寄存器并等待，区分是
   “power_on 清位本身导致冻结” 还是 “job 启动后冻结”；
2. 在 job 启动前/后用串口或摄像头记录 `GPU_INT_RAWSTAT`、GPU_STATUS、
   SHADER_PWRACTIVE；
3. 如果确认是 job 启动后冻结，再对照 vendor `kbase_pm_enable_interrupts`
   的 `GPU_INT_CLEAR/MASK=0x10581` 以及 GPU power state machine 补全
   IRQ/状态处理。

TV 当前 Android；p8 stock；FCIE 模块可 insmod；go2rtc/摄像头可用。
