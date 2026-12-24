# MStar M7642 PM RTC driver

```text
patches/rtc-m7642/0001-rtc-mstar-m7642.patch
```

Adds `drivers/rtc/rtc-mstar-m7642.c`, its Kconfig/Makefile entry, and the
`mstar,m7642-rtc` DT node.  The block is the MStar PM-domain RTC, with an
external 12 MHz crystal and word-addressed 16-bit registers.

Current verified support:

- read RTC seconds (`/sys/class/rtc/rtc0/since_epoch`);
- set RTC seconds (`hwclock`/`RTC_SET_TIME`);
- initialisation of the 12 MHz clock mux and counter;
- `hctosys` reads the hardware clock at boot;
- alarm/wakealarm (`/sys/class/rtc/rtc0/wakealarm`) through the PM sleep IRQ
  (GIC 33 / `mst_intc` child 1);
- RTC IRQ handler and alarm clear.

Not included yet: system suspend/resume state management and wake-source
policy (`device_init_wakeup` is enabled, IRQ is wired).

Technical details and pitfalls: [TECH.md](TECH.md).
