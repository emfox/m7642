# Android 端显示通路结构（反汇编定性）

> 2026-12-06 12:2x。方法：厂方内核 `android-kernel.elf`（43,832 符号）**全段指令编码扫描** + 调用点扫描 + 字符串/符号清点。
> 本篇只回答"结构"问题，不做任何板子操作。配套：`display-vendor-seq.md`（逐函数序列）。

---

## 0. 一句话结论

**Android 侧的像素通路只有两个软件可写的环节：GOP 窗口寄存器、OSD mux 使能位。
除此之外的一切（时序发生器/TCON、PLL、V-by-One）都是 mboot 留下的自由运行硬件状态，内核里没有驱动。
"Utopia" 不是通路上的一级，它是厂方用户态服务框架（+ 内核符号导出）；内核里那个 `utopia2k_str` 是 MCU 待机通道。**

---

## 1. 通路的全貌（自底向上分层）

```
用户态 (Android)
  SurfaceFlinger / HWC  ──ioctl──►  /dev/gflip          (Mstar-gflip 平台驱动)
                                     │  只做两件事：窗口信息存 RAM 影子、翻转时写缓冲地址
                                     ▼
内核                             _MDrv_GFLIPIO_IOCtl
                                   ├─ SetGwinInfo   → 仅存 0x946BD00[gwin*48]（24 B/项，纯 RAM）
                                   ├─ SetFlipInfo   → 入队
                                   └─ hrtimer / vsync IRQ
                                        └─ MHal_GFLIP_SetFlipToGop   ★ 唯一写"像素地址"的地方
                                             └─ MHal_GFLIP_WriteGopReg  (RMW 16-bit)
                                                  → GOP 窗口 bank: +0x00/+0x08/+0x0C, +0x74/78/7C
                                                  → GOP_BAK_SEL (0x240000+gop*0x600+0x5FC): FWR 位脉冲

  另一条完全独立、且只在 recovery 生效的路：
  /dev/fb0 (Mstar-fb) → mstar_fb_probe → _MDrv_GRAPHIC_Init/SetGOPDst/InitGopPart
                      → mstar_fb_pan_display  【comm=="recovery" 才继续】
                      → _fb_gwin_update → _HAL_GOP_SetGwinInfo + UpdateReg

  硬件（软件只能间接影响的两级）
  GOP 取数 ← MIU0 偏移地址（窗口寄存器）
      │
      ▼
  OSD mux 合成（0x260000 块，`0x1F260018` = opMux 使能，bit = 15−opMux）
      │  每个 opMux 归属哪个 GOP 实例由 GOP_MUX(0x1F2405F8) 的 3×3-bit 字段决定
      ▼
  时序发生器 / TCON（0x262000 块）—— ★ 内核从不初始化它
      │
      ▼
  V-by-One 8 lane ×2 → 面板 ST6451D02-5
```

---

## 2. "TCON" 到底是什么状态：**有硬件，没有驱动**

严格证据：对整个 `.kernel` 段扫指令编码，统计所有 `add xN, xM, #imm12, lsl #12` 中 `imm12 = 0x262` 的指令
（方法见 §5），**全内核只有 3 处**：

| 地址 | 所在函数 | 动作 |
|---|---|---|
| `0x88f3264` | `MHal_GOP_SetPipeDelay`（0x88f3214）| **读** `0x262010`（HStart）算 HS_PIPE |
| `0x88f4058` | `_HAL_GOP_GettXCTiming`（0x88f4020）| **读** `0x262014`/`0x262010` 算 H |
| `0x88f4078` | 同上 | **读** `0x26201C`/`0x262018` 算 V |

另有一条间接路径：`SC_Save_Bank/SC_Restore_Bank`（0x88ef1a8 / 0x88ef20c）以 `bank=16` 存档
`0x260000 + 0x200*16 = 0x262000`（`_MDrv_GFLIP_Suspend` @0x88ef3c0 传 0x10），
即**仅在 suspend/resume 时整块保存与回放**。

