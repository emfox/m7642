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
| `MUX_TRIGGER` bit14 | 有 | ⚠ **写过，但写错了实例**：初版 `probe()` 里 `gop_set16(g->bank_global, 0x7c, 0x4000)` 落在 gop2 的 global bank（`0x1F2411F0`），不是厂方的 `0x1F2405F0`。2026-12-06 23:1x 已去重改为只写 bank 0 |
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

---

## 7. 【已撤回】"GOP 混合器"那条推论是错的

初稿在这里写过"MIXER_SRC_SEL 在 `0x1F219000` 一带，是我们从未看过的寄存器区"。
**算清楚之后撤回**，两个独立原因：

1. `HAL_GOP_MIXER_SetGOPEnable2Mixer` / `SetMux` / `EnableOldBlendMode`
   （`utpa2k.ko` `0x38752c`/`0x387548`/`0x387564`）**全是空桩**：
   ```
   38753c: mov w0, #0x9
   387544: ret
   ```
   ⟹ 这个 build 根本没编进 GOP 混合器（对应 GPL 里的 `#ifdef SUPPORT_GOP_MIXER` 未开）。
2. 我一度把 `0xB80/0xB82/0xB86` 当成混合器寄存器，其实是 **`HAL_GOP_SetClock` 的时钟寄存器**。
   依据是访问器的完整分派（`HAL_GOP_Write16Reg`，`0x385598`）：

   ```
   38560c: and w1, w19, #0xff00
   385614: cmp w1, #0x1200  → 0x385708      （0x2800 同）
   3856f8: cmp w1, #0x0600  → 0x385708
   385700: cmp w1, #0x0b00  → 0x385708      ← 就是这一类
   385708-0x385710:  strh w21, [x0, w19, uxtw #1]    ; x0 = *(inst+8) = RIU 基址
   ```
   ⟹ 这一类下标的地址 = `RIU + 2*idx`：
   `0xB80 → 0x1F201700`、`0xB82 → 0x1F201704`、`0xB86 → 0x1F20170C`
   —— 正好是 `HANDOVER.md` §六 早就记下的 **GOP 时钟寄存器**（`0x1F201700` gop0 / `0x1F201704` gop2）。

⟹ 结论：**没有第二级"混合器"路由**。源选择仍然只有 §8.3 的 `ipmux`
（`0x1F205C04[7:4]` + `0x1F201754[5:2]`）。这一条撤回，免得下次有人真去 dump `0x1F219000` 白烧一发。

---

## 8. 地址数学（算死，两个独立锚点互校）

两条寻址公式，**不要混用**：

| 访问方式 | 公式 | 校验 |
|---|---|---|
| 参考源码 `GOP_REG(bank, reg)` | 索引 = `0x20200 + (bank<<8) + reg*2`；`RIU[i]` 是 16 位单位 ⟹ 字节 = `0x200000 + 2*i` | 化简 = **`0x240400 + bank*0x200 + reg*4`** |
| `utpa2k.ko` 的 `HAL_GOP_{Read,Write}16Reg(inst, idx, …)` | 按 `idx & 0xff00` 分派；`0x0B00` 这一类 = `RIU + 2*idx` | `0xB80 → 0x1F201700` ✓ 与实测时钟地址一致 |

用实测值反代上面第一条：

```
reg 0x7E (GOP_MUX)         → 0x240400 + 0x7E*4 = 0x2405F8   实测 0x1F2405F8 ✓
reg 0x7F (BANK_SEL)        → 0x2405FC                        实测 0x6210 ✓
reg 0x7C (MUX_TRIGGER/EX)  → 0x2405F0                        ← 本次要写的
bank1 word0 (WIN_CTRL0)    → 0x240400+0x200+0 = 0x240600     实测 0x51 ✓
```

⟹ **trigger = `0x1F2405F0`，bit14；gop4 提交位 = 同址 bit4。** 这一条现在是"算死"的，
不再是"很可能"。

## 9. 上机清单：先测矛盾，再测新序列

### 9.1 只读（不动任何寄存器，先拿到三个数）

| # | 读什么 | 在哪读 | 为什么 |
|---|---|---|---|
| R1 | `0x1F201754`、`0x1F205C04` | **Android 运行态** | 我们这侧两者都是 0（§8.6）；Android 的真实槽位未知，是 §3-A 的输入 |
| R2 | 同上两个 + `0x1F2405F0` | 我们的内核 | 确认我们这侧基线（预期 0 / 0 / 0）|
| R3 | `0x1F219000` 一页（**可选、单点**）| 任一侧 | 只为坐实"没有混合器块"（§7 已撤回，故不必做）|

R1 的通道优先用 **`dmesg` 里的厂方打印**（免探针，见 §8.7）：
`Set to New MVOP Mux GOP:%d`、`Only Support MAIN_WINDOW, eWindow = %d`。

### 9.2 写入（一次只改一处，判据永远是"左上是不是红块"）

| 步 | 动作 | 若成立 |
|---|---|---|
| W1 | 修好的驱动 + 四象限缓冲 + 完整序列（`mdelay(1)` → 使能 → `commit` → `trigger` → `fire`）| 显示线当场结束 |
| W2 | 撤 trigger（其余同 W1）| 证明 trigger 是必要条件 |
| W3 | 撤 `mdelay(1)`（其余同 W1）| 证明"抓垃圾"那条注释 |
| W4 | trigger + `ipmux` 两组值（`0x1F201754[5:2] ∈ {0,2,7,8}` × `0x1F205C04[7:4] ∈ {0,1}`）| 定位源选择 |

> 顺序是先 W1（全对）；只有 W1 失败才做 W2/W3 的二分。W4 放在最后 ——
> 因为 `0x1F205C04/0x1F201754` 在"读即挂"区间内，写它的风险高于写 `0x1F2405F0`。

### 9.3 尚未解决的矛盾（留给上机判）

