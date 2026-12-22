# PLL SDR/ATOP initialization magic values

Source of the values in the current PLL driver:

- vendor trace: `/home/emfox/coding/m7642-build/logs/fcie-mci-initscript.txt`
- vendor source: `/home/emfox/coding/m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/`
  (`hal/m7322/mmc/eMMC_platform.c`, `hal/m7322/mmc/eMMC_linux.h`,
  `drv/mmc/src/common/eMMC_hal_v5.c`)
- local implementation: `base006-ns` commit `f75e22b3c146`
  (`clk: mstar: m7642-emmc-pll: initialize the SDR PHY state`)

The vendor driver uses 16-bit registers with an index shifted by two
(`REG_OFFSET_SHIFT_BITS = 2`), so a byte offset in the Linux driver is four
times the vendor index:

```text
byte 0x024 = index 0x09     byte 0x068 = index 0x1a     byte 0x070 = index 0x1c
byte 0x080 = index 0x20     byte 0x18c = index 0x63     byte 0x1a0 = index 0x68
byte 0x1a4 = index 0x69     byte 0x1a8 = index 0x6a     byte 0x1ac = index 0x6b
byte 0x1b4 = index 0x6d     byte 0x1bc = index 0x6f     byte 0x1c0 = index 0x70
byte 0x1c4 = index 0x71     byte 0x1cc = index 0x73     byte 0x1fc = index 0x7f
```

## Mode fields cleared by `m7642_pll_mode_sdr()`

| byte | vendor reg | mask | vendor meaning |
|---|---|---|---|
| 0x024 | `reg_emmcpll_0x09` | BIT0 | `reg_emmc_rxdll_dline_en` |
| 0x068 | `reg_emmc_test` (`0x1a`) | BIT10, BIT5, BIT4 | bit10 is set only in the vendor `BYPASS` branch; bits 5:4 are set in HS200/HS400 branches |
| 0x070 | `reg_emmcpll_0x1c` | BIT8, BIT9 | vendor comment: meta issue of clk4x/skew; SDR sets bit9, HS modes set bit8 |
| 0x080 | `reg_emmcpll_0x20` | BIT9, BIT10 | `reg_sel_internal`; HS modes select internal path |
| 0x18c | `reg_emmcpll_0x63` | BIT0 | `reg_use_rxdll`; HS400 sets it |
| 0x1a0 | `reg_emmcpll_0x68` | BIT0, BIT1 | `reg_emmc_en` / `reg_emmc_ddr_en`; SDR sets bit0, HS400 sets both |
| 0x1a4 | `reg_emmcpll_0x69` | BIT4..7 | `reg_tune_shot_offset` |

## Values written in PLL probe

| byte | value | decoded meaning |
|---|---|---|
| 0x024 | 0x32 | `SetDelayLatch(7)`: bit1=LSB=1, bits4:7=(7>>1)=3; bit0 (`rxdll_dline_en`) is 0. The trace value before the vendor clear was 0x33, so this preserves the bootloader's delay-latch 7, not a constant from the vendor reset sequence. |
| 0x068 | 0x005 | `reg_emmc_test`: BIT0 = 1.8V IO enable, BIT2 = ATOP patch (`eMMC_PlatformInit`), with the common BYPASS/HS mode bits cleared |
| 0x068 | 0x405 | same register after adding BIT10; vendor sets BIT10 only in `eMMC_pads_switch(BYPASS)` |
| 0x070 | 0 | `reg_emmcpll_0x1c`: bits 8/9 clear. This is the common clear value; vendor SDR branch would set bit9. |
| 0x080 | 0 | `reg_emmcpll_0x20`: `reg_sel_internal` bits clear |
| 0x18c | 0 | `reg_emmcpll_0x63`: `reg_use_rxdll=0` |
| 0x1a0 | 0 | `reg_emmcpll_0x68`: `reg_emmc_en=0`, `reg_emmc_ddr_en=0` |
| 0x1a4 | 0 | `reg_emmcpll_0x69`: `reg_tune_shot_offset=0` (full write also clears bit3) |
| 0x1a8 | 0 | `reg_emmcpll_0x6a`: `reg_io_bus_wid=0` |
| 0x1ac | 0 | `reg_emmcpll_0x6b`: `reg_dqs_page_no=0` |
| 0x1b4 | 0 | `reg_emmcpll_0x6d`: `reg_ddr_io_mode=0` (SDR) |
| 0x1c0 | 0x00ff | after clearing BIT8 (`reg_sel_flash_32bif`) and BIT10/11 (AFIFO-related in the vendor code); low 8 bits are pre-existing state, not a named field in the vendor code |
| 0x1c4 | 0xffff | `reg_emmcpll_0x71` = `reg_tx_bps_en`, explicit vendor write `0xffff` |
| 0x1cc | 0xffff | `reg_emmcpll_0x73` = `reg_rx_bps_en`, explicit vendor write `0xffff` |
| 0x1fc | 0x0800 | `reg_emmcpll_0x7f` after clearing bits 1,2,3,8,9,10 (`reg_afifo_wen`); bit11 remains set. The vendor code does not name bit11. |
| 0x1bc | 0x0004, then 0x0007 | `reg_emmcpll_0x6f` macro reset: bits0/1 are the 8-bit/32-bit macro resets (vendor clears then sets them); bit2 is pre-existing state. The trace shows 4->7 because the macro-reset pulse is clear/set on bits0/1. |

