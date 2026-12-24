# base007-ns RTC / IR / watchdog on-device test 2026-12-24

Standard flow:
  tools/host/ws.sh verify base007ns
  image md5 ae818548136a7bdd34cef23acc2450ed
  kernel 7.4.0+ #14 SMP PREEMPT Thu Dec 24 23:25:00 CST 2026

Results:
- RTC: /sys/class/rtc/rtc0 is mstar-m7642-rtc; since_epoch 1798126063;
  date UTC consistent with hctosys; wakealarm +6s triggered PM IRQ
  (mstar-rtc count 0 -> 1) and cleared wakealarm.
- watchdog: /dev/watchdog, identity MSC313e watchdog, GETTIMEOUT=30,
  SETTIMEOUT=5, three KEEPALIVE, magic close succeeded; system stayed up.
- IR: MStar M7642 IR Receiver registered as event0 (kbd), IRQ line
  mst-intc 2 Level mstar-ir present; Mi Home cloud send returned ok for
  RIGHT/HOME/POWER, but mstar-ir IRQ count stayed 2 and evdev read returned
  0 bytes in this session. Driver/input/IRQ registration verified; physical
  IR emitter/receiver path not confirmed in this run.
TV restored to stock Android; tv-quiz still paused.
