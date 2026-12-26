# 354 · DIP 窗口/路由 HAL 寄存器写点（SetMux/SetMiuSel/SetBase0）

## 1. HAL_XC_DIP_SetMux

`HAL_XC_DIP_SetMux`（0x206850，0x304，参数 w1=source/字段，
w2=字段，w3=pipe/模式）：

### w3 == 0（DIP window/SC mux 路径）

```text
0x1f205c08 字节: (old & 0xf) | (w1 << 4)
0x1f201764 16位: (old & 0xffc3) | (w2 & 0x3c)
```

即 source 写入 `0x205c08` 高 nibble，目标窗口字段写入
`0x201764` 的 bits2..5。

### 其他分支

w3 == 1/2 继续改其它窗口寄存器（0x205c04 等方向），但 w3=0 已确认
DIP 窗口 mux 的实际写点。

## 2. HAL_XC_DIP_SetMiuSel

`HAL_XC_DIP_SetMiuSel`（0x209ea8，0xd54）在 w2=0 路径：

```text
0x1f26fe44 (0x26f000 + 3652) bit0x800 置位
0x1f266c08 bit0x2000 清除
0x1f266c1c bit0x8000 清除
其他 DIP 窗口位...
```

它是 DIP MIU/输入选择的一部分，但尚未完整映射全部分支。

## 3. HAL_XC_DIP_SetBase0

`HAL_XC_DIP_SetBase0`（0x208ff8，0x720）：

```text
参数: x1=窗口基址(64位)，x2=参数字段，w3=pipe
对齐因子通过 0x1fdd88 取得（0x20）
x25 = x1 / factor
w3 = x25 >> 16, w2 = x25 & 0xffff
写入 0x133xxx 窗口（0x620/0x622 等）+ DIP 局部状态
```

具体 0x133xxx 窗口的 RIU 地址仍需按全局 `_XC_Device_Offset`
解析；它是 DIP window base 的实际写入函数。

## 4. 其他 HAL 写入

```text
HAL_XC_DIP_SetY2R    -> 0x1f266.../0x1f267... bit0x800
HAL_XC_DIP_SetRGBSwap-> 0x1f266.../0x1f267... bit0x2000
HAL_XC_DIP_SetDataFmt-> 0x1f266.../0x1f267... 格式位
HAL_XC_DIP_IMI_ENABLE-> 仅 printk（w1=1），无硬件写
```

## 5. 当前状态

- TV mainline #290，`de=1`；
- `cma_probe.ko` 已重新加载，CMA PA 仍为 `0x9c100000`，`nz32=0`；
- 下一步应按 ftrace 的真实调用路径，逐一模拟：
  `SetWindow -> SetMiuSel/SetBase0/MuxDispatch/SetMux`，再
  `CpatureOneFrame2` 并轮询中断，最后检查 CMA 帧；
- 仅写 DIP buffer 地址和触发位不够，窗口/基址/路由是最可能缺失部分。

当前 TV mainline #290，`de=1`；mainline 视频捕获仍未实现。
