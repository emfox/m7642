# M7642 display：已确认信息、测试手段与仍缺数据（2026-12-22）

目标：分析显示初始化到底缺什么；尽量用寄存器/日志/静态分析做不需要人眼的测试。

## 已确认

| 项 | 结论 | 证据 |
|---|---|---|
| GOP0 帧事件 | 未加载显示模块时即约 60 Hz | `0x1F240420` 在 `00bb/40bb` 间跳变，reg-poll 61.5 Hz |
| GOP2 帧事件 | gflip 加载后约 60 Hz | `0x1F241020` 在 `40bb/00bb` 间跳变，reg-poll 58-64 Hz |
| GOP/SC/TG 状态 | `0x1F262148` 在当前状态恒定 0x2202 | reg-poll 2M 采样 0 Hz |
| mstar-pnl | 回放 internal_timing / XC_3D_LoadReg / sw_db；不使 STGEN 状态变化 | 2M 采样 0 Hz |
| SC mux 直写 | `0x1F201754=0x0C`、`0x1F205C04=0x0630`、`0x1F264040=0x2C01` 无可见变化 | 实机写入；系统存活 |
| PNL XC clock | `MHal_PNL_Init_XC_Clk` 93 条表在 `apply_clock=1` 时挂机 | SSH 失联；powercycle 恢复 |
| gflip InitGopPart | CTRL0 bit15 / MULTI_ALPHA bit10 / BANK_FWR bit7 / GOP clock enable 已写入；仍无可见变化 | dmesg + 实机屏幕状态 |
| SC mux 函数 | vendor `Hal_SC_mux_set_mainwin_ip_mux` 除了写 `0x1F201754[5:2]`、`0x1F205C04[7:4]` 外还推进 SC 私有命令队列 | `utpa2k.ko` 反汇编 |
| 无眼测试工具 | `tools/host/reg-poll.c` 可测寄存器变化率和 Hz；`mstar-pnl.status_probe=1` 经 UART 每秒输出 GOP0/GOP2/STGEN 状态 | 串口实测 GOP0/GOP2 约 60 Hz，STGEN 0 Hz；Android 探针验证 STGEN 在正常显示态有变化 |

## 已确认的判据边界

1. `GOP_INT`（`0x1F240420`/`0x1F241020`）的 60 Hz **不能证明面板在显示 GOP 内容**：
   GOP0 baseline 已经在跳，gflip 后 GOP2 也跳，但屏幕仍是旧帧。
2. `0x1F262004/014/018/01c`、`0x1F264004` 在采样窗口内恒定；
   `0x1F262148` 也恒定为 `0x2202`。
3. 因此需要把 **GOP 帧事件** 与 **SC/STGEN/面板输出事件** 分开记录；没有找到能让
   `0x1F262148` 产生周期变化的最小写序列之前，不能声称显示引擎在向面板输出新帧。

## 仍缺的信息

1. **SC/STGEN 启动动作**：谁把 STGEN/SC 从配置到扫描状态；是
   `MDrv_SC_Open/Activate`、`MDrv_SC_sw_db`、`Hal_SC_sw_db` 的哪个状态，
   还是 `MHal_PNL_Init_XC_Clk` 的某部分。
2. **SC 私有命令队列**：`Hal_SC_mux_set_mainwin_ip_mux` 在
   `SC_priv+0x5442/0x5446/0x544A/0x544C` 写命令状态；需要确定它只是软件簿记，
   还是硬件命令通道；后者不能只写两个 MMIO 寄存器。
3. **MHal_PNL_Init_XC_Clk 的安全序列**：整表会挂机；需要拆分定位哪条写依赖
   哪个前置时钟/复位状态。
4. **Gamma/TCON/panel 参数**：`0x1F264xxx` 页含 SC 主配置和 panel gamma 表；
   Android 运行态 gamma 数据存在，但来源/回放顺序尚未完全确认。
5. **无眼成功判据**：目前最明确候选是 `0x1F262148` 的周期变化；需要在 Android
   正常显示态验证它是否确实以帧率变化，否则需另找 SC/TCON 状态位。

## 建议的最小下一步

- 先在测试镜像中记录 `0x1F262148`、GOP0/GOP2、SC mux、OSD enable 的完整基线矩阵；
- 用静态分析找 `STGEN` 启动位和有条件写入者，不要整表应用 XC clock；
- 若能取得 Android 正常显示时的同一组寄存器（通过白名单注入），用差分确定
  真正帧节拍/输出使能位；
- 在没有找到可重复的 STGEN/SC 输出周期之前，不再继续修改 GOP 窗口几何/格式。
