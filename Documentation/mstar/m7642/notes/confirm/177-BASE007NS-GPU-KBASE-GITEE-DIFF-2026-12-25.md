# 177 · Gitee 的 kbase PM patch 下载、源码尚未成功提取

已成功用 curl 下载 OpenHarmony/Gitee 的完整 diff：

```text
analysis/gpu/upstream/kbase-pm-241.diff  (1.1 MB)
```

其中包含：

```text
linux-5.10/rk3568_patch/kernel.patch
  -> drivers/gpu/arm/bifrost_for_linux/backend/gpu/mali_kbase_pm_driver.c
```

但该 diff 是“外层 patch 增加 kernel.patch，kernel.patch 再增加
mali_kbase_pm_driver.c”的双层结构。按外层 `+` 重建 kernel.patch、再按内层
`+` 提取 driver 时，driver 段落未能正确还原（当前提取 0 行），因此还没有
可直接编译/对照的完整源码文件。

下一步：直接从 Gitee raw 下载：

```text
https://gitee.com/openharmony/kernel_linux_patches/raw/master/linux-5.10/rk3568_patch/kernel.patch
```

然后在内层 kernel.patch 中定位 `mali_kbase_pm_driver.c`，按
`kbase_pm_update_state -> L2 -> shader -> update_cores_state` 顺序读源码。

本轮没有再进行寄存器单点写入；vendor 二进制 helper 映射文件仍在：

```text
analysis/gpu/vendor-kbase-l2-shader-helpers.dis
analysis/gpu/vendor-kbase-pm-callpath.dis
```

TV mainline，p8 stock；目标 active。
