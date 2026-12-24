# 73 · 2026-12-24 base007-ns 加入 RTC / IR / watchdog

在 `base007-ns` 19-patch 序列后追加 3 个独立功能（base007 不改）：

```text
0020 rtc: mstar: add M7642 PM RTC driver
0021 input: mstar: add M7642 RCA IR remote receiver
0022 watchdog: msc313e: allow building on ARCH_MSTAR
```

- RTC：DTS rtc node + `rtc-mstar-m7642.c` + RTC Kconfig/Makefile；
- IR：`mst_intc_fiq` + `mst_intc` IRQ + `mstar-ir.c` + input misc Kconfig/Makefile；
- watchdog：只修改 `MSC313E_WATCHDOG` Kconfig 依赖以允许 `ARCH_MSTAR`；DTS 复用已有 `mstar,msc313e-wdt` 节点。

配置：

```text
CONFIG_INPUT_EVDEV=y
CONFIG_INPUT_MISC=y
CONFIG_INPUT_MSTAR_IR=y
CONFIG_RTC_CLASS=y
CONFIG_RTC_DRV_MSTAR_M7642=y
CONFIG_RTC_HCTOSYS=y
CONFIG_RTC_SYSTOHC=y
CONFIG_WATCHDOG=y
CONFIG_MSC313E_WATCHDOG=y
```

标准 workflow 构建通过：

```text
tools/host/ws.sh build base007ns
tools/host/ws.sh image base007ns
image_size 0xd90000
kimage 194bda020250d1b49326f3cea8521896
image md5  (见 baseline/base007-ns/fingerprints.txt)
kernel git 364a51b36f0e clean
```

本次只做本机编译/打包，尚未再上机测试；之前上机实测的是 19-patch 镜像。