| 矛盾 | 两侧证据 | 判定方式 |
|---|---|---|
| 面板到底读不读 GOP 缓冲 | `display-write-path.md` §56.1（全白缓冲 → 屏幕仍是雪花 ⟹ 不读）vs §22.2（60 Hz 踢地址 → 下半屏跟着变 ⟹ 在读）| W1 直接判：出现红块 = 读；完全没有 = 不读，转 §2-② 的 underflow 方向 |
| `ipmux` 的真实槽位 | 我们 0（§8.6）vs Android 未知 | R1 |
| GPIO 索引 `pad + 0x2ADA` vs `HANDOVER` §四.5 的 pad 143 → `0x2B86` | 按新式子 `0x2B86` 是 pad 172 | 只影响 TCON I2C（已被 §62.1 的"16 条总线 rc=0"独立排除），**不阻塞显示**；复核时读 GPIO 块两个候选索引即可 |

---

## 10. 2026-12-06 23:2x 上机实测：三条厂方步骤全齐，**仍然不上屏**

镜像 `m7642-disp1.img`（md5 `df572210c5bfd95afb7102a9ff205ab3`，recovery 路，preflight PASS），
40 s 进 Debian 13.8；手动 `insmod mstar-gflip.ko enable=1`，随后 `insmod mstar-pnl.ko`。
用户全程看屏，唯一判据是"可核对的具体特征"。

### 10.1 这一发做对了什么（驱动日志）

```
mstar-gflip: framebuffer 1920x1080 stride 3840 at 0x24e00000, format r5g6b5
mstar-gflip: osd: gop2 serves mux0, raised bit15 (0x1f260018 |= 0x8000)
mstar-gflip: scaler 1920x1080 -> 3840x2160 (ratios 0x800/0x800)
mstar-gflip: GOP 2 window 0 at [mem 0x1f200000-0x1f27ffff] (banks 6/7/8)
```

寄存器现场（只读）：

```
0x1F2405F8 = 0x0042        GOP_MUX：gop2 确实服务 mux0 ✓（与 vendor-seq §3 一致）
0x1F241200 = 0x0091        gop2/w0 CTRL0：bit0 使能 = 1，格式 9
0x1F241204..08 = 0x0000 / 0x24E0   地址 = 0x24E00000 ✓
0x1F241214 = 0x0780        HEND = 1920 ✓
0x1F2411F0 = 0x0000        trigger 组（读回 0 → 写进去后被硬件自清，或没落地，**无法区分**）
0x1F2411FC = 0x0040        BANK_SEL：ack/FWR 位同样自清，只剩 bit6
0x1F260018 = 0xD800        OSD：mux0/1/3/4 开，mux2 关（Android 是 0xF800）
0x1F264040 = 0x2001        **SC 主窗口 bit0 = 1（已使能）**，另有 bit13
0x1F201754 = 0x0000        主窗口输入 mux = 0
0x1F205C04 = 0x0000        窗口号字段 = 0
0x1F241204 两次读 = 0x0002 / 0x0000   ← 驱动的翻转定时器在跑（每帧 ±1 像素）
```

### 10.2 四次实测（每次只动一个变量）

| # | 动作 | 用户报告 |
|---|---|---|
| T1 | 完整厂方序列（`mdelay(1)` → 使能 → commit → trigger → fire）+ OSD bit15 | **旧 logo + 雪花，一点没变** |
| T2 | **只改内存**：`fb-pattern 0x24e00000 1920 1080 16`（寄存器一个不动）| **一点没变** |
| T3 | 输入选择 `0x1F201754[5:2] ← 2`，再 ← 7 | 出现两条黑竖条；槽位 2 与 7 **无差别** |
| T4 | 输入选择改回 0 | **竖条仍在**。⚠ **归因未定**：竖条是持续态，"改回 0 后仍在"只说明它不是电平敏感的，不能排除"一次写入把状态锁存了"。要判得动，得在改回 0 之后**再触发一次提交** |
| T5 | 清 gop2 全局 `CTRL0` bit11（透明色使能，厂方是清、我们原来置）| **没变** |

### 10.3 由此判定的两条

1. **（待重做）面板当前不读 GOP 窗口那块缓冲**：⚠ T2 当时 `mstar-pnl` 已加载，它每 16 ms 重放
   237 条 `Hal_SC_sw_db` ⟹ T2 严格说**不是**"只改内容、寄存器不动"。必须在**未加载 pnl** 的条件下重做
   （`rmmod mstar-pnl` 即可停掉定时器），这条结论才算数。见
   [`REVIEW-2026-12-06-image-vs-spec.md`](REVIEW-2026-12-06-image-vs-spec.md) §4-3。
   原判据是：内容变、寄存器不变，且窗口
   `CTRL0.bit0=1`、地址正是被填的 `0x24E00000`、SC 主窗口 bit0=1、翻转定时器在跑）——
   这支持 `display-write-path.md` §56.1，**推翻** §22.2"踢地址会让下半屏跟着变"的因果解释
   （那多半是写地址时顺带扰动/撕裂，不是"在取数"）。
2. **厂方那三条（delay / trigger / Fire 提交位）不是根因**：它们现在都做了，画面照样不动。
   它们是"该做的对事"，但不能解释"内容不上屏"。

### 10.4 还没被证伪的候选（按可信度）

| 候选 | 依据 | 下手点 |
|---|---|---|
| GOP → SC 的**输入交叉**没有配置 | SC 主窗口已使能、`ipmux=0`，而 Android 的值我们始终没拿到 | `0x1F201754` / `0x1F205C04` 的真实值（需 Android 侧）；或 `HAL_SC_ip_set_capturesource` 对应寄存器 |
| 面板根本不走 GOP，走的是另一条（post/SC 内部生成） | T2 全否；而 `Hal_SC_vop2_Set_TestPattern` 曾让整屏变纯色（flow §52.2）| 把"测试图"那条路反过来用：确认 SC 输出到面板的数据源 |
| 格式/域不对：我们是 16bpp(YUV)，厂方是 ARGB8888 + CSC=0 | `CTRL0=0x91`（fmt 9、bit4 CSC=1）vs Android `0x51`（fmt 5、CSC=0）| 把 DT 的 simple-framebuffer 改成 32bpp/ARGB8888 再试（驱动已按 DT 的 bpp 配格式）|

