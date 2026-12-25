# 129 · 找到 DSP2 mailbox 真正写入者：HAL_MAD2_SetMemInfo

在 Android 已加载的 `utpa2k.ko` 中，DSP2 mailbox 不是用户态盲写，而是
HAL 初始化路径明确写入。

## 1. HAL_MAD2_SetMemInfo

反汇编 `HAL_MAD2_SetMemInfo`（0x42e23c）见过：

```text
HAL_AUDIO_AbsWriteReg(0x112a90, 基址低 16 位)
HAL_AUDIO_AbsWriteMaskByte(0x112ac0, 位 16..19, 0xf)
HAL_AUDIO_AbsWriteMaskReg(0x112a20, 0x40/0x80/... 电源位)
HAL_AUDIO_AbsWriteReg(0x112d82, 0)
HAL_AUDIO_AbsWriteReg(0x112d84, 0x28)
```

这些偏移对应 DSP2 mailbox，最终物理读取值：

```text
0x1f225520 (0x2a90) = 0x2a91
0x1f225580 (0x2ac0) = 2
0x1f225b04 (0x2d82) = 0
0x1f225b08 (0x2d84) = 0x28
```

与 Android mailbox 实测一致；0x22a91/2/0x280000 解释了 DSP2 base/size。

## 2. DSP2 reboot 顺序

`MDrv_MAD2_RebootDsp -> HAL_MAD2_RebootDsp`：

```text
HAL_SIF_GetDspCodeType
HAL_AUDIO_GetDsp2CodeType
HAL_MAD2_SetMemInfo
HAL_AUDSP_DspLoadCode(0x4d)
HAL_AUDIO_SeSystemLoadCode
HAL_SIF_SendCmd(0x44, 0, 0)
MsOS_DelayTask(2)
...
HAL_SIF_SendCmd(0x44, 1, 0)
MsOS_DelayTask(500)
```

`HAL_MAD2_SetMemInfo` 本身会做 0x2a20 的 0x40/0x80 脉冲、
0x2d84=0x28、0x2cb2=1 等寄存器初始化；`HAL_AUDSP_DspLoadCode`
完成 DSP code 加载。

## 3. 意义

这给出了可移植的 DSP2 启动框架：不是简单给 mailbox 写 4 个值，而是
`HAL_MAD2_SetMemInfo` + `HAL_AUDSP_DspLoadCode` + SIF 命令/延迟序列。
下一步需要从 Android 内存/DSP2 code 表确认 firmware 源和搬运方式，
再考虑最小 mainline DSP2 启动；但至少已定位到真正的 HAL 代码路径。

TV 当前 Android（FCIE/BCB 恢复后）；p8 stock；utpa2k.ko 已确认加载。
