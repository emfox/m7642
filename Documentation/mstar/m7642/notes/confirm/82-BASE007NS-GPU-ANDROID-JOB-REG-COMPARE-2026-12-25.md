# 82 · base007-ns GPU：Android/ mainline job slot、AS、GPU 配置逐项对照

## 1. Android 厂方 job 寄存器（probeRW r32）

读取 `0x1f341800`：

```text
slot0: HEAD=0xed66c100 TAIL=0xed66c100 AFF=1
       JS_CONFIG=0x00007b00 JS_CMD=0 JS_STATUS=0
slot1: HEAD=0 TAIL=0 AFF=1 JS_CONFIG_NEXT=0x00007b00
slot2: ...
0x1f3400c0 JS_FEATURES = 0x20e, 0x4fe, 0x7e
```

因此 Android 实际 `JS_CONFIG` 是 **0x7b00，不含 `JS_CONFIG_START_MMU` bit10**。
这也说明上一轮给 MStar 强制 START_MMU 是错误方向，已从当前分支移除。

Android GPU 电源寄存器：

```text
0x1f340100 SHADER_PRESENT=1
0x1f340110 TILER_PRESENT=1
0x1f340120 L2_PRESENT=1
0x1f340140 SHADER_READY=1
0x1f340240 SHADER_PWRACTIVE=1
0x1f340250 TILER_PWRACTIVE=0
0x1f340260 L2_PWRACTIVE=1
```

Android `AS` 状态（0x1f342400）：

```text
AS_TRANSTAB_LO = 0x8b5d7000 (AS0), 0x86538000 (AS1), ...
AS_TRANSCFG    = 0x42000006
AS_MEMATTR     = 0x4c8d888d8f88
AS_STATUS      = 0
```

## 2. mainline 对照结果

当前 base007-ns 候选（低页表 + 低 GEM + vendor memattr + no START_MMU）：

```text
JS_CONFIG=0x7b00
JOB_INT_MASK=0x70007
GPU_INT raw=0x600 stat=0
SHADER_PWRACTIVE=0，L2_PWRACTIVE=1，TILER_PWRACTIVE=0
AS0/1: STATUS=0，TRANSTAB 低 4GB，TRANSCFG=0x42000006，
       MEMATTR=0x4c8d888d8f88
```

另对比 GPU 配置：

```text
GPU_JM_CONFIG     0x000f0000   (Android/mainline 一致)
GPU_SHADER_CONFIG 0x00020000   (一致)
GPU_TILER_CONFIG  0           (一致)
GPU_L2_MMU_CONFIG 0           (一致)
GPU_PWR_OVERRIDE0/1 = 0        (一致)
```

唯一显著差异是 Android `SHADER_PWRACTIVE=1`，mainline 为 0；同时 Android
`GPU_INT_MASK=0x10581`，mainline 为 `0x30081`（后者是 Panfrost 的
`error|perfcnt|clean_caches` 掩码）。

## 3. 已排除的方向

- 32-bit DMA mask 不能改变 GEM 页：`panfrost_gpu_init()` 之后会用
  `GPU_MMU_FEATURES` 的 PA bits=40 再次 `dma_set_mask_and_coherent()`；
  只有 `GFP_DMA` GEM patch 才让 job/页表实际落在低 4GB；
- 空 AS flush、INA bits、low page tables、vendor memattr、low GEM、
  START_MMU、DMA mask、运行时写 Android PM 值、写 `GPU_PWR_KEY`/
  `GPU_PWR_OVERRIDE1` 都没有让 job 完成；
- MIU offset 直接改 `paddr_to_iopte/iopte_to_paddr` 会破坏软件页表遍历
  （见 note 81），已 revert。

## 4. 下一步

关键仍是 **SHADER_PWRACTIVE=0** 与 **job 不启动**。需要：

1. 从 Android 的 `AS_TRANSTAB` 地址内容判断它装的是 CPU physical
   （如 0x8b5d7000）还是 CPU+0x20000000 的 MIU bus 地址；
2. 若页表/描述符地址确实是 MIU0 bus，需在 io-pgtable 中只对 leaf PTE 与
   root/child table 指针分别做正确转换，不能再用本轮失败的统一加减法；
3. 继续查厂方 shader power/clock 控制（Android `SHADER_PWRACTIVE=1`，
   mainline 0）；重点不是 AS/JS 配置，而是 GPU 电源状态机。
