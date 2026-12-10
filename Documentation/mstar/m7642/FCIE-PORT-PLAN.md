# FCIE-PORT-PLAN.md —— 分阶段从 MCI 源码抽出来的上游化移植

> 目标（同 goal）：`mstar-fcie` 能读能写、吞吐与 `mstar-mci` 相当、能挂 ext4；
> **代码按可提交上游的形态写**，不是把调试补丁堆在 Daniel Palmer 的驱动上。
>
> 方法：厂方 `drivers/mmc/host/mstar-mci/`（我们自己移植进来的那套）是**唯一能工作的实现**，
> 它同时是"厂商 HAL 风格"和"满是 m7322 世代常量"的混合体。阶段任务就是**逐段把它需要的
> 语义抽出来，用主线的写法重写**；抽不动的先记账（`FCIE-LEDGER.md`）。

---

## 〇、五条硬规矩（每阶段都适用）

1. **一次一处**：每个阶段只引入一个可独立验证的行为；对照（同一镜像 MCI=y）永远在。
2. **判据先行**：每阶段写清"看到什么算过"，不靠"好像好了"。
3. **不写死厂商常量**：任何偏移/取值都要在注释里给出**本机判据**（寄存器读数、外部观察），
   否则按 `RULES.md` §9.2 视为未验证。
4. **调试痕迹不进最终代码**：`inj_*`、sweep 参数、`dbg` 打印、`step N` 这类东西只允许存在于
   `#ifdef M7642_FCIE_BRINGUP` 里（见 §四），最终提交前整块删除。
5. **DT/binding 一起改**：新增的寄存器窗口、时钟、属性都要在 binding 里描述（`FCIE-LEDGER.md` §三.10/11）。

---

## 一、S1 时钟与门控（**已完成，待清理**）

| 项 | 内容 | 状态 |
|---|---|---|
| 卡时钟 | `mstar,m7642-emmc-pll`：PLL 16 档 + clock_gen 分频（含 300 kHz 识别档），gate 兼作源选择 | ✅ 能用（`CLKGEN0=0xF4`，`SRC_SEL=1`,`MASK=0xD`）|
| 门控极性 | `BIT_FCIE_CLK_GATING`(bit0) **0=通**（厂方只清不置）；`enable/disable/is_enabled` 已按此改 | ✅ 实测（改前 `timeout`，改后立即完成）|
| 待清理 | `slow_mask`/`src_sel` sweep 参数、`set_rate` 的 `pr_info`、`src_sel` 全局 | ⏳ §四 |

判据：`set_rate` 被调用一次、`CLKGEN0` 与期望位型一致；卡侧表现为"命令能完成"（不再是 `timeout`）。

## 二、S2 复位与初始化（**对齐厂方 `eMMC_FCIE_Init()` / `eMMC_PlatformInit()`**）

厂方源码里与本机有关的只有这几段（其余是 m7322 常量，**不要抄**）：

| 动作 | 厂方位置 | 本机判据 |
|---|---|---|
| `FCIE_RST` 软复位 + 等 4 个状态位 | `eMMC_FCIE_Reset()` | 状态位收敛到 0 |
| `emmc_test`(PLL+0x68) bit0 = 1.8V IO 使能；清 bit6/7 | `eMMC_PlatformInit()` | 与 MCI 工作态 `0x405` 对齐 |
| `PAD_CHIPTOP+0x6E/0x6F/0x50` | **本机全是 0，不要写**（实测工作态为 0） | 保持 0 |
| `emmcpll_0x45`、`0x1d`、`0x70` | 厂方只在特定档位写；本机工作态为 0 | 不要写，除非有判据 |
| `FCIE_BOOT_CONFIG`(0x38) RSTZ_EN/RSTZ | `eMMC_RST_L/H()` | 两值都是 1（复位释放）|

判据：探针后整块寄存器与 MCI 工作态**逐项对齐**（`logs/fcie-fullblock-mci.txt` vs `-ts3.txt`），
除了"命令结果类"寄存器（INT/STS/FIFO）之外不应再有差异。

## 三、S3 单条命令（**当前战场**）

照 `mstar_mci_send_command()`（`mstar_mci_v5.c:1648`）逐行抽，主线上写成一个清晰的流程：

```
1 清事件           REG_INT = 0xffff（写 1 清），并 INT_EN = 0（本驱动轮询）
2 D0 空闲          轮询 SD_STATUS.CARD_BUSY 连续两次为 0；先置 SD_MODE.CLK_EN
3 命令帧           CMDFIFO(0..2)：
                     (0) ((arg>>24)<<8) | (0x40|opcode)
                     (1) (arg & 0xff00) | ((arg>>16)&0xff)
                     (2)  arg & 0xff
4 响应尺寸         清 RSP_SIZE 的 mask，再写 16（R2）或 5（其余）；
                   RSP_NONE 时清 RSP_EN，否则置 RSP_EN（R2 另置 RSPR2_EN）
5 模式             SD_MODE = mode（CLK_EN | 总线宽度）
6 启动             SD_CTRL = ctrl；SD_CTRL |= JOB_START
7 等完成           **只读不写**轮询 REG_INT 的 CMD_END（厂方 PollingEvents）；
                   完成后一次性写回观测到的位清事件
8 判错             SD_STATUS & (RSP_TIMEOUT | RSP_CRC_ERR)
```

