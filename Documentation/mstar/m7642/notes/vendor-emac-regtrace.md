# 厂方 `MStar-emac` 的寄存器写序列（运行时抓取，2026-12-05 15:2x）

方法：在 `mhal_emac_v3.c` 的 `MHal_EMAC_WritReg32()` 里加 400 条上限的 `pr_info("m7642w: %03x=%08x")`，
只记 `off < 0x40` 与 `off >= 0x100`。厂方驱动是**唯一已知可用**的参照，dmesg 里能直接读，
不依赖 eMMC 黑匣子。抓到 309 条。

## probe（~21.49 s）

```
000=00000010     CTL  = MPE（MDIO 使能）
000=00000000     CTL  = 0
000=0000001c     CTL  = TE|RE|MPE  ← 厂方在 probe 时**开一次再关**，此时还没有 ring
000=00000000     CTL  = 0
004=00000803     CFG  = CLK(bit11)|SPD|FD
028=00000003     IER  = 0x3
```

## open / 使能（~31.8 s）

```
004=00000803     CFG
000=00000020     CTL  = CLRSTAT
02c=0000ffff     IDR
028=0200e437     IER  ← 厂方的掩码（我们原来用的是 macb 的）
004=00000803     CFG
004=00000843     CFG  ← 链路起来后加 bit6
018=01700000     RBQP ← 紧接在使能之前
000=0000000c     CTL  = RE|TE
004=00000843 …
028=00000002     IER  ← 中断里重开
…（之后是每包 TAR=0x01710x00 / TCR=0x5x，以及 RSR=0x20 写 1 清除）
```

## 结论（2026-12-05 15:4x）

macb 侧**逐条照抄**了上面 open 尾部（CFG→CLRSTAT→IDR→IER→CFG→CFG→RBQP→CTL=RE|TE，
`imr` 回读变成厂方的 `0x1d001bc8` ✓），**`RE` 置位后仍整机停住** ✗
⟹ **差异不在使能序列，而在 probe 阶段厂方建立的状态**（`MDev_EMAC_init` 的
`HW_Reg_init` + `MemInit`：RIU 模拟块、CFG2 的 power-up、内部 PHY、以及我们看不到的
probe 期自检 `CTL=0x1c` 那一下）。

**下一步只有两条有信息量的路**：
1. 抓 **probe 阶段**的完整寄存器序列（同样方法，上限放到 2000，从 `MDev_EMAC_init` 入口开始）
2. 或先把 macb 的 RX 换成厂方的**描述符/内存布局**（`MemInit` 的 1 MiB carve-out + RBQP 位置），
   而不是 macb 自己的 ring —— 厂方 `RBQP=0x01700000`，我们在 `0x0169xxxx`
