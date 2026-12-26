# 383 · SC IP 窗口对照与完整 DIP active 对齐测试（仍无帧）

## 1. Android 0x1f260000 窗口实测

使用已有 `probeRW.ko` 在 Android 抓取：

```text
0x1f260000 len 0x800 op=r32
```

分别在：

```text
home
选择 HDMI3 后
MI_CAP 成功捕获后
```

保存为 `logs/scip_home.txt`、`logs/scip_hdmi3.txt`、
`logs/scip_active.txt`。

差异统计：

```text
home -> HDMI3  : 74 个 32 位字不同
HDMI3 -> active: 3 个不同 (0x1f26032c/330/3a0)
```

这 74 个变化是 SC IP/输入时序配置，而不是单个 `0x1f260608`
（该寄存器在 home/HDMI3 之间不变，active 为 0）。

读 `0x1f2e20c0` 确认 Android HDMI3 状态：

```text
0x1f2e20c0 = 0x1d24  (bit5=1，DE-stable)
```

## 2. mainline 与 Android active 全量差异

读取 mainline 基线窗口并对照 Android active：

```text
0x1f266000 (8KB) : 133 个差异
0x1f242000 (8KB) :  55 个差异
0x1f260000 (2KB) :  91 个差异
合计              : 279 个差异
```

另外检查 `0x1f133000/0x1f607000/0x1f067000` active 全 0；
`0x1f667000` active 有 10 个非零值：

```text
0x1f667004=0x4000
0x1f667008=0xbfa
0x1f667014=0x3ff
0x1f66701c=0xaa
0x1f667048=0x4020
0x1f667050=0x8
0x1f6670a8=0x4020
0x1f6670b4=0xff
0x1f6670b8=0x36
0x1f66710c=0xff
```

## 3. 对齐测试

构建脚本 `analysis/hdmi-rx/dip_align_max2_test.sh`：

1. 保存所有旧值到 `/tmp/dip_capture_restore.sh`；
2. 写时钟 `0x1f201764=0x11f`、DVI/SC mux 值、EXT 端口
   `0x1f67be60 low6=0x0f`；
3. 把 `0x1f266000`/`0x1f242000`/`0x1f260000` 的 278 个差异全部写入
   Android active 值；
4. 写入 `0x1f667000` 的 10 个 active 值；
5. 写输出捕获/stream/中断候选位：
   - `0x1f261f5c=0x800`
   - `0x1f2669b8=0x800`
   - `0x1f2669f0=0x8000`
   - `0x1f266c08=0x700`
   - `0x1f266c0c=0x310`
   - `0x1f267808=0x700`
   - `0x1f26780c=0x110`
   - `0x1f266c20=0xff` / `0x1f266c24=0xff`
6. `0x1f2669fc` bit0 SWReset 脉冲；
7. 最后写 `0x1f267c14=2`；
8. 100 次轮询 `0x1f240664`，读 CMA，再恢复全部旧值。

结果：

```text
poll1..poll100 = 0
CMA_AFTER nz32 = 0 (CMA PA=0x9c100000, 1MB)
0x1f242c30/c50/c70/c90/cb0/cd0/cf0 = 0
0x1f240664 = 0
0x1f2669b8 = 0x800
0x1f2669f0 = 0x8000
0x1f266c08 = 0x400   (写入 0x700 后 bits8-10 被清)
0x1f266c0c = 0x110   (写入 0x310 后 bit0x200 被清)
0x1f267808 = 0x400   (写入 0x700 后 bits8-9 被清)
0x1f26780c = 0x110
0x1f267c14 = 0
de_stable = 1
```

恢复后 `de=1`，CMA `nz32=0`，无 hang。

## 4. 结论

- 已把 Android 运行态 DIP/SC 三个窗口全量对齐（279 项），并补齐
  SC IP 输入时序窗口 74 个变化和 0x1f667000 的 10 个 active 值；
- 即使精确对齐后执行输出捕获位、stream 位、EnableIntr/ClearIntr、
  SWReset 和触发序列，DIP 状态寄存器仍保持 0，CMA 无任何写入；
- 这不是缺少一个或几个可写寄存器的问题，而是 DIP/显示捕获链路在
  mainline 中根本没有被完整启动；
- mainline 没有 VOP/SC/XC 完整驱动，也没有 Android 的 MI_DISP/VSS/
  MI_CAP 栈；`MI_CAP` 的 DIP 捕获是**显示输出捕获**，需要先将 HDMI3
  接入 VOP/显示输出；
- 当前外部阻塞条件明确且连续多轮不变：缺少可用的 MStar VOP/XC/
  MI_DISP/VSS/MI_CAP 实现或源码/接口规范，无法在 mainline 完成 HDMI RX
  视频帧捕获与实机验证。

## 5. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- HDMI RX `DE-stable=1`，HPD/EDID/PHY/MAC/HPD 控制已实机成立。
