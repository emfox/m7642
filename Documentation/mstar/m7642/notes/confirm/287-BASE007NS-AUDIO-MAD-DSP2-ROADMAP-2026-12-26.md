# 287 · M7642 音频 MAD/DSP2 移植路线图（先记录，HDMI 先行）

## 0. 目标与边界

目标：在 mainline 7.4 上实现 **MStar MAD / DSP2 音频**，最终能通过 ALSA
PCM 播放/采集并由 TV 功放或 HDMI 音频路由实际出声。

非目标/前置边界：

- 本轮先做 HDMI RX；音频只记录路线，不启动实现；
- 不把 4.9 `utpa2k.ko` 直接加载进 7.4；它是反汇编/硬件序列参考；
- 不把 `mstar-4.9` 的 M7322 ALSA HAL 当作 M7642 完整驱动；它只覆盖
  ALSA PCM/DMA/control 主机侧语义；
- 在真实扬声器/HDMI 音频出声前不宣称音频移植完成。

## 1. 已有材料

### 1.1 源码参考

```text
m7642-build/kernel/mstar-4.9/drivers/mstar2/drv/alsa_audio_driver/mdrv_audio.c
m7642-build/kernel/mstar-4.9/drivers/mstar2/hal/m7322/alsa_audio_driver/mhal_audio.c
```

- MStar MAD ALSA PCM/playback/capture/control 与 DMA reader/capture 逻辑；
- `_MAD_*` 寄存器、mailbox、DMA reader、PCM capture 缓冲区常量；
- 未见 `MDrv_AUDIO_Init`、`MDrv_MAD_LoadCode`、`HAL_MAD2_RebootDsp`
  等 DSP2 启动/加载主体；
- 文件头为 MediaTek/MStar 2019 双许可（GPLv2/BSD），合入前仍需逐文件确认。

### 1.2 在板二进制/反汇编

```text
m7642-build/vendor-mods/utpa2k.ko
m7642-build/analysis/audio-dsp2/utpa2k-full.dis
m7642-build/analysis/audio-dsp2/dsp2-callgraph.txt
m7642-build/analysis/audio-dsp2/dsp2-chain-full.s
m7642-build/analysis/audio-dsp2/utpa2k.nm
m7642-build/analysis/audio-dsp2/code/
```

已知关键入口（来自既有反汇编记录）：

```text
MDrv_AUDIO_Init / HAL_AUDIO_GetChipType / MDrv_AUDIO_InitMMIO
MDrv_AUDIO_WriteInitTable / MDrv_AUDIO_WritePreInitTable
MDrv_MAD_LoadCode / HAL_MAD_LoadCode
MDrv_MAD2_RebootDsp / HAL_MAD2_RebootDsp
HAL_AUDIO_SeSystemLoadCode
HAL_AUDSP_DspLoadCode / HAL_AUDSP_DspLoadCodeSegment
HAL_MAD2_SetMemInfo / HAL_MAD2_GetLoadCodeAck
MDrv_AUDIO_DspBootOnDDR -> HAL_AUDIO_DspBootOnDDR  # 仅内部 flag
```

已观察到的 mailbox/ACK 地址：

```text
HAL_MAD2_SetMemInfo:
  0x112a90 base low
  0x112ac0 base high nibble
  0x112a20 power bits
  0x112d82 = 0
  0x112d84 = 0x28
HAL_MAD2_GetLoadCodeAck:
  0x112dfc (physical 0x1f225bf8) 期望 0xe3
```

Android 运行态曾读到 `0x1f225bf8 = 0x00`，因此出现
`DSP Load Code Ack timeout`。这只能证明 ACK 未完成，不能直接断言缺
独立 firmware 文件。

DSP code 相关：

- 147 记录 `HAL_AUDSP_DspLoadCode` 的默认表指向模块内 `.data` 的
  `mst_codec_*`/`mst_codec_sif_*` 可重定位 code 块，并已提取到
  `analysis/audio-dsp2/code/`；
- 146 更正过“缺独立 firmware”证据不足：`g_loadcodeinfo` 是 BSS 运行期
  表，`g_DSPBinBaseAddress` 也是 BSS；需要确认运行时由谁设置；
- 因此必须把“代码来源”和“运行时 ACK/加载状态”分开验证。

### 1.3 在板/厂商内核与引导材料

```text
m7642-build/analysis/vendor-kernel.elf        # 恢复符号的 4.9 vendor kernel
m7642-build/analysis/vendor-boot/MBOOT.img
m7642-build/work/MBOOT.dis
m7642-build/analysis/libutopia.so
m7642-build/analysis/hwc-m7642/libutopia.so
```

已有证据：

- vendor kernel 中 `MDrv_SYS_GetMBoxShareMemory`、`MDrv_SYS_PD_Audio`；
- `MDrv_SYS_PD_Audio` 只切换 audio power-domain bit，不是 DSP2 装载；
- 未在 vendor kernel 找到写 DSP2 mailbox 的完整启动函数；
- DSP2 mailbox/代码启动更可能在 Android 用户态 audio 中间件 +
  `utpa2k.ko` 的闭源链中完成；
