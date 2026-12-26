# 420 · HDMI3 source/port perf 跟踪

## 1. perf 采样

在 Android 上对 `MDrv_XC_SetIP1SignalSource` 下 perf 断点，再用 TV UI
切到 HDMI3，采到：

```text
x0=instance
x1=0x0a
x2=0x2
x3=0x1
x4=0x40a140f000
x5=0xffffffc0aa59e090
x6=0xffffffc03bde7640
x7=0
```

其中 `x1=0x0a` 很可能是 source 编码，`x2=2` 很可能是 HDMI port。
样本中另有 x1=2 的调用，推测是同一过程中的另一分支。

## 2. mainline port2 测试

恢复 mainline #304 后：

```text
echo 2 > port
echo 1 > hpd_enable
echo 1 > hpd
port2 de=0
port0 de=1
```

port2 没有 DE，当前 mainline 的源/端口不是 HDMI3。

## 3. 结论

- 当前驱动没有 source select；默认 `hpd_port=0`；
- HDMI3 的 source 编码/port 很可能是 **0xa / 2**；
- mainline 要捕获 HDMI3，必须实现 `MDrv_XC_SetIP1SignalSource` 等价的
  IP1/SCIP 源选择并切到 source 0xa、port 2，同时把 HPD/EDID/`de_stable`
  切到 port2；
- 当前 TV 已恢复 port0（de=1），无 DIP 帧；goal active（revision 11）。
