# 188 · r16p0 源码确认 Panfrost 与 vendor shader state machine 的结构缺口

r16p0 `kbase_pm_shaders_update_state()` 使用：

```text
backend->shaders_desired
backend->shaders_avail
backend->shaders_state
shaders_ready / shaders_trans
```

状态推进：

```text
OFF_CORESTACK_OFF
  -> 若 shaders_desired 且 L2 ON:
       只有 corestack_driver_control 时先 STACK PWRON
       状态 = OFF_CORESTACK_PEND_ON

OFF_CORESTACK_PEND_ON
  -> STACK ready 后:
       kbase_pm_invoke(SHADER, shaders_avail, ACTION_PWRON)
       状态 = PEND_ON_CORESTACK_ON

PEND_ON_CORESTACK_ON
  -> shaders_ready == shaders_avail 后:
       状态 = ON_CORESTACK_ON
```

因此 vendor 并不是在 probe 时直接写一次 `SHADER_PWRON`，而是由完整状态机的
`shaders_desired`/`shaders_avail` 驱动，且 PWRON 发生在
`OFF_CORESTACK_PEND_ON` 状态。

Panfrost 的 `panfrost_gpu_power_on()` 只在 probe/driver power 时写 PWRON，
没有这些状态字段；在 job 时重放 power_on 也没有恢复完整状态机。这是结构与
流程上的缺口，不是单个寄存器地址错误。

下一步应在 mainline 引入对应状态字段并实现：

```text
kbase_pm_update_state
  -> L2 state
  -> shader state (desired/avail/ready/trans)
```

不能再用单点 PWRON/JS 寄存器值代替。

TV mainline，p8 stock；目标 active。
