# MStar M7642 RTC technical notes

## 1. Hardware

- RTC is in the PM block at physical `0x1f002400` (`0x1f000000 + 0x1200*2`).
- Vendor registers are **word-addressed** (`REG16(addr) = RIU_MAP + (addr << 1)`):
  - CTRL at byte offset `0x00` (16-bit)
  - FREQ_CW low at `0x04`, high at `0x08`
  - LOAD_VAL low at `0x0c`, high at `0x10`
  - MATCH low at `0x1c`, high at `0x20`
  - CNT low at `0x2c`, high at `0x30`
- PM clock control `REG_PM_CKG_RTC` is word index `0x0e44`, physical
  `0x1f001c88`; bit 2 selects the 12 MHz RTC clock.
- Value registers are 32-bit counters split into 16-bit halves **4 bytes
  apart** (not 2 bytes); the hardware counts seconds directly with
  `FREQ_CW = 12,000,000`.

## 2. Driver flow

1. Claim `pm-ckg` resource and set bit 2.
2. Reset the RTC (`CTRL` bit 0), program `FREQ_CW = 12000000`, enable the
   counter (`CTRL` bit 1).
3. `read_time`: set `READ_EN` (bit 4), wait a short hardware latch delay,
   read CNT low/high via two 16-bit reads.
4. `set_time`: write LOAD_VAL low/high, set `LOAD_EN` (bit 3).
5. Register with the RTC class; the kernel `hctosys` consumes `read_time`.

## 3. Pitfalls

- **Do not treat vendor offsets as byte offsets.** The vendor source uses
  `REG16(addr)` with `addr << 1`; using `0x1f001200` and 2-byte high halves
  reads all zero. The correct physical base is `0x1f002400` and high halves
  are at `+4`.
- **Enable `CONFIG_RTC_CLASS=y`.** `CONFIG_RTC_DRV_MSTAR_M7642=y` alone is
  dropped by olddefconfig and no `/sys/class/rtc/rtc0` appears.
- This block is **not** compatible with the upstream `rtc-msc313` register
  layout (different match/counter byte offsets and 4-byte split), so a
  separate compatible/driver is used.
- The PM clock mux must be switched to 12 MHz; otherwise the counter timebase
  is wrong.
- No alarm IRQ is described yet.  `rtc_read_alarm`/`set_alarm` are not
  implemented; adding alarm wakeup needs the PM sleep interrupt routing
  (`GIC 34`/PM sleep line in the board DTS) and is separate work.

## 4. Verification

Android stock clock before the test:

```text
/sys/class/rtc/rtc0/since_epoch = 1798095434
```

Mainline `rtc-m7642` image (`out/m7642-rtc.img`, md5
`4b9f7aa9df833c1201115ebaea49e018`):

```text
rtc epoch: 1798096944
rtc name: mstar-m7642-rtc 1f002400.rtc
rtc time: 07:22:24
dmesg: setting system clock to 2026-12-24T07:21:47 UTC
```

The epoch advances at one second per second and is consistent with the
elapsed wall time from the Android reading.
