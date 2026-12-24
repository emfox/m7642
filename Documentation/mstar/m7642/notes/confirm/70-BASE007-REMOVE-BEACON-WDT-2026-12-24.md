# 70 · 2026-12-24 base007-ns 删除 m7642_beacon / m7642_mark / m7642-wdt

删除内容：

- `arch/arm64/kernel/m7642-wdt.c` 整个文件；
- `CONFIG_MSTAR_M7642_BEACON` Kconfig；
- `m7642_beacon` 与 `m7642_mark` 汇编（`m7642-dtb.S` 只保留 built-in DTB）；
- `head.S`、`arch/arm64/kernel/pi/map_range.c` 中的 beacon/mark 检查点；
- `setup.c` 中 beacon 相关注释（built-in DTB 保留）；
- Makefile 中 `m7642-wdt.o` 规则。

保留：

- `MSTAR_M7642_BUILTIN_DTB`、`__m7642_dtb`；
- `m7642-handover`、`m7642-restart`、MStar spin-table SMP；
- `m7642-logdump.c` 中自己的周期 logdump beacon 和 panic timer（与
  `m7642_beacon` 不是同一套，仍属于 commit 15 的 debug instrumentation）。

删除后本机 build/image 成功，并完成实机测试：

```text
kernel 7.4.0+ #10
image md5 d45a45ad3009103664f09bbe06b6ac4d
kimage md5 0d92063940343c72022e01caed34b1fd
tip 3e6f3557340c
```

实机结果：

- boot/SSH OK；
- `mstar-drm` GOP0、`/dev/dri/card0`/`renderD128`、`/dev/fb0` OK；
- `mstar-fcie.ko`：26 个 mboot 分区；
- Weston 14 DRM backend + Pixman，1920x1080@60，输出 enabled；
- Flex Launcher 运行；
- 活跃 dmesg 中 `flip_done`/`commit wait` 超时 0 条；
- kallsyms 中无 `m7642_beacon`/`m7642_mark`/`m7642_kwdt`。

测试后已 powercycle 回 stock Android（`sys.boot_completed=1`），
tv-quiz 仍保持暂停。
