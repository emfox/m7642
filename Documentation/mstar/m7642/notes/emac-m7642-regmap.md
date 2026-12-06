# m7642 EMAC 寄存器表（厂方真值）+ 上游化路径

> 2026-12-07。来源：`drivers/net/ethernet/mstar/emac/mhal_emac_v3.h` 的 `REG_*` 常量，
> 加上板上活体读数（厂方 `Mstar-emac` 驱动正常运行、RX/TX 都通）。

## 一、地址换算（关键，之前搞错过）

```c
#define REG_EMAC0_BANK        0x1020
EMAC0_XIU16_REG_ADDR_BASE = RIU_REG_BASE + ((REG_EMAC0_BANK*0x100) << 1)
                          = 0x1F000000 + 0x204000 = 0x1F204000      ← 与 DT 节点一致
寄存器字节地址 = BASE + offset * 2                                   ← 注意 ×2
```

并且 MStar 用 `WritReg32_XIU16()` 写 32 位值：**低 16 位写 `addr`，高 16 位写 `addr+4`**。

⟹ **上一轮我写 `0x1F20413A` / `0x1F204104` 是错地址**：那两条常量是"半字偏移"，真实字节地址要 ×2。

## 二、完整寄存器表（字节地址）

| 字节 | 名称 | 说明 |
|---|---|---|
| `0x000` | `REG_ETH_CTL` | 控制（NCR 等价）|
| `0x008` | `REG_ETH_CFG` | 配置（NCFGR 等价）|
| `0x010` | `REG_ETH_SR` | 状态 |
| `0x018` | `REG_ETH_TAR` | 发送地址（单帧 TX）|
| `0x020` | `REG_ETH_TCR` | 发送控制 |
| `0x028` | `REG_ETH_TSR` | 发送状态 |
| **`0x030`** | **`REG_ETH_RBQP`** | **RX 描述符环基址（MIU 相对）** |
| `0x038` | `REG_ETH_BUFF` | 缓冲控制（清/状态）|
| `0x040` | `REG_ETH_RSR` | RX 状态 |
| `0x048/0x050/0x058/0x060` | `ISR/IER/IDR/IMR` | 中断 |
| `0x068` | `REG_ETH_MAN` | MDIO |
| `0x130/0x138` | `SA1L/SA1H` | MAC 地址 #1（活体：`2c:e0:32:54:eb:a8`）|
| `0x140/0x148` … `0x168` | `SA2..SA4` | 另外三份 MAC 地址 |
| `0x170` | `REG_TAG_TYPE` | VLAN tag 类型（活体 `0x81`）|
| **`0x200`** | **`REG_RW32_CFG2`**（=`EMAC_JULIAN_0100`）| 活体 `0x0000f011` |
| **`0x208`** | **`REG_RW32_CFG3`**（=`EMAC_JULIAN_0104`）| 活体 **`0x000F`** |
| `0x210` | `RX_DELAY_MODE_STATUS` | 活体 `0x7f00` |
| `0x270` | `EMAC_JULIAN_0138` | 活体 `0` |
| `0x288` | `REG_RW32_CFG4` | 活体 `0` |
| `0x2B0` | `INT_MASK` | 活体 `0` |
| `0x2BC` | `LOW_PRI_TX_DESC_BASE` | TX 描述符队列 0 基址 |
| `0x2D0` | `HIGH_PRI_TX_DESC_BASE` | TX 描述符队列 1 基址 |
| `0x300/0x304/0x308/0x30C` | `TX_DESC_TRANSMIT0/1` | **TX 触发（写即发）** |

## 二·补：活体验证（2026-12-07，16 位读，厂方驱动运行中）

| 字节 | 值 | 判读 |
|---|---|---|
| `0x000` CTL | `0x000C` | RX_ENABLE + TX_ENABLE |
| `0x008` CFG | `0x0843` | — |
| `0x010` SR | `0x0005` | — |
| `0x018` TAR | `0x0900` | 发送地址（低半）|
| `0x020` TCR | `0x05EA` | 发送控制 |
| **`0x030` RBQP** | `0x0088 → 0x00A0`（两次读数不同）| **RX 描述符环指针在前进 ⟹ RX 正在被消费** |
| `0x034` RBQP 高半 | `0x0170` | 合起来 `0x017000A0` —— 与旧笔记的"厂方 RBQP=0x01700000"吻合 |
| `0x038` BUFF | `0x0000` | — |
| `0x040` RSR | `0x0002` | — |
| `0x130` SA1L | `0xE02C` | MAC 字节 `2c e0 …` ✓ |
| `0x200` CFG2 | `0xF011` | — |
| `0x208` CFG3 | `0x000F` | 软件描述符 + RX 校验 |
| `0x270` JULIAN_0138 | `0x0105` | — |