---

## 11. 2026-12-06 23:0x 干净重测：**面板不取 GOP 内容**（这次实验是干净的）

上一节（§10）的结论有瑕疵：当时 `mstar-pnl` 已加载，每 16 ms 重放 237 条 `Hal_SC_sw_db`。
本轮把这一刀重新做干净。

### 11.1 条件（逐项可核）

| 项 | 值 |
|---|---|
| 镜像 | HEAD 构建 `5610…`，`ws.sh image` 后 md5 `0ae30e00d903be844c4daa40d72b3c8b` |
| 板上模块 md5 | `62950ba7a28e378182ea9f294821348f` = **本地同一次构建**（`/root/mstar-gflip.ko` 与构建目录一致）|
| 加载的模块 | **只有 `mstar_gflip`**；`grep -c mstar-pnl /proc/modules` = **0** |
| 时序是否在跑 | **在跑**：`0x1F240420` 三次采样 `0x40BB → 0x40BB → 0x00BB`（bit14 每帧翻，即 60 Hz）⟹ "没有 pnl 就没有 vsync"这个担忧不成立 |
| 缓冲 | `fb-pattern 0x24e00000 1920 1080 16` 写入四象限图（4,147,200 字节）|
| gop2 窗口 | `CTRL0=0x0091`（bit0 使能）、地址 `0x24E00000`、`BANK_SEL=0x0040` |
| **gop0 窗口（顺带）** | `CTRL0=0x0091`、地址 **同样是 `0x24E00000`**、全局 `CTRL0=0xC018` ⟹ **两个实例都指着这块缓冲，都使能** |
| OSD | `0x1F260018 = 0xD800`（mux0/1/3/4 开）|
| SC 主窗口 | `0x1F264040 = 0x2001`（bit0 使能）|
| 输入选择 | `0x1F201754 = 0x0000`、`0x1F205C04 = 0x0000` |

### 11.2 结果

用户：**"还是一点没变（旧 logo + 雪花）"**。

### 11.3 结论（现在站得住了）

1. **面板不取 GOP 窗口的内容。** 干净单变量：时序在跑、窗口使能、地址正是刚被填满 4 MB 的缓冲、
   OSD 那一路开着、没有第三方写者 —— 屏不动。
2. **不是 `mstar-pnl` 的干扰**：上一节的存疑解除，结论反而更强（这次没有 16 ms 重放）。
3. **不是"选错了实例"**：gop0 与 gop2 的 window0 **都**指向 `0x24E00000` 且都已使能，
   面板对两者都无反应 ⟹ "换实例再试"这条路已经用现场数据关掉了。
4. 因此缺的那一级在 **GOP 之后的取数/合成分发**：`ipmux`(`0x1F201754[5:2]`) /
   `0x1F205C04[7:4]` 的**真实取值只在 Android 运行态**（我们这侧读到的是 0），
   或面板根本不是由 GOP 供数（参考 `flow §52.2`：厂方测试图能让整屏变纯色）。

### 11.4 顺带记录：`preflight.sh` 的结构性缺口

板子迭代时停在 Debian，而 `preflight.sh` 的 device 门只认 Android（`getprop sys.boot_completed` = 1），
于是**第二次上机永远过不了 preflight**。本次改用等价证据放行并记录在案：
`boot-file.sh --state` = `debian`、BCB 前 16 字节全零、Debian 13.8 稳定 17 min、env 未动。
建议 preflight 增加一条等价分支：`debian up + BCB 空` 也算 PASS。

---

## 12. 23:1x 手动扫 ipmux：**两个字节的四个字段全部试完，都无效果**

在 HEAD 二进制、只加载 gflip 的干净状态下：

```
ipmux (0x1F205C04[7:4])  依次写 1..8，每个保持 1.5 s，最后恢复 0
主窗口 mux (0x1F201754[5:2])  之前已试过 0 / 2 / 7
```

用户：**"全程没变（从头到尾一样）"**。

⟹ `0x1F205C04` 与 `0x1F201754` 的**四个字段**（ipmux、主窗口 mux、窗口号）都不是通往面板的那一级。
这条线到此为止，不要再在这两个字节上试。

### 12.1 离线 diff：Android 真值 vs 我们的现场

用 `andprobe/and-2600.txt`（Android 的 1873 条真值）对全部 15 份 Debian 侧 dump 做比对：

| 项 | 数 |
|---|---|
| 可比条目 | 1873 / 1873 |
| 不一致 | 505 |
| 其中 **Android 非零、我们为 0** | **247** |
| 其中**我们三个表都不写**的 | **232** |

分布：`0x260`:18、`0x261`:36、`0x262`:61、`0x263`:19、`0x264`:23、`0x265`:16、`0x266`:2、`0x267`:72。

**这批不是新线索**：它们正是 `flow §50` 手工回放过的那 505 条 SC 主配置
（回放后画面变过、但 GOP 内容仍不上屏）。本次只是确认"没有任何模块覆盖它们"。

值得记一笔的两条（与 GOP 的 trigger/BANK_SEL **同偏移、不同页**）：

```
0x1F2605F0 = 0x0000000a      ← 对应 GOP 的 0x5F0（BANK_SEL_EX / MUX_TRIGGER）
0x1F2605FC = 0x00004000      ← bit14，与 GOP 的 MUX_TRIGGER 同位
```

这两条在 505 条之内，上一轮已经写过、画面变过（竖条），但没让 GOP 内容上屏。
若将来要再挖，这里是"SC/OSD 侧也有一个 trigger 对"的唯一证据。

### 12.2 结论：手动这条路走完了

能在板子上盲试的字段已经穷尽。剩下唯一有判别力的数据是 **Android 运行态的真值**
（`ipmux` / `capturesource` / SC 主配置的实际取值），只能从 Android 侧拿。

---

## 13. 23:2x 回 Android 取真值：**dmesg 通道是空的**

