# 330 · SC mux 实际寄存器写点（mainwin/dipwin/dvi）

## 1. 基址确认

`utpa2k.ko` 中的 `_XC_RIU_BASE` 是模块 BSS 变量（符号 0x424ee0，
8 字节），运行时保存 XC/SC RIU 的虚拟基址 `0xffffff800a000000`
（见 note 290），对应物理基址 **0x1f000000**。

因此：

```text
_XC_RIU_BASE + off  ->  物理地址 0x1f000000 + off
```

## 2. Hal_SC_mux_set_dipwin_ip_mux

反汇编 `Hal_SC_mux_set_dipwin_ip_mux`（0x222f20，0x68）：

- `w1`（source/id）低 8 位保存；
- `w2`（destination）低 8 位保存；
- 读/写：

```text
base + 0x205000 + 3080 = base + 0x205c08
base + 0x201000 + 1892 = base + 0x201764
```

含义：

- `0x1f205c08`：字节低 nibble 保留，bits[7:4] 写入 source id；
- `0x1f201764`：字节 bits[3:2] 写入 destination（`w2<<2`）。

## 3. Hal_SC_mux_set_mainwin_ip_mux

反汇编 `Hal_SC_mux_set_mainwin_ip_mux`（0x222b40，0x194）：

- 先取 `UtopiaInstanceGetPrivate`/`UtopiaResourceGetPrivate`；
- `MDrv_XC_OPTEE_IsAnyPipe_Active` 为真时等待 resource private 状态
  （offset +0x5000 + 1222，即 +0x54c6），最多循环 0xc8 次；
- resource private +0x5000 + 0x442 是队列计数/项；
- 最终硬件写：

```text
base + 0x205000 + 0xc04 = base + 0x205c04  (source<<4 写入低/高 nibble)
base + 0x201000 + 1876 = base + 0x201754  (destination<<2 写入 bits[3:2])
```

- 对应物理地址：`0x1f205c04`、`0x1f201754`；
- resource private 中的队列写 (`+0x5446` 等) 是软件队列，不是直接寄存器。

## 4. Hal_SC_mux_set_dvi_mux

`Hal_SC_mux_set_dvi_mux`（0x222600，0x398）使用
`_XC_RIU_BASE` 的 `+0x2e7000`（以及 `+0x2e6000`、`+0x6c3000`）
子窗口做 16 位读改写，实际寄存器偏移为：

```text
0x2e7000 + 0x204 = 0x2e7204
0x2e7000 + 0x218 = 0x2e7218
0x2e7000 + 0x220 = 0x2e7220
0x2e7000 + 0x32c = 0x2e732c
0x2e7000 + 0x3a0 = 0x2e73a0
0x2e6000 + 0x608 = 0x2e6608
0x6c3000 + 0x808 = 0x6c3808
```

物理地址（基址 0x1f000000）：

```text
0x1f2e7204, 0x1f2e7218, 0x1f2e7220, 0x1f2e732c, 0x1f2e73a0,
0x1f2e6608, 0x1f6c3808
```

（此前把基址误读为 0x000，导致 0x1f000204 等错误地址；本节已修正。）
并伴有多处 `MsOS_DelayTask(1)` 和 `Hal_ADC_set_mux` 相关调用；
这是 DVI/HDMI 输入路径的实际时序/寄存器序列。

## 5. 其他 setter

| 函数 | 地址 | 说明 |
|---|---|---|
| `Hal_SC_mux_set_mainwin_ip_mux` | 0x222b40 | mainwin mux，写 0x205c04/0x201754 |
| `Hal_SC2_mux_set_mainwin_ip_mux` | 0x222f90 | SC2 mainwin mux，待逐字段 |
| `Hal_SC_set_subwin_ip_mux` | 0x222d70 | subwin mux，待逐字段 |
| `Hal_SC_mux_set_dipwin_ip_mux` | 0x222f20 | dipwin mux，写 0x205c08/0x201764 |
| `Hal_SC_mux_set_dvi_mux` | 0x222600 | DVI mux，写 0x204/218/220/32c/3a0/608/808 |
| `Hal_SC_mux_set_analog_mux` | 0x222b28 | analog mux |
| `Hal_ADC_set_mux` | 0x2a23c8 | ADC mux，调 Hal_ADC_port_mapping/LoadTable |

## 6. 下一步

1. 反汇编 `Hal_SC2_mux_set_mainwin_ip_mux` 与 `Hal_SC_set_subwin_ip_mux`，
   补全 SC2/subwin 寄存器偏移；
2. 结合 `Hal_SC_mux_dispatch` 的来源 ID 分支，确认 HDMI 输入对应
   source id 与 mainwin/dipwin 目标值；
3. 在 mainline 上用这些寄存器偏移与现有 `mstar-drm` SC 状态对比；
4. 继续 DIP/MI_CAP 捕获链。

当前 TV mainline #290，`de=1`；HDMI 函数尚未全部逆向，mainline 视频
捕获仍未实现。
