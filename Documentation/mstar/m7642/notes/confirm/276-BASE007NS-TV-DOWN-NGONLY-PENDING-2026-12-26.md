# 276 · TV 连续不可达，nG-only 变体待验证

Round 30/31/32 检查均为：

```text
ping: 100% loss
ADB: No route to host
SSH: No route to host
串口: 0 字节
```

Round 30 曾确认：
- clean no-cache 基线（#234）可启动，job 仍 timeout；
- bit54-only 变体使 verify 超时、TV 不可达；
- bit54-only quirk 已撤销。

当前源码为“只清 nG、不置 bit54”变体，已 build/image：

```text
image md5 841c72db155f2732f73f956b785cf6db
```

未安装到 TV，未 verify。TV 恢复后应先 verify 该 nG-only 镜像；
若仍失败，再构建/验证只清 SH 的变体；bit54 只能最后测且限制到
`IOMMU_NOEXEC`/数据映射。
