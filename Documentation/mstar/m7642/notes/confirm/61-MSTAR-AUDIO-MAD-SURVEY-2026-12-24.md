# 61 · 2026-12-24 声音线（MAD DSP/ALSA）初始调研

> 在声音和 HDMI 中选择先做 **声音**：厂方音频驱动源码在树内（ALSA DRV 约
> 2.2k 行、HAL 约 5k 行）；HDMI 仍为 RX/TX 零源码。本轮先确认音频硬件
> 资源与 mainline 上 DSP2/MAD 是否处于可用状态。

## 1. 厂方音频架构

- ALSA 卡/PCM：
  - `drivers/mstar2/drv/alsa_audio_driver/mdrv_audio.c`
    - card 名 `Mstar-alsa` / `MStar-MAD`
    - 4 个 playback substream：DMA reader 1..4
    - capture：PCM capture 1..3、DMIC、DMIC AEC
  - `drivers/mstar2/hal/m7322/alsa_audio_driver/mhal_audio.c`
    - 硬件寄存器/共享缓冲/DMA reader/capture 实现
    - 需要 MAD DSP2 的 mailbox 与 DDR 共享区
- 关键地址/常量：
  - PM/RIU 基址 `0x1f000000`（厂商以 `mstar_pm_base` 映射）
  - mailbox word-offset `0x110000`/`0x160000`/`0x320000`
    → 物理窗口分别在 `0x1f220000`/`0x1f2c0000`/`0x1f640000`
  - DSP2 mailbox 读取地址为 `mstar_pm_base + ((offset + 0x110000) << 1)`
  - DSP2 base 由 mailbox `0x2a90`/`0x2ac0` 计算；size 由
    `0x2d82`/`0x2d84` 计算；共享缓冲基址 = `dsp2_pa + dsp2_size`
  - 3 MB `MAD_BASE_BUFFER` 由厂商 `mmap_generic.h` 的 `MAD_BASE_BUFFER_ADR`
    给出；DMA reader/capture buffer 通过 PA→MIU BA 转换
    （MIU0 加 `0x20000000`）
- 关键结论：`_mhal_alsa_init()` 只 hook ALSA PCM operators；**不负责给
  MAD DSP2/mailbox 上电或装载固件**。因此厂商内核/更早启动阶段必须已经
  完成 DSP2 初始化。

## 2. Android vs mainline mailbox 对照

用 `tvroot.cmd` + `probes/probeRW` 在 Android 读到的 mailbox（见
`m7642-build/logs/android-audio-regs.txt`）：

```text
0x1f225520 (reg 0x2a90) = 0x00002a91
0x1f225580 (reg 0x2ac0) = 0x00000002
0x1f225a60 (reg 0x2d30) = 0x00000000
0x1f225b04 (reg 0x2d82) = 0x00000000
0x1f225b08 (reg 0x2d84) = 0x00000028
```

按 HAL 公式计算得到 Android 活动态：

```text
dsp2_pa   = (0x2a91 + (2<<16)) * 0x1000 = 0x22a91000
dsp2_size = (0x28 << 16)                 = 0x280000
common    = 0x22d11000
```

mainline（同地址 `/dev/mem` 读，见 `logs/mainline-audio-regs.txt`）：

```text
0x1f225520 = 0x00000000
0x1f225580 = 0x00000000
0x1f225a60 = 0x00000000
0x1f225b04 = 0x00000000
0x1f225b08 = 0x00000000
```

结论：**Android 上 MAD DSP2 mailbox 非零且可算出共享缓冲；mainline 上同一
窗口全零**。因此当前 mainline 尚未让 MAD DSP2 处于运行状态，直接移植
vendor `mhal_audio.c` 也拿不到 DSP2 base/size，无法建立 PCM。

## 3. 阻塞及下一步

- 需要先确认谁在 Android 上初始化/启动 MAD DSP2：
  - 厂方 `drv/voice`、`drv/mbx` 或另一早期驱动/用户态（Android 启动日志
    有 `audioInit`、`AudioAmpInit`、`_MI_AOUT_*` 等 MiTV 音频中间件）；
  - 或 bootloader 在 normal boot 预置，而 mainline 测试走 recovery 启动
    路径未执行该步骤。
- 在 DSP2/mailbox 为 0 的情况下，ALSA 驱动即使 probe 成功也不能真正播放。
- 当前结论：声音线已从“未知复杂度”缩小到具体的 **MAD DSP2 初始化和
  共享 DRAM/mailbox 启动依赖**；下一步需从厂方用户态/启动脚本或 boot
  路径确认 DSP2 的启动点，再决定最小播放路径或转 HDMI。

## 4. 谁初始化 DSP2（追加）

- Android `/proc/modules` 中没有单独的 audio/MAD 模块；MStar MAD ALSA
  驱动是 built-in 或厂方镜像内建。
- Android dmesg 的音频活动主要是用户态 MiTV 中间件：
  `sitatvservice/audioInit`、`AudioAmpInit`、`_MI_AOUT_*`、`/dev/mik` 等。
- 当前 mainline 测试通过 mboot `recoverycmd`：
  `ext4load ... /local/root/boot/our.img; bootm ...`，不是厂方 normal boot
  路径；厂方 bootloader/早期阶段可能只在 normal boot 时初始化 MAD DSP2。
- mstar 源码树中 `drivers/mstar2/drv/voice` 只有 Kconfig，没有 DSP2
  mailbox/固件加载实现；`mhal_audio.c` 初始化只 hook ALSA ops，也不负责
  DSP2 上电。
- 因此声音线当前结论：**mainline recoverycmd 启动下 DSP2 未初始化，
  mailbox 全 0；继续需要厂方 DSP2 启动/固件资料或改走 normal boot 路径；
  否则转 HDMI 或其他可做项。**

## 5. 追加：Android 符号与启动路径核对

- Android `/proc/kallsyms` 中可确认厂方音频主体是 built-in：
  `_mdrv_alsa_*`、`_mhal_alsa_*`、`_tlcy_alsa_*` 等符号存在；`/proc/modules`
  没有独立 audio/MAD 模块。
- 没有在 kallsyms 中看到明确的 DSP2 固件加载/上电初始化符号；DSP2 启动
  可能来自厂方内核未在 GPL 树中的部分、厂方 boot 阶段或 Android MiTV
  用户态音频中间件。
- mboot 环境：
  - `stagecmd=mmc read.p 0x30000000 boot 0x2000000`
  - `recoverycmd=...; run stagecmd; bootm 0x45000000`
  - 当前 mainline 走 `recoverycmd`，仍会执行 `stagecmd`；但 DSP2 mailbox
    仍全 0，说明不能仅靠现有 boot 参数得到 DSP2 初始化。
- 结论：声音线的 ALSA/PCM 代码不是当前主要难点；前置的 **MAD DSP2
  运行状态/DSP 固件/启动链** 缺失。没有该初始化，无法得到 dsp2_pa/size，
  也无法建立最小播放路径。下一步按目标要求记录该阻塞并转向 HDMI 评估。
