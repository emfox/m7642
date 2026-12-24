# 68 · 2026-12-24 base007-ns 上机实测

测试 image：

```text
local build md5 ba486889482ba1a36b254d07b965fb45
kimage md5     c201c80c04a14d022c1dd72169c9664c
kernel        7.4.0+ #6 SMP PREEMPT Thu Dec 24 21:40:35 CST 2026
kernel git    ce70eeb289f1 clean
```

安装到 TV p26 `/data/local/root/boot/our.img` 后，从 recovery 启动
mainline；测试完成后 powercycle 回 stock Android，Android
`sys.boot_completed=1`，tv-quiz 仍暂停。

## 结果

- 串口和 SSH 正常；cmdline 为
  `console=tty0 console=ttyS0,115200n8 earlycon m7642_emac_late cma=32M`；
- `mstar-drm` GOP0 初始化成功，`/dev/dri/card0`、`renderD128`、
  `/dev/fb0`（`mstar-drmdrmfb`）存在；
- `insmod mstar-fcie.ko` 成功，挂载 `/dev/mmcblk0p26`（ro）得到
  29 个分区节点（含 26 个 mboot 分区）；
- chroot Debian/Weston 14：DRM backend + Pixman，识别
  `1920x1080@60`，输出 enabled，desktop-shell 启动；
- Flex Launcher 进程保持运行（`flex_alive=yes`）；
- 活跃运行态 dmesg 中 `flip_done` / `commit wait` 超时为 **0** 条；
  plane 约 60Hz 交替使用两块 CMA buffer。

## 备注

一次主动 kill Weston/Flex 的早期脚本运行中，在停止阶段捕获到
`flip_done timed out` / `commit wait timed out` 日志；使用“保持运行、
不 kill”的活跃态复测时 dmesg 超时数为 0。日志保留在：

```text
baseline/base007-ns/onboard-2026-12-24/
  basic.txt
  display-live.txt
  display-teardown-timeouts.txt
```

基线元数据与指纹已更新为实测 image。
