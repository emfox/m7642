# display-upstream-dts

Upstream-style first batch for the MStar M7642 / FFALCON 65S535D Pro
display work, based on Linux v7.4.

- 0001-0004: existing upstream DTS v3 base (vendor prefix, arm binding,
  M7642 SoC DTSI, FFALCON board DTS).
- 0005: display memory reservations + simple-framebuffer / fbcon bootargs
  for the FFALCON board, using the generic simple-framebuffer binding.

Validated locally by building
`arch/arm64/boot/dts/mstar/m7642-ffalcon-65s535d-pro.dtb` with
`ARCH_MSTAR=y`.  No TV operation.

No new MStar display-controller binding is added here; that belongs with
the DRM/KMS driver cleanup series.
