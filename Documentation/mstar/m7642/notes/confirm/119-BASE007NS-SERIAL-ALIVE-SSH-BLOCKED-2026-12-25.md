# 119 · TV 串口证明仍活着；SSH/TCP 路径阻塞 GPU 测试

本轮串口冷启动抓取（`serial-round59-boot-103408.bin`）：

- TV 在约 32s 配置 eth0/默认路由，sshd 在 33s 监听；
- 约 50s 仍有 m7642w/EMAC 连续输出；
- 没有 panic、watchdog 复位或重启；
- 摄像头也能看到 console。

因此之前“TV 启动后半分钟失联/冻结”的判断不准确：TV 本身仍在运行，问题在
主机到 TV 的 TCP/SSH 路径或 Dropbear 状态；本轮 ping 通但 SSH 多次
connection timed out，重试 8 次仍失败。无法远程执行 GPU_INT_CLEAR 测试。

本轮仍未完成 note 117 的 raw bit10 清除测试；TV 当前 mainline #72、p8 stock，
串口和摄像头仍可用于观察，但 SSH 连接不可用。
