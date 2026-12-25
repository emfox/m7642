# 193 · r16p0 kbase 向 7.4 移植的编译进度

在独立副本 `analysis/gpu/kbase-r16-port` 中对 r16p0 kbase 做 7.4 兼容修补，
已通过的 API 适配：

```text
struct timespec -> struct timespec64
getrawmonotonic -> ktime_get_raw_ts64 / ktime_get_raw_ns
hrtimer_init -> hrtimer_setup 兼容宏
SetPagePrivate/ClearPagePrivate -> set_page_private
of.h include
totalram_pages -> totalram_pages()
mmap_sem -> mmap_lock
del_timer_sync -> timer_delete_sync
del_timer -> timer_delete
ksys_close -> close_fd
dma_buf_kmap/kunmap -> dma_buf_vmap/vunmap + iosys_map
get_user_pages_remote 8->6 参数
```

当前编译推进到：

```text
mali_kbase_mem_linux.c
```

剩余 7.4 API 差异：

```text
register_shrinker/unregister_shrinker（7.4 改为 shrinker_alloc/register/free）
get_user_pages 参数数量
vm_insert_pfn -> vmf_insert_pfn
vm_ops->fault 返回 int -> vm_fault_t
vma->vm_flags 直接赋值 -> vm_flags_set/vm_flags_clear
```

这说明完整 kbase 移植可行但工作量明确，仍缺 shrinker/vm/GUP/MStar platform
四个大块；不是短期能验证的路线。mainline 的 Panfrost 仍是当前测试候选。

TV mainline，p8 stock；目标 active。
