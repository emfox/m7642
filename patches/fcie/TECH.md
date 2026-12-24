# M7642 eMMC / FCIE 7-patch 技术说明

本文件给 `patches/fcie/` 的最终 7-patch 系列提供技术背景。它不记录早期
bring-up 的试错过程，只保留硬件结构、驱动流程、设计原因和已知坑。

## 1. 硬件块

- **FCIE**：MStar eMMC host controller，节点 `mmc@1f222600`；最终驱动
  `drivers/mmc/host/mstar-fcie.c`。
- **eMMC PLL**：`0x1f247e00`，最终描述范围 `0x200`，输出 1x/2x 和 300 kHz
  test clock，同时注册 generic PHY provider。
- **CLKGEN0**：`0x1f201600`，`#clock-cells=<1>`，当前只建模
  `MSTAR_M7642_CLKGEN0_FCIE` 输出。
- **IRQ**：FCIE 使用 MST_IRQ 中断路由，`irqchip/irq-mst-intc` 需要允许
  `ARCH_MSTAR` 使用 `MST_IRQ`（补丁 0004）。
- **DMA 地址窗口**：FCIE DMA 看到的是经过 MIU 映射的 bus address，DTS 用
  `fcie-dma-bus` 的 `dma-ranges` 描述；不要直接把 CPU physical 当 DMA 地址。

## 2. 时钟模型（为什么拆成 PLL + CLKGEN0）

硬件事实：

```text
PLL 块：    0x1f247e00..0x1f247fff
CLKGEN0：   0x1f201600..0x1f2017ff
eMMC clk 控制字 = CLKGEN0 index 0x64 = 0x1f201790
```

CLKGEN0 index 0x64 的位语义：

| bits | 语义 | 坑 |
|---|---|---|
| 0 | gate，**1 = 关** | 不要当成 enable=1 |
| 1 | clock invert | |
| 5:2 | 16 选 1 source mux | 0xB=PLL 1x，0xC=PLL 2x，0xD=300 kHz |
| 6 | glitch-free / 最终 source select | 厂方切换时先清后置；不是 gate |
| 7 | 保留/厂方保持 | 切换时不要破坏 |

因此：

- PLL 只提供自己那段编程寄存器，**没有独立 power/enable 位**；gate 在
  CLKGEN0，不在 PLL。
- PLL 和 gate 是两个 clock provider：`mstar,m7642-emmc-pll` +
  `mstar,m7642-clkgen0`。不要用 syscon 让 PLL 驱动去 poke 别人的时钟块。
- CLKGEN0 切换序列：清 bit6、等约 7 us、写 bits5:2、再置 bit6；bit7
  原样保留。这样避免切换毛刺。
- 0xA 不是当前 eMMC 的 4x 证据；当前代 eMMC 路径用 0xB/0xC/0xD。
- PLL 表有一行 200 MHz 按 DDFSET 公式实际是 191.919955 MHz；驱动报告
  192 MHz。vendor 注释称 195 MHz 不准确；0x22/0x8f5c 才是真正的 200 MHz
  备选组合。需要硬件测量时不要用注释值代替公式。

## 3. PHY / timing 流程

- 通用 PHY 增加 `PHY_MODE_MMC`（补丁 0001），用途是让 MMC host 通过
  generic PHY 表达 MMC timing 模式，而不是让 clk driver 偷偷做 pad 初始化。
- PLL driver 注册 generic PHY，负责 1.8 V/ATOP、BYPASS、macro reset 等
  pad/PHY 操作；FCIE host 负责通过 PHY API 调用。
- 最终实现采用 **BYPASS** 路径做 legacy 和 HS52 验证：
  - 卡枚举：`mmc0: new high speed MMC card at address 0001`
  - `mmcblk0: BJTD4R 29.1 GiB`
  - 可读 raw block、多块读、rmmod/insmod 重新枚举。
- vendor 的 SDR macro 路径（PLL SDR bits + 8-bit macro）在本板会破坏 HS
  切换；最终版本没有启用 SDR macro，SDR/HS200/HS400 属于后续工作。
- PLL 的 ATOP/SDR 寄存器在 `0x1fc` 附近，所以 PLL 节点必须覆盖至少
  `0x200`；早期 `0x100` 的模型会漏掉 ATOP/SDR 寄存器。

## 4. 驱动数据路径

- 支持两种数据路径：
  - 单段 MIU DMA：直接写 DMA address/len 寄存器；
  - ADMA descriptor ring：使用 16-byte descriptor，最多 512 个 descriptor，
    descriptor 里带 end/job count，支持多段。
- 传输完成条件是 `DMA_END` 或 `ERR_STS`，不能只看 `CARD_BUSY` 清零。
- `set_ios()` 更新时钟、总线宽度、block timeout；实际使用 `data->blksz`，
  不要假设固定 512 字节 block。
- regulator：host 可选获取 `vmmc/vqmmc`，有则用，无则保持 bootloader 配置。
- FCIE host 必须在 probe 中先拿到 CLKGEN0 时钟、PLL regmap/PHY，再初始化
  host、IRQ、DMA 内存；DMA mask/窗口来自 DTS。

## 5. 7 个 patch 的分工

1. `phy`：增加 `PHY_MODE_MMC`，为 timing 选择提供标准接口。
2. `dt-bindings`：PLL/CLKGEN0 两个时钟 provider 的 bindings。
3. `clk`：PLL（1x/2x/300k + PHY）和 CLKGEN0（mux/gate）驱动。
4. `irqchip`：允许 `ARCH_MSTAR` 使用 MST_IRQ。
5. `dt-bindings`：FCIE controller binding。
6. `mmc`：FCIE host driver（clock/PHY/IRQ/regulator/DMA/ADMA/SG）。
7. `dts`：在 M7642 DTS 中加入 PLL、CLKGEN0、FCIE 节点和 board 时钟。

## 6. 已知边界/坑

- 当前只验证到 **BYPASS + HS52**；SDR、HS200、HS400、pinctrl/chiptop 未完成，
 不要用未验证模式做回归。
- 不要把 PLL 的 gate/clock mux 写进 PLL driver；也不要把 ATOP/SDR pad
  初始化继续留在 PLL clock probe 的副作用里。
- `eMMC PLL` test clock 300 kHz 是 CLKGEN0 的一个 source（0xD），不是
  普通 1x/2x 输出；驱动用 clock consumer 关系表达它。
- 多段/ADMA 在旧 mstar-mci 路径曾不稳定；FCIE 最终 driver 虽然包含 ADMA
  代码，但本板验收以最终枚举/可读行为为准，新增模式必须重新做完整性测试。
- 该系列依赖前面的 DTS v3（`upstream-batch-1-v3`），不要单独把 eMMC 节点
  贴到更老的 M7642 DTS 上。
