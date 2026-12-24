# 81 · base007-ns GPU：MIU0 0x20000000 offset 试验把软件页表遍历打坏

## 1. 两次有效现场

### low page tables + 32-bit DMA mask

在 `9d80c17b8deb` 的 image（#44）上，低页表 + vendor memattr +
no-flush + 32-bit DMA mask 后：

```text
job map js=0 as=0 va=0xa0465c0 pa=0x22b755c0 tt=0x22b2c000
```

GEM pages 仍被 `drm_gem_shmem` 放在 4GB 以上；因此又给
`panfrost_gem_create` 加 `GFP_USER|__GFP_DMA`（commit `9d80c17b8deb`）：

```text
job map js=0 va=0xa0465c0 pa=0x2204c8c0 tt=0x21483000
```

job 描述符和页表都落在低 4GB，但仍：

```text
gpu sched timeout ... status=0x8 (ACTIVE)
gpu dbg: JOB raw=0 stat=0 jsstate=0 JS_CMD=0
         pwr sh=0x0 tiler=0x0 l2=0x1
```

所以“page table / GEM buffer 在 4GB 以上”不是 job ACTIVE 的唯一原因。

### MIU0 offset 试验（失败）

尝试把 PTE paddr 与根 TTBR 加 `0x20000000`（`MIU0_BUS_BASE`），
修改 `io-pgtable-arm.c` 的 `paddr_to_iopte()/iopte_to_paddr()` 与
Panfrost `transtab`：

- 构建成功（`0adffe470264`，image md5 `af73b55b...`）；
- 上机后 Weston/GL 初始化失败：`weston-simple-egl: Assertion
  'display.display' failed`；
- dmesg 出现 `__arm_lpae_map` 的 paging request：

```text
Unable to handle kernel paging request at virtual address ffffff8001579280
__arm_lpae_map+0xa4/0x454
arm_lpae_map_pages+0x100/0x1dc
panfrost_mmu_map+0x64/0xc0
```

该地址恰好是 CPU page-table 地址减去 `0x20000000`，说明在
`paddr_to_iopte()` 统一加 offset、`iopte_to_paddr()` 统一减 offset
的简单改法会破坏软件页表遍历（子页表 PTE 也被当 leaf 地址处理）。
该试验已 `git revert`，不保留为候选。

## 2. 有效结论

- AS_ACTIVE 已修复（低页表 + vendor memattr + no initial flush）；
- job 描述符/内存已经能落在低 4GB（`GFP_DMA` GEM patch）；
- job 仍 ACTIVE、JOB_INT_RAWSTAT=0、shader/tiler PWRACTIVE=0；
- 现在更像是 job slot 配置 / 电源或时钟，而不是 buffer 地址。

## 3. 下一步

1. 比较 Android 活跃 job 的 `JS_CONFIG/JS_CONFIG_NEXT` 和
   `JS_FEATURES`，确认 `JS_CONFIG_DISABLE_DESCRIPTOR_WR_BK` (bit15)
   等位是否为 MStar 必需；
2. 用 `job map`/寄存器 dump 检查 `SHADER_PWRACTIVE=0` 是 job 没到
   shader，还是 MStar 还要独立 shader clock/power 门控；
3. 如果再做 MIU offset，必须在 io-pgtable 中区分“leaf data PA”和
   “child table PA”，只对页表 root/child 做正确转换，不能简单在
   所有 paddr 上加减，否则会重现本轮 paging request。