⟹ 逐条清点：
* 内核**没有** TCON / TGEN / LPLL / V-by-One 驱动（`grep -iE 'tcon|tgen|lpll|vbyone'` 的命中全是 `cifs_*tcon*` 等无关符号）；
* 内核**从不配置**时序发生器（没有写点），只读它、只在 suspend 时存档；
* 所以 TCON 的时序、PLL、VBO 训练，全部是 **mboot 退出后继续跑的自由运行硬件状态** —— 这正是旧笔记 §86 的结论，现在有了"全段扫描"级别的硬证据。

> 结论：**"中间还有一级 TCON 要我们打开"这个方向不成立** —— 没有那一级软件开关。
> 若面板不出画面，只可能是 GOP 取数/mux 合成没到它，或面板自身时序/背光（同属 mboot 状态）。

---

## 3. "Utopia" 到底是什么：**用户态框架 + 符号导出，不是像素通路**

内核侧清点（`grep -i utopia syms.txt`，共 25 个符号）全部属于同一个驱动：

```
mstar_utopia2k_str_init / _probe / _open / _read / _write / _ioctl / _release
mdrv_utopia2k_str_get_data / _set_data / _send_condition / _wait_condition / _async_scheduler
utopia2k_str_module_timeout / utopia2k_str_debug_enable
MDrv_SYS_UtopiaMdbMkdir
```

⟹ 内核里的 "utopia2k" 是一个**字符设备 + 条件变量 + 异步调度**的**字符串/消息通道**，
对外是 `open/read/write/ioctl`，典型用途是 **MCU（待机/唤醒/遥控）通信**，与显示无关。
（`MDrv_SYS_UtopiaMdbMkdir` 是给这套通道建 MDB 节点的。）

厂方 GPL 源码里 "Utopia" 只出现 4 次，且全是这个含义：

| 位置 | 原文 | 含义 |
|---|---|---|
| `mdrv_pnl_cust.c:874` | `the caller is at utopia Ex:UTPA2-700.0.x\modules\xc\api\pnl\apiPNL.c` | **Utopia = 厂方用户态中间件**，`xc/api/pnl` 就是面板 API 在用户态的那一层 |
| `mdrv_gflip.c:2219/2271` | `#ifdef CONFIG_MP_PLATFORM_UTOPIA2K_EXPORT_SYMBOL → EXPORT_SYMBOL(MDrv_GFLIP_WaitForVsync)` | 为了给 Utopia 服务**导出内核符号** |
| `mhal_miu.c:1364` | `read this reserved register in kernel and utopia` | 同上，双端共享一个保留寄存器 |

⟹ **Utopia 是"用户态服务/中间件"这一层（厂商叫 UTPA2 = Utopia 2K），不是硬件级、也不在像素通路上**。
它和显示的关系仅限于：面板 API（`pnl`）的**调用方**住在 Utopia 里；
厂方可以选择把内核函数 `EXPORT_SYMBOL` 给 Utopia 服务直接用。

> 结论：**"中间还有 Utopia"也不成立**。旧笔记 §84 "UtopiaIoctl 在 Android 内核里也是空壳"之所以成立，
> 是因为内核里根本没有"Utopia 显示服务"这种东西可调 —— 那个名字指的是用户态框架和 MCU 通道。

---

## 4. 硬件块的"谁写"总表（全段扫描得出，可复现）

