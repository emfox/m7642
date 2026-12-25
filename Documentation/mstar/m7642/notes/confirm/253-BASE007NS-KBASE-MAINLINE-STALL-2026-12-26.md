# 253 · kbase 在 mainline 上和老驱动同样卡住，vendor 4.9 内核证据

## 已验证的 kbase 用户态路径

mainline 7.4 上 r16 kbase 需要三个修复才能跑通 UAPI：

1. 去掉 `kbase_fops.get_unmapped_area`（vendor stub 固定 -ENOMEM）；
2. tracking page VMA 增加 `VM_PFNMAP`，满足 7.4 mmap_validate；
3. `kbase_cpu_mmap` 只把 `VM_FAULT_ERROR` 当失败，`VM_FAULT_NOPAGE` 视为成功。

之后：

```text
mem_alloc ret=0 flags=0x300f gpu_va=0x41000
SAME_VA map at 0x10000000
job_submit ret=0 jc=0x10000000
```

但 kbase 自己的 GPU dump 仍是：

```text
GPU_STATUS=0x9
JOB_IRQ_RAWSTAT=0
JOB_IRQ_JS_STATE=1
JS0_STATUS=0x8 ACTIVE
JS0_HEAD_LO=0x10000000
SHADER_CONFIG=0x20000
JM_CONFIG=0xf0000
```

随后 kbase 的 soft/hard reset 也超时。

## 结论

Panfrost 与 kbase 是两套独立的 job/MMU/JS 实现，却都停在同一个 JS0 ACTIVE 状态，
因此不是 Panfrost 解析器、JS_CONFIG、AS 或 core/JS 状态机缺失的问题。

## vendor 4.9 进一步对照

- vendor `mstar_platform_init` / `mstar_pm_on/off/resume` 与 mainline
  `mali_kbase_config_mstar.c` 的 init_registers/power_on/off/resume 序列一致；
- vendor 没有 GPU firmware，只有 `/vendor/lib/modules/mali_kbase.ko`
  和 `/vendor/lib/egl/libGLES_mali.so`；
- vendor `gpu_clock=552`、`quirks_jm=0xf0000`、`quirks_sc=0x20000`；
- vendor boot 分区 p8 已拉取：
  `analysis/vendor-boot/vendor-boot.img`，kernel 4.9 ARM64 Image
  已用 vmlinux-to-elf 恢复符号：
  `analysis/vendor-boot/vendor-vmlinux.elf`；
- vendor 内核中未找到直接 0x20104c 字面量，`mstar_pm_regw` 只有一个 suspend
  wake 调用者，未找到明确的 GPU PLL/clock 符号；
- vendor mali power_on 不写 0x20104c，mainline 也不应写它（已移除 RMW）。

下一步应针对 vendor 内核/启动阶段的 MStar PM/时钟初始化和
`0x1f20104c`/0x201210 附近寄存器做动态追踪，或从 vendor bootloader/PM
固件中找 GPU PLL 设置；继续改 Panfrost/kbase job 路径已没有证据支持。

TV 当前 Android，full-cap su 保留。
