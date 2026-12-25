# 192 · r16p0 完整 kbase 源码在 7.4 上的 API 差异评估

尝试直接以 out-of-tree 模块构建 r16p0 kbase：

```text
M=.../bifrost/r16p0/kernel/drivers/gpu/arm/midgard
CONFIG_MALI_MIDGARD=m CONFIG_MALI_PLATFORM_NAME=devicetree
```

7.4 编译第一轮错误：

```text
struct timespec timestamp: field has incomplete type
SetPagePrivate / ClearPagePrivate: implicit declaration
hrtimer_init: implicit declaration
of_property_read_u32: implicit declaration
MIN/MAX redefine (mali_malisw.h vs linux/minmax.h)
```

说明 r16p0 (2018, Linux 4.9 时代 API) 与 Linux 7.4 有大量 API 差异，
“直接构建完整 kbase”不是短期路线，需要大量 compat 移植（timespec、
page private、hrtimer、OF、minmax 等）。

当前更现实的路线仍是：以 r16p0 源码为状态机参照，把缺失的
kbase PM/L2/shader/cores 状态机实现进 mainline 的 Panfrost/MStar 驱动。

本轮没有做寄存器单点写入；TV mainline，p8 stock；目标 active。
