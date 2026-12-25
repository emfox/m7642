# 101 · base007-ns：MStar PM power_on 时序组合试验（#80/#82）

## 1. vendor 顺序线索

`mali_kbase` 反汇编显示：

```text
mstar_platform_init -> init_registers
kbase_hwaccess_pm_powerup -> kbase_pm_init_hw
kbase_pm_do_poweron -> mstar_pm_on -> power_on
```

而 mainline `mstar_gpu_clk_enable()` 原先把
`mstar_gpu_init_registers() + mstar_gpu_power_on()` 都放在 GPU soft reset
之前，和 vendor 的“init_registers 早、power_on 在 kbase_pm_init_hw 后”
顺序不同，因此做了两个顺序组合：

### #80：保留早期 power_on，又在 Panfrost soft reset 后补一次 late power_on

- 内核提交 `e1fe50895f7d`；
- 镜像 md5 `681de4449dd843dd8387a5538462201d`；
- 启动后先能 SSH，随后 TV 失联；powercycle 回 Android。

### #82：移除早期 power_on，只保留 soft reset 后的唯一一次 power_on

- 内核提交 `cb63b27eaeca`；
- 镜像 md5 `4a45059006a34060fab5cb0fc2e8b5a6`；
- 同样启动后能 SSH，随后 TV 失联；powercycle 回 Android。

结论：**在当前 mainline/Panfrost 流程中，把 MStar PM `power_on` 放到
Panfrost GPU soft reset 之后会让系统失去稳定性**，无论是重复调用还是
唯一调用。不能直接照搬 vendor `mstar_pm_on` 的调用位置；放大镜方向应是
`kbase_pm_update_state` 的完整状态机和 `kbase_pm_init_hw` 的配置顺序，
而不是只移动 `mstar_gpu_power_on`。

## 2. 与 #76/#78 的合并结论

- 稳定基线：保留 override1/key，早期 power_on，且不启用其余末知状态；
  #72/#74 能稳定运行但 GPU job ACTIVE；
- 去掉 override1（#76/#78）或把 power_on 移到 reset 后（#80/#82）都会
  导致 TV 在启动后失联；
- 因此这些“看似匹配 Android 活动态”的改动都没有解决时序互锁，反而
  破坏系统稳定。

## 3. 当前现场

TV 已通过一次冷 powercycle 恢复到 Android（`sys.boot_completed=1`）；
p8 保持 stock；p26 是 #82；preflight 之前在 base007 mainline/Android 状态
均为 OK。当前内核分支在 #82，下一步应回退到稳定 #72/#74 作为实验底，
继续反汇编 `kbase_pm_update_state`/`kbase_pm_init_hw`。
