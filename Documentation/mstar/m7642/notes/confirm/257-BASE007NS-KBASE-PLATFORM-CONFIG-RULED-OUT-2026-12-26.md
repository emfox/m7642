# 257 · kbase platform config/io resources 排除

子代理复核结论：

- r16 `struct kbase_platform_config` 在 `CONFIG_OF=y` 下为空结构；
  没有 quirks/core-mask/js-features/max-jobs 等字段；
- mainline port 是 `CONFIG_OF=y`，`kbase_get_platform_config()` 在模块中
  没有调用点；DT `reg=<0x1f340000 0x4000>` 与 3 个 `GIC_SPI 53` 已替换了
  vendor 的非 OF `io_resources`；
- vendor `kbase_get_platform_config` 仅设置 `io_memory_region`：
  `*mstar_pm_base + 0x340000 .. 0x343fff`，即 GPU 0x1f340000..0x1f343fff；
- vendor PM callbacks、platform funcs 与 mainline 一致；
- vendor `get_num_disabled_cores` 恒返回 0，port 的 shader_present/core_mask
  计算与之等价；
- 因此 platform config 不可能解释 JS0 ACTIVE 不执行，无需 patch。

另外两名子代理（GPU stall 分析、vendor clock/PLL 分析）仍在运行；本轮还确认
MBOOT 中没有可见 GPU PLL 初始化。

TV 当前 Android，full-cap su 保留。
