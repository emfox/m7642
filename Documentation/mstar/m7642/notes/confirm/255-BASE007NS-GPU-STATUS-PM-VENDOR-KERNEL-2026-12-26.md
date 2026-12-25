# 255 · GPU_STATUS/PM/vendor kernel 边界

- Panfrost timeout 时 `GPU_STATUS=0x39`，kbase `0x9`，vendor 活动快照 0；
  kbase 定义中 protected-mode active 是 bit7（0x80），不是 0x8，
  因此不是 protected mode。
- vendor PM 0x201/0x221 全部差异写入 mainline 后 job 仍 timeout；
  `0x20104c` 仍没有 vendor 的 bit12 锁定位。
- vendor 4.9 kernel 已恢复符号并完整反汇编：
  `analysis/vendor-boot/vendor-vmlinux.elf` / `vendor-vmlinux.dis`。
- vendor 内核没有 `0x20104c` 直接字面量；`mstar_pm_regw` 只被 suspend wake 调用；
  没有明确的 GPU PLL/clock 导出符号；vendor mali_kbase platform glue 与 mainline 一致。
- vendor 没有 GPU firmware 文件，只有 mali_kbase.ko 和 libGLES_mali.so。

当前证据更支持：缺失在 vendor bootloader/PM 固件对 GPU PLL 或启动状态的初始化，
而不是 Panfrost/kbase job 路径或可见 PM 寄存器。

TV 当前 mainline，Android full-cap su 保留。