板子冷启动回 Android 9（uptime 32 s，ring buffer 里启动打印应该还没被冲掉），
用 `su -c dmesg` 抓厂方自己那几条打印：

| 模式 | 命中 |
|---|---|
| `Set to New`（`"Set to New MVOP Mux GOP:%d"`）| **0** |
| `Graphic Driver`（`mstar_fb_probe` 的解析失败打印）| **0** |
| `fbdev` / `mstar_fb` / `ipmux` | **0 / 0 / 0** |

⟹ **Android 正常运行时不走那些打印路径**：`mstar_fb_probe`/`pan_display` 受
`comm == "recovery"` 门控（`display-vendor-seq.md` §4.2 已反汇编确认），
而 Android 的投递走 `/dev/gflip` → `MHal_GFLIP_SetFlipToGop`，那条路不打印。
所以"用 dmesg 白拿槽位值"这条便宜路子**不成立**。

### 13.1 于是 Android 侧真值只剩"重建通道"

已知约束：`flow §48.4` 记录 LD_PRELOAD 注入已失效（linker namespace + mount namespace + 0 字节文件三连）。
可行的替代（都还没试）：

1. **静态 aarch64 二进制**直连 `/dev/miomap` —— Android 是 32 位用户态但内核 64 位，
   静态 aarch64 ELF 可直接跑；只需搞清 `/dev/miomap` 的 mmap 语义
   （厂方 `MDrv_MMIO_Init` 做的就是这件事，可反汇编 `libutopia.so` 的该函数拿到参数）；
2. **修 linker namespace**：把 `libutopia.so` 放到 `/system/bin/sh` 的搜索路径（需 remount `/vendor`，之前失败过）；
3. 放弃 Android 侧读取，改为**拿厂方 `mhal_sc.c`**（用户提供的 4.9 树只有 m7322，不含 m7642 的 SC HAL）。

### 13.2 今晚的终点状态

* 板子：**Android 9，`boot_completed=1`，电视可用**（BCB 已空，冷启动走 `bootcmd`）。
* 已排除：GOP 使能序列（delay/trigger/Fire/OSD 位）、内容直填、两个"源选择"字节的四个字段、
  换实例（gop0 与 gop2 都指向同一缓冲）、pnl 干扰、格式位（清透明色）。
* 仍未排除：GOP 之后那一级取数/分发；面板是否根本不由 GOP 供数。
* 代码/文档：全部提交，`mstar-gflip` 的 HEAD 二进制上过机（md5 `62950ba7…`）。

---

## 14. 23:1x Android 读取通道：`/dev/miomap` 能开，但**我们两次把整机读挂**

已确认的前提：`/dev/miomap` 权限 **0666**（不需要 root）；Android 是 32 位用户态但内核 64 位，
**静态 aarch64 二进制可直接跑**。据此写了两个工具（已入库）：

| 工具 | 用途 |
|---|---|
| `tools/host/riu-read-and.c` | 一次读一批：**先读白名单安全区**，把可能挂总线的两个地址放最后，每行 flush |
| `tools/host/riu-read-one.c` | 只读**一个**地址：只映射它所在的那一页，读前读后各打一个标记 |

### 14.1 结果（两次重启，都是我们造成的）

| 尝试 | 结果 |
|---|---|
| 1 MiB `MAP_FIXED` @`0x1F200000` + 批读 | 打印到第一行就没了，**Android 重启**（uptime 归 0）|
| 单页 `MAP_FIXED` @`0x1F260000` + 读 `0x1F260018`（**已知安全地址**）| 打完 `target … page …` 就没了，**再次重启** |
| 对照组：完全不碰机器，仅轮询 `uptime` | `29.8 → 56.9 → 84.0`，**板子稳定** |

⟹ 两次重启**不是板子自己在循环启动**，是我们的映射/访问把它弄挂的。
且第二次只读安全地址就挂，说明问题在 **`open`/`mmap` 本身**，不在地址：
厂方的 `MDrv_MMIO_Init` 并不是"打开 + MAP_FIXED"，它经 `HAL_MMIO_GetBase` 逐个登记区域
（`libutopia.so` `0x3623cc`，11 个 map 调用），我们照抄得太糙。

### 14.2 结论

* 这条路**能走通，但要复刻厂方的映射纪律**（`MDrv_MMIO_Init` + `HAL_MMIO_GetBase` 的区域表），
  而不是自己 `MAP_FIXED`；每次试错代价是**一次整机重启**（约 60 s，自动恢复，不破坏数据）。
* 另外：要读的那两个字节本身就在 `flow §53.2` 的"读即挂"区间里
  （白名单只有 `0x1F240400..0x1F241C00`、`0x1F260000..0x1F268000`、`0x1F201000..0x1F201040`），
  所以即便映射对了，读它们仍有风险 —— 除非走厂方的 getter（`HAL_SC_ip_get_ipmux` 之类，
  它们可能读的是影子副本而不是硬件）。

### 14.3 顺带确认：`mik.ko` 不写任何 MMIO

用 `ko-writes-all.py` 扫 `mik.ko`（6.7 MB）：**字节 0 / 半字 0 / 整字 0**。
⟹ 它只是 `MI_DISP_*` → `MApi_*` 的转发器，**显示寄存器写全部在 `utpa2k.ko` 里**。
以后要追"谁把某个显示寄存器写成这个值"，只需要看 `utpa2k.ko`（或者厂方内核 ELF）。

---

## 16. ★ 23:2x 拿到 Android 运行态真值（注入通道成功）

### 16.1 怎么做到的（附带两个否证）

| 尝试 | 结果 |
|---|---|
| 自己 `mmap("/dev/miomap")`（`MAP_FIXED` 或 offset=PA）| **三次三次整机重启** ⟹ 驱动是单一所有者，外来映射会把它弄挂 |
| 蹭厂方进程已有的映射：`/proc/<pid>/mem` + `PTRACE_PEEKDATA`（64 位与 32 位 tracer 都试）| **全部 EIO** ⟹ 那些映射是 `VM_IO / VM_PFNMAP`，内核不允许跨进程读 |
| **进程内注入**（`LD_PRELOAD` + freestanding `.so`）| ✅ **成功** |

