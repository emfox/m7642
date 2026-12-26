# 344 · DIP 时钟位 0x1f201764 bit1 设置后 DIP 仍不可写

## 1. Hal_SC_EnableCLK_for_DIP

反汇编 `Hal_SC_EnableCLK_for_DIP`（0x223778，0x94）：

```text
base = _XC_RIU_BASE
 addr = base + 0x201000 + 0x764 = 0x1f201764
 enable(w1==0):  byte |= 0x2; byte |= 0x1
 disable(w1!=0): byte &= ~0x2; byte &= ~0x1
```

`MDrv_SC_EnableCLK_for_DIP` 调 `Hal_SC_EnableCLK_for_DIP`；
`MApi_XC_EnableCLK_for_DIP` 经 MDrv 包装。

## 2. mainline 实测

mainline #290，`de=1`：

```text
0x1f201764 = 0x121  (bit1=0)
写入 0x1f201764 = 0x123 (bit1=1) -> 回读 0x123
```

随后写 DIP：

```text
0x1f242c30 = 0x7f8
0x1f242c50 = 0x7f8
0x1f242c70 = 0x7f8
0x1f242c90 = 0x7f8
```

回读仍全部为 `0`，`de=1`。恢复 `0x1f201764=0x121`，`de=1`。

## 3. 结论

- DIP 时钟位 `0x1f201764 bit1` 可直接设置并回读，但单靠该位
  不足以让 `0x1f242c30` 等 DIP 寄存器写入生效；
- 还需要：
  - `HAL_XC_DIP_Enable` 的 bit 0x400 配置（经
    `MDrv_XC_DIP_ConfigPipe_U2` 对 pipe 2/3 调用）；
  - DIP 电源/使能或 `DIPIoctl`/`EnableCaptureStream` 初始化；
  - 可能还有 DIP 相关 clock selector/其它门控。
- DIP 时钟寄存器本次修改已恢复，系统正常。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
