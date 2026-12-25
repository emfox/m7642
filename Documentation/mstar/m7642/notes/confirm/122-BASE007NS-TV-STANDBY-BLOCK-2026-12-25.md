# 122 · GPU POWER_CHANGED_ALL 候选仍待测；TV 处于不可达/standby

`93f8dd40c72a`（power_on 后清 GPU_INT_CLEAR=GPU_IRQ_POWER_CHANGED_ALL）候选
镜像已构建，md5 `4339bc47140fb0ee06d975496265639b`，但仍未上机。

本轮现场：

- TV ping 不通；
- SSH 路径 no route/timeout；
- UART 无输出，仅发送一个普通 `echo` 探测是否 console 有 shell，也无可读输出；
- 摄像头此前在 10:37 看到过 TV console 和来自 192.168.250.3 的 SSH auth，
  随后 TV 再次不可达；
- 单次 `tvpower.sh on` 尝试唤醒后仍 ping 不通；
- 不再重复按键/重启。

因此当前无法验证 candidate；TV 状态更像 standby/网络失联而不是内核可操作。
p8 为 stock；go2rtc/摄像头本身仍在线。vendor `kbase_pm_enable_interrupts`
清/掩码 `0x10581` 的证据保留在 note 121。
