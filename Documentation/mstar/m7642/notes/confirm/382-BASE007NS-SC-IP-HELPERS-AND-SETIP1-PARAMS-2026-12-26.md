# 382 · SC IP helper 写点与 SetIP1 HDMI 分支未决参数

## 1. MDrv_XC_SetIP1SignalSource HDMI 组

source 0x17..0x1b 分支（190070）：

```text
MDrv_XC_GetHdmiSyncMode
  if sync_mode != 0: w25=1, w27=4
  if sync_mode == 0: w25=7, w27=7
MDrv_XC_Mux_GetHDMIPort
MDrv_HDMI_GetSourceVersion
Hal_SC_ip_set_DE_Mode_Glitch
Hal_SC_ip_set_input_sync_reference_edge
Hal_SC_ip_set_de_only_mode
Hal_SC_ip_set_post_glitch_removal
公共块:
  Hal_SC_ip_set_input_source(instance,
    w1=w27, w2=w26, w3=w25, w4=w24, w5=index)
```

该分支中：

```text
w24, w26 未在 190070 路径中显式初始化
```

因此仅凭这段反汇编无法确定 `Hal_SC_ip_set_input_source` 的全部 5 个参数，
此前假设 w24=w26=0 得到的 0x104/0x707 只是候选。

其他分支：

```text
source 0x10..0x13 -> 18ff48: ADC_SwitchSource + SC IP 设置，不直接写 ip_set_input_source
source 0x1d..0x21 -> 1901fc: Hal_SC_ip_set_input_source(w1=5,...,w5=index) => 0x5
source 0x28       -> 190140: Hal_SC_ip_set_input_source(w1=3,...,w5=index) => 0x3
source 0x29/0x2a/0 -> 18fe44
source 0x2b       -> 18fda4: Hal_SC_ip_set_input_source(w1=3,...)
```

## 2. SC IP helper 的写点

反汇编显示这些 helper 都不是单寄存器写：

- `Hal_SC_ip_set_input_sync_reference_edge`（0x2ac7a0，0x238）：
  - 读写 `0x130xxx` 窗口（按 DeviceOffset/FSS/pipe 索引）；
  - 对 16 位位域做 `& ~0x18` / 设置 `w19`、以及 `0x260000 + 0x60c` 等窗口；
- `Hal_SC_ip_set_de_only_mode`（0x2acc38，0x7ac）：
  - 多路分支，读写 `0x201xxx`、`0x260xxx`、`0x130xxx` 窗口；
  - 使用 `0x80/0x4/0x2` 等位和 pipe/FSS 状态；
- `Hal_SC_ip_set_DE_Mode_Glitch`（0x2ad650，0x200）：
  - 读写 `0x130xxx` 窗口并做 `& 0xff00` / 低字节设置；
  - 以及 `0x260000+0x69c` 窗口；
- `Hal_SC_ip_set_post_glitch_removal`（0x2ae4c8，0x238）：
  - 通过 `w23<<7`/`w19<<4` 构造位域，写 `0x130xxx` 和
    `0x260000+0x698` 等窗口；
- `Hal_SC_ip_set_handshaking_md`（0x2b5128，0x18）很小，可能仅软件状态。

这些 helper 的寄存器值依赖参数 w1/w2/w3（DE/sync/glitch 模式）、pipe
index、DeviceOffset、FSS 使能，以及全局 SC 状态。

## 3. 当前判断

- `0x1f260608` 的 0x470/0x5/0x104/0x707 候选实测均不能启动 DIP 或出帧；
- SC 输入路径不是写一个寄存器就完成，而是 `SetIP1SignalSource` +
  多个 SC IP helper + `MApi_XC_SetInputSource_U2` 的整条状态机；
- `0x17..0x1b` HDMI 分支的 w24/w26 参数来源尚未确认，静态假设不可靠；
- 另一方面，DIP 捕获本身还需要 pipe/clock/stream 初始化；仅把输入源切到
  HDMI3 也不会自动让 DIP 运行。

## 4. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- HDMI RX `DE-stable=1`。
