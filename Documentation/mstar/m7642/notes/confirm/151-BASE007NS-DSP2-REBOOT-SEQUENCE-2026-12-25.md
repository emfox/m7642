# 151 · HAL_MAD2_RebootDsp 完整序列与寄存器

## 完整函数流

`HAL_MAD2_RebootDsp`（0x42e8b0）：

```text
w20 = HAL_SIF_GetDspCodeType()
w21 = HAL_AUDIO_GetDsp2CodeType()
g_audioShared+1336 状态检查（>1 时打印）
HAL_MAD2_RSTMAD_DisEn_MIUREQ
MsOS_DelayTask(2)
if state <= 3:
    HAL_SIF_SendCmd(0x44, 0, 0)
    HAL_MAD2_SetMemInfo
    HAL_AUDSP_DspLoadCode(w20)
    HAL_AUDSP_DspLoadCode(w21)
    HAL_AUDSP_DspLoadCode(0x4d)
    HAL_AUDIO_SeSystemLoadCode   # 内部 DspLoadCode(0x49), retry ACK
    if g_audioShared+456 == 1:
        HAL_SIF_SetDspCodeType(-1)
        HAL_SIF_SetSystem(HAL_SIF_GetDspCodeType())
    HAL_SIF_SendCmd(0x44, 1, 0)
    MsOS_DelayTask(500)
```

注意 `HAL_AUDIO_SeSystemLoadCode` 内部又调用
`HAL_AUDSP_DspLoadCode(0x49)`，并重试 `HAL_MAD2_GetLoadCodeAck()` 最多
200 次；所以 code type 至少涉及 `w20`、`w21`、`0x4d`、`0x49`。

## 相关寄存器（PMIO 物理 = 0x1f000000 + offset*2）

```text
HAL_MAD2_SetDspIDMA:
    HAL_AUDIO_AbsWriteMaskByte(0x112a80, 0xff, 0x03)
    -> physical 0x1f225500, mask 0x03, value 0xff

HAL_MAD2_RSTMAD_DisEn_MIUREQ:
    AbsWriteMaskReg(0x112aa0, 0x40, 0x40)
    AbsWriteMaskReg(0x112aa0, 0x80, 0x80)
    Delay(1)
    AbsWriteMaskReg(0x112aa0, 0x80, 0)
    AbsWriteMaskReg(0x112aa0, 0x40, 0)
    -> physical 0x1f225540

HAL_MAD2_SetMcuCmd(cmd):
    AbsWriteMaskReg(0x112ddc, 0xffffff00, (cmd&0xff)<<8)
    -> physical 0x1f225bb8
    cmd==0xf3 额外写 0x112e9e / 0x1629e?（实为 0x16<<16|0x39e）

HAL_MAD2_GetLoadCodeAck:
    AbsReadByte(0x112dfc) -> physical 0x1f225bf8
    期望 0xe3
```

## 当前实测

Android 上：

```text
0x1f225bf8 = 0x00
```

`HAL_AUDIO_SeSystemLoadCode` 的 ACK 检查因此失败，日志
`DSP Load Code Ack timeout`；这不是 firmware 文件缺失。

下一步可用上述完整序列做最小 mainline DMA/SIF 测试，先确认
`0x1f225bf8` 何时变为 0xe3，再确定 code type 0x49/0x4d 与
`mst_codec_*` 表项的对应关系。
