# 109 · base007-ns：bootcmd 正常路径下 DSP2 mailbox 仍为 0

为验证“MAD DSP2 是否只在 normal/bootcmd 路径由 bootloader 初始化”，
按 RULES 的 boot 槽路线做了测试：

- `mk-bootslot.py` 生成的 #72 bootslot 镜像
  md5 `f5d9badb7c401659c94b8f3fc49befce`；
- 从 Android 将镜像写入 `/dev/block/by-name/boot`（by-name，非整盘），
  回读精确长度 md5 一致；
- cold boot 走 normal/bootcmd 路径，SSH 确认内核 #72；
- 读取 note 61 的 DSP2 mailbox：

```text
0x1f225520 = 0
0x1f225580 = 0
0x1f225a60 = 0
0x1f225b04 = 0
0x1f225b08 = 0
```

与之前 recoverycmd 路径一样全为 0。

因此：**MAD DSP2 不是由正常 boot 路径预置的**；声音线仍需厂方内核/
用户态（MiTV audioInit 等）或 DSP2 固件/启动链，当前 mainline 无法靠
切换 boot 路径拿到 DSP2 base/size。

测试完成后已把 stock p8 写回，回读 md5
`6272b10dcaf5e9efa40491d87f2c1289`。当前 TV 停在 mainline #72，
摄像头/go2rtc 仍可用；声音线暂未进入可实现的最小路径。