| 寄存器块 | 唯一写者 | 备注 |
|---|---|---|
| GOP 窗口 bank（`0x240600+gop*0x600+mux*0x80`）| ① `_HAL_GOP_SetGwinInfo`（fb 路径，recovery 专用）<br>② `MHal_GFLIP_SetFlipToGop`（Android 路径，只写地址）| 两条路径的寄存器**布局互斥**，见 `display-vendor-seq.md` §6.1 |
| GOP 全局 bank（`0x240400+gop*0x600`）| `_HAL_GOP_Init`、`MHal_GRAPHIC_InitGopPart`、`SetStretchWin/HScale/VScale`、`GWIN_SetDstPlane`、`SetBlending`… | 全是 fb/recovery 路径的 HAL |
| GOP_MUX（`0x2405F8`）/ OSD 使能（`0x260018`）| **仅** `MHal_GOP_SetOSDBEnable`，**唯一调用者**是 `MHal_GRAPHIC_InitGopPart` | 无清位路径；全 ELF 无 `SetOSDBDisable` |
| 时序发生器（`0x262000`）| **无人初始化**；仅 Suspend/Resume 存档回放 | 见 §2 |
| GOP 时钟源（`0x201700`/`0x201704` 的 bits[13:10]、[5:2]）| `_HAL_GOP_SetGOPClk`，**只有 2 个调用点**（`0x88f4918`、`0x88f49e0`，都在 `_HAL_GOP_GWIN_SetDstPlane` 里）| 即"时钟源是跟着 dst plane 选的"，不是独立配置 |
| 面板上电/背光 | `KApi_PNL_Cust_*`（`mdrv_pnl_cust.c`）| 只有上电时序，无时序发生器 |

**这张表最重要的含义**：像素地址只有两个写者，而其中一个（fb 路径）在 recovery 之外根本不跑
（`strncmp(comm,"recovery",8)` 门控）。所以**在 Debian 下我们自己写窗口寄存器，是在走 recovery 的语义**，
而 Android 用另一套布局写地址 —— 这解释了为什么"地址变了画面会变，但内容不跟"这类矛盾现象会反复出现：
两条布局指的是不同的寄存器（`+0x00/+0x04/+0x08` vs `+0x00/+0x08/+0x0C`）。

---

## 5. 方法（可复现，供后来者复用）

### 5.1 全段指令扫描：找"谁碰某个寄存器块"

```python
# scan_imm.py —— 在大内核里找出所有 `add xD, xN, #imm12, lsl #12`（RIU 块基址就是这么算的）
import struct
F='android-kernel.elf'; base_off=0x1c0; base_va=0xffffff8008080000; size=0x12d4a00
imm=0x262                      # 要查的块，例如时序块
data=open(F,'rb').read()[base_off:base_off+size]
for off in range(0,len(data)-3,4):
    w=struct.unpack_from('<I',data,off)[0]
    if (w & 0xFFC00000)==0x91400000 and ((w>>10)&0xFFF)==imm:
        print(hex(base_va+off), 'add x%d, x%d, #%#x, lsl#12' % (w&0x1f,(w>>5)&0x1f,imm))
```

已用它验证：`0x262`→3 处（全为读）；`0x260`→10 处（5 处 `SetOSDBEnable` + 5 处 Suspend/Resume）。

### 5.2 调用点扫描：找"谁调用某个函数"

```python
# BL 指令编码：imm26，目标 = pc + imm*4
if (w & 0xFC000000)==0x94000000:
    imm = w & 0x3FFFFFF
    if imm & 0x2000000: imm -= 0x4000000
    if base_va+off + imm*4 == target: print('caller', hex(base_va+off))
