# 262 · 决定性突破：MStar identity AS + PA JS_HEAD 使 Panfrost job 完成

在 Panfrost 上临时做两个诊断改动：

1. `panfrost_mmu_enable()` 对 MStar 把 AS 设为 identity：
   ```text
   AS_TRANSTAB = 0
   AS_TRANSCFG = AS_TRANSCFG_ADRMODE_IDENTITY
   ```
2. `panfrost_job_hw_submit()` 对 MStar 把 `jc_head` 设为 job 描述符的物理地址
   （`iova_to_phys()` 结果）而不是 GPU VA。

测试结果：

```text
job map js=0 as=0 va=0x2000000 pa=0x21484000 tt=0x21483000
JS start head=0x21484000 status=0x8
job complete after 5 ms: exception_status=1 fault=0x0
```

因此：

- GPU 核心、JS slot、shader 核心路径都能执行 job；
- job 能正常完成并写回 exception_status；
- 根因确定为 **MStar 的 AArch64 GPU MMU 页表/地址翻译**，不是 shader 时钟、corestack、PM51 或 job slot；
- 之前 `AS_MEMATTR`/`AS_TRANSCFG`/`AS_TRANSTAB` 表面值一致，但页表内容/PTE 属性或 GPU 访问页表路径有差异。

## 下一步

对比 Panfrost 的 AArch64 页表（root `tt=0x21483000`，VA 0x2000000）和 vendor
Android AS1 的 leaf PTE；检查：

- leaf PTE 的 output address、AttrIndx、AF、SH、AP；
- 页表内存是否需要 MStar MIU/coherency offset 或 cache sync；
- root/leaf 地址是否被 GPU MMU 正确访问；
- 是否需要不同 PTE 属性/AS 配置后再关闭 identity 模式。

TV 当前 mainline（identity 诊断版本，job 可完成），Android full-cap su 保留。