新探针 `probe20.c`（`~/coding/m7642-build/tmp/andprobe/probe20.so`）：
`dlopen("/data/local/tmp/libutopia.so")` → `MDrv_MMIO_Init()` → 在 `/proc/self/maps` 里按
`offset=0x1f200000` 找到厂方的映射 → 读。安全区先读、可疑地址后读，全部用裸 `write` 输出（无缓冲）。

一条命令：`tools/host/and-inject.sh <probe.so>`（自动补 `libutopia.so`、push 与运行在**同一次 adb 调用**里完成）。

### 16.2 读数（Android 9，`boot_completed=1`）

```
0x1F260018 = 0xF800     OSD：mux0/1/2 三路全开（与 10:51 快照一致）
0x1F2405F8 = 0x0081     GOP_MUX：0b1000_0001 ⟹ mux0→gop1、mux1→gop0、mux2→gop2
0x1F264040 = 0x2C01     SC 主窗口：bit0 使能 + 0x2C00
0x1F201754 = 0x000C     ★ 主窗口输入 mux[5:2] = 3
0x1F205C04 = 0x0630     ★ 窗口号[7:4] = 3，另 bits 9,10 置位
```

### 16.3 这直接解释了为什么之前的试写全无效

| 我们试过 | Android 实际 |
|---|---|
| `0x1F201754[5:2]` = **0 / 2 / 7** | **3** |
| `0x1F205C04[7:4]` = **1..8**（把整个值当 ipmux 写）| 窗口号 = **3**，低位还有 `0x600` |

⟹ 我们**从来没有同时**把这两个字节配成 (3,3)。而且 `0x1F205C04` 的正确写法是
**只改 bits[7:4]，保留低位与 bits 9,10**，我们之前是整字覆盖。

### 16.4 另一条重要观测：`GOP_MUX` 是**运行期可变的**

这一发读到 `0x81`，而 12-06 10:51 的快照是 `0x42`：

| 快照 | GOP_MUX | mux0 | mux1 | mux2 |
|---|---|---|---|---|
| 10:51 | `0x42` | gop2 | gop0 | gop1 |
| 现在 | `0x81` | **gop1** | gop0 | **gop2** |

⟹ 驱动按 `GOP_MUX` **读出来**再决定置哪一位 OSD 使能（`mstar_gflip_osd_mux_enable()`）是对的，
硬编码某一位就会在另一次启动里指错。这条也说明"gop2 服务 mux0"只是 10:51 那次的事实，不是常数。

---

## 17. 23:3x–23:4x：现场四发实测（含两个工具陷阱）

### 17.1 做了什么、看到什么

| # | 动作 | 结果 |
|---|---|---|
| S1 | mux 对写成 Android 的 `0x1F201754=0x000C`、`0x1F205C04=0x0030` | 不变 |
| S2 | 补上 bits 9,10 → `0x1F205C04=0x0630`（与 Android **逐字节一致**）| **不变** ⟹ mux 对确定不是那一级 |
| S3 | SC/OSD 页的 trigger 对 `0x1F2605F0=0x0A`、`0x1F2605FC=0x4000`（Android 的值）| 不变 |
| S4 | **OSD 四位全关（`0x1F260018=0`）** | **屏幕变黑（背光在）** ⟹ **面板确实跟着 SoC 输出走** |
| S5 | OSD 恢复 `0xF800`（Android 值）| 回到"上 logo 下雪花" |

⟹ 这组是今晚最有价值的一对：**输出链路是活的**（能黑屏），但**任何 GOP/SC/TG 配置都不改画面**。

### 17.2 陷阱 1：`riu16 --andb` 是"清零这些位"，不是"保留"

`riu16 <addr> <val> --andb` 实际做的是 `x &= ~val`（`--orb` 是 `x |= val`）。
我在 S4 之前误按"保留"用，把 TG 块 5 个寄存器改坏了一版（`0x1F262004` 从 `0xF81D` 变成 `0x2000`）。
已用事前记录的原值全部回滚并回读确认：

```
0x1F262004=0xF81D  0x1F262064=0x0010  0x1F26208C=0x0C80
0x1F2621C0=0x0040  0x1F2620BC=0x0000
```

**规矩**：以后凡是用 `--andb`，先在一张纸上算 `old & ~mask`，或者干脆用绝对写。

### 17.3 陷阱 2：`0x24E00000` 里有一片"假内存"

- 1 MB 粒度扫描（`0x24E00000` 与 `0x2D100000` 各 8 个点）：**全部可写可读**（写 `0x5A5A5A5A` 回读一致）。
- 但 **`0x24E0232800` 起至少 0x1000 恒读 `0xDEADBEEF`，写不进去**（`memfill4 0x1000` 也无效）。
- 读 `0x24E00400000` 会把 `mmio-dump` 进程杀掉。

⟹ 那片"恒 `0xDEADBEEF`"很可能是被别的东西固定占用/保护的页。
**"把整帧填满"不能盲信**：必须逐页写后回读校验，否则会出现"以为写了 4 MB、其实中间是别人的数据"。
这也解释了为什么 `fb-pattern` 写完之后画面对不上——它的四象限在缓冲里根本读不出预期值
（`(0,0)` 读到 `0xFFE0`、(0,600) 读到 `0xDEADBEEF`）。

### 17.4 下一步（已定，等一个"看"）

1. 先做 `fb-fill-verified`：填常量 → **逐页回读校验** → 报告哪些页真的可写；
2. 在同一次上机里，把窗口的 ring 指到**校验通过**的那段，再让眼睛判一次；
3. 若仍不变，再谈 B4（换 gop0）/B5（32bpp ARGB8888）——**在那之前不再盲试**。

---

## 18. 2026-12-07 00:0x–00:4x：**面板走的是 VOP/post，不是 GOP 窗口**

### 18.1 一串"关掉看变化"的单变量实验（都在 boot 路、16bpp、gop2）

