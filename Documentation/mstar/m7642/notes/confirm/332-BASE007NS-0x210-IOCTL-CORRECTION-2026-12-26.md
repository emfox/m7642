# 332 · 0x210 线索纠正：GetDEStableStatus 的 0x210 是 ioctl 命令

## 1. 纠正

上一轮扫描 `#528/#0x210` 时发现 `MDrv_HDMI_GetDEStableStatus`
含 `0x210`，容易误认为它写寄存器 0x1f000210。反汇编确认：

```text
MDrv_HDMI_GetDEStableStatus (0x1991b8)
  ...
  mov w1, #0x210
  ...
  bl UtopiaIoctl
```

`0x210` 是 **UtopiaIoctl 命令字**，参数为端口/输出 byte；
不是 SC 寄存器偏移，也不写 0x1f000210。

## 2. Hal_HDMI_SCDCIsr 的 0x200/0x210

`Hal_HDMI_SCDCIsr`（0x29f078，0x78c）中存在：

```text
add x0, x21, #0x200
add x0, x0, x0
ldrh ...
```

这是 SCDC/HDMI 状态读取路径中的偏移，`x21` 为该路径的端口/寄存器
基址变量；目前不能直接等价为物理 `0x1f000210`。

## 3. 当前事实

- Android home vs HDMI3 实测中，**唯一发现的变化**仍是
  `0x1f000210: 0x4874 -> 0x0654`；
- `0x1f205c04/08`、`0x1f201754/64`、`0x1f000204/218/220/32c/3a0/608/808`
  均无变化；
- 尚未定位 `0x1f000210` 的写入者，也未证明它是 HDMI3 mux；
- 不应把 `MDrv_HDMI_GetDEStableStatus` 的 `0x210` ioctl 命令
  误算为寄存器写入。

## 4. 下一步

1. 继续通过函数/动态追踪定位 `0x1f000210` 写入者；
2. 确认 `0x1f000210` 是否为 HDMI/SCDC 状态，而非 SC 输入 mux；
3. 重新核对 HDMI3 源切换是否真的走到 SC mux setter；
4. 继续 mainline DIP/MI_CAP 视频捕获链。

当前 TV mainline #290，`de=1`；HDMI 逆向未全部完成，mainline 视频捕获
仍未实现。
