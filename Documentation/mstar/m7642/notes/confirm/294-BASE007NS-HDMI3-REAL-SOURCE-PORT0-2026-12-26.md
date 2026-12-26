# 294 · HDMI3 外接盒子：Android port0 DE-stable 对照，mainline 仍缺 PHY/clock/XC 初始化

## 1. 外部 source

用户确认 **HDMI3 外接电视盒子**。Android 运行态（带盒子）用 probeRW 读取：

```text
0x1f001c9c (HPD enable) = 0x0000800f
0x1f001cd8 (HPD mode)   = 0x00007000
0x1f020430 (port0 reg)  = 0x00000160
0x1f020630 (port1 reg)  = 0x00000124
0x1f020830 (port2 reg)  = 0x00000124
```

`Hal_DVI_GetDEStableStatus` 对应的 DE 寄存器：

```text
port0 0x1f2e20c0 = 0x00001d24   bit5=1（DE stable）
port1 0x1f2e28c0 = 0x00001d04   bit5=0
port2 0x1f2e30c0 = 0x00001d04   bit5=0
```

因此 **HDMI3 物理输入在 vendor 端口映射中对应 port0/0x50**，而非 port2；
Android `dumpsys tv_input` 仍为空（TCL 不走 AOSP tv_input 框架），不能以它判断
HDMI source 是否存在。

## 2. mainline 测试

### 2.1 基线

mainline #284：

```text
hpd_en   = 0x800f
hpd_mode = 0x0000
de0/1/2  = 0x1d0a / 0x1d0a / 0x1d0a   (bit5=0)
```

注意：之前 `hpd_enable` sysfs 的“1”会把低字节写成 0x00，反而会关闭/改变
HPD enable；后续应保持低字节 0x0f，不要再用该布尔属性盲目改写。

### 2.2 HPD mode / 端口

只把 HPD mode 写成 Android 值 `0x7000`，并保证 port0..2 HPD 位/寄存器：

```text
mode = 0x7000
de0/1/2 仍为 0x1d0a（或 0x0004，取决于是否执行 init）
```

没有 DE stable。

### 2.3 Android 0x1f2e7000 快照恢复

从带盒子的 Android 抓取 `0x1f2e7000..+0x3000` 快照
(`android-hdmi-withbox-1f2e7000.raw`)：

- 恢复前 mainline 全 0；
- `hdmi_restore` 效果：`diff=14`，`0x1f2e7008=0x100`；
- 再设置 HPD mode=0x7000、port0..2 HPD high：

```text
de0/1/2 = 0x1d0a
```

仍没有 DE stable。恢复 `0x2e7` 块本身不足以让 HDMI RX PHY/clock/输入路径
锁定。

### 2.4 Hal_HDMI_init 序列

执行零初始态 `Hal_HDMI_init` 写序列后：

```text
de0/1/2 = 0x0004   (bit5=0)
```

仍没有 DE stable，TV 保持 alive。

## 3. 结论

现在具备真实 HDMI3 盒子，并确认：

- **HDMI3 → port0/0x50**；
- Android 的 DE-stable 只有 port0 置位；
- mainline 的 HPD/EDID/hpd mode/0x2e7 snapshot/零初态 `Hal_HDMI_init` 都未让
  port0 进入 DE-stable。

因此当前缺失的是 **HDMI RX PHY/MAC/clock/电源/XC/DTV 输入路径初始化**，以及
`dtv_driver` 的 `MTGVDECEX_HDMI`/`MTGVSS`/`MI_CAP` 栈。单靠 `utpa2k` 的
`Hal_HDMI_init` 或 HPD/EDID 寄存器写无法让真实 source 锁定/捕获。

## 4. 当前状态

- TV 当前 mainline #284；已恢复带盒子 Android 的 `0x2e7` 快照，
  HPD mode=0x7000，port0..2 HPD high；TV alive。
- Android full-cap su 保留。
- 已有 in-tree HPD/EDID sysfs 原型；
- **全功能 HDMI RX 尚未完成**：缺真实 source 的 DE lock、PHY/clock/XC、
  VSS/MI_CAP 视频捕获。

## 5. 下一步

1. 在 Android 带盒子状态下捕获 **HDMI PHY 窗口**（`0x1f6a...` 等）和
   HPD/clock/XC 相关寄存器，与 mainline 对照，找缺失的时钟/电源/PHY 初始化；
2. 继续分析 `dtv_driver`/`mik` 的 `MTGVDECEX_HDMI`、`MTGVSS`、`MI_CAP`
   依赖，评估是否能提取最小硬件捕获路径；
3. 用真实 HDMI3 盒子依次验证 DE-stable、timing、packet、VSS 帧缓冲。