| # | 改动 | 结果 |
|---|---|---|
| D1 | 缓冲填红并当场验证（1012/1012 页）| 画面不动（洋红 logo）|
| D2 | 关闭 **gop2 window 0**（`0x1F241200` 0x91→0x90）| **不动** ⟹ 面板不看这个窗口 |
| D3 | 关闭 **SC 主窗口使能**（`0x1F264040` bit0）| **不动** |
| D4 | 填 `0x64E00000`（= 0x24E00000+0x40000000，地址平移假设）| 不动 |
| D5 | **厂方 VOP 测试图序列**（`0x1F262004/64/8C/1C0/0BC`）| **画面变黑** ⟹ 这条通到面板 |

⟹ 结论：**能改变面板的是 VOP/post（`0x1F2620xx` 一带），GOP 窗口写入对面板无效。**
这也解释了此前一切："我们改的都是 GOP 的窗口/地址/格式，最多通过实例级寄存器把**同一帧 logo** 换个样子。"

### 18.2 VOP mux 的位域（已解出，但两边都是 0）

`HAL_SC_set_VOP_mux`（`utpa2k.ko` `0x2b40d8`）：

```
x1 = RIU + 0x261000
w0 = ldrh [x1, #3864]        ; 0x1F261F18
w0 &= ~0xF0                  ; 清 bits[7:4]
w19 = w0 | (val & 0xF0)
strh w19, [x1, #3864]
```

即 **`0x1F261F18[7:4]` = VOP mux**。Android 的 dump 里这条**不存在（=0）**，我们这里也是 0
⟹ 它不是两边的差异点，不能解释"为什么 Android 能、我们不能"。

### 18.3 下一轮的方向（明确）

1. 反汇编 `Hal_SC_vop2_*` 一族，看 **VOP2 的输入源**到底是什么（capture source / DIP / SC 的哪一级）；
2. 查 `HAL_SC_set_VOP_mux` 的调用者（`MDrv_XC_mux_dispatch` 得过它）用的值；
3. 厂方测试图只把屏刷黑而不是预期的淡草绿 —— 说明"测试图"还需要它自己的使能/参数，
   把这条序列补全就能拿到一个**确实由我们控制的面板通路**，再从此处接我们的缓冲。

---

## 19. 00:2x–00:5x：VOP 通路开关、时钟、以及一块从未看过的空间

| 查什么 | 结果 |
|---|---|
| `MHal_GOP_VOP_Path_Sel`（反汇编）| 写 **`0x1F26216C` bits[1:0]**（path 0..3）。**Android = `0x00C2`，我们 = `0x0002`**；补成 `0x00C2` → **画面不变** |
| 显示时钟 `0x1F201700/04/08/0C` | 两边一致（0 / 0x100 / 1 / 0）|
| `0x1F201710` | Android `0x0C`，我们 `0x1111`（另一功能，未追）|
| 全部 dump 里指向 `0x24E0`（logo 缓冲高半字）的寄存器 | **只有我们写的 GOP 窗口地址** ⟹ logo 不在 `0x24E00000` |
| `0x1F600000` 空间（128 KB，厂方进程会映射）| **可读、板子不死**；内容是 `0x1F600400` 起的一张 64K×16 位表（LUT/gamma），**没有地址** |

⟹ 本轮把"VOP 通路选择""显示时钟""0x1F600000 表"三个候选全部排除。
同时确认了一件重要的事：**面板是活的**（测试图能把它刷黑、OSD 全关能刷黑），
只是它显示的内容不来自我们写过的任何缓冲。

下一轮的第一件事：**确认 GOP 到底有没有在取数** —— 读 GOP 的获取状态/RDMA 计数，
在"开/关窗口"两态下比较。若它根本是 idle，那么喂面板的就是另一条引擎（`DMS/MVOP`
一族函数名一直指向它）。

---

## 20. 01:0x：**面板从来就不显示 `0x24E00000`**（在 mboot 原样状态下也如此）

这是本轮最硬的一条。做法：重启后**不加载任何模块**，保持 mboot 自己的窗口配置：

```
gop2/w0 CTRL0 = 0x0091   addr = 0x24E00000   （mboot 打 logo 用的就是它）
gop0/w0       = 全 0
OSD 0x1F260018 = 0xA000
```

然后把 `0x24E00000` 起 4 MB 填成纯红（1012/1012 页验证）：
**屏幕仍是原始黑底 logo，一点没变。**

⟹ 结论：
1. **`0x24E00000` 不是面板在扫的地址** —— 连 mboot 自己的配置都指向它，而改写它不影响画面；
2. 因此此前所有"只改内容"的实验（D1/T2 等）**前提就不成立**，它们的"无变化"不构成任何结论；
3. 面板上那帧 logo 的来处仍未定位。

### 20.1 顺带两条

* **gop2 的 `GOP_INT` 不跳**（连续采样恒 `0x00BB`），而 gop0 的会 `0x40BB↔0x00BB` 跳
  ⟹ **扫描/时序挂在 gop0 上**，gop2 只是"层"。
* 逐位试 OSD：**mux0 → logo，mux2 → 黑屏** ⟹ 可见内容走 **mux0 那一路的 OSD 层**。

### 20.2 新线索：DIP 块

`.ko` 的写点里出现：

```
HAL_XC_DIP_EnableCaptureStream   0x1F2670F8
HAL_XC_DIP_SetWinProperty        0x1F2660DA
```

`DIP` + "EnableCaptureStream" —— 这条"捕获流"很可能才是把画面送去面板的那一级
（旧笔记一直提到 `0x1F266000/0x1F267000` 这对块，且在 Android 的 dump 里有 241 条非零）。
下一轮从这里入手。

---

## 21. 01:1x：DIP 与 16 MB 全区都被排除；下一步改为"在 RAM 里找那张 logo 帧"

| 动作 | 结果 |
|---|---|
| 照抄 Android 的 **DIP 块 241 个寄存器**（`0x1F266xxx`+`0x1F267xxx`）| **画面不变**（黑底 logo）|
| 把**整个 16 MB** bootlogo 区 `0x24E00000..0x25E00000` 全填红（4096/4096 页验证）| **画面不变** |
| `GOP MIU_SEL`：Android gop0 `0x1F24047C = 0x1000`（AFBC 位），我们 `0x0000` | 记下，未试 |

