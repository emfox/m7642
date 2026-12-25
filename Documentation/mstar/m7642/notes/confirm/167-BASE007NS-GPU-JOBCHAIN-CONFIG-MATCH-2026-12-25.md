# 167 · 强制 JOB_CHAIN_FLAG 后 JS_CONFIG 与 Android 完全一致，job 仍 ACTIVE

Android job `JS_CONFIG=0x7b00`，mainline 在恢复 FLUSH_REDUCTION 后为
`0x7300`，差 `0x800` = `JS_CONFIG_JOB_CHAIN_FLAG`。

候选在 MStar 上强制：

```c
return JS_CONFIG_JOB_CHAIN_FLAG;
```

- 内核提交 `b11b53487ede`；
- 镜像 md5 `9962677bc6d6a0499830f90cf3ed6f40`。

上机结果：

```text
gpu sched timeout, config=0x7b00 / 0x7b01
status=0x8 ACTIVE
GPU_INT raw=0x200 stat=0
JOB raw=0 stat=0 jsstate=0 JS_CMD=0
pwr sh=0/0 tr=0/0 l2=1/0
```

即：

- `JS_CONFIG` 已与 Android 的 `0x7b00` 完全一致（部分 job 为 `0x7b01`）；
- job 仍 ACTIVE，shader 仍 0；
- `JS_CONFIG` 的 flush/chain/priority 配置位不是根因；
- 下一步应比较 job descriptor 内容/AS/MMU/head-tail 路径或 shader power，而不再调
  `JS_CONFIG`。

TV mainline，p8 stock；目标 active。
