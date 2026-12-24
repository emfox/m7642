# base007-ns on-device tests 2026-12-24

## Current 19-patch image (beacon/mark/kernel-wdt removed)

Tested image `d45a45ad3009103664f09bbe06b6ac4d`, kernel `7.4.0+ #10`,
tip `3e6f3557340c`.

- `nobeacon-basic.txt`: boot/DRM/fb0 state.
- `nobeacon-display-live.txt`: FCIE + p26 mount + Weston 14 DRM/pixman +
  Flex Launcher, live dmesg 0 flip timeouts.
- `nobeacon-final.txt`: 26-partition eMMC, running weston/flex processes,
  kallsyms has no m7642_beacon/m7642_mark/m7642_kwdt symbols.

Earlier 21-patch image test (ba486) is preserved in `basic.txt`,
`display-live.txt`, `display-teardown-timeouts.txt`.
TV restored to stock Android; tv-quiz pause retained.