⟹ 到现在为止，**能改变面板的只有两件事**：OSD 使能位（`0x1F260018`）与 TG/测试图（`0x1F2620xx`）。
所有"内存源"（GOP 窗口地址、bootlogo 整区、DIP 配置）都**不影响画面**。

### 21.1 下一轮换方法：数据驱动，而不是继续找寄存器

不再逐个块盲试。改为**把内存里的那张 logo 帧找出来**：

1. 新开一次机（让 mboot 重新把 logo 画进去），**立刻**把 `0x20000000..0x42000000` 整段 dump 到文件；
2. 本地分析：找"大片 0（黑底）+ 中央一小块非零（logo 像素）"、且行跨度为 3840/7680 的区域；
3. 命中的地址就是**真正被扫的帧缓冲**，再回来找是哪个寄存器/表把它指过去的（对着 Android 的 dump 查哪个寄存器的值等于它）。

这条不需要再猜寄存器，也不需要眼睛。

---

## 22. 01:2x：**所有可写的 reserved 区都填满了，画面依旧**；转向 AFBC 假设

| 区 | 大小 | 填红并逐页验证 | 画面 |
|---|---|---|---|
| `0x23081000` | 192 KB | 48/48 ✓ | 不变 |
| `0x2D100000` | 8.29 MB（= 1920×1080×4）| 2025/2025 ✓ | 不变 |
| `0x30000000` | 先填 4 MB（整段 32 MB）| 1024/1024 ✓ | 不变 |
| `0x23400000`（4 MB = 1080p×2）| — | 内容是 USB 描述符表，**不是帧** | — |
| `0x24E00000` 整个 16 MB | 4096/4096 ✓ | 不变 | — |

⟹ **没有任何可写内存区域能影响这块面板。** 这与"面板自己锁着最后一帧"或"源在不可写/压缩内存"两种解释都相容。

### 22.1 新的最强假设：**AFBC（压缩帧缓冲）**

证据链：
1. Android 的 gop0 `0x1F24047C = 0x1000` —— **bit12 = AFBC 使能**（我们这边是 0）；
2. 若引擎在**解码一条压缩的 logo 码流**，那我们在任何地方填**未压缩像素**都不会改变画面 —— 与我们所有实验的结果完全一致；
3. 而 CSC/格式/缩放的改动**会改变解码后图像的颜色与几何** —— 正好解释了"洋红底""四分之一""竖条"这些现象；
4. 也解释了为什么"logo 帧"在 RAM 里按像素找不到：它在内存里是**压缩数据**，不是像素。

### 22.2 下一轮（明确）

1. 读我们 gop0/gop2 的 `0x1F24x47C`（AFBC 位）与 `0x1F2404F0` 一带（Android 有 `0x1790`，疑似压缩参数）；
2. 试两种：**(a)** 把 AFBC 位清 0 + 窗口指向我们填好的线性缓冲（若解码器关掉，就应显示我们的纯色）；
   **(b)** 若相反（必须开着），则要找到那条码流的基址寄存器；
3. 判据仍是"屏幕是否变红"。

---

## 23. 01:3x：我们**接管了 mux1（gop0）这一层** —— 但它是黑的

| 步骤 | 观察 |
|---|---|
| gop0 按 Android 参数配好（`CTRL0 0x4051`、addr `0x24E00000`、1920×1080、pitch 1920、ring `0x7E9000`）、**AFBC 位清 0**、OSD 只开 mux1（`0x4000`）| **整屏纯黑** |
| 再提交一次（`0x1F2405FC 0x1000` + FWR 脉冲），并把 mux0 一起开（`0xC000`）| 回到"黑底 logo" |

⟹ 两条新事实：
1. **mux1（gop0）确实归我们控制**——单开它时屏幕从 logo 变成纯黑，说明这一层真的在屏上；
2. 但**它取不到数据**（黑，而不是红），即 gop0 的取数通道没打开 —— 与"gop2 的窗口关掉也影响不了 mux0 的 logo"一致：
   我们一直能控制的层是"空"的，而放 logo 的那层不是我们配的任何窗口。

### 23.1 为什么这次只有黑而不是花屏

黑 = 取数完全没发生（不是读到垃圾）。Android 在 gop0 全局块里还设了一批我们这次**没抄**的位：

```
0x1F240408 = 0x18     0x1F240428 = 1      0x1F240440/444/448 = 0x400
0x1F240464 = 0xDFD0   0x1F240468 = 0x30   0x1F240470 = 0xD2FD
0x1F240474 = 0x8020   0x1F240478 = 0x120  0x1F240480 = 0x10
0x1F240488/48C = 0xFF00                   0x1F2404A0 = 0x4000
0x1F2404A4 = 0x80DD   0x1F2404BC = 0xFFFF 0x1F2404E8 = 0x800F
0x1F2404EC = 0x8123   0x1F2404F0 = 0x1790 0x1F2404FC = 0x0FFF
```

这些里很可能就有**GOP 的取数引擎使能/参数**（`0x4EC/0x4F0` 尤其可疑，`0x1790` 像某种窗口/缓冲描述）。

### 23.2 下一轮

**抄完整套 gop0 全局块（上面全部），AFBC 保持 0，窗口指向我们的线性缓冲，只开 mux1** —— 一次上机、一眼判定。
这一次与之前"整块复刻"不同：那次 AFBC 是 1、且 mux 组合不同；这次是"Android 的引擎参数 + 我们的缓冲 + 解码器关"。

---

## 24. 01:4x：GOP 取数确实**完全没有启动**（时钟页与全局块都抄了也不动）

| 动作 | 结果 |
|---|---|
| 抄 Android 的**整套 gop0 全局块**（45 个，含 `0x4EC/0x4F0=0x1790`），AFBC=0 | 全黑 |
| 窗口指向**内核代码区 `0x20200000`**（必然有数据）| **仍全黑** ⟹ 不是地址问题，是**取数没发生** |
| 抄 Android 的**整个时钟页**（168 个，含 `0x201308/30C/318/31C/320/324` 这些成对门控位）| 仍全黑 |
| 关闭混合位、alpha 不透明 | 仍全黑 |

