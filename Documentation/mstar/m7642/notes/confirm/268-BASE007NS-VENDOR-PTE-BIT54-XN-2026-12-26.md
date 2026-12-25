# 268 · vendor PTE 高位是 bit54（XN），不是 bit62

vendor AS1 leaf PTE：

```text
0x40000055ff0443
bits set: 0,1,6,10,16,17,18,19,20,21,22,23,24,26,28,30,54
```

正确解码：

```text
valid = 3
AttrIndx = 0
AP1 = 1, AP2 = 0
SH = 0
AF = 1
nG = 0
bit54 = 1
bit62 = 0
```

Panfrost 去 IOMMU_CACHE 后的 leaf：

```text
0x21707e43
AttrIndx=0, SH=2, AF=1, nG=1, bit54=0, bit62=0
```

关键修正：vendor 高位 1 是 **bit54（XN/XN[1]）**，不是 bit62。

之前两个导致 TV 不可达的尝试：
- `mstar_fix_ptes` / `mstar_fix_ng` 页表后处理；
- `IO_PGTABLE_QUIRK_MSTAR_PTE` 中 `pte |= 1 << 62`
都把 **bit62** 当成目标位，这是错误位，很可能就是 TV 挂死/不可达的原因。
正确的下一步 quirk 应该是：

```text
PTE &= ~(nG | SH_OS | SH_IS)
PTE |= (1 << 54)
```

（同时保留 no-IOMMU_CACHE 带来的 AttrIndx=0。）

## 当前状态

- 上述错误 quirk/后处理已从源码撤销；
- 当前源码/镜像为 clean 无 cache 基线；
- TV 仍停在 U-Boot 后 Power Down，网络/ADB/SSH/串口不可达；
- TV 需手动断电恢复，之后重新验证 bit54 quirk。
