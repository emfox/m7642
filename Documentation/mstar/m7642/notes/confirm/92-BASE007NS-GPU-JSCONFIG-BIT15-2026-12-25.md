# 92 · base007-ns：JS_CONFIG bit15（DISABLE_DESCRIPTOR_WR_BK）候选失败

针对 vendor `kbase_job_hw_submit` 中可能存在的
`JS_CONFIG_DISABLE_DESCRIPTOR_WR_BK` 条件，追加候选 `34b6945d85cd`：

- 当 `GPU_QUIRK_MSTAR_MEMATTR` 时给 `JS_CONFIG` 加 bit15；
- 其余保持 #62 的移除 dma-ranges/coherent、显式 BO DMA sync 配置。

镜像 md5 `5236c1e4f3a2fd47067b95d45ef40c95`，通过 `ws.sh verify`
上机为 `#64`。GPU 测试：

```text
gpu sched timeout, js=1, config=0xf300 / 0xfb01, status=0x8
GPU_INT raw=0x600 stat=0x0
JOB_INT raw=0x0 stat=0x0 jsstate=0x0 JS_CMD=0x0
pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
job map PA 低 4GB
```

bit15 不是启动条件。当前 TV 运行 mainline #64，网络 SSH 可达；
ESP32 串口入口 `192.168.10.66:2323` 仍为 closed（ESP32 自身可 ping）。
preflight 在 base007 mainline 下为 OK。
