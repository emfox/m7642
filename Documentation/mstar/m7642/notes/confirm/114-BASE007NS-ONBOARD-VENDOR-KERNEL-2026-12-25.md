# 114 · 用在板厂方内核（stock p8）复核 prebuilt 结论

## 1. 在板内核提取

从 TV 的 stock p8 备份：

```text
m7642-build/backups/partitions/boot-stock-backup.bin
ANDROID! 头，page_size=0x800，kernel_size=0x12d4a00
```

按 page offset 提取：

```text
m7642-build/analysis/onboard-vendor-kernel.bin (19 MiB)
Linux version 4.9.118+ (chenzhengmao@ub14-113-28) ... Sat Sep 17 16:02:34 CST 2022
```

再用 `vmlinux-to-elf` 恢复符号：

```text
m7642-build/analysis/onboard-vendor-kernel.elf (21 MB)
```

网上下载的 `ref/m7642-dt/prebuilt_kernel` 与在板版大小/符号地址不同
（约 0x3000 偏移），以后以 on-board ELF 为权威。

## 2. 在板复核结果

- `gpu_info_init`：只把 `[x0+144]` 置 1 后返回；
- `ipel_boost_gpufreq` / `ipel_get_gpufreq` / `ipel_get_gpuload`：全部
  直接返回 0；
- `MDrv_SYS_PD_AEON`：仍是 `0x1f203c4c` bit6（`mstar_pm_base +
  0x203c4c`），是 AEON/co-processor 域，不是 Mali；
- `MDrv_SYS_GetMBoxShareMemory`：仍只是向用户态拷贝 16 字节；
- `MDrv_SYS_PD_Audio`：只切换 audio power-domain bit；
- 在板内核里没有 `Hal_HDMI_init` / `MDrv_HDMI_init` 等 MStar HDMI RX
  初始化函数，HDMI 只有 DRM infoframe 标准 helper（与 prebuilt 一致）。

## 3. 结论

之前在 `prebuilt_kernel` 上得到的 GPU clock/IPEL、AEON、DSP2 mailbox
边界等结论，在在板 vendor 内核上均复现，不是网上下载版独有的差异。
后续 GPU/audio/HDMI 继续以 `analysis/onboard-vendor-kernel.elf` 为最终
二进制依据；声音 DSP2 仍依赖厂方用户态/固件启动链，HDMI RX 初始化不在
在板内核/可见 bootcmd 路径里。
