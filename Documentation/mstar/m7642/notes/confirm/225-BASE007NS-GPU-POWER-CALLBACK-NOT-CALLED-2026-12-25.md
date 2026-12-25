# 225 · kbase reset 前未调用 mstar_pm_on；手动预上电仍无 IRQ

在 module `mstar_pm_on` 加 `pr_info` 后：

```text
mstar_pm_on called 没有出现
mali 1f340000.gpu: GPU identified ... status 0
Reset interrupt didn't reach CPU
```

说明 kbase 的 reset 路径之前没有调用 platform `power_on` 回调。

又在 `mstar_platform_init` 里手动补：

```text
mstar_gpu_pm_init();
mstar_gpu_pm_power_on();
pr_info("mstar pre-power done");
```

此时：

```text
mstar pre-power done
GPU identified ... status 0
Reset interrupt didn't reach CPU
```

手动预上电也没有改变 reset IRQ 失败。

结论：

- 不是“power_on 回调完全没执行导致 IRQ 不出现”；
- 即使手动执行 vendor power_on，GPU reset IRQ 仍未产生；
- 还需查 GPU 内部状态/IRQ 输出，而不是 power 回调是否调用。

临时 print 和预上电已撤销，TV 已恢复正常 mainline。目标 active。
