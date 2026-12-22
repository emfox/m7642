# Android vs Linux SC/TG register difference probe (2026-12-22)

Goal: use no-eye register diffs to find what starts STGEN/SC scan.

## Method

- Android: 32-bit LD_PRELOAD probe `tools/host/andprobe/probe_dump.c`, reading
  `0x1F260000..0x1F268000` through `/dev/miomap` (read-only).
- Linux: static `tools/host/reg-dump.c` reading the same RIU range through
  `/dev/mem` on the display test image.

Dumps saved in `m7642-build/analysis/` (not committed binaries):
`android-sc-dump.txt`, `linux-sc-dump.txt`.

## Result

656 of 8192 16-bit words differed between Android running display and Linux
test image (with gflip+pnl loaded).  Key visible differences included:

| Address | Android | Linux | Note |
|---|---:|---:|---|
| `0x1F26000C` | `0x1400` | `0x3400` | bit13 difference |
| `0x1F264004` | `0x0201` | `0x0001` | SC window/config |
| `0x1F264040` | `0x2C01` | `0x2001` | SC main-window enable |
| `0x1F26407C` | `0x40F2` | `0x00E2` | bit14/bit4 difference |
| `0x1F262014` | `0x0FA7` | `0x0001` | PNL `MDrv_XC_3D_LoadReg` overwrote it to 1 |
| `0x1F26201C` | `0x0896` | `0x0000` | same 3D-table overwrite |
| `0x1F262148` | changes (STGEN) | constant `0x2202` | validated Android frame flag |

## Follow-up writes (Linux)

1. Loaded `mstar-pnl` with `apply_3d=0` so the bootloader timing values stayed:
   ```text
   0x1F262014=0x0FA7
   0x1F26201C=0x0896
   ```
   Result: GOP0/GOP2 still ~60 Hz; `0x1F262148` still 0 Hz.
2. Wrote visible SC values:
   ```text
   0x1F260018=0xF800
   0x1F264004=0x0201
   0x1F264040=0x2C01
   0x1F26407C=0x40F2
   0x1F26000C=0x1400
   ```
   Result: system alive; `0x1F262148` still 0 Hz.

## Conclusion

- The 3D load-register table was definitely clobbering bootloader timing values on
  this board, so `apply_3d=0` is an important safe mode for no-eye tests.
- Even with those timing values restored and all obvious Android SC visible-bit
  values matched, STGEN still does not toggle.
- Therefore the missing gate is not a single visible SC/TG register; it is likely
  vendor `MDrv_SC_Open/Activate` / private command-queue state or the
  `MHal_PNL_Init_XC_Clk` startup sequence.
- STGEN `0x1F262148` remains the best no-eye success indicator because Android
  normal display state has periodic changes there.
