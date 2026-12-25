# 137 · HDMI RX Hal_HDMI_init 可移植路径与依赖

反汇编 utpa2k.ko 的 `Hal_HDMI_init`（0x294238，size 0x454）：

- 约 44 次 `strh`、35 次 `ldrh`，主要写 `mstar_pm_base + 0x2e7000`
  附近的 HDMI RX 寄存器；
- 有端口循环 0x50..0x53，对每个端口调用：
  - `_Hal_tmds_PHYInit`
  - `_Hal_tmds_MACInit`
  - `_Hal_tmds_H21MACInit`（2.1 port）
  - `_Hal_tmds_HDMIInit`
- 因此可以提取最小 HDMI RX init 序列，但需要一起移植这些 PHY/MAC
  子函数，不是单个寄存器写；
- `MDrv_HDMI_init` 还依赖 Utopia/HDCP resource/中断任务，mainline 若只做
  HDMI RX bring-up 可以尝试跳过 HDCP/任务部分，先验证 RX block 是否能被
  初始化并读到非零状态。

下一步可用一个 mainline 测试模块/用户态 /dev/mem 程序复现
`Hal_HDMI_init` + PHY/MAC 子函数，对比 Android 的 0x1f2e7000 块。当前
尚无 mainline HDMI 实现。TV Android，p8 stock；FCIE 可加载；摄像头可用。
