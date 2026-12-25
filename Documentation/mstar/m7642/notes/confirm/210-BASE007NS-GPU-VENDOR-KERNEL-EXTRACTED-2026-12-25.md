# 210 · 从 V8 升级包提取 vendor kernel 并恢复符号

按用户提示，本地完整升级包：

```text
/home/emfox/coding/m7642-build/firmware/V8-T652T03-LF1V147.bin (46MB)
```

中有两个 `ANDROID!` 容器：

```text
offset 40960    boot，ramdisk_size=0x75d1f1
offset 27512832 recovery，ramdisk_size=0
```

两个容器 kernel_size 均为 `0x12d4a00`（19,745,280 B），kernel_addr
`0x20280000`，page_size `0x800`；提取出的内核相同：

```text
analysis/vendor-boot/boot-40960-kernel.bin
analysis/vendor-boot/boot-27512832-kernel.bin
```

`file` 识别：

```text
Linux kernel ARM64 boot executable Image, little-endian, 4K pages
Linux version 4.9.118+ ... #1 SMP PREEMPT Sat Sep 17 16:02:34 CST 2022
```

用 `vmlinux-to-elf` 恢复 ELF 符号：

```text
analysis/vendor-boot/vendor-vmlinux.elf  (43833 symbols)
base = ffffff8008080000
```

初步符号检查：

- `mali_kbase` 不在 vmlinux（是模块）；
- 有 `Mstar_Chip_hw0_irqdispatch`（处理 IRQ 0x20 到 0x50 的 MStar 内部
  中断，不是 GIC SPI 53/85）；
- 有 `mstar_pm_init`（当前只看到 suspend ops 设置）；
- `gpu_info_init` 仅设置一个字段，不是 GPU IRQ route。

下一步：在 vendor 升级包的模块/ramdisk 中找 `mali_kbase.ko`/MStar platform
模块，或继续在该 vmlinux 中查 GPU IRQ route。

TV 正常 mainline。目标 active。
