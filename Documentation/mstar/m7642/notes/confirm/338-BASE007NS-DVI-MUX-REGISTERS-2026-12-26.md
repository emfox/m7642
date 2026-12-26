# 338 · DVI mux 真实寄存器（Hal_SC_mux_set_dvi_mux / MHal_XC_SetDviMux）

## 1. 地址修正

`Hal_SC_mux_set_dvi_mux`（0x222600，0x398）的 RIU 访问不是
`_XC_RIU_BASE + 0x000xxx`，而是使用三个子窗口：

```text
_XC_RIU_BASE + 0x2e7000
_XC_RIU_BASE + 0x2e6000
_XC_RIU_BASE + 0x6c3000
```

实际 16 位寄存器（物理基址 0x1f000000）：

```text
0x1f2e7204 = base + 0x2e7000 + 0x204
0x1f2e7218 = base + 0x2e7000 + 0x218
0x1f2e7220 = base + 0x2e7000 + 0x220
0x1f2e732c = base + 0x2e7000 + 0x32c
0x1f2e73a0 = base + 0x2e7000 + 0x3a0
0x1f2e6608 = base + 0x2e6000 + 0x608
0x1f6c3808 = base + 0x6c3000 + 0x808
```

（之前 note 330 误写成 0x1f000204 等，已在 note 330 中修正。）

## 2. Hal_SC_mux_set_dvi_mux 参数

反汇编入口：

```text
w1 = 端口索引（0..3；HDMI3 E_MUX_INPUTPORT 0x53 -> 3）
w2 = destination（该函数内未使用）
```

函数按 w1 分支，HDMI3/port 3 走 **case3**：

```text
0x2e732c |= 0x3        (0x812)
0x2e7220 |= 0x3        (0x544)
0x2e73a0 |= 0x700      (0x928)
0x2e7218 |= 0xc0       (0x536)
0x2e6608 |= 0x8000     (0x608)，延时后清 0x8000
0x6c3808 |= 0x8000     (0x808)，延时后清 0x8000
最后 0x2e7204 (0x204)  &= ~0x40
```

case0/1/2 分别清/设置对应低 2 位（0/1/2/3），并带有
`MsOS_DelayTask(1)`。

## 3. MHal_XC_SetDviMux

`MHal_XC_SetDviMux`（0x2229b0，0xc4）：

```text
if w1 <= 3:
  MHal_XC_EXT_W2BYTEMSK(priv, 0xdf30, w1, 3)
  MHal_XC_EXT_W2BYTEMSK(priv, 0xdf30, w1 << 2, 0xc)
```

即对 EXT 寄存器 0xdf30 的低 2 位/bit2..5 做 RMW，设置 DVI 端口
索引。

## 4. 调用链

```text
Hal_SC_mux_dispatch(w1=输入端口, w2=输出端口)
  source 0x50..0x53:
    w19 = source - 0x50        // 0..3，HDMI3=3
    MHal_XC_SetDviMux(w1=w19)
    Hal_SC_mux_set_dvi_mux(w1=w19, w2=w20)
    然后按 destination w20:
      1      -> Hal_SC_mux_set_mainwin_ip_mux
      0xa    -> Hal_SC_set_subwin_ip_mux
      0x64   -> Hal_SC_mux_set_dipwin_ip_mux
      2      -> Hal_SC2_mux_set_mainwin_ip_mux
```

## 5. 下一步

1. 确认 `MHal_XC_EXT_W2BYTEMSK` 的 `_XC_RIU_BASE`/EXT 窗口地址；
2. 在 mainline 上按 HDMI3 的 DVI 端口 case3 + mainwin/dipwin 目标
   做一次完整写入实验（保存基线并可恢复）；
3. 结合 DIP/DWIN 输出=0x64 进行捕获验证；
4. 其余 HDMI 函数继续逆向。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频
捕获仍未实现。
