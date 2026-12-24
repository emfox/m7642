# 62 · 2026-12-24 声音转 HDMI：HDMI RX 寄存器块探测

> 声音线在前置 MAD DSP2 初始化处阻塞（见 61）；按目标转 HDMI 评估。
> HDMI RX/TX 仍为零源码（notes/hdmi.md）；本轮先把寄存器访问路径和
> Android/mainline 状态差异确认下来。

## 1. 安全访问方式

- 之前 notes/hdmi.md 用 **逐字节读** `0xffffff800a2e7000`（HDMI RX 块）
  导致电视重启；本轮先用 `probeRW.ko op=r32` 做 32 位对齐读。
- 结论：**32 位对齐读不再触发重启**；`0xfd2e7000` 返回 `0xdeadbeef`
  （不是正确物理访问路径），正确访问地址是 **0x1f2e7000**（mainline
  PM 同窗口）。

## 2. Android 与 mainline 读数

Android（`tvroot` 加载 probeRW，r32）：

```text
0x1f2e7000 = 0x00000005
0x1f2e7004 = 0x000000a9
0x1f2e7008 = 0x00000100
0x1f2e700c = 0x00000000
0x1f225000 = 0x00000000
0x1f225004 = 0x0000000f
0x1f225008 = 0x00000000
0x1f22500c = 0x00000000
```

mainline（同地址 `/dev/mem`）：

```text
0x1f2e7000..7010 = 0x00000000
0x1f2e7208       = 0x0000ffff
0x1f225000       = 0x00000000
0x1f225004       = 0x0000000f
0x1f225008       = 0x00000000
0x1f22500c       = 0x00000000
```

结论：

- 第二个块 `0x1f225000` Android/mainline 读数一致，说明至少该块可见；
- **HDMI RX 主块 `0x1f2e7000` 在 Android 上有非零初始化值，mainline 全 0**，
  说明厂方内核在启动时初始化了 HDMI RX，而 mainline recoverycmd 路径
  没有 HDMI 初始化；
- `0x1f2e7208` 在 mainline 读为 `0xFFFF`（`Hal_HDMI_init` 反汇编中有
  `strh wzr, [base+520]` 即 offset 0x208 的 16 位写），具体极性/含义仍需
  继续反汇编确认。

## 3. 结论

- 正确的 HDMI RX 32 位探测窗口：`0x1f2e7000`；不要再用
  `0xfd2e7000`，不要用逐字节 `op=r` 探测（旧记录中的重启风险）。
- 当前 mainline 上没有厂方 HDMI 初始化；HDMI RX 主块全 0。HDMI RX/TX
  在 GPL 树中分别只有 `drv/hdmitx4vx1/` 的 Kconfig（0 行 C）、没有
  hdmirx 源码，HDCP/AVI/EDID/均衡器需要继续从 721 个厂方符号和二进制
  恢复。
- 这意味着 HDMI 最小路径同样前置依赖厂方 HDMI 初始化/固件/闭源驱动，
  暂未达到可提交主线驱动或可验证播放/接收路径的条件。

## 4. 下一步（若继续 HDMI）

- 从 Android 导出/反汇编 `Hal_HDMI_init` 等函数（旧记录地址
  `0xffffff80013c2238`），确定 0x1f2e7000 块初始化写入序列和对应的
  clock/power/reset 控制；
- 查询 Android 输入切换到 HDMI 时相关 PM 寄存器变化，找出 HDMI 上电/
  时钟门控；
- 在此之前不读/不写未初始化 HDMI RX 块；候选应先用 32 位 probe 验证。
