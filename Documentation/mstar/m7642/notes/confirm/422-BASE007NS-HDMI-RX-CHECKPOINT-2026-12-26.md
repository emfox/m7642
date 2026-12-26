# 422 · HDMI RX 移植 checkpoint（2026-12-26）

## 1. 当前状态

- TV mainline #304，`de=1`，`port=0`；
- 无 DIP status/帧；
- goal 已标记 blocked（revision 12，roundsStarted 137）；
- 当前镜像：

```text
/home/emfox/coding/m7642-build/out/m7642-base007ns.img
md5 6da63e53949fb60063683689d2678d81
kernel #304 SMP PREEMPT Sat Dec 26 16:44:48 CST 2026
kernel git 690d917ef0db
```

## 2. 已完成

- HDMI RX init/HPD/DDC/EDID/default EDID；
- DIP 函数层：SetOutputCapture、EnableIntr、DWIN sw_db、
  SetBase0、SetMiuSel、WriteReqNum、SetWinProperty1、Clear/EnableIntr、
  SWReset、Cpature2、轮询；
- CMA 分配与 DIP 基址；
- Unicorn 执行 `Hal_SC_DWIN_sw_db` 得到 9 条写序列；
- active/idle/after SetWinProperty 的 DIP/SC/DWIN/0x240000 状态对照；
- MI_CAP 使用 DIP pipe0 的确认；
- VOP 基址 0x1f2e0000 确认；
- HDMI3 源切换分析：
  - `MDrv_XC_SetIP1SignalSource` perf 参数 x1=0xa、x2=2、x3=1；
  - HDMI1/HDMI3 差异：SCIP 52 处、HDMI RX 2 处；
  - HDMI3 source 寄存器测试仍无帧。

## 3. 具体阻塞

- mainline 没有 MStar VOP/MVOP 显示输入驱动；
- vendor MVOP 函数依赖 board 提供的 MMIO 基址/OSAL/私有上下文；
- 驱动尚无 `MDrv_XC_SetIP1SignalSource` 等价源选择；
- 但仅写源寄存器也不足以启动 DIP；
- 需要完整 VOP/SC 显示输入栈或 board/VOP 寄存器/OSAL 文档。

## 4. 下一步

1. 用 HDMI1/HDMI3 两次 perf 对照确认 source 0xa/port 映射；
2. 实现源选择/HPD/EDID/port 映射；
3. 继续 VOP/MVOP 显示输入栈移植；
4. 再次验证 DIP status/CMA。

当前 TV 安全停在 mainline #304，未修改。
