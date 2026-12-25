# 155 · 运行时写 SHADER_PWRON 实验失联，停止此类试验

在 #93 mainline 上通过 `ws.sh verify` 上电，SSH 握手成功，但执行最小命令：

```text
busybox devmem 0x1f340180 32 1
```

期间无命令输出并再次失联。无法区分：

- 网络/SSH 路径再次中断；
- 或运行时写 `SHADER_PWRON_LO` 触发了电源状态机/硬件异常。

但 `SHADER_PWRON` 属于 power-on 时序寄存器，不在运行时随意重写；
因此停止通过 SSH 运行时写 GPU power 寄存器做试验，后续若要测试只能：
1. 在 kernel 的 power_on 序列内控制并记录；
2. 用串口/摄像头作为主观察通道；
3. 不把 read-modify/write 的 power 寄存器写到运行中的 GPU。

已 powercycle 回 Android；TV Android，p8 stock；目标 active。
