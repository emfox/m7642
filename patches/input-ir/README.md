# MStar M7642 IR remote input

Current implementation of the TV infrared receiver on mainline:

```text
patches/input-ir/0001-input-mstar-ir-rca-receiver.patch
```

Based on `display-base` / `base006-ns`; adds:

- `drivers/input/misc/mstar-ir.c`: MStar M7642 RCA IR receiver input driver
- `drivers/input/misc/Kconfig` + `Makefile`: `CONFIG_INPUT_MSTAR_IR`
- `arch/arm64/boot/dts/mstar/m7642.dtsi`: `mstar,m7642-ir` node at
  `0x1f007b00`

The TV remote uses the RCA protocol (not NEC and not RC5/RC6). The driver
keeps the IR block in raw software-decode mode, polls its pulse FIFO from a
1 ms hrtimer, decodes the 24-bit RCA frame and reports Linux keycodes through
the input subsystem.

Scoped in this first input patch:

- physically/reliably receive the MStar IR receiver output;
- RCA frame validation (address inverse and command inverse);
- key table for the TCL RCA remote and the Mi Home virtual remote;
- key down/key up and repeat suppression.

Not yet in this patch:

- hardware IRQ instead of polling (currently 1 ms hrtimer);
- full remote keymap and long key-repeat semantics;
- Bluetooth remote / MTK keypad / other input devices;
- the actual event path was validated through Weston/libinput and Flex
  Launcher; the minimal chroot needed a manual udev database entry because it
  has no normal udev startup (see `TECH.md` §6).

Technical details, protocol timing, register flow and pitfalls:
[TECH.md](TECH.md).