## Important finding: the trace is BYPASS, not SDR

Trace steps 1-25 correspond to `eMMC_PlatformInit()` followed by
`eMMC_pads_switch(BYPASS)`:

- `FCIE_DDR_MODE = 0x6400` = `BIT_PAD_IN_SEL_SD | BIT_FALL_LATCH |
  BIT_CLK2_SEL`, exactly the vendor `BYPASS` branch;
- `reg_emmc_test = 0x405` includes BIT10, which the vendor code sets only in
  `BYPASS`;
- `pads_switch(SDR)` would instead clear BIT10 and set
  `reg_emmcpll_0x1c` BIT9 and `reg_emmcpll_0x68` BIT0.

The PLL driver's function is named `m7642_pll_mode_sdr()` and the commit says
"SDR PHY state", but the values it writes are the vendor **BYPASS/initial
ATOP** sequence. The later FCIE driver's `hw_init()` also writes
`DDR_MODE=0x6400`.  This naming and the actual mode need to be resolved
before upstream.

## Upstream implications

1. Many "magic values" are not independent hardware constants: they are
   read-modify-write results or residual bootloader state (notably 0x32,
   0x00ff, 0x0800 and the 0x4->0x7 macro-reset trace).
2. The PLL binding declares `reg = <0x1f247e00 0x100>`, but the probe writes
   offsets up to `0x1fc`. The block must be described as `0x200` bytes, or
   the ATOP/SDR registers must be split into a separately described block.
3. SDR/ATOP PHY initialization belongs in a documented PHY/MMC sequence, not
   as an opaque clk driver probe side effect.
4. The values are useful evidence for a vendor trace, but current comments
   and commit messages overstate them as "SDR" constants.

## BYPASS vs SDR in vendor mstar-mci

Vendor `mstar_mci_set_ios()` selects the pad/macro mode by MMC timing:

```text
MMC_TIMING_LEGACY -> eMMC_pads_switch(FCIE_eMMC_BYPASS)
MMC_TIMING_MMC_HS -> eMMC_pads_switch(FCIE_eMMC_SDR)
MMC_TIMING_MMC_DDR52 / UHS_DDR50 -> FCIE_eMMC_DDR
MMC_TIMING_MMC_HS200 -> FCIE_eMMC_HS200
MMC_TIMING_MMC_HS400 -> FCIE_eMMC_HS400
```

The trace in `fcie-mci-initscript.txt` stops before command traffic and
therefore records the initial `eMMC_PlatformInit()`/`BYPASS` state, not the
later HS mode switch.

| item | BYPASS | SDR |
|---|---|---|
| FCIE DDR_MODE bits | `PAD_IN_SEL_SD | FALL_LATCH | CLK2_SEL` = `0x6400` | `8BIT_MACRO_EN` (BIT7) after common clear |
| PLL reg_emmc_test (byte 0x68) | BIT10 set (`0x405` with 1.8V/ATOP bits) | BIT10 clear |
| PLL reg_emmcpll_0x1c (byte 0x70) | BIT9 clear | BIT9 set (clk4x/skew meta) |
| PLL reg_emmcpll_0x68 (byte 0x1a0) | emmc_en/ddr_en clear | `reg_emmc_en` BIT0 set |
| use | initial/legacy and low-speed identification | 8-bit single-data-rate HS52 |

The current local `mstar-fcie` driver writes the BYPASS `DDR_MODE=0x6400`
once in `hw_init()` and its `set_ios()` only updates clock, bus width and
block timeouts; it never performs the vendor SDR branch.  The current PLL
probe likewise writes BYPASS values.  This explains why the local card can
enumerate while the code is not actually using the vendor HS SDR path.


## 2026-12-22 implementation result

The vendor SDR branch was implemented in the FCIE host through the PLL
syscon regmap and tested on the FFALCON board.  Two variants were tried:

- SDR PLL bits with BYPASS `DDR_MODE`: HS switch failed with `-ETIMEDOUT`
  (`-110`);
- BYPASS PLL bits with `DDR_MODE` 8-bit macro (`0x80`): HS switch failed
  with `-16`.

Keeping BYPASS for both legacy and HS52 (the state seen in the vendor
working dump `fcie-fullblock-mci.txt`) succeeds:

```text
mmc0: new high speed MMC card at address 0001
mmcblk0: BJTD4R 29.1 GiB
```

The final implementation therefore:

- removes ATOP/SDR initialization from the PLL clock driver;
- gives the FCIE host the PLL regmap and performs the vendor common clear /
  BYPASS setup;
- widens the PLL reg range to `0x200`;
- leaves the SDR macro path disabled until the missing PHY behavior is
  understood.
