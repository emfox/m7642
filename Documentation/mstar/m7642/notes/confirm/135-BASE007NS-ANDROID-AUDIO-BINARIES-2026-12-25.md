# 135 · Android 音频二进制与 DSP2 firmware 边界

Android 上确认：

```text
/vendor/lib/modules/utpa2k.ko      已加载（mik/misck 等依赖）
/vendor/lib/modules/mik.ko         已加载
/vendor/bin/aiaq_audio             AI audio，服务 stopped
/vendor/bin/hw/mstar.hardware.audio@2.0-service
/system/bin/dsp_dev_main           mbf.bin/feature.bin
/system/bin/dspcap
/system/bin/bd_dsp_flash_tool
/vendor/lib/libaudioparser.so      只做 audio parsing
/system/lib/libbddspdev.so         Broadcom DSP bin loader
```

- `utpa2k.ko` 中的 `HAL_MAD2_SetMemInfo` / `HAL_MAD2_RebootDsp` 仍是
  DSP2 mailbox / 启动路径的明确参考；
- 在 `/system`、`/vendor` 没找到 DSP2 的明显 firmware 文件；`dsp_dev_main`
  引用的 `mbf.bin`/`feature.bin` 也不在系统里；
- `libbddspdev.so` 是 Broadcom DSP 的 load/upgrade 工具，不应直接当作
  MStar MAD DSP2 firmware；
- Android 自身 `DSP Load Code Ack timeout` 说明 DSP2 加载链在厂方系统上
  也未必成功，至少不能按 0x22a91000 dump 直接当 firmware。

因此 sound 线当前两个关键事实：

1. mailbox 写入者已定位为 `HAL_MAD2_SetMemInfo`；
2. 真正的 DSP2 code/firmware 来源未定位，Android 侧也没有可用 firmware
   文件。

TV 当前 Android（`sys.boot_completed=1`），p8 stock；FCIE 模块可加载；
go2rtc/摄像头可用。GPU 未解决，HDMI RX 初始化在 utpa2k 闭源模块。
