# 247 · Panfrost corestate/JS 状态实测

在当前 #192 内核上：

```text
JS prehead: sh_ready=1 tiler_ready=1 l2_ready=1
            sh_active=0 tiler_active=0
            status=0x0 cmd_next=0 gpu_status=0x20 raw=0x600
            corestate=0x1/0x1/0x0/0x0/0x0
JS start:   head_next=0 head=0x2000000 status=0x8
            cmd_next=0 cfg_next=0x7b00
            sh_ready=1 sh_active=0
```

corestate 对应 `0xE00/0xE10/0xE20/0xE30/0xE40`：

- 0xE00=1，0xE10=1（core present/ready）；
- 0xE20 写 1 后读回 0（可能是 write-only 的 PWRON 或状态位）；
- 0xE30=0，0xE40=0。

## 结论

- SHADER_READY/TILER_READY 已为 1，不是“PWRON 没写”；
- JS_COMMAND_NEXT 写 START 后被消费，head_next 从 0x2000000 变为 0；
- JS_STATUS=0x8 ACTIVE，但 SHADER_PWRACTIVE=0、JOB_INT_RAWSTAT=0；
- 真实 Mesa GL job（weston-simple-egl）同样 timeout；
- 关闭 jm_poll、IRQ 计数 0，排除轮询/Mesa job 格式问题；
- 当前缺口是 vendor kbase core/JS 状态机和 JS 配置条件，不是简单 PM/PWR 常量。

TV #192 normal mainline，/mnt/data 只读挂载 Debian rootfs，Android full-cap su 保留。