**写测试**：`riu16 0x1F204208 0x000F` 同值回写成功、回读一致、RX 计数继续增长（41797）
⟹ 地址与可写性都确认了（上一轮写 `0x1F204104` 无效是地址错）。

## 三、★ 关键发现：CFG3 的 bit0 就是"软件描述符"开关

```c
#define RX_DESC_MODE                  /* 编译期开启 */
#define SOFTWARE_DESCRIPTOR_ENABLE  0x0001UL
config3_Value |= SOFTWARE_DESCRIPTOR_ENABLE;     /* 写 REG_RW32_CFG3 */
```

板上活体：**`0x1F204208 = 0x000F`** ⟹ bit0=1（软件描述符）、bits1-3=0xE（RX 校验）。

**这就是社区给 msc313 写的那两条之一的等价物**：
他们写 `MSC313_JULIAN_104 = 1`，我们的表里 `REG_EMAC_JULIAN_0104` = `CFG3` = 字节 `0x208`，**同一个寄存器、同一个 bit**。
上一轮"写不进去"纯粹是地址算错了（写了 `0x104` 而不是 `0x208`）。

⟹ **对 macb 的含义**：任何 MAC 复位之后必须重新把 `CFG3` bit0 置 1，否则 MAC 退回"硬件描述符"模式，
RX DMA 就会按错误的格式写内存 —— 正是社区注释里"controller corrupts the memory"、也是我们"一开 RE 就死"的原因。

## 四、我们自己 macb 支持的现状（源码事实）

`drivers/net/ethernet/cadence/macb_main.c` 里已有 `m7642_config`，判断是 **AT91-EMAC 路径**
（`MACB_CAPS_MACB_IS_EMAC`，TX 走 TAR/TCR 单帧），并带 `m7642_no_rx` / `m7642_no_tx` 两个隔离开关。
`CONFIG_MACB` 当前**未编入内核**（`is not set`），板上只有厂方 `Mstar-emac` 在跑。

**寄存器表对不上**：本表里 `CFG=0x08`、`SR=0x10`、`TAR=0x18`、`RBQP=0x30`，
而 mainline macb 用 `NCFGR=0x04`、`NSR=0x08`、`TAR=0x0C`、`RBQP=0x18` —— 全部错位。
⟹ 直接用 mainline macb 的偏移访问这颗 MAC 是不可行的，**必须有 m7642 专用的偏移表**。

## 五、上游化路径（三条，按可行性）

| 路径 | 做法 | 工作量 |
|---|---|---|
| **A. macb 加"每 SoC 偏移表"** | macb 的寄存器访问**已经全部走 `bp->macb_reg_readl/writel` 函数指针**（`macb.h:821`），所以在 m7642 的 config 里换掉这两个实现即可：偏移×2 + 高低半字拆分；再用 CFG3/TX 队列/`BUFF` 补初始化 | 中（改动面小，因为入口已收敛）|
| **B. 复用社区 `MACB_CAPS_MSTAR_RIU` 思路** | 他们的 cap 就是为"寄存器布局不同"加的，可参照其实现，加 `MSTAR_M7642` 变体 | 中 |
| **C. 独立 host 驱动** | 照本表写一个 ~800 行的 `mstar-emac` 驱动（macb 已不适合），再上游 | 中大，但最干净 |

**建议顺序**：先把 **A/B 的偏移表**做出来并编译；运行时验证必须有人在场（切驱动会短暂失去 eth0，
而 eth0 是我们唯一的 ssh 通道，无串口）。


---

## 六、第 2 轮：把厂方 HAL 的四步初始化内联进 macb（去掉闭源依赖）

`macb_main.c` 里 probe 原本直接调用厂方模块的符号，这永远进不了上游：

```c
MHal_EMAC_Power_On_Clk();      /* 内部 PHY 模拟 + RX 描述符格式 */
m7642_vendor_cfg_init();       /* CFG2 / CFG3 */
m7642_vendor_phy_up();         /* 内部 PHY 复位/自协商 */
MHal_EMAC_HW_init();           /* 两个 patch 字 */
```

现已内联（`m7642_emac_power_on/cfg_init/hw_init`），**全部值都来自厂方源码 + 板上回读交叉验证**：

