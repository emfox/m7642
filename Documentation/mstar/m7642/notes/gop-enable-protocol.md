# GOP 使能/提交协议 —— 从 m7642 自己的 GPL 源码里挖出来的三条

> 来源：`Documentation/mstar/m7642/reference/m7642-hal/`（TCL 的 GPL 发布，**m7642 的** HAL，
> 不是 `kernel/mstar-4.9/drivers/mstar2/` 那套 m7322 参考实现）。
> 关键文件：`mhal_gflip_reg.h`（105 条寄存器定义）、`mdrv_gflip.c`、`mhal_gflip.c`、`mhal_graphic.c`。
> 发现时间：2026-12-06 23:0x。此前工程里所有"trigger 不存在""地址不存在"的判断都要按这份重新看。

---

## 1. 我们一直缺的那个寄存器：`REG_GOP_MUX_TRIGGER`

```c
/* mhal_gflip_reg.h */
#define REG_GOP_MUX_TRIGGER          0x007c
    #define REG_GOP_MUX_TRIGGER_BIT  (BIT(14))

/* mhal_gflip.h */
#define SUPPORT_GOP_OPMUX_TRIGGER        ← 是**开着**的

/* mdrv_gflip.c, MDrv_GFLIP_Set_GWIN_Enable() */
#ifdef SUPPORT_GOP_OPMUX_TRIGGER
    // mux trigger need to effective before enable GWIN
    MHal_GFLIP_WriteGopReg(0x0, 0x0, REG_GOP_MUX_TRIGGER,
                           REG_GOP_MUX_TRIGGER_BIT, REG_GOP_MUX_TRIGGER_BIT);
#endif
MHal_GFLIP_Fire(u32GOPBitMask);
```

**地址换算**（用我们自己的实测锚点 `REG_GOP_MUX = 0x7E → 0x1F2405F8` 校准，
全局 bank 的字步长 = 4 字节）：

```
word 0x7C → 0x1F240400 + 0x7C*4 = 0x1F2405F0     ← trigger 在这里，bit14 = BIT(14)
word 0x7F → 0x1F240400 + 0x7F*4 = 0x1F2405FC     ← REG_GOP_BANK_SEL（实测 0x6210）
```

而且这个字是**双用途**的：

```c
#define REG_GOP_BANK_SEL_EX      0x007c      ← 同一地址
```

| `0x1F2405F0` 位 | 含义 |
|---|---|
| bit 4 | **GOP4 的提交位**（gop4 的 ack 不在 `0x5FC`，在 `0x5F0`）|
| bit 14 | **OPMUX trigger**（升一次，与窗口使能同一批提交）|

## 2. 提交位（`Fire`）到底写哪一位

`MHal_GFLIP_Fire(u32GopBitMask)` 把实例号映射成**名字对不上号**的位：

| 实例 | 宏名 | 位 | 寄存器 |
|---|---|---|---|
| gop0（4G）| `GOP2G_WR_ACK` | BIT(12) | `0x1F2405FC` |
| gop1（2G）| `GOP2GX_WR_ACK` | BIT(13) | 同上 |
| gop2（1G）| `GOP1G_WR_ACK` | BIT(14) | 同上 |
| gop3（1GX）| `GOP1GX_WR_ACK` | BIT(15) | 同上 |
| gop4（DW）| `GOP1GX0_WR_ACK` | BIT(4) | **`0x1F2405F0`** |

与 `_HAL_GOP_UpdateReg()` 的 `u8Gop == 0 → GOP_BIT12 … 4 → GOP_BIT4` 完全一致。
另有强制路径：`GOP_FWR = BIT(9)`（`0x5FC` 的 bit9），`bForceWriteIn` 时"置 FWR → 回读 → 清 FWR"。

## 3. 使能窗口前必须 `mdelay(1)`

```c
/* mdrv_gflip.c, 恢复窗口使能 */
if (GWinEnable[i] > 0) {
    // delay 1ms
    // because of the GWIN clock is not gated, GOP clock is gated
    // if we enable GWIN without delay, the GWIN would fetch some garbage
    mdelay(1);
}
MHal_GFLIP_WriteGopReg(i, GFLIP_GOP_BANK_IDX_1, REG_GOP4G_GWIN_CTRL0(0),
                       GWinEnable[i], 0xFFFF);
```

