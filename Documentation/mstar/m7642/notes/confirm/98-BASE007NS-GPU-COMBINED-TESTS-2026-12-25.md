# 98 · base007-ns：按“组合条件”重做验证

针对“单条件各自失败、但多个条件可能互相依赖”的提醒，本轮做了两组
组合实验。

## 1. 运行态组合：一次性写全部 Android PM/clock 差异

在 #72 mainline 上一个 shell 中写入：

```text
0x1f221030, 0x1f221130/134, 0x1f2211b0..1cc,
0x1f2211dc/e0=0xffff, 0x1f2c2070, 0x1f2c2444..2470
```

读回显示大多数并没有保持 Android 值（如 0x1f221030 仍为 0；
0x1f221130 变成 D4FC；0x1f2c2444 变成 0），说明这些多数是
状态/受保护寄存器，不是简单可写组合。随后提交 GPU job 仍 ACTIVE、
SHADER_PWRACTIVE=0。

## 2. 源级组合 #74：START_MMU + MIU1 0xFFFF + 其它全部

在 #72 基础上只增加 MStar `JS_CONFIG_START_MMU`（保留 MIU1
0xFFFF、低 GEM/页表、无 dma-ranges/coherent、BO sync、每次 enable
重跑 init、power-on 前 key/override、Android GPU_INT_MASK）：

```text
kernel 0e6550d08e78d? -> 实际 e6550d08e78d
image md5 df580b22f8e33985f0d4bc5581c8e629
```

上机为 `#74`，config 读回 `0x3700 / 0x3301`，仍：

```text
job status=0x8 ACTIVE
JOB_INT raw=0 stat=0
GPU_INT raw=0x600
pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
```

因此“START_MMU + MIU1 0xFFFF + 全部已有修复”的组合也不启动。

## 3. 结论与下一步

简单把所有已知 Android 可读的差异同时打开仍不启动，说明还存在
尚未观测到的 MStar 侧条件，或者某些配置只在特定时序才生效。
下一步应做完整的 Android/mainline GPU 寄存器窗口 diff（0x0..0x3000
分段 dump），而不是只挑已知几个寄存器。

当前 TV 运行 #74 mainline，SSH 可达；ESP32 串口和 preflight 状态
需下一次现场再确认。
