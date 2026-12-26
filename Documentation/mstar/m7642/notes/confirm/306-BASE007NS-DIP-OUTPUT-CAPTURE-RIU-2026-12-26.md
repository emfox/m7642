# 306 · 路线1：HAL_XC_DIP_SetOutputCapture 的 RIU 寄存器

## 1. 直接写入

`HAL_XC_DIP_SetOutputCapture`（utpa2k 0x20c118）反汇编显示：

```text
x1 = _XC_RIU_BASE (literal 0x20c658)
x1 += 0x261 << 12            -> 0x1f261000
ldrh w0, [x1, #3932]         -> 0x1f261f5c
w0 |= 0x800                  -> bit 11
strh w0, [x1, #3932]         -> 0x1f261f5c
```

所以 DIP output-capture 配置会直接写：

```text
0x1f261f5c bit11
```

（具体分支取决于 input/output 参数；这是 `HAL_XC_DIP_SetOutputCapture` 中
的一个直接配置点。）

`HAL_XC_DIP_SelectSourceScanType` 此前已确认的直接寄存器：

```text
0x1f266c04 bit15
0x1f267604 bit15
0x1f267804 bit15
```

`HAL_XC_DIP_SetOutputCapture` 继续直接操作 RIU（无 UtopiaIoctl），与 note
303 的结论一致。

## 2. 尚未定位

- DIPR buffer 物理地址寄存器；
- SetWindow / SetDIPRProperty 的窗口/格式字段；
- MI_DISP/XC 的 HDMI RX -> VOP 输入路由；
- 目前只读到 MI_CAP active 对 `0x1f266000`/`0x1f242000` 的少量控制位变化，
  没有看到明显的 buffer 地址字段。

## 3. 下一步

反汇编：

```text
HAL_XC_DIP_SetWindow         0x1720f0 / 0x...
HAL_XC_DIP_SetWinProperty    0x214288
HAL_XC_DIP_SetDIPRProperty   0x20d168
HAL_XC_DIP_SetBuffer         0x2103f8
HAL_XC_DIP_SetDataFmt        0x204918
HAL_XC_DIP_Init              0x210eb0
```

定位 buffer/窗口字段，再写 mainline DIP 最小测试模块。

当前 TV：mainline #290，de=1；mainline 视频捕获仍未实现。
