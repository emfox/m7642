# 263 · Panfrost normal MMU leaf PTE 有效，但只有 identity AS 能执行

## normal MMU walk

identity 诊断版本仍构建 normal AArch64 页表。保留 context 后读取：

```text
job map va=0x2000000 pa=0x215ee000 tt=0x215ed000
root/L1 0x215ed000[0] -> table 0x215fe000
0x215fe000[0x10] -> table 0x215ff000
leaf PTE 0x215ff000 = 0x215EEF47
```

解码：

```text
output address = 0x215EE000 (与 job map pa 一致)
low bits = 0xF47
AttrIndx = 1, AF = 1, SH = 1, page valid, nG = 1
```

PTE 的 output address 正确，说明 Panfrost 页表内容和 walk 层级没有简单的 PA 错位；
但 GPU 在 normal AS 下不执行，identity AS 下 5ms 完成。

## 结论

问题不在:

- GPU core clock/commands（552MHz、clean-cache、cycle counter 正常）；
- job header、JS slot、shader 执行路径（identity 模式 job 可完成）；
- 简单 PTE output address/root offset。

剩余最可能:

- leaf PTE 属性（AttrIndx/SH/AP/AF/nG）与 MStar GPU MMU 期望不一致；
- AS_MEMATTR 与 leaf AttrIndx 的对应关系；
- GPU MMU 对页表内存的 cache/coherency 访问；
- vendor AS1 leaf PTE 与 Panfrost 的逐位差异。

下一步需在 Android 活动态 walk vendor AS1 的一个已映射 VA，比较其 leaf PTE
AttrIndx/AF/SH/AP 与 Panfrost `0x215EEF47`，而不是继续改 JS/clock。

TV 当前 mainline（identity 诊断版本），Android full-cap su 保留。
