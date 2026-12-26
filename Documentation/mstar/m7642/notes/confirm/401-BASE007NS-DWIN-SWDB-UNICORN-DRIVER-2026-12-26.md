# 401 · Unicorn 执行 DWIN sw_db 并接入驱动

## 1. Unicorn 仿真结果

用 workspace venv 的 Unicorn 2.1.4 + Capstone 5.0.7 执行
`Hal_SC_DWIN_sw_db`（0x2015a0，0xddc），输入：

- x19 状态 `.bss+0x424b68`，[808]/[809]/[810]=0；
- x20 DWIN 20 字节状态：
  `0000000f0000700801000280010002800002e001`；
- `_XC_Device_Offset=0`、`g_bSWDSGenScenario=0`、`_XC_RIU_BASE=0x60000000`；
- 跳过 `_mcount`。

记录到的 RIU 写序列：

```text
0x266810=1
0x266814=0x8002
0x266820=1
0x266824=0x8002
0x266980=3 (RMW)
0x266984=1
0x266988=0xf00
0x26698c=1
0x266990=0x870
```

## 2. 驱动改动

内核提交：

```text
e0b40e6a9f08 misc: mstar_hdmi_rx: port DWIN sw_db window sequence
```

`dip_capture` 中顺序改为：

```text
SetOutputCapture → EnableIntr → DWIN sw_db(9 writes) →
SetBase0 → SetMiuSel → WriteReqNum → SetWinProperty1 →
ClearIntr → EnableIntr → SWReset → CpatureOneFrame2 → 轮询
```

镜像：

```text
out/m7642-base007ns.img md5 cf731e03daa2d6de4ee71568dfd50cb1
kernel #298 SMP PREEMPT Sat Dec 26 16:26:19 CST 2026
kernel git e0b40e6a9f08 clean
```

## 3. 安装与实测

按 RULES 标准流程：p26 `/boot` bind、fcie、preflight PASS、`boot-file.sh`
安装（注意 fcie 探测异步，必须等 `/dev/mmcblk0p26` 出现后再 mount/bind）。
启动 #298，`de=1`、`dma pa=0x9c100000`。

驱动 `dip_capture` 结果：

```text
dip_capture: 0 0
c40=0x8000 c44=0x04e0
cc0=0xbf48 cc4=0x84e0
266980=0x0003 266984=0x0001 266988=0x0f00
26698c=0x0001 266990=0x0870
CMA 0x9c100000 first 8 words = 0
de=1
```

寄存器已恢复，`de2=1`。没有 DIP status/帧。

## 4. 当前状态

- TV mainline #298，`de=1`；
- DWIN sw_db 9 写已作为驱动函数流执行，DIP 基址/DWIN 寄存器写入正确；
- CMA 仍无帧，`GetIntrStatus` 仍为 0；
- 仍需 `HAL_XC_DIP_SetWinProperty`（0x6fa0）、`HAL_XC_DIP_Init`
  以及完整 DWIN 上游 set_* 窗口状态函数；
- goal active（revision 11）。
