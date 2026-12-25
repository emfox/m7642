# 110 · vendor 内核符号恢复：GPU clock 与 DSP2 audio 的新证据

## 1. 恢复 vendor Android 内核符号

用 `vmlinux-to-elf`（workspace venv）处理 `ref/m7642-dt/prebuilt_kernel`：

```text
analysis/vendor-kernel.elf
```

21 MB 带符号 ARM64 ELF，kallsyms 基址 `ffffff8008080000`。这使得此前只看
模块/字符串的 MStar 内核函数现在可以直接反汇编。

## 2. GPU clock/PLL 的新证据

vendor kernel 相关符号：

```text
gpu_info_init
ipel_boost_gpufreq
ipel_get_gpufreq
ipel_get_gpuload
```

反汇编结果：

- `gpu_info_init` 只把 `[x0+144]` 置 1，然后返回；
- `ipel_boost_gpufreq` / `ipel_get_gpufreq` / `ipel_get_gpuload` 都直接
  返回 0。

因此厂方内核没有额外的 GPU clock/PLL setter。之前“缺少一个 MStar GPU
时钟驱动”的方向基本可以排除；GPU job ACTIVE 更可能来自 GPIO/power-state
或 GPU job slot 配置/状态机，而不是时钟频率设置。

## 3. DSP2/audio 的新证据

反汇编 vendor kernel：

- `MDrv_SYS_GetMBoxShareMemory` 只做共享内存向用户态拷贝；
- `MDrv_SetDram` / `MDrv_SetData` 只把 code/data DRAM 地址存入全局变量；
- `_MDrv_PM_SetCodeDramAddr` / `_MDrv_PM_SetDataDramAddr` 是用户 ioctl
  入口，调用上述 setter；
- `MDrv_SYS_PD_Audio` 只切换一个 audio power-domain bit（写
  `mstar_pm_base` 相关的 0x5550/0x0 到某个 PM 寄存器），不是 DSP2
  mailbox 装载；
- 未找到内核里写 DSP2 mailbox (`0x1f225520` 等) 的启动函数。

因此 DSP2 mailbox 更可能是 Android 用户态 MiTV audio 中间件通过共享内存/
ioctl 写入的，而不是 bootloader 或 mainline 可直接复制的内核初始化。
这也解释了 Android mailbox 非零而 mainline 全零。

## 4. 当前状态

TV 当前运行 mainline #72；p8 为恢复后的 stock；go2rtc 摄像头 console
fallback 仍可用（主机 172.21.23.222，API 127.0.0.1:1984）。声音线阻塞在
厂方用户态 DSP2/firmware 启动链；GPU 时钟线的排除进一步收窄。
