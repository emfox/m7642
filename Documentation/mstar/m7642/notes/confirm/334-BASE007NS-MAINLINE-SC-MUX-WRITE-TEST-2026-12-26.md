# 334 · mainline SC mux 写入实验（Android HDMI3 值）

## 1. Android 精确参数

解析 Android home/HDMI3 采集文件后，SC mux 目标值：

| 寄存器 | Android home | Android HDMI3 |
|---|---|---|
| `0x1f205c04` | `0x610` | `0x610` |
| `0x1f205c08` | `0x77` | `0x77` |
| `0x1f201754` | `0x4` | `0x4` |
| `0x1f201764` | `0x11c` | `0x11c` |
| `0x1f000218` | `0x10c` | `0x10c` |
| `0x1f000808` | `0x69` | `0x69` |
| `0x1f000210` | `0x4874` | `0x654` |

其余 DVI/SC 候选 (`0x1f000204/220/32c/3a0/608`) 均为 0。

## 2. mainline 基线

mainline #290，`de=1`：

```text
0x1f205c04 = 0x0
0x1f205c08 = 0x0
0x1f201754 = 0x0
0x1f201764 = 0x121
0x1f000218 = 0x10C
0x1f000808 = 0x69
0x1f000204/220/32c/3a0/608 = 0
```

（`0x1f000210` 曾读 0x65E，后续读 0x403C；随时间/显示状态变化，仍按状态寄存器处理。）

## 3. 写入/恢复实验

通过 SSH + `devmem` 写入 Android HDMI3 的 4 个 SC mux 值：

```text
0x1f205c04=0x610
0x1f205c08=0x77
0x1f201754=0x4
0x1f201764=0x11c
```

结果：

- 写入全部成功，回读一致；
- `de_stable=1`，uptime 持续，没有 hang/reboot；
- 2 秒后恢复为 mainline 基线：

```text
0x1f205c04 = 0
0x1f205c08 = 0
0x1f201754 = 0
0x1f201764 = 0x121
```

- 恢复后 `de=1`。

## 4. 结论与限制

- mainline 可以直接写入这些 SC mux 寄存器并恢复，硬件路径可访问；
- 但本次没有视觉或 DIP 帧级确认，不能证明显示的 HDMI 输入已经接通；
- 需要配合 DIP 捕获（或可见的屏幕确认）才能确认 mux 值和 HDMI 视频输出；
- 4 个 Android 值在 home/HDMI3 相同，说明它们不是区分 HDMI 与 home 的最终
  源选择位，可能是 SC 管线固定配置。

当前 TV mainline #290，`de=1`；video capture 仍未实现。
