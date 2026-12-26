# 296 · HDMI3 真实盒子：PHY 读导致 Android 重启；局部 PHY patch 未锁定

## 1. probeRW16 / 目标地址列表

新增 4.9 探针：

```text
probes/probeRW16/probeRW16.c      # op=r16，16-bit 读
probes/probeRWlist/probeRWlist.c  # 按 Hal_HDMI_init 的 859 个地址做 16-bit 读
```

两者 vermagic 均为 `4.9.118+`。注意 probeRW 的 work 在 `module_exit` 中执行，
需从 Android 侧用 `su` insmod/rmmod。

## 2. Android 带盒子 PHY 读结果

### 2.1 0x1f6a0000 的 64KB r16 读取

- 输出完整 237634 字节文本（`logs/phybox-r16-0.txt`）；
- 但 Android 随即重启（uptime 归 0）；
- `0x1f6a0000..0x1f6affff` 中，`Hal_HDMI_init` 写过的 600 个地址里
  **132 个与零初态 trace 不同**（例如 `0x1f6a2080` trace 0x300 vs
  Android 0x310；`0x1f6a208c` 0x80ff vs 0x8001 等）。

### 2.2 859 个目标地址列表读取

`probeRWlist` 按 **859 个唯一的 Hal_HDMI_init PHY 地址** 逐项 `readw`，
在 Android 上 insmod/rmmod 后：

```text
Android uptime 0（重启）
/data/local/tmp/probeList.out = 0 字节
```

即读取 PHY 区域（即使只按 16-bit 目标地址列表）也会触发 Android 重启，
无法可靠取得全部 Android PHY 状态。**停止在 Android 上继续读取 PHY 窗口。**

## 3. 局部 PHY patch 测试

mainline #286 上执行：

```text
Hal_HDMI_init 零初态对应序列
-> 写入 0x1f6a 块的 132 个 Android 差异值
-> port0 vendor EDID + HPD high
```

结果：

```text
en=0x800f
mode=0x1000
de0=0x0004
o hpd=1 de=0
```

无 DE-stable。仅仅修复 `0x1f6a` 的 132 个差异不足；剩余关键配置可能在
`0x1f6b/0x1f6c`、clock/XC/MI 等区域，而 Android PHY 读本身不安全。

## 4. 当前结论

- Android 带盒子时 port0 DE=0x1d24；mainline 确实缺 HDMI RX PHY/clock/XC
  路径的额外配置；
- 通过 Android probe 继续读取 PHY 已经不可靠（重启）；
- 闭源 `dtv_driver`/`MTGVSS`/`MI_CAP` 视频捕获路径仍无可移植源码；
- 因此 full HDMI RX 视频捕获与真实 source 视频验收仍未完成。

## 5. 当前状态

- TV 已恢复 mainline #286；
- HDMI3 盒子保持连接；
- 当前 HPD=0、de=0（刚重启后默认）；
- in-tree `mstar_hdmi_rx` HPD/EDID/port/de_stable 可用；
- Android full-cap su 保留。

## 6. 下一步

- 不再进行 Android PHY 宽读/列表读；
- 继续分析 `dtv_driver`/`mik` 的 `MTGVSS`/`MI_CAP` 静态函数与接口，
  或等待 vendor PHY/MI 源码；
- 用离线反汇编/寄存器语义缩小 PHY 缺失项，避免硬件读副作用。
