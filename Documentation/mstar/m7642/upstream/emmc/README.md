# eMMC / MStar bootloader partition table — patch set for upstream

Status as of 2026-11-30.  **One patch is ready; the rest is deliberately excluded.**

## Included

### `0001-block-add-a-partition-parser-for-MStar-mboot-tables.patch`

Adds `block/partitions/mstar.c` plus its Kconfig/Makefile/`check.h`/`core.c` glue
(126 lines total).  The TV's bootloader keeps its own partition table in a
vendor-specific sector instead of a GPT or a DOS label, so without this the
kernel sees no partitions on the eMMC at all.

Why it is upstreamable as-is:

* it is a normal `block/partitions` backend, selected by Kconfig, tried only
  when no other parser matched;
* no MStar SoC code is referenced;
* it is testable on any block device: `dd` a copy of the vendor table onto a
  loop device or a USB stick and check `lsblk` / `/proc/partitions`.

Measured facts it rests on (vendor kernel, 2026-11-27):

```
LBA0 tail = d4 28        -> no 0x55aa, so no MBR
LBA1      = 40 58 00 00  -> not "EFI PART", so no GPT
```

## Excluded on purpose

| What | Why not upstream |
|---|---|
| `drivers/mmc/host/mstar-mci/*` (**15,024 lines**) | vendor HAL port (`eMMC_hal_v5.c`, `eMMC_prg.c`, …). Would need to be rewritten against the MMC host framework before it can be submitted. |
| `arch/arm64/kernel/m7642-emmc-wtest.c` | bring-up self-test, opt-in via bootargs. Not a feature. |
| `drivers/mmc/core/block.c` hook (`strstr(saved_command_line, "m7642_emmc_wtest")`) | board-specific hook inside MMC core. Must never be submitted. |
| `CONFIG_M7642_DISABLE_CACHE` | workaround switch for this eMMC part; belongs in the driver rewrite, not in a Kconfig knob of its own. |

## Before sending

1. **Author identity** — the patch currently says `emfox <emfox@localhost>`.
   Replace with a real address and add the `Signed-off-by` you intend to sign.
2. **Binding** — `Documentation/devicetree/bindings/mmc/mstar,mci.yaml` does not
   exist yet. Needed once the driver is submitted (the parser itself needs none).
3. **Reword check** — the subject was rewritten from the original
   `arm64: m7642: add an MStar (mboot) partition table parser`; the commit body
   still cites this board's measurements, which is intentional (upstream likes
   evidence), but trim anything that reads like a lab notebook.
4. **Test recipe** — put a copy of the vendor table at the right offset of a
   loop device and check that the expected 26 partitions appear.

## How to work with this directory

```bash
# regenerate from the kernel tree
cd ~/coding/m7642-build/kernel/linux-git
git format-patch -1 2a9386522 -o ~/coding/m7642/Documentation/mstar/m7642/upstream/emmc

# verify it applies to a clean mainline checkout
git -C /path/to/clean/linux am --check .../0001-*.patch
```
