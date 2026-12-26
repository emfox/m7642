# 289 · HDMI snapshot 初始态回放导致 TV 失联；恢复与安全边界

## 1. 实验

在 mainline #280 上：

1. 用既有 `logs/hdmi_restore` 恢复 Android `0x1f2e7000` 3KB 快照：
   ```text
   before: 00000000 00000000 00000000 00000000
   after:  00000000 00000000 00000100 00000000
   diff=20
   ```
   `0x1f2e7008` 恢复为 `0x100`；`0x7000/7004` 仍为 0。
2. 运行 snapshot 初始态写序列 `hdmi_init_replay_snap`：
   ```text
   before 7000=0000 7004=0000 7008=0100 7208=0000 720c=0000 7324=e505 73a0=8400
   after  7000=0000 7004=0000 7008=0100 7208=0000 720c=0000 7324=e505 73a0=8400
   writes=1122 delay_positions=12
   ```
   回放程序本身返回。
3. 随后读取 `hdmi_dump` 时命令超时，TV ping 与 SSH 均不可达（`No route to host`）。

## 2. 恢复

- 执行硬件 `tools/host/powercycle`，等待后 TV 恢复为 Android（ADB
  `192.168.10.61:5555` 在线）。
- 再通过 Android full-cap su：
  ```text
  su -p -c "sync; reboot recovery"
  ```
  回到 mainline #280，SSH 可用。
- 回查 `Linux version 7.4.0+ #280`。

## 3. 结论与边界

- **零初始态 `Hal_HDMI_init` 回放**：先前没有导致失联，31/32 个被写寄存器与模拟
  一致，仍然是最小 bring-up 的有效结果；
- **恢复 Android snapshot 后再执行 snapshot 序列**：导致 TV 失联；具体是
  `hdmi_restore` 写入状态寄存器、`0x1f2e7008` 初始化、PHY 序列还是其它电源/
  HDMI 状态副作用，尚未定位；
- 在定位清楚前，不再直接执行“全量 snapshot 恢复 + 全量 HDMI PHY 写回”；
- 禁止把 snapshot 恢复后的值当作 mainline 安全初态；后续应：
  1. 只在可恢复的测试循环中做**小批量、可回滚**的写；
  2. 先排查 `0x1f2e7000/4/8`、`0x1f2e76xx`、`0x1f2e7axx` 的只读/状态/电源
     语义；
  3. 逐步定位哪个寄存器写导致 TV 失联（记录写前/写后并保留硬件 powercycle）；
  4. 不把本次 hang 当作 HDMI 成功或普通寄存器验证结果。

当前 TV：Android 恢复后已回到 mainline #280；Android full-cap su 保留。
