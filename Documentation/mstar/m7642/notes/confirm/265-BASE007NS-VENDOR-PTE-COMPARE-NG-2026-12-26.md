# 265 · vendor AS1 PTE 对照与 Panfrost PTE 属性差异

## vendor 活动态 AS1

```text
AS1 TRANSTAB=0x85aab000
AS1 TRANSCFG=0x42000006
AS1 MEMATTR=0x4c8d:0x888d8f88
JS0_HEAD=0xf2aac280
```

4 级页表 walk：

```text
L0[0] -> 0x8541a000
L1[3] -> 0x8541f000
L2[0x195] -> 0x70902000
L3[0xac] = 0x40000055ff0443
```

解码：

```text
output PA=0x55ff0000
AttrIndx=0
AP=1
AF=1
SH=0
nG=0
bit62=1
```

## Panfrost normal PTE

```text
原始：
  0x215EEF47  AttrIndx=1, SH=3, AF=1, nG=1, bit62=0
去掉 IOMMU_CACHE 后：
  0x21707E43  AttrIndx=0, SH=0, AF=1, nG=1, bit62=0
```

因此去掉 IOMMU_CACHE 后，只余：

```text
vendor nG=0 bit62=1
Panfrost nG=1 bit62=0
```

但去 cache 后 job 仍 timeout。

## nG/bit62 后处理实验

在 `panfrost_mmu.c` 中临时增加 PTE 后处理（先同时清 bit11/置 bit62，再单独清
bit11）后，mainline 启动后 SSH/ADB 不可达，powercycle 回 Android 后恢复；
说明该后处理或 PTE 位修改不安全，已全部撤销。随后重建干净 no-cache mainline
并验证启动成功：

```text
Linux version 7.4.0+ #224 ... Sat Dec 26 00:03:23 CST 2026
SSH_UP
```

## 结论

- identity AS 可让 job 完成（旧结论有效）；
- vendor 与 Panfrost PTE 差异确认为 AttrIndx/SH 以及 nG/bit62；
- 只做去 `IOMMU_CACHE` 可将 AttrIndx/SH 调到 vendor 值，但不足以完成 job；
- 直接页表后处理不安全，需用更安全的方式（io_pgtable 属性或单 bit 串口验证）测试
  nG/bit62，不能把导致启动不可达的补丁留在 TV。

TV 当前 mainline（clean no-cache #224），Android full-cap su 保留。
