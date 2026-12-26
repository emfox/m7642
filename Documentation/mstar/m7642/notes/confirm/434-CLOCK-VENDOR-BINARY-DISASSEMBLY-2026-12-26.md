# 434 · 在板 vendor 二进制反汇编结果

目的：寻找 GOP source mux 的 ODCLK/IDCLK1/IDCLK2 父时钟/速率，以及
clock manager 表。

## 1. `utpa2k.ko`

- `HAL_GOP_SetGOPClk`（0x3870e8）反汇编：按 source index 分支，直接写
  `0xb80`/`0xb82` 寄存器；没有频率/父时钟表。
- `MDrv_GOP_SetGOPClk`（0x3767ec）只调用 `HAL_GOP_SetGOPClk`；
  `GOP_SetGOPClk`/`MApi_GOP_SetGOPClk` 是上下文/ioctl 封装。
- `MHal_XC_IdClkMappingPatch`（0x250040）只做 0xb/0xc 到
  0xb800/0xbc00 的位映射，不涉及速率。
- 模块里有 `MHal_CLKGEN_FRC_*`（STGEN FRC），但没有 GOP clock manager 表。

## 2. 其他在板模块

- `mik.ko`、`misck.ko`：无 `CKG/CLKM/GOP clock` 符号；
- `pm_kara_release.ko`：只有 PM/ioctl/PWM 等符号，无 clock manager；
- Android `/proc/kallsyms`：只有通用 `clk_set_parent/clk_set_rate` 等
  CCF 符号，没有 `MDrv_CKG/CLKM` 中心 clock manager。

## 3. Vendor boot image

- 从 `/dev/block/by-name/boot` 拉取 `vendor-boot.img`（Android bootimg）。
- 解析并提取 `vendor-kernel.bin`（19,745,280 字节，ARM64 Image，4.9.118+）。
- `strings` 中没有 ODCLK/IDCLK/GOP clock manager 表；只有 eMMC
  `reg_ckg_fcie` / `clockgen reg` 等。

## 4. 结论

GOP source index 的写入在 `utpa2k.ko` 中可反汇编确认，但 ODCLK/IDCLK
父时钟和速率不在可见的 vendor 模块、Android kallsyms 或 vendor kernel
Image 字符串/符号中；clock manager 很可能是关闭源码的 vendor 部分或
bootloader 内部。继续反汇编只能得到 source index 编码，不能安全推导 DTS
parent/rate。

因此 GOP source mux、CLKGEN2 FCIE_SYN/CLKGEN1 parent/rate、GOP
power-domain 仍需 vendor datasheet/closed-source clock tree 资料。
