# 95 · base007-ns：去 flush bits 与 MIU1 0xFFFF 候选结果

## #68：清空所有 JS_CONFIG flush bits

候选 `3a71c663b9b4`，镜像 md5
`90b135fa55b7737e33a0940e5a36b8e7`，上机 #68。

在 MStar job 上清除：

```text
JS_CONFIG_START_FLUSH_CLEAN_INVALIDATE
JS_CONFIG_END_FLUSH_CLEAN_INVALIDATE
JS_CONFIG_ENABLE_FLUSH_REDUCTION
```

读回 config 为 0x0 / 0x800（仅 AS 位和 job chain 位），仍然：

```text
job status=0x8 ACTIVE
JOB_INT raw=0
GPU_INT raw=0x600
pwr sh=0x0 l2=0x1 tiler=0x0
```

因此 flush bits 不是根因。

## #72：MIU1 remap 寄存器写 Android 的 0xFFFF

回退 #68，只把 `mstar_gpu_init_registers()` 中：

```text
0x2211dc = MIU1_BUS_BASE >> 20   (0x0A00)
0x2211e0 = MIU1_BUS_BASE >> 20   (0x0A00)
```

改为：

```text
0x2211dc = 0xFFFF
0x2211e0 = 0xFFFF   (保留 nibble 逻辑)
```

内核提交 `e596bef1ef91` + revert `7d370976eec2`（取消 #68），
镜像 md5 `65fead5642c3a3f4caf18c4940ee68f1`，上机 #72。

结果仍：

```text
gpu sched timeout, js=1, config=0x3300 / 0x3b00, status=0x8
JOB_INT_RAWSTAT=0
GPU_INT raw=0x600
SHADER_PWRACTIVE=0, L2_PWRACTIVE=1
job map PA 低 4GB
```

MIU1 remap 值 0xFFFF 也不是启动条件；且必须注意它是 init 时
写下去的值，之前只做运行时写不能替代此试验（本试验已做源级设置）。

## 当前状态

TV 当前运行 mainline #72（08:41:58），preflight 在 base007 mainline
下为 OK；ESP32 串口入口在上一轮曾恢复并成功抓到 42 KB #68 启动日志，
之后状态需再确认。当前没有新的可验证修复。
