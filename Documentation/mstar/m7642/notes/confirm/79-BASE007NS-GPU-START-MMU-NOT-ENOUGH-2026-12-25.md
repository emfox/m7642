# 79 · base007-ns GPU：START_MMU + 32-bit DMA mask 仍未让 job 完成

## 1. 已上机验证的合并候选

从 Android 标准 `ws.sh verify base007ns` 安装的镜像是：

```text
kernel git 0a78c388f297
/proc/version: #38 SMP PREEMPT Fri Dec 25 02:25:26 CST 2026
/proc/kallsyms: 2 个 panfrost_pgtable* 符号
```

该镜像包含：

- AArch64 4K MMU，`AS_TRANSCFG=0x42000006`
- no INA bits
- skip 空 AS initial flush
- ZONE_DMA 低页表
- 厂方 `AS_MEMATTR=0x00004c8d888d8f88`
- `GPU_SHADER_CONFIG=0x20000`
- 32-bit GPU DMA mask
- `JS_CONFIG_START_MMU`

## 2. 结果：config 从 0x7b00 变为 0x7f00，但 job 仍 ACTIVE

`gpu-test-startmmu-dmamask.log`：

```text
panfrost: pgtable size=256 phys=0x000000002157a000
...
gpu sched timeout, js=1, config=0x7f00, status=0x8, head=0xa104380,
    tail=0xa104380, sched_job=...
gpu sched timeout, js=0, config=0x7f00, status=0x8, ...
```

- `config` 从上一轮的 `0x7b00` 变为 `0x7f00`，确认
  `JS_CONFIG_START_MMU` 的 bit10 已经设置；
- `status=0x8` 仍是 `DRM_PANFROST_EXCEPTION_ACTIVE`；
- `/proc/interrupts` 的 GIC 85 `panfrost-gpu/mmu/job` 仍为 0；
- 没有页表 fault / bus fault。

因此 **START_MMU 和 32-bit DMA mask 都不是最后缺失项**。

## 3. 厂方配置逻辑的进一步线索

反汇编厂方 `kbase_job_hw_submit`：

- 除 `JS_CONFIG_START_MMU` (bit10) 外，若
  `[kbase,#6904] bit23` 且 job attr bit11 成立，厂方还会设置：
  - `JS_CONFIG_DISABLE_DESCRIPTOR_WR_BK` (bit15)
  - `JS_CONFIG_THREAD_PRI(8)` (bit19)
- 厂方 `JS_CONFIG` 从每个 slot 的 `js_features` 读取（`[slot,#3580]`），
  Panfrost 则完全自己构造；后续需要比对 Android 实际 job slot 的
  `JS_CONFIG/JS_CONFIG_NEXT/JS_FEATURES`。

## 4. 已构建的下一诊断镜像（未上机）

`e4e4a3c8575a test: dump GPU/JOB/power registers on job timeout`：

在 timeout 时额外打印：

```text
GPU_INT_RAWSTAT/GPU_INT_STAT
GPU_FAULT_STATUS / GPU_FAULT_ADDRESS_HI:LO
JOB_INT_RAWSTAT / JOB_INT_STAT / JOB_INT_JS_STATE / JS_COMMAND
SHADER/TILER/L2 PWRACTIVE & PWRTRANS
```

镜像 md5：

```text
37521cfeee56ba1c784267d8760dfea8
```

该镜像曾尝试通过 p26 + BCB 安装，但电视在重启后再次离线，尚未取得 dump
输出。

## 5. 下一步

电视恢复后先取 timeout 寄存器 dump：

1. 若 `JOB_INT_RAWSTAT` 有 bit 但 GIC 计数为 0：查中断路由/使能；
2. 若 `JOB_INT_RAWSTAT=0`、`JS_COMMAND/status=ACTIVE`：查 JS_CONFIG
   的 bit15/js_features、GPU 核心 clock/power；
3. 若 `GPU_FAULT_STATUS` 非 0：按 fault 地址查页表/AS_MEMATTR；
4. 需要时再测试 `JS_CONFIG_DISABLE_DESCRIPTOR_WR_BK` 或统一 MIU0
   `0x20000000` bus 地址。
