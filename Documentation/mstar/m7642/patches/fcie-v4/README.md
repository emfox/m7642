# M7642 eMMC staging series (2026-12-22, v13)

Branch: `fcie-upstream-v13`
Worktree: `/home/emfox/coding/m7642-build/kernel/fcie-upstream-v13`
Base: `1a4cb3e` (upstream-dts-v3)

This is a **staging** tree (16 patches).  The original 13-patch reordered
series is in `../fcie-v3/`; v13 adds:

- 300 kHz test clock as a PLL clock output; CLKGEN0 no longer uses syscon;
- generic `PHY_MODE_MMC` and FCIE SDR timing support;
- SDR applied only after the bus width reaches eight bits;
- optional vmmc/vqmmc regulator lookup.

Before submission the follow-up commits need to be folded into the final
13/14-patch submission series.  The FCIE SDR path is tested on the FFALCON
board; pinctrl/chiptop hardware description and full HS200/HS400 support
remain out of scope.
