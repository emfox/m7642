# FCIE-VENDOR-MAP.md —— 原厂驱动的函数级结构图

> 用途：把 `drivers/mmc/host/mstar-mci/`（厂方 eMMC 驱动，15.2k 行）**当作新基底**，
> 删掉无效部分、逐步适配上游。本文是动手前的结构分析；数据由脚本从源码抽取
> （`m7642-build/logs/vendor_map.json`，238 个函数定义 + 调用关系）。
>
> 规模参照（上一轮实测）：总 15,217 行；去注释/空行/`#if 0` 后 9,603 行；
> **实际被编译 3,057 行**；调试打印 666 条 ⟹ **有效逻辑约 2,300–2,400 行**。

---

## 一、六个 `.c` 的分层

| 层 | 文件 | 函数 | 代码行 | 职责 |
|---|---|---|---|---|
| **Linux 胶水** | `mstar_mci_v5.c` | 58 | 3,303 | `mmc_ops`（request/set_ios/get_cd…）、probe/remove、IRQ、workqueue、sysfs 属性、**块层命令发送 `mstar_mci_send_command`**、DMA 准备 |
| **HAL 核心** | `eMMC_hal_v5.c` | 76 | 3,629 | 寄存器原语（`SendCmd`/`WaitEvents`/`WaitD0High`/`ClearEvents`）、**每条命令的 API `eMMC_CMDxx`**、错误处理与 dump、IRQ 体 |
| **速度档/时序** | `eMMC_hal_speed.c` | 13 | 625 | `ChooseSpeedMode`、`ApplyTimingSet`、`SetATopTimingReg`、`SetDDR48TimingReg`、`EnableFastMode`、`LoadTimingTable`、HS400/HS200 探测 |
| **平台/时钟/pad** | `eMMC_platform.c` | 46 | 1,484 | `pads_switch`、`clock_setting`、`pll_setting`、`pll_dll_setting`、硬件定时器、`Lock/UnlockFCIE`、`PlatformInit/ResetPre/Post`、时序表 |
| **初始化/擦除** | `eMMC_prg.c` | 33 | 1,578 | `eMMC_Init_Device(_Ex)`、`CMD35/36/38` 擦除、监控 |
| **工具** | `eMMC_utl.c` | 12 | 286 | `eMMC_dump_mem`、`eMMC_ChkSum`、延时 |

---

## 二、四条主链（真正的骨架）

### 1) 探针与使能
```
mstar_mci_probe
├── eMMC_LockFCIE            (platform)  ← 置 FUNC_CTL.EMMC_ACTIVE + SD_MODE.CLK_EN
│   ├── eMMC_clock_setting   ← 按速率编程（含块超时、PLL/clock_gen）
│   ├── eMMC_pads_switch     ← 按模式编程（BYPASS/SDR/DDR/HS200/HS400 的 PLL 高段）
│   └── eMMC_FCIE_Init       ← 控制器块初始化（复位、INT_EN=0、RSP_SIZE、BLK_SIZE…）
└── mstar_mci_enable
    ├── eMMC_PlatformInit    ← 1.8V/pad 开关 + pads_switch(BYPASS) + clock_setting(最慢档)
    └── eMMC_FCIE_WaitD0High
```

### 2) 卡片识别（数据相的第一条命令就在这里）
```
eMMC_Init_Device                (prg)
├── eMMC_Init_Device_Ex  ──────► eMMC_CMD3_CMD7, eMMC_CMD16
└── eMMC_FCIE_ChooseSpeedMode   (hal_speed)  ← 识别完成后选档
    ├── eMMC_CMD13 / eMMC_GetR1 / eMMC_CheckR1Error
    ├── eMMC_FCIE_EnableFastMode ─► EnableFastMode_Ex ─► SetBusSpeed / SetBusWidth / pads_switch
    └── eMMC_FCIE_BuildDDRTimingTable / HS200 / HS400 探测
```

### 3) 块层请求（读写的实际路径）
```
mstar_mci_request                     (胶水层)
├── [数据] mstar_mci_send_command      ← 块层的命令发送（31 个下游调用）
│   ├── eMMC_FCIE_ClearEvents_Reg0
│   ├── mstar_mci_WaitD0High
│   ├── [读] mstar_mci_pre_adma_read    ← ADMA：描述符 + MIU_DMA_ADDR/LEN=0x10
│   └── [写] mstar_mci_dma_write
├── eMMC_CMD35_CMD36 / eMMC_CMD38      ← 擦除路径
└── eMMC_Init_Device                   ← 未初始化时先识别
```