```

已用它验证：`_HAL_GOP_SetGOPClk` 只有 2 个调用点；`MHal_GOP_SetOSDBEnable` 只有 1 个调用者。

### 5.3 地址类寄存器搜法（陷阱：地址是拆成两个 16-bit 半字存的）

对 `mmio-dump` 的整块快照，**必须同时搜 32-bit 值和 16-bit 高低半字**，否则会漏掉"只存了高半字"的地址寄存器。
例：在 `0x1F240000..0x1F250000` 全 64 KB 里搜"像 DRAM 偏移高半字（0x2400–0x2800）"的值，只找到 4 处：

```
0x1F240608[lo]=0x24e0   ← gop0 窗口地址高位（我们写的）
0x1F241C08[lo]=0x24e0   ← gop4（"DW"）全局 word2，也是 0x24e0，用途未查
0x1F2450B4[lo]=0x2687   ┐ 不在五个实例块内（>0x242200），属于别的子块，未查
0x1F24656C[lo]=0x265d   ┘
```

⟹ **GOP 空间里没有第二个"隐藏的像素源地址"**。可见内容若不是来自 `0x24Exxxx`，那它就不是从这个
Aperture 取的（这为"面板在重复最后一帧/自由跑"提供了旁证，见 `display-vendor-seq.md` §10）。

---

## 6. 由此得到的下一步（结构层面）

1. **不要再找 TCON/Utopia 的"开关"** —— 不存在。
2. 像素通路上软件能做的只剩：GOP 窗口寄存器（两条布局，选一条）、`0x1F260018` 的 opMux 位、`GOP_MUX`。
3. 因此所有"画面不动"的现象，必须用**面板是否收到新帧**来解释，而不是"还有一级没打开"。
   判据只有两个：**颜色序列**（`tools/host/disp-probe.sh`）和**面板对一次写入是否只响应一帧**。
4. 若要把"写一次 → 一帧"变成"持续出帧"，要查的是 **GOP 取数是否被 hrtimer/IRQ 持续驱动**
   （Android 里是 `_MDrv_GFLIP_FlipBufWithTimer` 驱动的；我们 Debian 侧没有任何东西在驱动它，
   而 mboot 也不是"持续写寄存器"型的驱动 —— 这一点决定了硬件的 GOP 必须**自维持**才能真正出画面）。
5. 最后一条可查的"自维持"线索：`MHal_GFLIP_CheckVEReady` / `IsVSyncInt` 的产物
   （字符串 `"no Signal for GOP Clock Source and GFlip Vsync Interrupt disabled!!!"`
   说明厂方会**检测 GOP 时钟源有没有信号**，没有就把 vsync 中断关掉）。这条与"GOP 是否在真正扫描"强相关，
   值得单独反汇编（`MHal_GFLIP_IsVSyncInt` @ `0x88f1128`、`CheckVEReady` @ `0x88f206c`）。

---

## 7. 两个"是否在扫描"判据函数的实体（补 §6-5）

### 7.1 `MHal_GFLIP_IsVSyncInt(gop)` @ `0x88f1128`

```
gop ≤ 3 : reg = 0x240000 + 0x600*gop + 0x420        // 即 该实例 global + 0x20 = GOP_INT
          if ((ldrh & 0x100) == 0) return 0;        // bit8 = VS 状态位
          return (ldrh >> 8) & 1;                   // 再读一次确认，返回 bit8
gop == 4: reg = 0x240420
```

⟹ 与 HANDOVER §6 "`0x08 GOP_INT`（bit8 = VS0 状态；bit1 = VS 使能）"完全一致，
本节把地址**定死**为 `instance_global + 0x20`（gop0 = `0x1F240420`）。
现场实测该寄存器 = `0xC803` ⟹ bit8 = 0（此刻没有 VS 状态脉冲）、bit1 = 1（VS 中断使能已开）。
注意：bit8 是**脉冲型**状态，单次读为 0 不能推出"没有 vsync"（旧笔记 §79 的教训同样适用于此）。

### 7.2 `MHal_GFLIP_CheckVEReady()` @ `0x88f206c`

```
if ((ldrh[0x1F2077FC] & 1) == 0) return 0;        // VE 就绪
return ((ldrh[0x1F2077C0] >> 14) & 3) != 0;       // 与 GetFrameIdx 同一个 2-bit 帧号字段
```

⟹ 这条属于 **VE（视频编码/捕获）** 子系统（`0x1F207000` 块），**不在 OSD 出屏路径上**，
是 `MDrv_GFLIP_ProcessIRQ` 里"顺手"检查的旁路，不要拿它当"是否出帧"的判据。