| 动作 | 内容 | 验证 |
|---|---|---|
| `m7642_power_on[]` | **54 条 RIU 字节写**（bank 0x32-0x34 模拟、0x100b ADC、0x1021 RX 描述符格式）| `0x1F204274 = 0x0100` ✓、`0x278/0x27C` 同值 ✓ |
| `m7642_emac_cfg_init` | `CFG2 (0x200) = 0xf011`、`CFG3 (0x208) = 0x000f` | 活体读数一致 ✓ |
| `m7642_emac_hw_init` | `0x136 = 0x3244`、`0x138 = 0x0105` | `0x1F204270 = 0x0105` ✓ |

RIU 字节写地址：`RIU + bank*0x200 + (reg<<1) - (reg&1)`（与 `MHal_EMAC_WritReg8` 一致）。

开关：`m7642_self_init`，默认值 = **`!IS_ENABLED(CONFIG_MSTAR_EMAC)`**
⟹ 有厂方驱动时仍走 HAL（行为不变），没有厂方驱动的上游构建则自动用内联路径。

## 七、测试路径（需要人在场）

* **不能**把 macb 编成模块：基础内核没有 phylink/mdio 的导出符号，`modpost` 直接失败。
* 可行做法：**内置 macb**（`CONFIG_MACB=y`），probe 由 `m7642_enable` 门控，
  `=0` 时第一行就 `-ENODEV`，厂方 `Mstar-emac` 照常绑定 ⟹ 启动安全。
* 运行时交班（30 秒内可完成，失败就 unbind 回去）：

```sh
echo 1 > /sys/module/macb/parameters/m7642_enable
echo 1f204000.ethernet > /sys/bus/platform/drivers/mstar-emac/unbind
echo 1f204000.ethernet > /sys/bus/platform/drivers/macb/bind
ip link set eth0 up; ip addr add 192.168.10.61/24 dev eth0; ping -c3 192.168.10.1
# 回滚：
echo 1f204000.ethernet > /sys/bus/platform/drivers/macb/unbind
echo 1f204000.ethernet > /sys/bus/platform/drivers/mstar-emac/bind
```

* 先试 `m7642_self_init=1`（走内联路径）与默认（走厂方 HAL）各一次，比较哪个能 ping 通。

### 7.1 已备好的测试镜像（**未刷机**）

```
kimage md5 : ab60dfb1c98661d3f9f4e7f5d2086c4a
bootslot   : ~/coding/m7642-build/out/bootslot-disp1.img  (16,388,096 B, md5 a5c7cc7c…)
kernel     : 6c8f7708a "net: macb: m7642 bring-up without the vendor HAL"  (clean)
config     : CONFIG_MACB=y（内置、由 m7642_enable 门控）
```

**没有刷**：刷机后在 sysfs 交班之前不会有任何变化，但无人值守时一旦引导异常就永久失联（无串口、无看门狗）。
刷写命令（有人在时）：

```sh
tools/host/flash-bootslot.sh ~/coding/m7642-build/out/bootslot-disp1.img
tools/host/powercycle
```

---

## 八、第 3 轮：最后一步也内联了 —— **macb 已能完全脱离厂方驱动编译**

### 8.1 `m7642_vendor_phy_up()` 的真身

```c
MHal_EMAC_write_phy(0, MII_BMCR, 0x1000);  udelay(100);
MHal_EMAC_write_phy(0, MII_BMCR, 0x1000);
```

而内部 PHY **不在 MDIO 上**，是内存映射的（`REG_ALBANY0_BANK = 0x32`）：

```
INTERNEL_PHY_REG_BASE = RIU + (0x32 << 9) = 0x1F006400，每个 PHY 寄存器占 4 字节
BMCR (reg 0) = 0x1F006400
```

板上回读：**BMCR = 0x3100**（AN 使能 + 100M + 全双工）、**BMSR = 0x78ED** ✓

现内联为 `m7642_emac_phy_up()`：向 `0x1F006400` 写 `0x1000`，`udelay(100)`，再写一次。

### 8.2 里程碑：无厂方驱动也能编译

```
CONFIG_MSTAR_EMAC=n + CONFIG_MACB=y  ⟹  macb_main.o 编译通过、零告警
```

（两个只有厂方路径才用的辅助函数加了 `__maybe_unused`。）

⟹ **macb 的 m7642 支持已经不再依赖 `MHal_EMAC_*` / `mstar_pm_base` 任何符号** ——
这是"可上游"的硬前提。`m7642_self_init` 默认仍是"没有厂方驱动时才走内联路径"，
所以现有板子的行为未变，等硬件实测过再切换默认值。

### 8.3 当前镜像

```
kernel : f386c00ee "net: macb: m7642: inline the internal PHY power-up…" (clean)
kimage : b059194bd328b252387af56a81819342
config : CONFIG_MACB=y（内置 + m7642_enable 门控）、CONFIG_MSTAR_EMAC=y
```
（仍未刷机，等你上机。）
