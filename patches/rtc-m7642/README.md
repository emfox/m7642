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
- `hctosys` reads the hardware clock at boot.

Not included yet: alarm interrupt, PM sleep wakeup IRQ, suspend/resume.

Technical details and pitfalls: [TECH.md](TECH.md).
