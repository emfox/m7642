# 146 · 更正：没有证明声音需要独立 DSP2 firmware 文件

此前说“DSP2 firmware 源缺失”证据不足。更准确的静态事实：

- `g_loadcodeinfo` 只有 0x10 字节，是 BSS 运行期表；
- `g_DSPBinBaseAddress` / `g_DSPDDRBinBaseAddress` 也是 BSS；
- `HAL_AUDSP_DspLoadCode` 从 `g_loadcodeinfo` 取 segment 地址/长度/data
  pointer，再调用 `HAL_AUDSP_DspLoadCodeSegment`；
- `MApi_AUDIO_AseSetBinAddress` / `MDrv_AUDIO_SetDspBaseAddr` 是外部
  供给 DSP base 的接口；
- utpa2k 里没有找到音频 DSP2 的静态 code 数组（只有视频 `AVD_*`）；
- Android 的 `DSP Load Code Ack timeout` 只说明 code-load ACK 未完成。

因此不能由此断定存在一个独立的 firmware 文件，可能的解释包括：

1. code 被编译/嵌入在另一个未检查的 Android 二进制或分区中；
2. 用户态 audio HAL 通过 `MApi_AUDIO_AseSetBinAddress`/ioctl 提供 buffer；
3. DSP2 有一部分 ROM/内置代码，只加载可选 overlay；
4. 主要问题其实是 SIF/IDMA/时钟/电源状态未就绪，ACK 超时并非缺文件。

要确定，需要在 Android 上对 `HAL_AUDSP_DspLoadCode`、
`HAL_AUDSP_SetDspLoadCodeInfo`、`MDrv_AUDIO_SetDspBaseAddr` 或
`MApi_AUDIO_AseSetBinAddress` 做 ftrace/kprobe，运行时读
`g_loadcodeinfo`/base 指针及调用者参数，并确认 Android 音频本身在该
DSP2 load timeout 下是否仍能输出。当前结论应改为：

**DSP2 启动/代码加载链未定位，未证明“缺独立 firmware 文件”。**

TV 当前 Android（p8 stock）；go2rtc/摄像头可用。
