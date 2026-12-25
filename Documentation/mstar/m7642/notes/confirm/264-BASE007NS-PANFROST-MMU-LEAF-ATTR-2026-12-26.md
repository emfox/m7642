# 264 · Panfrost normal leaf PTE 读回与 identity 对照

保留 context 后读 normal AArch64 MMU：

```text
root 0x215ed000
L1/L2 0x215fe000
L2/L3 0x215ff000
leaf PTE 0x215ff000 = 0x215EEF47
```

解码：

```text
output address = 0x215EE000 (与 job map pa=0x215ee000 一致)
AttrIndx = 1
AF = 1
SH = 1
nG = 1
valid page
```

## 当前结论

- identity AS + JS_HEAD=PA 时 job 5ms 完成（见 note 262/263）；
- normal AS 下 leaf PTE 的 output address 正确，说明不是简单 PA/offset 错误；
- normal AS 下 job 不执行，而 identity AS 下可执行；
- 因此剩余差异集中在：
  - leaf PTE 属性与 MStar GPU MMU 期望不一致；
  - AS_MEMATTR 与 AttrIndx 的对应/缓存属性；
  - GPU MMU 访问页表的 cache/coherency/PTW 语义；
  - 页表层级/root 布局与 vendor 不同。

下一步：从 vendor Android AS1 取一个已映射 VA 的 leaf PTE，逐位比较 output、AttrIndx、AF、SH、AP、nG、PTW 配置；不要再改 JS/clock。

TV 当前 mainline（identity 诊断版本，job 可完成），Android full-cap su 保留。