**踩过的坑（都写进代码注释）**：轮询里不能清事件（会把自己要等的位抹掉）；
FIFO 中间字必须按上式而不是大端平铺；`INTMASK` 保持 0。

判据：CMD0/CMD1 能拿到 `CMD_END` 且 `SD_STATUS` 无错；`INT` 读到 `0x2`（和 MCI 工作态一致）。

## 四、S4 数据传输（ADMA）

照 `mstar_mci_v5.c` 的 ADMA 分支（厂方真正跑过的那条）：

- 描述符 `_AdmaDescriptor`（`addr/size` 或 `addr/jobcnt/end`，按厂方结构）、`FCIE_JOB_BL_CNT`、`FCIE_BLK_SIZE`；
- `MIU_DMA_ADDR_*` 三段写（48 位）、`MIU_DMA_LEN_*`；
- **DMA 地址要按本机 `dma-ranges` 平移**（`eMMC_translate_DMA_address_Ex` 的等价物，
  主线写法是用 `dma_map_sg` + `sg_dma_address`，不要学厂方的 `virt_to_phys`）；
- cache 维护用主线的 DMA API，不写厂方的 `Chip_Clean_Cache_Range_VA_PA`；
- 写路径注意厂方注释："打开 errdet 会让 trigger 不发"（`errdet_en=0` for write）。

判据：单块/多块读写对小分区（**先在 scratch 分区，永不动 p12**），回读逐字节一致。

## 五、S5 速度档与 ext4

| 项 | 目标 |
|---|---|
| 档位 | legacy → HS(52M) → HS200(可选)；1/4/8 位 |
| `set_ios` | 用 `clk_set_rate` 表内档位；总线宽度字段；DDR/2X 路径按厂方 1X/2X 选择 |
| 挂载 | `mount` 一个 scratch ext4（建议只读先） |
| 吞吐 | 与 MCI 同量级；两边都用 `dd bs=1M count=128` 记录 MB/s |

判据：`fsck`/`mount` 无错 + 吞吐数字并列记录在 `FCIE-LEDGER.md`。

---

## 五·补、S2 的真值：厂方 init 的 110 条写入（2026-12-11 采到）

对厂方访问宏加了追踪后，从 `tr1`（MCI=y）抓到 **init 阶段 110 条寄存器写**，完整列表在
`~/coding/m7642-build/logs/fcie-mci-initscript.txt`。要点（按序列）：

| 段 | 内容 | 我们原来做的 |
|---|---|---|
| 1–6 | `SD_MODE=0x5`（CLK_EN+8 位）、`FUNC_CTL=0x1001`、`chiptop 0x6F=0`、`0x6E=0` 再 `0x40`、`0x50=0` | 全没做 |
| 7–10 | `DDR_MODE=0`、`PLL 0x24=0x32`、`0x68=0x5`、`0x70=0` | 只写了 DDR_MODE |
| 11–21 | PLL 窗口 `0x80..0xffc` 一批（ATOP/skew 常量；多数 0，`0xfc0=0xff`、`0xfc4/0xfcc=0xffff`、`0xffc=0x800`） | 没做 |
| 22–25 | `DDR_MODE=0x6400`、`PLL 0x68=0x405`、`0x247fbc=4→7` | 部分 |
| 26–36 | `SD_MODE=0x4`、`ckg 0xb0→0x80→0xb4→0xf4`、`0x5c/0x60=0x805c`、`PLL 0x74=0→1`、`0x68=0x405` | 部分 |
| 37–45 | `SD_MODE=0x5`、`chiptop 0x13c=4`、`BOOT_CONFIG 0x3→0x2→0x2→0x3`（RSTZ 脉冲）、`SD_CTRL=0x0e`、`SD_MODE=0x4` | 只读改写 0x3 |
| 53–54 | `RST 0xfc = 0 → 0x1f` | 写了 0→1 |
| 64–74 | `INTMASK=0`、`FUNC_CTL=0x1002`、`RSP_SIZE=0x5`→`0x505`、`SD_CTRL=0`、`SD_MODE=0x1`、`0x24=0x200`、`0x48/0x4c=0`、**`INT=0x37`**、**`SD_STS=0`** | 缺 STS 清、INT 掩码不同 |
| 75–109 | 反复 `FUNC_CTL 0x2↔0x1002` + `SD_MODE 0→1`（Lock/Unlock），中间夹 ckg/0x5c/0x60/`PLL 0x74` 的重复写 | 已按 Lock/Unlock 实现 |
| 110 | `INT=0x37`（发命令前清事件） | 用 0xffff |

**已知写不进去的两个**（用户态 `devmem` 也写不进，读回不变）：`chiptop 0x6E`（本次为 0 也正常）、
`RST`（读回恒 1）。⟹ 它们不是差异点，不必强求。

---

## 六、调试痕迹的隔离方式

`#ifdef M7642_FCIE_BRINGUP` 包住（Kconfig 里默认 n，仅本地镜像打开）：

- `inj_func / inj_3c / inj_5c / inj_60 / inj_84 / inj_6e4 / inj_1a / inj_70 / skip_calibrate`
- `fcie_dbg()`、`FCIE: step N …`、`cmd N arg=…` 追踪
- 时钟侧：`slow_mask / src_sel` 与 `m7642_ckg_set()`

**移除清单**在 `FCIE-LEDGER.md` §三，结项时逐条划掉。
