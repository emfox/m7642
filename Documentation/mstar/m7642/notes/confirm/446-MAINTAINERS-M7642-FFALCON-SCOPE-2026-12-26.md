# 446 · MAINTAINERS 收窄到 M7642 / FFALCON 65S

不再用 `Documentation/devicetree/bindings/arm/mstar/` 和
`arch/arm64/boot/dts/mstar/` 目录通配，因为：

- `mstar.yaml` 是 MStar platforms 共享 binding，含 infinity/infinity2m/
  infinity3/mercury5/m7642；
- 目录通配会覆盖其它 MStar mxxx DTS/binding。

现在条目为：

```text
ARM/MSTAR M7642 TV SoC SUPPORT
M: Emfox Zhou <emfox@debian.org>
L: linux-arm-kernel@lists.infradead.org
S: Maintained
F: arch/arm64/boot/dts/mstar/m7642-ffalcon-65s*
F: arch/arm64/boot/dts/mstar/m7642.dtsi
```

效果：

- 其它 MStar mxxx 文件不匹配 Emfox；
- FFALCON 65S 系列 DTS 匹配；
- M7642 SoC DTS 匹配；
- `mstar.yaml` 不再匹配 Emfox（它是共享 MStar binding，M7642 的
  binding 改动由 Daniel/DT maintainers 继续 review）。
