# 131 · DSP2 基址 0x22a91000 内存确实包含代码/数据

用 Android root `probeRW` 从 `0x22a91000` 按 0x40000 分块 dump DSP2
区域，输出到 `logs/android-dsp2-22a91000.hex`（2.6 MB 文本，约 48,560
行）。开头地址 `0x22a91000` 的内容例如：

```text
0x22a91000: 00100595 0201000c 0000002e 00100590
0x22a91010: 0202000c 00002e2e 00100596 01080010
0x22a91020: 2e747061 666e6f63 00100597 010f0018
```

不是全零，说明 mailbox 指向的 `base=0x22a91000` / `size=0x280000`
确实存放了 DSP2 的代码/数据（或至少厂商预置的 firmware 区域）。

这与 `HAL_MAD2_SetMemInfo` 写入的：

```text
0x2a90 = 0x2a91  (base 编码)
0x2ac0 = 2
0x2d82 = 0
0x2d84 = 0x28  (size 0x280000)
```

一致。

## 下一步

1. 需要更可靠地 dump 完整 0x280000（目前输出文本可能被 probeRW 的分块/
   输出长度截断；需用更小 chunk 校验首尾与 md5）；
2. 在 mainline 里找到/保留同一段物理内存，把 DSP2 firmware 放回
   `0x22a91000`（或按 HAL 改 base）；
3. 实现 vendor `HAL_MAD2_RebootDsp` 的 mailbox/控制序列：
   `HAL_MAD2_SetMemInfo` -> `HAL_AUDSP_DspLoadCode` ->
   `HAL_AUDIO_SeSystemLoadCode` -> `HAL_SIF_SendCmd(0x44,...)`；
4. 之后再接 ALSA/MAD PCM 输出。

目前 TV Android（`sys.boot_completed=1`），p8 stock，FCIE 模块可加载；
DSP2 mailbox 在 Android 非零、mainline 全零的根因已从“用户态写 mailbox”
细化为“firmware 位于 0x22a91000 + HAL_MAD2_RebootDsp 未执行”。
