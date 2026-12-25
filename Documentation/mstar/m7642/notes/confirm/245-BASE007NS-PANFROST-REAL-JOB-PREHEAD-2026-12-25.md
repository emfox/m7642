# 245 · Panfrost 新内核真实 job 状态与 corestack 试验

## 关键过程

此前多次只运行 `ws.sh build`，没有运行 `ws.sh image`，因此 `ws.sh verify`
一直启动旧的 `out/m7642-base007ns.img`（`/proc/version` 仍是 #174 17:25）。
后来先 `ws.sh image base007ns` 再 verify，TV 才运行新内核（#192 21:42:21）。

## 新内核上 null job

诊断打印：

```text
JS prehead: sh_ready=0x1 tiler_ready=0x1 l2_ready=0x1
            sh_active=0 tiler_active=0 status=0x0
            cmd_next=0 gpu_status=0x20 raw=0x600
JS pre: js=0 pending=0 head_next=0x2000000 cmd_next=0
        job_raw=0 js_state=0
JS start: js=0 head_next=0 status=0x8 cmd=0 cmd_next=0
          cfg_next=0x7b00 job_raw=0 js_state=0
          gpu_status=0x39 sh_ready=1 sh_active=0
```

结论：

- `SHADER_READY=1`、`TILER_READY=1`，core 电源 ready；
- `JS_COMMAND_NEXT` 写后读回 0，job 已被 slot 消费；
- `JS_STATUS=0x8` ACTIVE，`JS_HEAD=0x2000000`，`HEAD_NEXT=0`；
- 但 `SHADER_PWRACTIVE=0`，`JOB_INT_RAWSTAT=0`，job 不完成；
- 关闭 `jm_poll`（`panfrost.jm_poll=0`）结果相同，排除轮询误清；
- `/proc/interrupts` IRQ 85 仍为 0。

所以不是 job 提交代码没执行，而是 **GPU 接收 job 后没有推进执行**。

## 真实 Mesa GL

通过只读挂载 `/dev/mmcblk0p26` 到 `/mnt/data`，在 Debian rootfs
`/mnt/data/debian-west` 的 chroot 中启动 weston（headless + GL renderer）：

```text
EGL vendor: Mesa Project
GL renderer: Mali-G52 r1 (Panfrost)
```

运行 `weston-simple-egl` 同样超时；dmesg 显示 js=1 和 js=0 的 job
都 `status=0x8`、`sh_active=0`、`JOB raw=0`、`gpu_status=0x39`。
因此不是我们手写 null job 的格式问题。

## 已排除

- `jm_poll` 误清：关掉轮询仍不完成；
- null job 描述符非法：真实 Mesa GL job 同样失败；
- JS_CONFIG_START_MMU/chain/flush 位：Android 即 0x7b00；
- Android PM 状态复制、GPU_PWR_KEY/OVERRIDE1：无改善；
- 简单 `0xE20=1` corestack 写：无改善；
- GIC enable/level/target：正常且 IRQ 计数 0；
- MStar 层级 intc/GIC route：不是当前第一缺口。

## 下一步

优先比较 vendor kbase 的 core/JS 状态机与 Panfrost：

1. 读 vendor `0x1F340E00..E44` 的活动状态（必须在 GPU active 时）；
2. 确认 `0xE30` 是否需要清零、`0xE20` 是否需要 64-bit/RMW/状态值；
3. 对照 vendor `kbase_pm_update_state` 的 shader state（desired/avail/ready/trans）
   与 `kbase_job_hw_submit`；
4. 暂不再盲写 PM/PWR 常量；先在 Panfrost driver 内打印这些状态。

TV 当前 normal mainline（#192，带 Panfrost job poll/诊断），Debian data 分区
只读挂载在 /mnt/data，Android full-cap su 保留。
