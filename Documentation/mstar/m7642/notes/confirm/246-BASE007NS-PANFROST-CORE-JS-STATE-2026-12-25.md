# 246 · Panfrost 真实 GL job 与 core/JS 状态

## 新内核（#192）真实结果

- null job：`JS prehead` 显示 `sh_ready=1 tiler_ready=1 l2_ready=1`，
  `sh_active=0`，`gpu_status=0x20`，`raw=0x600`；
  `JS pre` pending=0、head_next=0x2000000；
  `JS start` 后 `head_next=0`、`head=0x2000000`、`status=0x8`、
  `cmd_next=0`、`cfg_next=0x7b00`；
  timeout 时 `JOB raw=0`、`JOB_MASK=0`、`JS_CMD=0`、`IRQ=0`。
- 关闭 `panfrost.jm_poll` 后仍相同，排除轮询误清。
- corestate 打印：`0xE00=1, 0xE10=1, 0xE20=0(read), 0xE30=0, 0xE40=0`。

## 真实 Mesa GL

挂载 `/dev/mmcblk0p26` 到 `/mnt/data`，在 Debian rootfs 的 chroot 中运行
headless weston + GL renderer：

```text
EGL vendor: Mesa Project
GL renderer: Mali-G52 r1 (Panfrost)
```

`weston-simple-egl` 提交的 js=1 和 js=0 job 也全部 timeout：
`status=0x8` ACTIVE、`sh_active=0`、`JOB raw=0`、`gpu_status=0x39`。
因此不是手写 null job 格式问题。

## 结论

- GPU core ready 已成立（SHADER_READY/TILER_READY=1）；
- JS command 已被消费，slot 为 ACTIVE；
- 但 shader 不进入 active，job 不完成；
- 当前需要的是 vendor kbase core/JS 状态机（0xE00..0xE40、shaders desired/
  avail/ready/trans、JS config/hardware feature 条件），而不是继续找 GIC route
  或盲写 PM 寄存器；
- 现有 `0xE20=1` 简单写无效，`0xE20` 读回 0 可能是 write-only/状态寄存器。

TV 当前 mainline #192，带 Panfrost job poll/诊断；`/mnt/data` 只读挂载 Debian
rootfs；Android full-cap su 保留。
