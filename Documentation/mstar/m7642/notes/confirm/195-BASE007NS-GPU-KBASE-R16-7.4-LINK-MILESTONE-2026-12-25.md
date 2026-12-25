# 195 · r16p0 kbase 7.4 移植里程碑：所有对象编译、链接成 mali_kbase.o

继续修补 API 后，r16p0 kbase 的 7.4 移植副本已经：

```text
CC [M] 所有 .o
LD [M]  mali_kbase.o
```

即所有 C 文件编译通过，链接成 `mali_kbase.o`，进入 modpost 阶段。

本轮新增适配：

```text
vma->vm_flags -> vm_flags_set/clear
vm_insert_pfn -> vmf_insert_pfn
vm_fault_t
get_user_pages 4 参数
shrinker 注册暂时 stub
FMODE_UNSIGNED_OFFSET 删除
platform remove 改 void
__asmeq 删除
strlcpy -> strscpy
dma_fence_signal 返回 void
dma_fence_ops.fence_value_str 删除
timespec64 / ktime_get_raw_ts64
hrtimer_setup
```

当前 modpost 失败：

```text
dma_buf_* namespace 'DMA_BUF' 未 import
mm_trace_rss_stat undefined
meson_gpu_data_invalid_count undefined
meson_gpu_fault undefined
```

其中：

- DMA_BUF namespace 可用 `MODULE_IMPORT_NS` 处理；
- `mm_trace_rss_stat` 是 7.4 移除的 mm 内部符号；
- `meson_gpu_*` 来自现在用的 vexpress 平台，不是 MStar；
- `thirdparty/mali_kbase_mmap.c` 目前是编译用 stub，尚未实现 maple 版本。

因此完整 kbase 移植已从“编译不通”推进到“对象链接完成、剩平台/namespace/stub
适配”。但离可运行仍缺 MStar platform、mmap maple 实现、shrinker 原生化。

TV mainline，p8 stock；目标 active。
