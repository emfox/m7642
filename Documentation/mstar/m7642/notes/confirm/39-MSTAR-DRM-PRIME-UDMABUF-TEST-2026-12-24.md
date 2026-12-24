# 39 · 2026-12-24 PRIME/UDMABUF 导入测试：测试环境被 SWIOTLB 限制

> 状态：**为验证 AOSP/HWC 必备的 DMA-BUF PRIME 导入路径，临时启用
> `CONFIG_UDMABUF=y` 并写了 `kms-prime` 测试工具。`/dev/udmabuf` 和 memfd
> 创建成功，但 `PRIME_FD_TO_HANDLE` 失败，内核报 `swiotlb buffer is full
> (sz: 2752512 bytes)`。因此 PRIME 导入路径尚未验证成功；这是测试环境
> DMA 映射限制，不是驱动明确拒绝导入。**

## 1. 测试工具

新增：`m7642-build/display-tools/kms-prime.c`（静态 aarch64）

流程：

1. `memfd_create(MFD_CLOEXEC|MFD_ALLOW_SEALING)`，`ftruncate(1920*1080*4)`；
2. 必须 `F_ADD_SEALS(F_SEAL_SHRINK)`（`udmabuf.c` 的
   `check_memfd_seals()` 要求；未 seal 时 `UDMABUF_CREATE` 返回 EINVAL，
   加 seal 后成功）；
3. `UDMABUF_CREATE` 得到 dma-buf fd；
4. `DRM_IOCTL_PRIME_FD_TO_HANDLE` 导入 DRM，再 `ADDFB2` + atomic 提交 primary。

## 2. 失败现象

启用 `CONFIG_UDMABUF=y` 后的镜像：

```text
out/m7642-disp-gop0win.img
md5 e393cb816660b7d90b988ada7ec822b0
kernel HEAD 9de7651b9205
```

板端结果：

```text
crw------- /dev/udmabuf
udmabuf fd=6
PRIME_FD_TO_HANDLE: Input/output error
```

内核日志：

```text
mstar-drm chosen:framebuffer@24e00000: swiotlb buffer is full (sz: 2752512 bytes), total 32768 (slots), used 350 (slots)
```

说明：1920×1080 的 memfd 8MB 在 `dma_buf_map_attachment()` 时落入 SWIOTLB
bounce 缓冲，失败于映射阶段，还没有执行到 `gem_prime_import_sg_table`。
当前测试内核的 SWIOTLB 只有 32KB 级容量（total 32768 slots，used 350）。

## 3. 结论与后续

- `CONFIG_UDMABUF=y` 的测试镜像已 boot 过，recovery 的 fbcon 显示正常；驱动代码
  未改，当前稳定显示仍是 d6df/9de7651 的对齐状态。
- 同设备 `PRIME_HANDLE_TO_FD` + `PRIME_FD_TO_HANDLE` 会被
  `drm_gem_prime_import_dev()` 的 `drm_gem_is_prime_exported_dma_buf()`
  短路，不经过 `gem_prime_import_sg_table`，不能验证真实导入路径；
  UDMABUF 是当前做真实 sg 导入测试的唯一现成 exporter。
- 真正验证 PRIME 需要：
  1. 使用更大 `swiotlb=` 启动参数；或
  2. 使用 CMA/DMA32 可映射的 vmap 导出器（如 vendor gralloc 风格的 dma-heap）；
  3. 检查 mstar-drm 的 DMA mask/设备是否需要对 shmem 页做 bounce。
- AOSP/HWC 真正使用的 gralloc buffer 多半来自 CMA/dma-heap，不会走这个
  swiotlb 路径；该测试只说明当前 memfd/UDMABUF 测试器材受限，不能据此判断
  PRIME 导入实现正确。
- 测试后 TV 已恢复 stock Android 在线；`CONFIG_UDMABUF=y` 保留在测试镜像
  构建配置中，仅用于后续继续调试。

## 补记（2026-12-24 11:55）

随后启用 CMA dma-heap 测试成功（`/dev/dma_heap/reserved`，绿屏帧
`cma-green-on-20261224-1152.jpg`，RGB 0/243.7/0.1）；PRIME 导入路径已用
连续 CMA dma-buf 验证。详见
[40-MSTAR-DRM-PRIME-CMA-HEAP-2026-12-24.md](40-MSTAR-DRM-PRIME-CMA-HEAP-2026-12-24.md)。
