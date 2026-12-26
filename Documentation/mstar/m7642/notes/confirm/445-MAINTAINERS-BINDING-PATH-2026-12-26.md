# 445 · MAINTAINERS 增加 arm/mstar binding 路径

`ARM/MSTAR ARM64 TV SoC SUPPORT` 现在包含：

```text
F: Documentation/devicetree/bindings/arm/mstar/
F: arch/arm64/boot/dts/mstar/
```

v4 已重新生成，cover 的 changes 增加：

```text
 - add the arm/mstar binding path to MAINTAINERS
```

`get_maintainer.pl` 对 binding 和 DTS 路径现在会列出 Emfox Zhou，
同时仍列出 DT maintainers 和 linux-arm-kernel/devicetree 列表。

含义：

- `F:` 只是把路径映射到该 MAINTAINERS 条目；
- `M:` 表示 Emfox 是 maintainer，未来这两类路径的 patch 会被 Cc，
  社区期望其 review/ack；
- 这不是“没有你的 Ack 就不能合入”的硬门槛；arm-soc/DT maintainers
  仍可 review/apply，长期不回应时其他 maintainer 也可能继续推进；
- 如果只想做 reviewer 而不是 maintainer，应使用 `R:` 而不是 `M:`。
