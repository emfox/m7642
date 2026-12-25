# 118 · TV 冷启动后约 30 秒失去网络/console（阻塞运行态测试）

本轮尝试在 stable #72 上做 GPU `POWER_CHANGED_ALL` raw bit10 清除测试：

- 冷 powercycle 后 SSH 在约 20 秒内可用；
- 但在同一个连接里执行 `GPU_INT_CLEAR=0x400` + GPU 测试时 SSH 超时；
- 之后 TV ping 不通，SSH connection timed out；
- 摄像头抓帧（`logs/camera-round58.jpg`，10:33:25）显示 TV 屏幕仍在
  m7642w/SSH console，最后日志约到启动 31 秒左右，之后无新输出；
- 串口无输出，IR `tvpower on` 也未能恢复网络。

此前 #72 曾能持续运行数分钟并完成 GPU 测试；当前现象不是先前那种
“candidate 启动即冻结”，而更像启动后半分钟失去网络/console。可能是
TV/PM 或网络状态问题，但在缺少串口/网络的情况下无法区分；不继续重复
powercycle。

因此 note 117 的 `GPU_INT_CLEAR` bit10 假设仍未获得实测结果。p8 为 stock，
TV 当前不可达；go2rtc 与摄像头本身仍在线。
