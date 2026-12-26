# arm64 DTS v4 — prepared 2026-12-26

Base: Linux v7.4 final `87b69755cfd3`.

This series supersedes `01-dts` v3.  It absorbs the upstreamable DTS and
DT-binding work from the later M7642 series:

- `02-fcie`: eMMC PLL/CLKGEN0 and FCIE bindings, clock IDs and DTS nodes;
- `03-display`: display memory and simple-framebuffer;
- `04-input-ir`: RCA IR receiver node (new binding added here);
- `05-rtc`: PM RTC node (new binding added here);
- `07-gpu`: Mali GPU clock/power and GPU node (new clock and Mali bindings
  added here).

Driver code is not part of this series.  The DTS/binding hunks currently
carried by 02-07 should be dropped from those driver series when they are
rebased on v4.

Deliberately excluded:

- EMAC, USB/EHCI/PHY and logdump bring-up nodes (no upstream bindings);
- earlycon/cma bootargs (the bootloader supplies the command line).

Validation:

```text
DTB build: ARCH_MSTAR=y, mstar/m7642-ffalcon-65s535d-pro.dtb  PASS
dt-validate: PASS (only the known UART reg-shift=3 warning)
dt-doc-validate: new IR/RTC/GPU/Mali bindings PASS
```

The series was prepared with AI assistance (DeepSeek coding assistant) from
the earlier M7642 patch series.  The human submitter is responsible for
reviewing the changes and adding their own Signed-off-by.


> **2026-12-26 update:** Display parts of this v4 snapshot (display memory and
> simple-framebuffer) are superseded by `09-dts-v5`, which adds the GOP
> controller and timing and removes the simple-framebuffer fallback.
