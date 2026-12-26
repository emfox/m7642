# 435 · MBOOT 反汇编结果

## 1. 拉取

- 从 Android `/dev/block/mmcblk0p1` 拉取 `MBOOT` 分区到
  `m7642-build/vendor-mods/mboot.img`（5,242,880 字节）。
- 头部 `MBOT-1106.0.10.1426731`，board string
  `MT167B_10AT_MT5888_M7642_CUS19`，`Kernel=64BIT`，`Security=OPTEE`。

## 2. 架构与入口

- 0x2400 是 ARM32 异常向量（`ea000016` = `b 0x2460`，
  `e59ff014` = `ldr pc,[pc,#0x14]`）；
- 0x2460 之后是 ARM reset/初始化代码；
- MBOOT 是 **ARM32**，不是 MIPS。

## 3. clock 相关

- MBOOT 字符串只有 `HAL_GOP_SetGOPClk`/`MDrv_GOP_SetGOPClk`/`GOP_SetGOPClk`
  和 eMMC `reg_ckg_fcie` 等，没有 `ODCLK/IDCLK/CKG/CLKGEN` 的 clock manager
  名称或频率表。
- 绝对地址引用：
  - `0x1f201700` 在 0x70eb4/0x71e94；附近代码读取
    `[base+0x90]`（FCIE/CLKGEN 相关寄存器），没有 GOP source parent/rate；
  - `0x1f201600` 在 0x5a9e0；附近是 eMMC clock/CLKGEN 初始化代码。
- 反汇编未发现 GOP source ODCLK/IDCLK1/IDCLK2 父时钟或频率表。

## 4. 结论

MBOOT 是 ARM32、包含 GOP/eMMC 寄存器代码，但 clock manager 的频率/父时钟
表仍不在可见代码中；source index 也不足以推导 upstream 的 CCF parent。
因此 GOP source mux / CLKGEN2/1 / power-domain 仍需 vendor datasheet
或封闭时钟管理资料。
