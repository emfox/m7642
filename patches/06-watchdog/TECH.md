# MStar M7642 watchdog technical notes

## Hardware

- Block: `0x1f006000`, compatible `mstar,msc313e-wdt`.
- Registers used by mainline `drivers/watchdog/msc313e_wdt.c`:
  - `0x00` clear/kick
  - `0x10` timeout low, `0x14` timeout high
- Clock: 12 MHz crystal (`clocks = <&xtal>`); timeout hardware count is
  seconds * 12,000,000.
- M7642 Android uses the same watchdog block, with a default 10 s vendor
  timeout; mainline driver defaults to 30 s.

## Patch

Only `drivers/watchdog/Kconfig` changes:

```text
depends on ARCH_MSTARV7 || ARCH_MSTAR || COMPILE_TEST
```

`ARCH_MSTAR` is the symbol used by the M7642 platform/DTS.  The DTS node
already exists and needs no change.

## Verification

```text
/dev/watchdog
identity = "MSC313e watchdog"
timeout = 30 -> 5 s
3 x WDIOC_KEEPALIVE
magic close 'V'
system did not reset
```

This confirms the driver probes, clock enable works, and hardware timeout
programming/ping work.  A deliberate timeout reset was not run on this test
because a WDT reset loses DRAM on this board; that is intentionally left for
a destructive test.

## Pitfalls

- Enable both `CONFIG_WATCHDOG` and `CONFIG_MSC313E_WATCHDOG`; otherwise
  `watchdog0` is absent.
- Do not leave `/dev/watchdog` open without keepalive/magic close during
  tests; the hardware will reset the TV and DRAM will be lost.
- Do not add a second M7642-specific watchdog node: this block is the existing
  MSC313e driver block.
