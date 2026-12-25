# 148 · 从 utpa2k.ko 提取 mst_codec DSP code

从 `utpa2k.ko` 的 `.data` 提取所有 `mst_codec_*` 符号，保存在：

```text
m7642-build/analysis/audio-dsp2/code/
```

共 16 个 code blob，4.6 MB。默认 DSP2 加载表引用的代码块：

```text
mst_codec_dec_pm1    0x18   md5 a61b9fc0daf1adad267458f4e07308d8
mst_codec_dec_pm2    0x27   md5 c2cebbd33ee6c0edc7beef3780c9e42e
mst_codec_dec_pm3    0x09   md5 841a35e4d8560517c74618abf39a0cbe
mst_codec_pm1        0x4704 md5 eb45ffbda1fd99d7f0b76c733d449eae
mst_codec_pm2        0x2b2  md5 c35af7be13a39acb4b07295442be53b0
mst_codec_pm3        0x1c59 md5 71d939dabdb4e6a7d3d8787615fc9ce5
mst_codec_pm4        0x09   md5 10abeb08b4c5572c97847b6cab4940fe
mst_codec_sif_btsc_pm1/pm2/pm3
mst_codec_sif_palsum_pm1/pm2/pm3
```

另外两个大块：

```text
mst_codec_r2          0x294ecc md5 a763e2decbb2ef651f8caae4b9ab26b4
mst_codec_r2_MS12V22  0x1ddef4 md5 b5c5ab2a897dbebf6901919245cc21e8
```

`mst_codec_*` 的数据首字节多为 `01 01 00 ...`，`file` 会误判成
PDP-11/ldp，格式上应按 DSP 原始 code blob 处理。`mst_codec_r2` 两块首
字节为 0，仍需确认它们在图中的使用方式；默认 `HAL_AUDSP_DspLoadCode`
表已明确引用前面的 `dec/pm/sif` 块。

这进一步推翻了“缺外部 DSP2 firmware 文件”的判断：至少默认加载表使用
的 code 已在 `utpa2k.ko` 内。后续重点变为加载/握手路径与 ACK 条件，而
不是找 firmware 文件。
