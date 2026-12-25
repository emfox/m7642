# 94 · base007-ns：关闭 flush reduction 后仍 ACTIVE

候选 `29f560c849bc`：
- 从 #64 回退 bit15 试验；
- 对 MStar 的 job 不再设置 `JS_CONFIG_ENABLE_FLUSH_REDUCTION`，
  也不再写 `JS_FLUSH_ID_NEXT`；
- 其余保持 #62 的移除 dma-ranges/coherent、低 GEM/页表、显式 BO sync。

镜像 md5 `513ee51b7e3f49ee30b455f4698328e9`，通过标准
`ws.sh verify base007ns` 上机为 `#66`。

结果仍：

```text
gpu sched timeout, js=1, config=0x3b00 / 0x3301, status=0x8
GPU_INT raw=0x600 stat=0x0
JOB_INT raw=0x0 stat=0x0 jsstate=0x0 JS_CMD=0x0
pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
job map PA 低 4GB
```

因此 flush reduction / `JS_FLUSH_ID_NEXT` 也不是 job 不启动的原因。
当前 TV 运行 #66，网络 SSH 可达；ESP32 串口 2323 仍超时；
preflight 已 OK。项目记录提交见下一次提交。