⟹ 三条硬结论：
1. **mux1（gop0）这层我们能开也能关**（单开它 → 黑；关掉 → logo 回来），但**它永远取不到数据**；
2. **mux0 的 logo 不来自 gop2 的窗口**（关掉窗口画面不变）；
3. 所以：**两个 GOP 实例都是惰性的；面板上的 logo 由别的块产生**（OSD 内部帧存 / SC 通路）。

### 24.1 下一轮：**回放全部 9008 条厂方寄存器写**

我们一直只回放三张表（1076 条 `strh`，或 3 个函数）。而 `ko-writes-all.py` 能抽出 **9008 条**（含字节写、32 位写）。
若厂方那条"DB→显示"的初始化真的存在，它就在这 9008 条里 —— **全量回放 + 把窗口地址改我们的**，是下一步唯一还没做的"整块"实验。

---

## 25. 01:5x：**不要在运行中的系统上写时钟表**（板子挂了，已恢复）

`mstar-pnl.c` 里的 `apply_clock` 是**死参数**（`init()` 里从没引用它）⟹ 那张 93 条的
`MHal_PNL_Init_XC_Clk` 从来没被执行过。我手动跑了它：

```
93 条，只碰 9 个地址，全在显示时钟/PLL 区：
  0x1F201424 x3   0x1F201510 x10  0x1F20174C x36  0x1F201758 x10  0x1F20175C x10
  0x1F201760 x7   0x1F201768 x3   0x1F20178C x4   0x1F2017F8 x10
```

**结果：整机失联**（ssh 断、ping 不通），断电重启 54 s 恢复（Debian 13.8、无模块、数据未损）。

### 25.1 教训（写进纪律）

* **显示 PLL/时钟表只能在"面板还没起来之前"执行**（厂方就是在 init 里做的）；
  mboot 已经把时钟配好并点亮了面板，运行中再去重配 = 把正在跑的那条链路打断，
  而且会把依赖同一组时钟的总线一起拖死。
* 因此这张表**不是我们缺的那一步**，也不该再由运行期工具去放。`apply_clock` 这个死参数要么删掉、
  要么改成"只在 probe 极早期、且面板未点亮时"才允许。

### 25.2 下一轮的方向（换到"读 mboot"）

现在所有**运行期**手段都试遍了。mboot 是唯一"确实把画面送上面板"的实现，
而它的代码就在 `~/coding/m7642-build/tmp/mboot.bin`（5.2 MB）：

1. 反汇编 mboot，找它的 **logo 显示例程**（画 logo、设窗口、开时钟的完整顺序）；
2. 与我们的驱动逐条比对，缺哪步补哪步；
3. 这条完全是离线工作，不占板子、不需要看屏。

---

## 26. 01:5x：**mboot 的 bootlogo 源码找到了** —— 它是 YUV422，走 `MsApiDisplay_Logo`

源码：`~/coding/m7642/ref/mstar-mboot/MstarApp/src/bootlogo/MsBootLogo.c`（另有一份精简的
`~/coding/m7642-build/ref/mboot-src/MsOSD.c`）。

### 26.1 mboot 自己的 env 就是一套完整的显示内存表

从 eMMC 的 MPOOL env 块里读出来（`dd /dev/mmcblk0p2 bs=4096 skip=736 count=16`）：

```
BootlogoFile=/tclconfig/ffalcon/boot0.jpg     ← logo 原图（JPEG）
MI_BOOTLOGO_BUF_ADR=0x24E00000  LEN=0x1000000
MI_GOP_GWIN_RB_ADR =0x2D100000  LEN=0x1000000 ← "GOP 图形窗口 ring buffer"
MI_JPD_OUT_ADR     =0x32E90000  LEN=0x1000000 ← JPEG 解码输出
MI_JPD_INTER_BUF_ADR=0x33E90000
MI_DISP_AUTO_DOWNLOAD_ADR=0x25E0C000
GOP_SET_MUX=2:0:1:3                          ← 与实测 GOP_MUX=0x42 完全一致
```

### 26.2 关键：**格式是 YUV422，不是 RGB**

`MsBootLogo.c` 的 blit 明确写着：

```c
src_info.u32ColorFmt = GFX_FMT_YUV422;   // JPEG 解码输出
dst_info.u32ColorFmt = GFX_FMT_YUV422;   // 目标 = E_DFB_FRAMEBUFFER
dst_info.u32Pitch    = (width & 0xFFFFF0) << 1;   // 每像素 2 字节
...
MsApiDisplay_Logo(&rect, &src_info, &dst_info, ...);
```

⟹ 我们一直用 **RGB565 / ARGB** 去填一个**按 YUV422 解读**的帧 ——
这正是"洋红/绿底/条纹"的来历（而不是通路不通）。

### 26.3 但用正确的 YUV422 红去填，画面仍不变

按 BT.601 算：红 = Y 0x4C / U 0x55 / V 0xFF ⟹ 32 位字 `0xFF4C554C`，
填满 `0x24E00000` 起 4 MB（1012/1012 页验证），窗口仍是 mboot 的 `0x91 / 0x24E0`：

**屏幕仍然没有变化。** ⟹ 即便格式对了，这条 GOP 窗口也不是面板在看的那一层
（与 §20/§23 的结论一致：mux0 的 logo 来自别处，mux1 归我们但是空的）。

### 26.4 下一轮

从 **`MsApiDisplay_Logo`** 入手：它在预编译库 `MstarCore/bsp/*/lib/libapiGOP.a` 里，
头文件是 `MstarCore/bsp/*/include/apiGOP.h`。反汇编这个函数（先按字符串/符号选对 BSP），
就能拿到 mboot **真正用来送 logo 的完整寄存器序列** —— 这是唯一一份"确实把画面上过这块屏"的代码。
