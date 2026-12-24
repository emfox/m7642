# 85 · base007-ns GPU：dma-ranges + coherent 与低页表的组合候选

## 1. 本轮背景

在 `82c9cc16e2bb`（Android GPU_INT_MASK 0x10581 + power-on 前
GPU_PWR_KEY/PWR_OVERRIDE1）基础上，本轮再试 GPU DMA 地址转换：
`dma-ranges` 把 CPU low 地址映射为 MIU0 bus `+0x20000000`，并保留
`dma-coherent` 让 io-pgtable 接受页表 DMA 地址。

这不是之前的 LPAE 版本；现在同时具备：

- AArch64 4K MMU、no-INA、vendor `AS_MEMATTR`
- 跳过空 AS flush、无 START_MMU
- page table + GEM 都落在低 4GB
- `dma-ranges = <0x0 0x0 0x0 0x20000000 0x0 0x80000000>` 与
  `dma-coherent`

候选：

```text
kernel git 9481ff427c39
image md5 72540b2db42a0e4e57311891bf52dacb
```

## 2. 仍待上机

电视在本轮再次离线（ping/ADB/SSH 均不可达），候选未上机验证。
上机后先确认 `/proc/version` 为 `9481ff427c39` 构建时间，再检查：

```text
job map/AS_TRANSTAB
SHADER_PWRACTIVE
JOB_INT_RAWSTAT
/proc/interrupts
```

若 `dma-ranges + coherent` 生效但 job 仍 ACTIVE，则说明 GPU 的 root/child
页表地址或 shader power 仍需单独处理；注意 note 81 的统一 io-pgtable
offset 方案会破坏软件页表遍历，不能复用。
