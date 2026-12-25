# 120 · TV 侧 SSH 已认证，主机侧 TCP/SSH 路径仍失败

串口抓取（`serial-round59-boot-103408.bin`）证明 TV 在启动 50s 后仍运行；
摄像头抓帧（`camera-round60.jpg` / `camera-round60b.jpg`，10:37）显示 TV
console 持续出现：

```text
sshd: Child connection from 192.168.250.3:...
sshd: Pubkey auth succeeded for 'root' ...
```

即 TV 侧的 sshd 实际收到来自主机的 TCP 连接并完成公钥认证；但主机侧
`ssh` 仍报 `Connection timed out` 或 `No route to host`，ping 有时通、
有时不通。`ip route get 192.168.10.61` 显示：

```text
192.168.10.61 dev CCF_WireGuard src 192.168.250.3
192.168.0.0/17 dev CCF_WireGuard
```

摄像头 `192.168.10.59` 始终可达，go2rtc 正常。问题更可能是 host 到 TV
的 WireGuard/TCP 回程路径或 TV 网络接口在约 30–60s 后变得不稳定，而不
是 TV 内核挂死。

因此无法稳定通过 SSH 执行 `GPU_INT_CLEAR=0x400` 测试；本轮没有新的
GPU/audio 代码结果。TV 仍为 mainline #72，p8 stock；串口/摄像头可观察，
go2rtc 可用。
