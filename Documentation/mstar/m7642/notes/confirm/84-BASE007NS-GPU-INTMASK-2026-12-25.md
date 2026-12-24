# 84 · base007-ns GPU：Android GPU_INT_MASK 差异与最新候选

## 1. Android vs mainline 最后一个明显配置差异

Android GPU 寄存器（probeRW）：

```text
GPU_INT_MASK = 0x00010581
```

mainline Panfrost `panfrost_gpu_soft_reset()` 写入：

```text
GPU_INT_MASK = 0x00030081
```

Android 的掩码多了 **bit10 (POWER_CHANGED_ALL)** 和 bit8 (RESET_COMPLETED)，
少了 Panfrost 的 bit17 (CLEAN_CACHES_COMPLETED)。目前 mainline：
`GPU_INT_RAWSTAT=0x600`、`GPU_INT_STAT=0`，job 中断仍为 0。

## 2. 最新候选

`base007-ns-gpu` HEAD：

```text
82c9cc16e2bb test: match Android GPU_INT_MASK in MStar GPU quirk
```

该候选在 `panfrost_gpu_mstar_quirk()` 中：

- 保留 `GPU_PWR_KEY`/`GPU_PWR_OVERRIDE1` 在 power-on 前的写入
  （来自 `75edee5b8ce0`）；
- 将 `GPU_INT_MASK` 设为 Android 值 `0x00010581`；
- 其余保持低页表、低 GEM、AArch64 4K、no-INA、vendor memattr，
  不强制 START_MMU。

镜像：

```text
out/m7642-base007ns.img
md5 6ed386f1edb610c9d8118d895984b4b2
```

电视目前在安装/重启后再次离线（ping/ADB/SSH 均不可达），该候选尚未上机。

## 3. 下一步

1. 电视恢复后先验证 `82c9cc16e2bb`，并读取
   `/proc/version` 确认镜像；
2. 若 `GPU_INT_MASK` 仍不能使 job 启动，继续以
   `SHADER_PWRACTIVE=0` 为主线索，检查 MStar shader 电源/时钟；
3. 若 Android AS_TRANSTAB 内容表明页表/描述符使用 MIU0 bus 地址，
   再做区分 leaf/table 的 offset 实现（见 note 81 的失败教训）。