完整顺序（与 `SUPPORT_GOP_OPMUX_TRIGGER` 一起看）：

```
1. BAK_SEL/CTRL0 复位位 → 恢复 CTRL0                                     (收尾性动作)
2. 使能前 mdelay(1)                                                      ★ 从没做过
3. 写 GWIN_CTRL0（bank1 word0）= 使能值，掩码 0xFFFF
4. MUX_TRIGGER（0x1F2405F0）bit14 ← 1                                    ★ 从没做过（地址未知）
5. Fire：BAK_SEL |= 该实例的 ack 位（gop0 = bit12）
```

> 注 1：`_HAL_GOP_GWIN_Enable()`（graphic 路径）**没有** delay 也没有 trigger，
> 只做"清 `GOP_4G_CTRL0` bit11 + 写 GWIN0_CTRL0 bit0"。两条路径不是一回事。
> 注 2：代码里 trigger 写在窗口使能**之后**，但注释要求它"在使能 GWIN 之前生效"——
> 两者靠第 5 步的 `Fire` 一起锁存，所以关键是**trigger 与窗口使能在同一批提交里**，
> 而不是源码里的先后行号。

## 4. 对照：我们的驱动原来缺什么（已在 `mstar-gflip.c` 补齐）

| 项 | 厂方 | 我们（改之前）|
|---|---|---|
| 使能前 `mdelay(1)` | 有，附原因注释 | ✗ 无 |
| `MUX_TRIGGER` bit14 | 有 | ✗ **从来没写过**（地址当时未知）|
| 提交位 | 按实例映射 12/13/14/15/4 | ✓ 已有 `commit_bit`，但 **gop4 写进了错误的 bank** |
| `Fire` 与 `FWR` | 两种路径并存 | ✓ 两种都有 |

改动（`drivers/video/fbdev/mstar-gflip.c`）：

1. 新增 `G_BANK_SEL_EX 0x7c` / `G_MUX_TRIGGER BIT(14)` 与 `mstar_gflip_mux_trigger()`；
2. `mstar_gflip_fire()`：`instance < 4` 走 `0x5FC`，否则走 **`0x5F0`**；
3. `mstar_gflip_enable(on=true)`：先 `mdelay(1)`；
4. 使能序列末：`commit → mux_trigger → fire`。

## 5. 为什么这条值得单独写一篇（它可能就是根因）

工程里最顽固的症状是"**面板上是旧 logo + 雪花/彩条**"。
厂方注释给的失败模式是"**GWIN 会抓到垃圾（fetch some garbage）**"。
我们在 12-06 之前的每一次"使能窗口"实验，恰好**三条都缺**（无 delay、无 trigger、gop4 走错 bank），
而所有"画面变了一点"的记录都是改格式/缩放/OSD 使能位得到的 —— 那些正好绕过了这一层。

⟹ 下一次上机的实验（判据仍然是"**左上角是不是红块**"，不是"变了吗"）：

```
1. 我们的内核 + 修复后的 mstar-gflip（enable=1）
2. 缓冲填四象限图，窗口指向它，1920×1080 / ARGB8888 / CSC=0
3. 依次：mdelay(1) → 窗口使能 → trigger(0x5F0 bit14) → Fire(0x5FC bit12)
4. 若仍无内容，再单独试：只写 trigger 不使能窗口 / 使能窗口不写 trigger（两态对照）
```

## 6. 附带：m7322 内核树里的三条约定（来自用户提供的 4.9 树）

| 约定 | 值 | 备注 |
|---|---|---|
| `REG_CHIP_BASE` | `mstar_pm_base + 0x203C00` ⟹ **`0x1F203C00`**（chip-top / PADMUX，字访问 `addr<<2`）| 我们从未碰过这块 |
| `PADMUX_REG_BASE` | `0x151E00`，每 pad 2 字节 | 与 chip-top 结合才能定位 pad 复用 |
| GPIO 索引 | ≈ `pad + 0x2ADA`（m7322 上 4 例验证：95→0x2B39、172→0x2B86、173→0x2B87、181→0x2B8F）| ⚠ **与 `HANDOVER.md` §四.5 的 GPIO 表冲突**（那里 pad 143 → `0x2B86`，而按此式 `0x2B86` 是 pad 172）⟹ TCON I2C 那条"排除"要复核 |
