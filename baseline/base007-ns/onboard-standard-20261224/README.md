# Standard ws.sh verification 2026-12-24

- Image built with standard `tools/host/ws.sh build base007ns` and
  `tools/host/ws.sh image base007ns` (default source: detached base007-ns
  commit 3e6f3557340c in linux-full).
- Installed/booted with `tools/host/ws.sh verify base007ns`.
- wait-boot: debian 192.168.10.61 (base007-ns initramfs SSH).
- SSH, FCIE module (26 mboot partitions), and display module (mstar-drm
  GOP0, card0/renderD128, fb0=mstar-drmdrmfb) verified.
- Run record: work/base007ns/runs/20261224-222742.
- TV restored to Android through standard powercycle; tv-quiz paused.
