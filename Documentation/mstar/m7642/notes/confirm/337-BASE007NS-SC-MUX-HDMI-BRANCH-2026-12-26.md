# 337 · Hal_SC_mux_dispatch 0x50..0x53 HDMI 分支

## 1. 输入/输出参数

`Hal_SC_mux_dispatch`：

- w1 = E_MUX_INPUTPORT（低 8 位 w22/w23）
- w2 = E_MUX_OUTPUTPORT（低 8 位 w20）
- 入口 `w23=w1`、`w20=w2`、`w22=w1&0xff`（已由反汇编确认）。

## 2. 0x50..0x53 分支

```text
w3 = w22 - 0x50       // 0..3
if w3 <= 3 -> 2236a4
```

2236a4 路径：

```text
w19 = uxtb(w3)          // 输入端口索引 0..3
w22 = w22 - 0x51       // 用于后续表的索引
MHal_XC_SetDviMux(x0, w1=w19)
Hal_SC_mux_set_dvi_mux(x0, w1=w19, w2=w20)
```

随后根据 destination `w20` 分发：

```text
w20 == 1   -> Hal_SC_mux_set_mainwin_ip_mux
w20 == 0xa -> Hal_SC_set_subwin_ip_mux
w20 == 0x64 -> Hal_SC_mux_set_dipwin_ip_mux
w20 == 2   -> Hal_SC2_mux_set_mainwin_ip_mux
```

部分路径还会从查表取 w2（`x25+0x38 + (w22)*4`）并传给 setter。

## 3. 与 HDMI3 的关系

- HDMI3 = `E_MUX_INPUTPORT.DVI3 = 0x53`；
- 进入 HDMI 分支后端口索引 = `0x53-0x50 = 3`；
- `MHal_XC_SetDviMux` 与 `Hal_SC_mux_set_dvi_mux` 收到 `w1=3`；
- 如果 destination = `OUTPUT_PORT_SCALER_MAIN_WINDOW=1`，走 mainwin setter；
- 如果 destination = `OUTPUT_PORT_DWIN=0x64`，走 dipwin setter。

## 4. 仍需确认

反汇编中 mainwin 分支的最后参数传递为（片段）：

```text
mov w1, w20
...
bl Hal_SC_mux_set_mainwin_ip_mux
```

而 setter 内部把 w1 的低 nibble 写入 `_XC_RIU_BASE+0x205c04`，w2 写入
`_XC_RIU_BASE+0x201754`。当前不能仅凭地址顺序断定 w1/w2 分别是
source/destination；需要通过调用参数/实机或源代码确认。

`MHal_XC_SetDviMux` 和 `Hal_SC_mux_set_dvi_mux` 的真实寄存器写入已知：
后者写 `_XC_RIU_BASE+0x204/0x218/0x220/0x32c/0x3a0/0x608/0x808`，
带 MsOS_DelayTask。

## 5. 当前状态

TV mainline #290，`de=1`；HDMI 输入路径未完整接通，mainline 视频捕获
仍未实现。