### 4) 内部命令（HAL 路径，与块层并行的一套）
```
eMMC_CMD8   → eMMC_CMD8_MIU       (非 ADMA：MIU_DMA_ADDR=缓冲, LEN=字节, 清 0x08)
eMMC_CMD17  → eMMC_CMD17_MIU / _CIFD
eMMC_CMD24  → eMMC_CMD24_MIU / _CIFD
eMMC_CMD18  → eMMC_CMD18_MIU
eMMC_CMD25  → eMMC_CMD25_MIU
```

---

## 三、枢纽函数（改动风险最高的）

| 函数 | 被调用 | 说明 |
|---|---|---|
| `eMMC_FCIE_ErrHandler_Stop` | **31** | 出错统一停摆（内含 dump + 重新 Init） |
| `eMMC_FCIE_ClearEvents` | **24** | 每条命令前清事件 |
| `eMMC_FCIE_SendCmd` | **22** | **唯一的命令发送原语**（所有 `CMDxx` 与块层都经过它） |
| `eMMC_FCIE_ErrHandler_Retry` | 21 | 重试 |
| `eMMC_clock_setting` | 17 | **按速率**编程 |
| `eMMC_CheckR1Error` | 16 | R1 状态检查（内含 `CmdRspBufGet`/`GetCMDFIFO`） |
| `eMMC_FCIE_WaitEvents` | 14 | 事件轮询（polled 模式） |
| `eMMC_ModifyExtCSD` | 14 | 改 EXT_CSD（CMD6 封装） |

---

## 四、可以整块删/搁置的部分（按对上游的价值排序）

| 组 | 数量 | 处置建议 |
|---|---|---|
| `*_CIFD` 命令形态 | 3 | **删**：CIFD 属于 FCIE1 实例，本机 eMMC 走 FCIE0，永远不编译 |
| HS400 / HS400_5.1 探测与时序 | ~8 | **暂搁置**：本板 eMMC 只需到 HS200；先保留常量表、删探测分支 |
| sysfs 调试属性 | 12 | **删**（`fcie_pwrsvr_gpio_*`、`eMMC_*_log_enable`、`monitor`）|
| dump 函数 | 21 | **删**（`eMMC_FCIE_DumpRegisters`、`DumpPadClk`、`DumpDebugBus`、`Dump*Table`…）|
| 擦除/安全擦除 | 8 | **搁置**（`CMD35/36/38`、`EraseAll/BootPart/Block`）|
| `eMMC_prg.c` 的监控/日志 | 其余 | 删 |
| m7322/M7821/Murphy 的 `#ifdef` 分支 | ~200 个 `#if` | 逐个裁掉，只留 m7642 |

---

## 五、改造路线（以本图为基础）

1. **剪枝**：删上表四类（CIFD、sysfs、dump、擦除）→ 先掉 ~1,200 行，编译通过、板子仍能枚举。
2. **合并双路径**：块层的 `mstar_mci_send_command` 与 HAL 的 `eMMC_FCIE_SendCmd` 是**两套命令发送**；
   统一到 `eMMC_FCIE_SendCmd` 之上，删掉块层那份重复实现（这也是我们净室移植时对不上的根源）。
3. **换 Linux 接口**：`mmc_ops` 保持现成形态即可；把 vendor 的 `eMMC_debug/printk` 换成 `dev_dbg`；
   `eMMC_hw_timer_delay` → `udelay/ndelay`；`Lock/Unlock` 用 mutex。
4. **时钟/PHY 归位**：`clock_setting`/`pll_setting`/`pll_dll_setting` 搬进时钟驱动（`clk_ops`），
   `pads_switch` 的 per-mode 位按模式调用（已在我们的驱动里验证过顺序很关键）。
5. **逐段验证**：每一步都用 **能枚举 + `dd` 读通 + 写通** 作为判据（当前"能读"已验证过一次，需稳定化）。

---

## 六、现状对照（我们已确认的事实）

- **能读**：曾成功一次（`mmcblk0 30535680` + p1..p5），但不稳定；症结在**第一条数据命令 CMD9(16 B)**。
- 已确认的必需项（都在本图的链上）：
  - 块超时 `RD/WR_SBIT_TIMER`（`clock_setting` 的一部分，值不能太小）；
  - 短传输的 `jobcnt=1`、`BLK_SIZE=dmalen`（`pre_adma_read` 的特例）；
  - 命令前清 `JOB_START`（`eMMC_FCIE_Reset` 的 "clear for safe"）；
  - 复位期间切换 12 MHz 时钟（`eMMC_FCIE_Reset`）；
  - `pads_switch(BYPASS)` 的 `DDR_MODE=0x6400`（bit10/13/14）。
