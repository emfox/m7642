# 252 · kbase 在 mainline 上成功提交 job，但和 Panfrost 同样停在 JS ACTIVE

## kbase UAPI 客户端打通

修复了 r16 移植的三个 7.4 用户态/内存问题：

1. 去掉 `kbase_fops.get_unmapped_area = kbase_get_unmapped_area`；
   原 `thirdparty/mali_kbase_mmap.c` 是返回 `-ENOMEM` 的占位实现；
2. tracking page 增加 `VM_PFNMAP`，满足 7.4 `mmap_validate` 对 `VM_IO` 的校验；
3. `kbase_cpu_mmap()` 不再把 `vmf_insert_pfn()` 的 `VM_FAULT_NOPAGE`（0x100）
   当成失败，只检查 `VM_FAULT_ERROR`。

`kbase_null_job` 客户端：

```text
version ret=0 (11.13)
set_flags ret=0
track mmap OK
mem_alloc ret=0 flags=0x300f gpu_va=0x41000
map=0x10000000 (SAME_VA low address)
job_submit ret=0 jc=0x10000000
```

## 结果：kbase 同样卡住

kbase 自己打印的 GPU 状态：

```text
GPU_STATUS=0x00000009
JOB_IRQ_RAWSTAT=0x00000000
JOB_IRQ_JS_STATE=0x00000001
JS0_STATUS=0x00000008 ACTIVE
JS0_HEAD_LO=0x10000000
GPU_FAULTSTATUS=0
SHADER_CONFIG=0x00020000
L2_MMU_CONFIG=0
TILER_CONFIG=0
JM_CONFIG=0x000f0000
```

随后 kbase 在 context exit 时 soft/hard reset 也超时。也就是说：

- **Panfrost 和 kbase 两套独立驱动都停在同一个 JS0 ACTIVE / JOB_IRQ_RAWSTAT=0 状态**；
- 因此不是 Panfrost core/JS 状态机缺失，也不是 Panfrost 用户态 job 格式问题；
- 是 mainline 共有的 GPU 时钟/电源/MMU/平台初始化条件，或 GPU 硬件未真正进入可执行状态。

## vendor 对照

- vendor `mstar_platform_init` / `mstar_pm_on/off/resume` 与 mainline
  `mali_kbase_config_mstar.c` 调用的 init_registers/power_on/power_off 序列一致；
- vendor `mali_kbase.ko` 没有 GPU firmware 加载；
- vendor `/sys/kernel/debug/mali/gpu_clock` = 552，quirks_jm=0xF0000、
  quirks_sc=0x20000，和 mainline 配置一致；
- vendor 平台没有独立 GPU clock 模块，只有 `mali_kbase.ko`；
- vendor `mstar_pm_base` 符号存在，真正的 GPU PLL/clock 初始化可能在
  vendor 内核内置的 MStar PM 代码中；
- mainline `0x1F20104C` 为 0x2003，vendor 活动态为 0x3003，但 vendor
  `mali_kbase.ko` 的 power_on/init_registers 并不写该寄存器，说明它由更底层
  MStar PM/clock 代码设置，而不是 mali 驱动。

## 下一步

从 vendor boot image 中提取的内核位于：

```text
analysis/vendor-boot/vendor-kernel.bin
```

它是 Linux 4.9 ARM64 Image（约 18.8MB），字符串里有 `mstar_pm_base`。
下一步应反汇编/恢复 vendor 内核符号，定位 MStar PM/GPU clock 的实际初始化，
而不是继续改 Panfrost/kbase 的 job submit。

TV 当前 Android，full-cap su 保留。
