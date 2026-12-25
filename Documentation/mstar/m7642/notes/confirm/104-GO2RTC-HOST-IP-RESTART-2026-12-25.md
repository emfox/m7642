# 104 · 主机 IP 变更后 go2rtc 重启与摄像头 console fallback

## 1. 主机 IP 变化

当前主机网络：

```text
wlp0s20f3  172.21.23.222/22
CCF_WireGuard 192.168.250.3/24
```

旧地址 `192.168.10.100` 已不可达；TV/摄像头的 192.168.10.0 网段
通过 WireGuard 路由可达。摄像头仍是：

```text
192.168.10.59
```

## 2. go2rtc 重启

- 旧 `go2rtc` 进程已停止；
- 以持久后台作业重新启动 `m7642-build/go2rtc/go2rtc`
  （配置 `go2rtc.yaml`，API 监听 `:1984`）；
- 新主机 IP 下 WebRTC 绑定地址为 `172.21.23.222:8555`；
- API 验证：

```text
$ curl http://127.0.0.1:1984/api/streams
{"tv":{"producers":[{"url":"xiaomi://***@192.168.10.59..."}]}}
```

- `camera/get_frame.sh` 默认 base 已从
  `http://192.168.10.100:1984` 改为 `http://127.0.0.1:1984`；
- 抓帧验证成功，当前画面：
  `m7642-build/logs/camera-now.jpg`（1920x1080，能看到 TV 的
  m7642w/console 输出和 SSH 登录日志）。

## 3. 当前 TV

抓屏时 TV 的 SSH/网络仍不可达（`ping 192.168.10.61` down），但
ESP32 UART `192.168.10.66:2323` 为 open，摄像头 console 画面可见。
#86 安装后的 GPU 测试因网络窗口未完成，需等网络恢复或改用串口后继续。

## 4. 结论

新的 console fallback 链路已建立：

```bash
m7642-build/camera/get_frame.sh /tmp/tv-console.jpg
```

后续 UART 抓不到时，可直接抓 TV 屏幕画面做人工/OCR 读取。
