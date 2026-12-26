# 419 · VOP 基址确认（0x1f2e0000）与 DE port 状态

## 1. DE_STABLE 寄存器地址

驱动：

```text
HDMI_RIU_PHYS = 0x1f000000
REG_DE_STABLE0 = 0x2e20c0
```

物理地址：

```text
0x1f000000 + 0x2e20c0 = 0x1f2e20c0
```

即 **VOP 基址 0x1f2e0000 + 0x20c0**。

因此此前候选 VOP 基址 **0x1f2e0000 是正确的**；之前对
`0x1f2e2638/263c/2838/283c` 写 0x200 的 VOP 使能测试基址没有猜错，
但仅写这些使能位不足以启动 DIP。

## 2. DE port 状态

mainline #304：

```text
port0 de=1
port1 de=0
port2 de=0
port3 de=0
```

当前 VOP/DE 只有 port0 有活动；HDMI3 对应的 port 仍待确认。

## 3. 源切换

- 驱动没有源选择；
- mainline 下 INPUT 键不切源；
- 遥控器 key 列表没有 HDMI3；
- 需要在驱动里实现 `MDrv_XC_SetIP1SignalSource`/`Hal_SC_ip_set_input_source`
  等源选择，并确认 HDMI3 的 source 编码和 port 映射。

TV mainline #304，`de=1`，无 DIP 帧；goal active（revision 11）。
