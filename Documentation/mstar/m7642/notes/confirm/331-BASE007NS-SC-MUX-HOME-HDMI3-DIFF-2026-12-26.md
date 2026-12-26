# 331 · Android home/HDMI3 下 SC mux 寄存器实机对比

## 1. 测量

在 Android 上读取以下 32 位寄存器块（home vs HDMI3）：

```text
0x1f205c00  x0x40
0x1f201750  x0x40
0x1f000200  x0x40
0x1f000320  x0x20
0x1f0003a0  x0x20
0x1f000600  x0x20
0x1f000800  x0x20
```

切换 HDMI3 后再次读取，结果：

```text
0x1f205c04/08  -> 无变化
0x1f201754/64  -> 无变化
0x1f000204/218/220/32c/3a0/608/808 -> 无变化
唯一差异:
0x1f000210: 0x00004874 (home) -> 0x00000654 (HDMI3)
```

（`0x1f000200` 块中 `0x1f000210`；其余目标均相同。）

## 2. 与之前 SC setter 的关系

已知 SC setter 写点：

```text
Hal_SC_mux_set_dipwin_ip_mux  -> +0x205c08 / +0x201764
Hal_SC_mux_set_mainwin_ip_mux -> +0x205c04 / +0x201754
Hal_SC_mux_set_dvi_mux        -> +0x204/218/220/32c/3a0/608/808
```

但 Android home vs HDMI3 的上述目标都没有变化，`0x1f000210` 不在这些
显式写点中。可能：

- `0x1f000210` 由另一个 SC/ADC/PQ 路径写入（需定位）；
- IR 源切换后，HDMI 路径没有调用这些 `Hal_SC_mux_set_*` setter；
- 或 TV 的 HDMI3 输入不需要改这些 SC 主/子/DIP mux，只改更上层的
  输入选择寄存器。

## 3. 已知其他候选

`Hal_ADC_set_mux`（0x2a23c8）只调用：

```text
Hal_ADC_port_mapping
Hal_ADC_LoadTable
```

`Hal_ADC_LoadTable` 最终进入 `0x29fe58`（`Hal_HDMI_VSIF_CNT+0x58`），
该函数处理表项并写 `_XC_RIU_BASE + 0x204xxx`，不是 0x210。

因此 `0x1f000210` 的写入者仍需继续定位。

## 4. 当前状态

- TV 已恢复 mainline #290，`de=1`；
- HDMI 函数/输入路径仍未完整逆向；
- mainline 视频捕获仍未实现；
- 下一步定位 `0x1f000210` 的写入函数，并验证 HDMI3 是否确实进入
  mainline/SC 所需路径。
