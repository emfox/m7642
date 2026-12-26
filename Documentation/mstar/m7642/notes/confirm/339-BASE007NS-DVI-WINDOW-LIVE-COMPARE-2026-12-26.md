# 339 · DVI mux 窗口实机对比与 mainline 单寄存器写入

## 1. Android home vs HDMI3（正确 DVI 窗口）

读取 `0x1f2e7200`、`0x1f2e7320`、`0x1f2e73a0`、`0x1f2e6600`、
`0x1f6c3800` 窗口：

| 寄存器 | home | HDMI3 | 变化 |
|---|---|---|---|
| `0x1f2e7204` | `0x3000` | `0x3040` | bit6 置 1 |
| `0x1f2e7324` | `0xe707` | `0xe505` | 数值变化 |
| `0x1f2e7218` | `0` | `0` | 不变 |
| `0x1f2e7220` | `0x820` | `0x820` | 不变 |
| `0x1f2e732c` | `0x30` | `0x30` | 不变 |
| `0x1f2e73a0` | `0x8400` | `0x8400` | 不变 |
| `0x1f2e6608` | `0xf80` | `0xf80` | 不变 |
| `0x1f6c3808` | `0xf80` | `0xf80` | 不变 |

## 2. mainline 基线

mainline #290，`de=1`：

```text
0x1f2e7204 = 0x3000   (与 Android home 相同，缺 bit6)
0x1f2e7324 = 0xC307   (与 Android home/HDMI3 都不同)
0x1f2e7218 = 0
0x1f2e7220 = 0x20     (Android 为 0x820，缺 0x800)
0x1f2e732c = 0x30
0x1f2e73a0 = 0x400    (Android 为 0x8400，缺 0x8000)
0x1f2e6608 = 0xf80
0x1f6c3808 = 0xf80
```

## 3. mainline 单寄存器测试

在 mainline 写 `0x1f2e7204 = 0x3040`：

- 写入成功，回读 `0x3040`；
- `0x1f2e7324` 仍为 `0xC307`（未自动更新）；
- `0x1f000210` 读为 `0x640`（该寄存器多次读到 0x65E/0x403C/0x640，
  明显是随时间/状态变化的动态字段，不可作为稳定 mux 判据）；
- `de_stable=1`，系统未 hang；
- 恢复 `0x1f2e7204=0x3000`，回读正确，`de_stable=1`。

## 4. 结论与限制

- DVI 窗口是 HDMI/DVI 输入路径的实际寄存器窗口；
- Android HDMI3 相比 mainline 至少缺少：

```text
0x1f2e7204 bit6
0x1f2e7324 对应值 (0xe505 vs 0xc307)
0x1f2e7220 0x800
0x1f2e73a0 0x8000
```

- 单写 `0x1f2e7204` 不足以证明 HDMI 输入接通（未读视觉/DIP 帧）；
- 需要继续确认 `0x1f2e7324/7220/73a0` 的写入时序和副作用，尤其是它们是否
  需要配合 `Hal_SC_mux_set_dvi_mux` case3 的延时/脉冲顺序；
- 下一步应在可回退前提下做完整 DVI mux（HDMI3 case3）+ mainwin/dipwin
  写入，并结合 DIP/DWIN 捕获验证。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
