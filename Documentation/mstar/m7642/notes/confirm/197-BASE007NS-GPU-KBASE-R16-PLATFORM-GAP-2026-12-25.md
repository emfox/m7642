# 197 · r16 kbase 7.4 构建成功后的平台/用户态缺口

`mali_kbase.ko` 已能构建，但使用的是 vexpress 平台，MStar 平台尚未实现。
r16 kbase 的平台接口由：

```text
kbase_platform_config / kbase_get_platform_config()
kbase_pm_callback_conf（power_on/off/resume/suspend）
```

控制。devicetree 平台通过 `platform/devicetree/mali_kbase_config_devicetree.c`
和 `mali_kbase_config_platform.h` 提供配置；MStar 需要新增 `platform/mstar`
并实现：

```text
mstar_pm_on  -> vendor kbase_pm_clock_on 的 callback_power_on
mstar_pm_off -> callback_power_off
mstar_pm_resume -> callback_power_resume
mstar_pm_suspend -> callback_power_suspend
```

这些在在板二进制中的实现已反汇编；mainline 侧已有
`drivers/clk/mstar/clk-m7642-gpu.c` 的 MStar PM 序列，可作为 MStar platform
函数的来源。

此外还需：

- r16 of_match_table 增加 mainline Bifrost compatible（或 DT 匹配）；
- 用 maple tree 重写 `kbase_get_unmapped_area`；
- 原生化 shrinker；
- Mali DDK 用户态接口（Panfrost/Mesa 走 Panfrost ioctl，不走 kbase ioctl）。

当前 `.ko` 仅用于证明 7.4 API 移植和链接可行，未加载、未上机、未改
mainline 镜像。TV mainline，p8 stock；目标 active。
