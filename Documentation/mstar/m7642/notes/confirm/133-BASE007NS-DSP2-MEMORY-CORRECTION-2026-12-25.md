# 133 · 更正：0x22a91000 不是 DSP2 代码，DSP2 在 Android 上也未运行

重新检查 `logs/android-dsp2-22a91000.hex` 首段内容：

```text
0x22a91020: 2e747061 666e6f63 00100597 010f0018
0x22a91030: 666e6f63 72756769 6e692d65 00786564
0x22a91040: 00100598 010e0018 69626564 732e6e61
0x22a91050: 6372756f 00007365 ...
```

小端解码后可见：

```text
pta conf
configure-indexed
debain.sources
preferences
```

这是 Debian/apt 文件系统字符串，不是 DSP2 code/firmware。说明 mailbox 中
`0x2a91/2/0x28` 指向的 0x22a91000 区域当前只是页面缓存/其他共享内存，
并不能证明其中是已加载的 DSP2 固件。

结合 Android 日志中的：

```text
[Utopia][AUDIO][FATAL]: (HAL_AUDIO_SET_INIT_FLAG): DSP Load Code Ack timeout
```

更合理的解释是：Android 自身也没有成功把 DSP2 code 加载/启动，mailbox
的 base/size 只是 HAL 的期望参数或预留信息。此前 note 131 的“DSP2 代码
存在”结论应被本 note 更正。

因此声音线还需要：找到真正的 DSP2 firmware 来源；解决 `DSP Load Code Ack
timeout`；不能按 0x22a91000 直接搬运当 firmware。TV 当前 Android、p8
stock；FCIE 模块可加载；go2rtc/摄像头可用。
