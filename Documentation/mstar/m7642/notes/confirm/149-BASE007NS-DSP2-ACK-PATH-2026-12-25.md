# 149 · DSP2 Load Code ACK 的完整路径与寄存器

## GetLoadCodeAck

`HAL_MAD2_GetLoadCodeAck`（0x42e190）只有一条硬件访问：

```asm
mov w0, #0x2dfc
movk w0, #0x11, lsl #16      ; w0 = 0x112dfc
bl HAL_AUDIO_AbsReadByte
```

`HAL_AUDIO_AbsReadByte(0x112dfc)` 的实现：

```asm
sub w0, w0, #0x100, lsl #12   ; 0x12dfc
add x0, base, (w0 << 1)       ; base + 0x25bf8
ldrb w0, [x0]
```

`mstar_pm_base` 为 `0x1f000000` 时，ACK 物理地址是：

```text
0x1f225bf8
```

`HAL_AUDIO_SET_INIT_FLAG` 和 `HAL_AUDIO_SeSystemLoadCode` 都要求这个
byte 等于 **0xe3**。

## SeSystemLoadCode 流程

`HAL_AUDIO_SeSystemLoadCode`（0x41ee38）：

```text
HAL_MAD2_SetDspIDMA
HAL_AUDSP_DspLoadCode(code_type = 0x49)
loop:
    ack = HAL_MAD2_GetLoadCodeAck()
    if ack == 0xe3 and two status bytes == 0xe3:
        break
    HAL_AUDIO_... delay
repeat up to 200 times
if timeout:
    HAL_MAD2_SetMcuCmd(-13)
    return 1
```

其中两个状态字节分别来自：

```text
g_audioShared/... + 0xc0<<12 + 1884
g_audioShared/... + 0x25<<12 + 3420
```

具体基址/结构还需按 `x20/x21` 指针来源继续展开；但核心条件明确：
`HAL_MAD2_GetLoadCodeAck` 的 0x1f225bf8 必须为 0xe3。

## HAL_AUDIO_SET_INIT_FLAG

`HAL_AUDIO_SET_INIT_FLAG`（0x414240）：

```text
if g_audio... == NULL: MDrv_AUDIO_SHM_Init()
ack = HAL_MAD2_GetLoadCodeAck()
if ack != 0xe3 -> 后续状态检查/超时日志
```

Android 的 `HAL_AUDIO_SET_INIT_FLAG: DSP Load Code Ack timeout` 对应这里的
0xe3 条件未满足；它不是“没有 DSP2 firmware 文件”。

## DspBootOnDDR 非 loader

`HAL_AUDIO_DspBootOnDDR`（0x4181b8）仅：

```asm
strb w0, [x1, #3376]
```

即写内部 flag；不访问 mailbox/DMA。调用者是
`_MApi_AUDIO_SetFwStatus`，不能把 `DspBootOnDDR` 当成 code loader。

## 结论

声音当前真正要解决的是：

1. 0x1f225bf8 的 0xe3 ACK；
2. `HAL_MAD2_SetDspIDMA` / `HAL_AUDSP_DspLoadCode` / SIF-IDMA 的时序；
3. `HAL_AUDIO_SeSystemLoadCode` 检查的两个状态字节。

DSP2 默认 code（`mst_codec_*`）已确认内嵌在 utpa2k.ko；不存在“缺独立
firmware 文件”的证据。TV 当前 Android，p8 stock；root loop 可用。
