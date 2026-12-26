# 335 · HDMI source id / mux port 路径

## 1. API 与内部函数

```text
MApi_XC_Mux_GetHDMIPort        -> UtopiaIoctl cmd=0x62
MApi_XC_Mux_GetHDMIPort_U2     -> MDrv_XC_Mux_GetHDMIPort
MDrv_XC_Mux_GetHDMIPort        -> 0x175bfc, 0x150
MDrv_XC_Mux_GetPort            -> 0x1c5550, 0xc8
MDrv_XC_mux_dispatch           -> 0x175b5c -> Hal_SC_mux_dispatch
```

## 2. MDrv_XC_Mux_GetHDMIPort

对 w1（source id）检查：

```text
0x1d..0x21  (5 个)
0x17..0x1b  (5 个)
```

只要属于其中一组，就调用：

```text
MDrv_XC_Mux_GetPort(instance, source, &out1, &out2)
```

返回 `out1`（port）；不匹配则返回 0。

这两个 5 值区间很可能是 HDMI/DVI source 组，但尚未从公开 source enum
或 V4L2 编号确认 HDMI0..4 的精确排列（若 HDMI0=0x1d，则 HDMI3=0x20）。

## 3. MDrv_XC_Mux_GetPort

`MDrv_XC_Mux_GetPort` 从 resource private 读：

```text
private + 0x3000 + (source*7)*4 + 1564/1568/1572
```

即每 source 一项、每项 28 字节；分别写回 out 参数的 byte/word/word。

`MDrv_XC_MUX_MapInputSourceToVDYMuxPORT` 会先调用：
`MDrv_XC_Mux_GetPort`，再按 source 范围决定返回 port 或固定值
0/0x64（如 0x22/0x23/0x24 -> 0x64）。

## 4. SC mux dispatch 调用者

`MDrv_XC_mux_dispatch` 的调用点在 utpa2k 内部函数 0x1c5628（无独立
符号，紧邻 `MDrv_XC_Mux_GetPort`）。该内部函数先调用
`MDrv_XC_Mux_GetPort`，然后在循环里把每项 port/source 送入
`MDrv_XC_mux_dispatch` -> `Hal_SC_mux_dispatch`。

## 5. 与 HDMI3 的关系

- HDMI3 输入候选 source id：0x20（若 HDMI0=0x1d，需确认）；
- `Hal_SC_mux_dispatch` 的 source 分支覆盖 0x1e..0x2e，包含 0x20；
- `MDrv_XC_Mux_GetHDMIPort` 的 HDMI 组还包含 0x17..0x1b；
- 仍需要从 source enum/V4L2 或实机调用确认 HDMI0..4 与 0x1d..0x21
  的精确对应。

当前 TV mainline #290，`de=1`；HDMI 函数/输入路径未全部逆向，mainline
视频捕获仍未实现。
