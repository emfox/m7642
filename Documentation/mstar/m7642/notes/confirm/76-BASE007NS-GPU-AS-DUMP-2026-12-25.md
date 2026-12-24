# 76 · base007-ns GPU：Android AS 寄存器与 mainline AS_ACTIVE 现场

本轮继续以 `base007-ns` 为测试容器（`kernel/base007-ns` @ `364a51b36f0e`），
GPU 候选在 `kernel/base007-ns-gpu` 分支；没有回落旧 base006-ns 容器。

## 1. Android 厂方 MMU 配置（probeRW r32，现场）

`logs/android-gpu-mmu-regs.txt` 中 AS1/2/3 的共同值：

```text
AS_TRANSTAB_LO = 0x55f93000 / 0x3f1c8000 / ... （低 4GB）
AS_MEMATTR     = 0x00004c8d888d8f88
AS_TRANSCFG    = 0x42000000 | 0x6 = 0x42000006
```

`AS_TRANSCFG=0x42000006` 表明厂方使用 **AArch64 4K page table**，不是
默认的 ARM_MALI_LPAE；且 `INA_BITS` 字段为 0，`PTW_SH` 为 NS（非 coherent walk）。
`logs/android-gpu-config-regs.txt`：

```text
0x1f340f00 GPU_JM_CONFIG     = 0x000f0000
0x1f340f04 GPU_SHADER_CONFIG = 0x00020000
0x1f340f08 GPU_TILER_CONFIG  = 0
0x1f340f0c GPU_L2_MMU_CONFIG = 0
```

## 2. mainline 复现与 AS_ACTIVE 现场

在 `base007-ns` 容器上强制 AArch64 4K、去掉 INA bits（匹配 Android 的
`AS_TRANSCFG=0x42000006`）后，仍失败。给 `panfrost_mmu.c` 的 `AS_ACTIVE`
超时打印 AS 寄存器（commit `3342d93aa47e`）后得到：

```text
AS_ACTIVE bit stuck as=1 status=0x1 tt=0x0:0x0 tc=0x0:0x0 ma=0x0:0x0
AS_ACTIVE bit stuck as=1 status=0x1 tt=0x1:0x94c85000 \
    tc=0x0:0x42000006 ma=0x8f8f8f8f:0x8c4c8f4c
```

这两个现场给出两条确定事实：

1. **第一次失败发生在 `panfrost_mmu_enable()` 最开始的
   `AS_COMMAND_FLUSH_MEM`**：此时 TRANSTAB/MEMATTR/TRANSCFG 全 0，AS1 的
   `AS_STATUS.AS_ACTIVE` 已置 1 且不消失。厂方 `kbase_mmu_mode`/update 路径
   是写入配置后发 `AS_COMMAND_UPDATE`，没有在空 AS 上先发 FLUSH。
2. 写完配置后的失败现场显示：
   - `AS_TRANSTAB = 0x1_94c85000`（**页表在 4GB 以上**，Android 样例在低 4GB）；
   - `AS_TRANSCFG = 0x42000006`（与 Android 一致）；
   - `AS_MEMATTR = 0x8f8f8f8f8c4c8f4c`，**与 Android 的
     `0x00004c8d888d8f88` 不一致**。

另：单独把 Android 的 `GPU_SHADER_CONFIG=0x20000` 在运行时写入，仍
AS_ACTIVE；GPU_JM_CONFIG 已匹配，TILER/L2_MMU 也匹配。因此 shader config
不是唯一问题。

## 3. 当前候选与下一步

`base007-ns-gpu` 分支当前实验：

- `0b6e90d85c16`：GPU clock/power、GPU DTS、Panfrost compatible；
- `45fa3823001a`：AArch64 4K + no-INA transcfg，match Android；
- `3342d93aa47e`：AS_ACTIVE 现场寄存器 dump；
- `2f9844361f86`：**测试跳过 enable 开头的空 AS FLUSH**（尚未上机验证，
  测试期间电视电源/网络掉线）。

下一步（电视恢复后）：

1. 先验证 `2f9844361f86` 是否越过第一次空 AS FLUSH；
2. 若仍在 UPDATE 挂起，按现场做两项之一：
   - 让 GPU 页表落在低 4GB（分析 Panfrost `io-pgtable` 的分配方式），或
   - 将 `AS_MEMATTR` 校正到 Android 值并按厂方 dma 约定调整页表地址；
3. 继续从厂方二进制/`utpa2k` 确认 GPU 页表是否要求低 4GB 或 MIU 地址转换，
   不把 Mesa `GL renderer` 初始化当成硬件渲染验收。

测试记录：

```text
m7642-build/logs/gpu-test-as-dump.log
m7642-build/logs/gpu-test-base007ns-vendor-transcfg.log
m7642-build/logs/android-gpu-mmu-regs.txt
m7642-build/logs/android-gpu-config-regs.txt
```
