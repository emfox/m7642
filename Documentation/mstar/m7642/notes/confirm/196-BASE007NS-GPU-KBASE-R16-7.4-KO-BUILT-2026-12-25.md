# 196 · r16p0 kbase 7.4 移植：mali_kbase.ko 构建成功

继续处理 modpost：

```text
MODULE_IMPORT_NS("DMA_BUF")
add_mm_counter -> percpu_counter_add（避开未导出的 mm_trace_rss_stat）
vexpress 平台补 meson_gpu_data_invalid_count / meson_gpu_fault 定义
```

最终：

```text
CC [M]  mali_kbase.mod.o
CC [M]  .module-common.o
LD [M]  mali_kbase.ko
```

即 r16p0 kbase 在 Linux 7.4 上，经过一轮 API 兼容后，已经能成功构建出
`mali_kbase.ko`（当前使用 vexpress 平台，且 mmap 为编译用 stub）。

但这还不是可运行方案：

- 当前平台是 vexpress，不是 MStar；需要补 `mstar_pm_on/off/resume` 等
  platform hooks；
- r16 的 of_match_table 不含 mainline Bifrost DT compatible，需要补；
- `thirdparty/mali_kbase_mmap.c` 仍为编译 stub，需重写 maple tree 版本；
- shrinker 仍是 stub；
- 要真正加速，还需要 Mali 用户态（DDK）接口；Mesa/Panfrost 用户态走的是
  Panfrost ioctl，不是 kbase ioctl。

本轮没有加载该模块，没有改 mainline 镜像，也没有上机测试。
TV mainline，p8 stock；目标 active。
