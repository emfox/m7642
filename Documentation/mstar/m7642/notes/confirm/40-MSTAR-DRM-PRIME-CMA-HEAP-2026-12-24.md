# 40 · 2026-12-24 CMA dma-heap 的 PRIME 导入扫描成功

> 状态：**在启用 `CONFIG_DMABUF_HEAPS`/`CONFIG_DMABUF_HEAPS_CMA` 后，用
> `/dev/dma_heap/reserved` 分配 1920×1080 CMA dma-buf，经
> `DRM_IOCTL_PRIME_FD_TO_HANDLE` 导入 mstar-drm、ADDFB2 并 atomic 提交 primary，
> 绿色全屏成功显示；恢复原 primary 后 fbcon 正常。**
> 这验证了 AOSP/HWC 所需的连续 CMA dma-buf PRIME 导入路径。
> 最终测试镜像 md5 `02bbcd36a23870a14b28666f7ae3b3c4`，kernel HEAD
> `9de7651b9205` clean；测试后 TV 已恢复 stock Android。

## 1. 配置与工具

- 构建配置新增：
  - `CONFIG_DMABUF_HEAPS=y`
  - `CONFIG_DMABUF_HEAPS_CMA=y`
  - 另有 `CONFIG_UDMABUF=y`（前一轮测试保留）
- 板端 heap 设备：

```text
/dev/dma_heap/default_cma_region
/dev/dma_heap/reserved
```

- 新工具：`m7642-build/display-tools/kms-cma.c`（静态 aarch64）
  - 依次尝试 `linux,cma`、`cma`、`reserved`、`system`，本板实际打开
    `/dev/dma_heap/reserved`；
  - `DMA_HEAP_IOCTL_ALLOC` 分配 1920×1080×4 字节；
  - mmap dma-buf 填绿色（XRGB `0x0000ff00`）；
  - `PRIME_FD_TO_HANDLE` → `ADDFB2` → atomic 提交 primary；
  - 保持 8 秒后恢复原 fbcon primary。

## 2. 板端结果

镜像：`out/m7642-disp-gop0win.img` md5
`02bbcd36a23870a14b28666f7ae3b3c4`，clean HEAD `9de7651b9205`。

```
crtc=39 1920x1080 orig_fb=47
primary=35
heap=/dev/dma_heap/reserved
dma-heap fd=5
imported handle=1
imported fb=50
PRIME_ON imported green primary
PRIME_OFF restored orig_fb=47
```

相机帧：

- 注入后：`logs/camera/cma-green-on-20261224-1152.jpg`
  - 中央区域平均 RGB = `0.0 / 243.7 / 0.1`（全绿）
- 恢复后：`logs/camera/cma-green-after-20261224-1152.jpg`
  - 中央区域平均 RGB = `95.3 / 89.5 / 94.7`（fbcon 文字恢复）
- normal 路径：`logs/camera/cmaheap-normal-20261224-1154.jpg`，fbcon 文字可见。

测试后从测试镜像写回 `tv-before-normal-736/752.bin` 两份 Env 并 cold
powercycle，stock Android `sys.boot_completed=1`。

## 3. 结论

- `drm_gem_dma_prime_import_sg_table()` 要求 dma-buf 的 sg_table 在
  `attach->dmabuf->size` 范围内物理连续（`drm_prime_get_contiguous_size`
  必须覆盖全部大小）；CMA heap 的 buffer 满足该条件，导入/扫描成功。
- 之前的 UDMABUF（见 note39）失败是因为 1920×1080 memfd 在 SWIOTLB bounce
  映射阶段失败（同一块 buffer 的 sg 映射问题），且 UDMABUF 的 shmem 页本身
  也不保证连续；CMA heap 是更贴近 AOSP/HWC gralloc 的测试路径。
- 当前 Linux DRM 已具备：
  - 连续 CMA GEM/DMA 主平面扫描；
  - PRIME 导入连续 dma-buf 并作为 fb 提交；
  - 标准 atomic/pageflip/overlay/zpos/partial geometry；
  - fbdev/fbcon 双路径。
- 仍需解决/继续：
  1. 非连续 dma-buf（system heap/gralloc 若产生）导入会被 GEM DMA 拒绝，需要
     用户态用 CMA heap 或自定义连续 allocator；
  2. 同 GOP 两 window 的 alpha 合成因 GOP MIXER 空桩不可用（note37）；
  3. HWC/MI_OSD/AOSP 用户态栈、SC/OCMIXER 路径仍待完成。
