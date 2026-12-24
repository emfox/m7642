# M7642 基础 DTS v3 技术说明

本目录是 2026-12-22 已发送的 4-patch DTS v3 系列；技术内容如下，不含发送过程
之外的试错记录。

## 1. SoC 描述（m7642.dtsi）

- CPU：4 个 Cortex-A73，PSCI 0.2。
- 中断控制器：GIC-400；timer 使用 ARM architected timer。
- 时钟源：12 MHz fixed crystal，节点名 `clock-12m`。
- UART0：`ns16550a`，地址 `0x1f201300`，`clock-frequency = <123000000>`，
  `reg-shift = <3>`（每次寄存器访问 8 字节步进），`interrupts` 为 GIC SPI 0。
- Watchdog：`watchdog@1f006000`，使用已存在的
  `mstar,msc313e-wdt` compatible，不新增 watchdog binding/driver。
- 注意：v3 **没有**把 eMMC PLL 放到 SoC DTS；PLL/CLKGEN0/FCIE 由后面的
  FCIE 7-patch 系列独立引入。

## 2. 板级描述（FFALCON 65S535D Pro）

- bootloader 不传 memory node，且三个 DRAM window 不连续，因此板级 DTS 显式
  列出：
  ```text
  0x20200000 size 0x21600000   (LX_MEM=0x21600000 是 size 而不是 base)
  0x54400000 size 0x49600000   (LX_MEM2: base,size)
  0x180000000 size 0x40000000  (LX_MEM3: base,size)
  ```
- UART0 作为 console，`stdout-path = "serial0:115200n8"`。
- 板级 compatible：`ffalcon,65s535d-pro` + `mstar,m7642`。

## 3. 绑定为什么这样拆

- 0001 厂商前缀 `ffalcon`，0002 板级/SoC compatible，后两封是 SoC/board DTS。
- v3 移除了 ARMv8 timer 的 `clocks` property：`arm,arch_timer` binding 不允许，
  且 firmware 已把 `CNTFRQ_EL0` 配成 12 MHz（板上直接读到 `0xb71b00`），
  无需 fixed `clock-frequency`。
- fixed clock 命名为 `clock-12m`，不要再叫含义不明确的 `oscillator`。
- 不引入新的 watchdog binding：M7642 watchdog 与 MSC313e 同块，已有
  `mstar,msc313e-wdt` 驱动能绑定；保留 `mstar,m7642-wdt` 的 binding 属于后续
  需要时再提交的独立工作。

## 4. 验证与坑

- 基线：`87b69755cfd3`（v7.4 final）。
- 用 `ARCH_MSTAR=y` 构建 `m7642-ffalcon-65s535d-pro.dtb`，并做
  `dt-validate`；watchdog schema 匹配现成 `mstar,msc313e-wdt`。
- 仍有一个已知 warning：
  `serial@1f201300 (ns16550a): reg-shift: 3 is not one of [0, 1, 2]`
  （`reg.yaml` schema 只允许 0/1/2；旧 32-bit sigmastar DTS 也有同样值）。
  正确修复需要 dtschema/reg-shift 的通用决定或专用 UART compatible/quirk，
  不在本系列内偷偷绕开。
- 不要把这版 DTS 与旧 `Documentation/.../patches` 的 mstar-mci bring-up
  版本混用；本版是给上游的基础，显示/FCIE 等私有节点在各自系列或本地基线中
  叠加。

## 5. 文件

- `0001` vendor prefix
- `0002` arm/mstar board binding
- `0003` SoC DTS
- `0004` board DTS
- 发送记录：`SENT.md`；原始邮件：`upstream-batch-1-v3.mbox`
