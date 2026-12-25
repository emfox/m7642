# 194 · r16p0 kbase 7.4 移植遇到 maple tree/VMA 大改

继续编译已通过：

```text
mali_kbase_mem_linux.c（GUP、vm_flags、vmf_insert_pfn、fault 返回、
                        shrinker 暂用空实现）
mali_kbase_core_linux.c（FMODE_UNSIGNED_OFFSET、platform remove void）
mali_kbase_smc.c（移除 __asmeq 检查）
mali_kbase_tlstream.c（strlcpy -> strscpy）
...
```

现在卡在：

```text
thirdparty/mali_kbase_mmap.c
```

错误：

```text
struct mm_struct has no member named 'highest_vm_end'
struct mm_struct has no member named 'mm_rb'
struct vm_area_struct has no member named 'vm_rb'
struct vm_area_struct has no member named 'rb_subtree_gap'
struct vm_area_struct has no member named 'vm_prev'
```

Linux 7.4 的 VMA 管理已经改为 maple tree，r16 这个第三方 mmap 文件仍直接操作
red-black tree。这个文件不能靠宏适配，需要重写 VMA 查找/插入逻辑，是完整
r16 kbase 移植中最大的块之一。

因此当前结论：

- r16 kbase 直接移植在 7.4 上仍需大量工作（至少 maple tree VMA 重写、
  shrinker 原生化、MStar platform hooks）；
- Panfrost + 完整状态机实现仍是当前较小风险的路线；
- 本轮没有改 mainline 镜像，没有上机测试。

TV mainline，p8 stock；目标 active。
