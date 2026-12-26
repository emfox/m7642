# 405 · 4K DWIN + 0x11f 时钟组合测试

## 1. 测试目的

补齐此前未组合的 Android 捕获时条件：

```text
DWIN 4K 状态（0x266988=0x0f00, 0x266990=0x0870）
+ DIP 时钟使能 0x1f201764=0x11f
```

## 2. 构建与安装

内核提交：

```text
bb5b5692077e misc: mstar_hdmi_rx: restore 4K DWIN state for clock-enable test
```

镜像：

```text
md5 c2fee62d86855e2c0ced700f4ceca587
kernel #302 SMP PREEMPT Sat Dec 26 16:35:21 CST 2026
kernel git bb5b5692077e clean
```

按标准 fcie → wait `/dev/mmcblk0p26` → mount/bind `/boot` → preflight →
`boot-file.sh` 安装。

## 3. 实测

```text
dip_capture: 0 0
c40=0x8000 c44=0x04e0
cc0=0xbf48 cc4=0x84e0
266980=0x0003 266984=0x0001 266988=0x0f00
26698c=0x0001 266990=0x0870
CMA 0x9c100000 first 8 words = 0
de=1
```

恢复后 `de2=1`。

## 4. 组合结果汇总

```text
DWIN 4K + clock 11c : 无帧
DWIN 1080p + clock 11c : 无帧
DWIN 1080p + clock 11f : 无帧
DWIN 4K + clock 11f : 无帧
```

因此 DWIN 源分辨率与 clock bit0/1 均不是充分条件。

当前 TV mainline #302，`de=1`；goal active（revision 11）。
缺口仍是 `HAL_XC_DIP_SetWinProperty`/`HAL_XC_DIP_Init` 和 VOP/SC 显示输入路径。
