# 307 · DIP SetBuffer 寄存器候选与 MI_CAP 路径差异

## 1. HAL_XC_DIP_SetBuffer

反汇编 `HAL_XC_DIP_SetBuffer`（utpa2k 0x2103f8）显示直接写 RIU：

```text
x0 = buffer address (low/high 16-bit)
x1 = _XC_RIU_BASE + 0x667000

strh low16  -> 0x1f667038
strh high16 -> 0x1f66703c
strh low16  -> 0x1f667098
strh high16 -> 0x1f66709c
```

所以潜在的 DIP buffer 寄存器是：

```text
0x1f667038  low16
0x1f66703c  high16
0x1f667098  low16
0x1f66709c  high16
```

此外该函数还会更新 `_XC_RIU_BASE + 0x...` 内的软件状态字节。

## 2. 但 MI_CAP 当前路径未使用它

Android + HDMI3，MI_CAP idle/active 抓取 `0x1f667000..0x1f668fff`：

```text
idle = active，0 个差异
0x1f667038/03c/098/09c 均为 0
```

此前 `MI_CAP` 的 active 快照在 0x1f266000/0x1f242000 只有少量控制位变化；MI_CAP 的调用清单中也没有 `MApi_XC_DIP_SetBuffer`，而是
`SetDIPRProperty` / `SetWinProperty` / `SetOutputCapture` 等。

因此结论是：

- `HAL_XC_DIP_SetBuffer` 是 DIP 的另一条 buffer 配置入口；
- 当前 MI_CAP 屏幕捕获路径没有走它；
- MI_CAP 的 DIPR buffer/window 仍需要从
  `HAL_XC_DIP_SetDIPRProperty`、`HAL_XC_DIP_SetWinProperty`、`HAL_XC_DIP_SetWindow`
  或 MI_DISP/XC 路径中找。

## 3. 下一步

1. 反汇编 `HAL_XC_DIP_SetDIPRProperty`/`SetWinProperty`/`SetWindow` 的 RIU 写点，重点找 buffer/窗口字段；
2. 同时检查 MI_DISP/XC 窗口的 idle/active 差异，确认 HDMI 输入路由；
3. 定位后才写 mainline DIP 捕获测试模块。

当前 TV 恢复 mainline #290，`de=1`；视频捕获仍未实现。
