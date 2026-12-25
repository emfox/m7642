# 178 · kbase 完整源码下载限制

尝试从 Gitee raw 直接下载内层 kernel.patch：

```text
https://gitee.com/openharmony/kernel_linux_patches/raw/master/linux-5.10/rk3568_patch/kernel.patch
```

结果只有 55 字节：

```text
[session-...] large file require login for access.
```

之前下载的 `kbase-pm-241.diff`（1.1MB）是嵌套 patch，按两层 `+` 提取
driver 仍未成功（当前 driver 段落 0 行）。

因此本轮没有拿到可编译/可对照的完整 `mali_kbase_pm_driver.c`，也没有再做
寄存器单点写入。下一步可选：

1. 从 Gitee PR 页面/仓库用带认证的 clone 获取 kernel.patch；
2. 从 Amlogic r15p0 的 GitHub 镜像直接拿 `mali_kbase_pm_driver.c`；
3. 继续以 vendor 二进制 + 已确认 helper 顺序做手工 state-machine 移植。

TV mainline，p8 stock；目标 active。
