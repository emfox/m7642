# 113 · base007-ns：bootcmd 正常路径下 HDMI RX 与 DSP2 mailbox 仍为 0

mboot 字符串里有完整 HDMI RX 实现（`MDrv_HDMI_init`、`Hal_HDMI_init`、
`mdrv_hdmi.c`），因此验证它是否只在正常 bootcmd 路径初始化 HDMI RX：

- 用 #72 bootslot 镜像 `f5d9badb7c401659c94b8f3fc49befce` 写入 p8，
  回读精确长度 md5 一致；
- 清 BCB，冷启动走 normal/bootcmd 路径，SSH 确认 #72；
- 读 HDMI RX 和 DSP2：

```text
0x1f2e7000 = 0
0x1f2e7004 = 0
0x1f2e7008 = 0
0x1f2e700c = 0
0x1f2e7208 = 0xffff
0x1f225520 = 0
0x1f225580 = 0
0x1f225b08 = 0
```

和 recoverycmd 路径相同，仍未初始化。

结论：mboot 的 HDMI 字符串/函数并没有在这条 bootcmd 路径实际执行初始化，
HDMI RX 与 DSP2 都不能靠 normal boot 路径解决。测试后已把 stock p8 写回
并清除 BCB；TV 当前仍停在 mainline #72（p8 已恢复 stock，p26 为 #72）。
摄像头/go2rtc console fallback 仍可用。
