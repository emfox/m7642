# 71 · 2026-12-24 base007-ns 标准 ws.sh 流程验证

按 `WORKFLOW.md` 的标准命令：

```sh
tools/host/ws.sh build base007ns
tools/host/ws.sh image base007ns
tools/host/ws.sh verify base007ns
```

- 默认内核源码 `~/coding/m7642-build/kernel/linux-full` 检出在 base007-ns
  commit `3e6f3557340c`，不再用 `MSTAR_SRC` 环境覆盖。
- 镜像 `a1b7e20e4e5b3a69540afb3af45f54d0`；
  kimage `1af8f1e5dc2302b67d44bc64ff60f8d9`。
- `ws.sh verify` 结果：`wait-boot: debian 192.168.10.61`（initramfs SSH）。
- 补充 SSH 检查：
  - kernel 7.4.0+ #12；
  - display：`/dev/dri/card0`、`renderD128`、`/dev/fb0=mstar-drmdrmfb`，
    `mstar-drm` GOP0 init；
  - FCIE：`insmod mstar-fcie.ko`，26 个 mboot 分区，`/dev/mmcblk0p26` 存在。
- 标准 run 记录在
  `work/base007ns/runs/20261224-222742`；副本归档在
  `baseline/base007-ns/onboard-standard-20261224/`。

另修复标准 `ws.sh verify` 在本机 Android 上的两个阻塞点：

1. `su -c` 在当前 Android su 实现下仍是 shell uid，改为 `su -p -c`；
2. 直接写 `/dev/block/by-name/misc` 被 SELinux 拒绝，改用 Android 自带的
   `adb shell reboot recovery` 设置 BCB。

测试结束后用标准 `tools/host/powercycle` 恢复 stock Android，`tv-quiz` 保持暂停。
