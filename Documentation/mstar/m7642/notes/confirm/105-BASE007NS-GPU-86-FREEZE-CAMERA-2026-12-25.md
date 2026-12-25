# 105 · base007-ns：#86 coherency NONE + override1=0 的延迟挂死（摄像头确认）

## 1. go2rtc / 摄像头恢复

主机 IP 变更后，go2rtc 已用持久后台作业重启：

```text
API: http://127.0.0.1:1984
主机新 IP: 172.21.23.222
摄像头: 192.168.10.59
```

`camera/get_frame.sh` 已改为使用本机 `127.0.0.1:1984`。摄像头可以作为
UART 之外的 console 读取手段。

## 2. #86 复测

#86 = coherency NONE（quirk/power-on 后）+ GPU_PWR_OVERRIDE1=0。

之前因为主机网络 IP 变化，启动后 SSH 窗口短，曾误以为只是“失联”；
这次用摄像头持续观察：

- TV 启动后能进入 mainline 并出现 SSH 登录；
- 屏幕停在约 09:47:28 的 console/SSH 日志；
- 之后串口无新 m7642w 输出，TV ping 不再响应；
- 摄像头当前帧仍是同一静止画面。

因此 #86 确实会在启动/SSH 后延迟冻结，不是单纯网络时间窗口。
相反 #88（coherency NONE 提前 + 保留 override1）能持续运行，但 GPU job
仍然 ACTIVE。

## 3. 结论

- 单独写 coherency NONE 可以稳定运行（#88），但 job 不执行；
- 再把 override1 改成 Android 的 0 会导致 #86 挂死；
- 这说明 overrides/coherency 与 vendor CM/PM 时序确实存在耦合，不能直接
  照抄 Android 活动态值；
- 已通过 cold powercycle 恢复到 Android（`sys.boot_completed=1`），
  p8 保持 stock，p26 当前 #86。

下一步继续围绕 `kbase_pm_update_state` / `kbase_pm_init_hw` 和
`mstar_pm_on/off/resume` 的状态转换，避免直接写活动态数值。
