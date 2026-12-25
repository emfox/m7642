# 242 · kbase 用 RAWSTAT 接受 reset，probe 成功

## 改动

`backend/gpu/mali_kbase_pm_driver.c` 的 `kbase_pm_do_reset()`，reset IRQ 超时后：

- 原本检测到 `GPU_IRQ_RAWSTAT.RESET_COMPLETED` 就返回 `-EINVAL`；
- 现改为打印 warning、清 `GPU_IRQ_CLEAR.RESET_COMPLETED`，并返回 0，继续 probe。

## 构建

在 `work/base007ns-kbase/build` 下，外部模块构建必须显式给：

```text
CONFIG_MALI_MIDGARD=m
CONFIG_MALI_PLATFORM_NAME=mstar
```

命令：

```text
make -C kernel/linux-full O=work/base007ns-kbase/build \
  ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- \
  M=$PWD/analysis/gpu/kbase-r16-port \
  CONFIG_MALI_MIDGARD=m CONFIG_MALI_PLATFORM_NAME=mstar modules
```

## 实测

启动 `base007ns-kbase`，加载新模块：

```text
mali 1f340000.gpu: GPU identified as 0x2 arch 7.4.0 r1p0 status 0
mali 1f340000.gpu: Reset interrupt didn't reach CPU; accepting RAWSTAT completion
mali 1f340000.gpu: Probed as mali0
```

设备节点：

```text
crw-rw-rw- 1 root root 10, 257 /dev/mali0
```

这说明 GPU reset/probe 已绕过 IRQ route 问题。尚未解决的是 job completion 的 IRQ：
后续需要在 module 内定时轮询 `GPU_IRQ_RAWSTAT`/调用 GPU IRQ handler，
让无中断情况下 job 也能完成。

TV 当前 mainline kbase，/dev/mali0 存在；Android full-cap su 仍保留。
