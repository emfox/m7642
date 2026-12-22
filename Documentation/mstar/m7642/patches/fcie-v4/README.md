# M7642 eMMC staging series (2026-12-22, v13)

Branch: `fcie-upstream-v13`
Worktree: `/home/emfox/coding/m7642-build/kernel/fcie-upstream-v13`
Base: `1a4cb3e` (upstream-dts-v3)

This is a **staging** tree (17 patches).  The original 13-patch reordered
series is in `../fcie-v3/`; v13 adds:

- 300 kHz test clock as a PLL clock output; CLKGEN0 no longer uses syscon;
- generic `PHY_MODE_MMC` and FCIE SDR timing support;
- SDR applied only after the bus width reaches eight bits;
- optional vmmc/vqmmc regulator lookup;
- safer SG block-size handling.

Before submission the follow-up commits need to be folded into a clean
submission series.  The FCIE SDR path, multi-block reads and module reload
are tested on the FFALCON board; pinctrl/chiptop hardware description and
HS200/HS400 support remain out of scope.
