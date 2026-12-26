# 285 · 硬件加速成功：4 级页表 + MMU fault polling + heap sgts 修复

## 关键修复

### 1. 4 级页表

MStar GPU `GPU_MMU_FEATURES_VA_BITS=0x23`（35），Panfrost 原先用 3 级页表，
而 vendor AS1 使用 4 级页表。对 MStar 强制：

```c
va_bits = 48;
```

后，null JS0/JS1 job 均能完成。

### 2. MMU fault polling

`/proc/interrupts` 的 panfrost 计数为 0，JOB 路径已有 2ms 轮询，但 MMU fault
没有轮询。新增 `panfrost_mmu_poll_irq()`，在 `panfrost_jm_poll_work` 中检查
`MMU_INT_RAWSTAT` 并调用既有 MMU handler thread。

### 3. tiler heap fault 修复

MMU polling 暴露出 `panfrost_mmu_map_fault_addr()` 的问题：

- tiler heap BO 的 `bo->base.pages` 已由 shmem 路径预分配，但 `bo->sgts` 仍为
  NULL；fault handler 直接访问 `bo->sgts[...]`，造成 NULL Oops；
- 修复：只要 `bo->sgts` 为空就分配；
- 同时发现 pages 已预分配时再次 `shmem_read_folio` 会触发
  `WARN_ON(already_owned)`；修复为已有 pages 时跳过重复填充。

## 验证结果（#274）

- Weston headless GL：
  ```text
  GL version: OpenGL ES 3.1 Mesa 25.0.7-2+deb13u1
  GL renderer: Mali-G52 r1 (Panfrost)
  Using GL renderer
  ```
- `weston-simple-egl` 持续运行 5 秒（timeout 返回 124，未 abort）；
- 内核统计：
  ```text
  gpu sched timeout = 0
  already_owned = 0
  soft/hard reset = 0
  ```
- dmesg 中 JS0/JS1 job map 和 JS start 正常推进，没有 timeout。

## 当前代码

- 4 级页表 `va_bits=48`；
- MStar no `IOMMU_CACHE`；
- MStar `get_pgsize` 强制 4K；
- MMU fault polling；
- heap BO sgts 按需分配、已有 pages 不重复填充；
- 上游 JS_CONFIG/flush/job chain；
- 不再使用错误 PTE bit62/全局 PTE quirk。

TV 当前 mainline #274，Weston + weston-simple-egl 已跑通。
