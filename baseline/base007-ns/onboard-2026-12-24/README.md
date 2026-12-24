# base007-ns on-device test 2026-12-24

Tested image: local current base007-ns build, image md5
`ba486889482ba1a36b254d07b965fb45`; kernel git `ce70eeb289f1` clean.

- `basic.txt`: boot log/state: 7.4.0+, DTS cmdline, /dev/dri/card0,
  renderD128, /dev/fb0, mstar-drm GOP0 + fb0 init.
- `display-live.txt`: FCIE load + 26-partition eMMC mount, Weston 14 DRM
  backend on card0 (1920x1080@60, pixman), Flex Launcher process running;
  live dmesg had zero flip_done/commit wait timeouts.
- `display-teardown-timeouts.txt`: an earlier run that actively killed
  Weston/Flex produced flip_done/commit-wait timeout messages during
  teardown; active-state run above had none.

TV restored to stock Android after testing; tv-quiz pause retained.