- `mboot` 主要提供早期时钟/电源/引脚/DRAM/PM51 证据，不应当当音频驱动
  或完整 DSP2 loader；
- Utopia/4.9 ABI 与 7.4 不兼容；workspace 的 `utpa2k-7.4.ko` / `kdrv_xc-7.4.ko`
  实验文件有缺失符号记录，不能作为已验证捷径。

## 2. 分阶段路线

### 阶段 A：资产与 ABI 索引（无硬件改动）

交付：

- 音频关键函数地址、调用图、寄存器/结构体/缓冲区索引；
- 区分“host ALSA/DMA 层”和“DSP2 boot/load/ACK 层”；
- 为每个阶段建立 Android 运行态样本（probeRW/kprobe/ftrace）。

验收：能在文档中逐条指出每个暂存器/寄存器和函数来源。

### 阶段 B：mainline ALSA/PCM 骨架

参考 `mstar-4.9` 的 `_mdrv_alsa_*`、`_mhal_alsa_dma_reader*`、PCM capture
路径，实现 7.4 原生 ALSA platform card 骨架：

- card/device/PCM；
- playback/capture substream；
- 缓冲区、period、DMA reader 计数；
- 通过纯软件/空硬件路径先验证 ALSA 接口与内存生命周期。

验收：`/proc/asound/cards` 出现目标卡，PCM open/prepare/hw_params 可走通，
但不把这个阶段当作实际出声。

### 阶段 C：MAD 音频 MMIO / 时钟 / 电源

从 `utpa2k` 与 vendor kernel 提取：

- `MDrv_AUDIO_InitMMIO` 的 MMIO base/resource；
- `WriteInitTable` / `WritePreInitTable` / clock 表；
- DSP2 MMIO window、`mstar_pm_base` 相关 power-domain/clock 依赖；
- PM51/音频 DSP 电源顺序。

验收：

- mainline 访问音频寄存器不再 fault；
- 上电/下电/时钟序列在寄存器回读上与 Android 基线一致；
- runtime PM suspend/resume 后寄存器可恢复。

### 阶段 D：DSP2 启动与 code load/ACK（最高风险）

从 `HAL_MAD2_SetMemInfo` / `HAL_MAD2_RebootDsp` / `HAL_AUDSP_DspLoadCode`
恢复最小启动链，顺序验证：

1. `MDrv_AUDIO_Init` 的 MMIO/init table；
2. `HAL_MAD2_SetMemInfo` mailbox 配置；
3. `HAL_MAD2_RST/IDMA` 与 `HAL_SIF_SendCmd(0x44,...)`；
4. `HAL_AUDSP_DspLoadCode`（先确认运行时 `g_loadcodeinfo`/DSP base）；
5. `HAL_AUDIO_SeSystemLoadCode` 与 `0x112dfc == 0xe3` ACK；
6. 只有 ACK 成功后，再验证 PCM capture/playback 通路。

验收：真实 mainline 上 `0x1f225bf8` 进入并保持期望 ACK 状态，DSP2 不
在加载后重启/reset；失败时保留寄存器/调用路径，不把它伪装成成功。

### 阶段 E：PCM 数据通路与输出路由

- DMA reader 1/2/3/4 与 PCM capture 1/2/3；
- 播放/采集 buffer 与周期中断/轮询；
- TV 功放/PM51 路由；
- 如后续做 HDMI 音频，再接 HDMI 音频回传/输出；
- 最后做 sample rate/channel/格式、suspend/resume、长时间运行。

验收：真实扬声器或 HDMI 音频实际输出，且可重复、可 suspend/resume。

## 3. 关键风险与未决问题

1. **DSP2 code 来源**：147 找到了模块 `.data` 的 `mst_codec_*` 块，但
   146 指出 `g_loadcodeinfo`/base 是运行期 BSS；需确认 Android 实际设置者
   和 mainline 是否必须动态传入。
2. **ACK 失败原因**：`0x1f225bf8` 读 0 可能是 SIF/IDMA、时钟/电源、
   mailbox 顺序、code type 或参数问题，不能只按“缺 firmware”处理。
3. **平台差异**：`mstar-4.9` HAL 是 M7322，不是 M7642；寄存器/表必须
   以 `utpa2k.ko` 和 M7642 实测为准。
4. **路由依赖**：音频 DSP 起来不等于出声；TV 功放/PM51/HDMI 音频路径
   要单独验证。
5. **7.4 ABI**：4.9 模块/utopia 不能直接搬运。

## 4. 当前顺序决定

按用户要求：**先完成 HDMI RX bring-up；音频先记录本路线图，待 HDMI
最小寄存器级验证有结论后再启动阶段 A。**
