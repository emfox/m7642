# 185 · vendor kbase_job_hw_submit 源码确认 JS_HEAD 也是 GPU VA

从 r18p0 Bifrost 源码读出 `kbase_job_hw_submit`：

```c
u64 const jc_head = select_job_chain(katom);
...
kbase_reg_write(kbdev, JOB_SLOT_REG(js, JS_HEAD_NEXT_LO), jc_head & 0xFFFFFFFF);
kbase_reg_write(kbdev, JOB_SLOT_REG(js, JS_HEAD_NEXT_HI), jc_head >> 32);
affinity = kbase_job_write_affinity(...);
cfg = kctx->as_nr;
...

```

即 vendor 也是直接把 `select_job_chain(katom)`（GPU VA/job chain）
写进 `JS_HEAD_NEXT`，没有 PA/MIU 转换。Panfrost 的 `job->jc` 写入方式
与 vendor 一致。

因此：

- job active 不是 JS_HEAD 写成 VA 而不是 PA 的问题；
- vendor 的 JS_CONFIG/affinity/head 写入与 Panfrost 同构；
- 仍未解决的是完整 `kbase_pm_update_state` 状态机与 MStar 现场的结合。

本轮没有做寄存器单点写入。TV mainline，p8 stock；目标 active。
