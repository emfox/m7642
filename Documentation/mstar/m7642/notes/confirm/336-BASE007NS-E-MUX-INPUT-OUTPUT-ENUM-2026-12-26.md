# 336 · E_MUX_INPUTPORT / OUTPUTPORT 枚举确认（HDMI3=0x53，DIP=DWIN=0x64）

## 1. 输入端口枚举

来自 `m7642/ref/mstar-mboot/MstarCore/bsp/k2/include/drvXC_IOPort.h`
（与 `drv_HDMI.h`/`mdrv_hdmi.c` 同源）：

```text
INPUT_PORT_NONE_PORT = 0
INPUT_PORT_ANALOG0..4 = 1..5
INPUT_PORT_YMUX_* = 30..
INPUT_PORT_CMUX_* = 50..
INPUT_PORT_DVI0 = 80  (0x50)
INPUT_PORT_DVI1 = 81  (0x51)
INPUT_PORT_DVI2 = 82  (0x52)
INPUT_PORT_DVI3 = 83  (0x53)
INPUT_PORT_MVOP  = 100 (0x64)
INPUT_PORT_MVOP2/3 = 101/102 (0x65/0x66)
```

因此：

- **HDMI3 输入端口 = 0x53**；
- `MDrv_XC_Mux_GetHDMIPort(source)` 的 **输入 source id** 可能是
  `0x1d..0x21` / `0x17..0x1b` 范围内的 source 类型，但它返回的
  **E_MUX_INPUTPORT** 是 `0x50..0x53`，不是 0x1d..0x21；
- 之前把 HDMI3 候选写成“source=0x20”需要区分：
  - `0x20` 是 **source id 候选**；
  - **port 是 0x53**。

## 2. 输出端口枚举

```text
OUTPUT_PORT_SCALER_MAIN_WINDOW = 1
OUTPUT_PORT_SCALER_SUB_WINDOW1 = 10 (0x0a)
OUTPUT_PORT_CVBS1 = 20 (0x14)
OUTPUT_PORT_CVBS2 = 21 (0x15)
OUTPUT_PORT_YPBPR1 = 40 (0x28)
OUTPUT_PORT_HDMI1 = 60 (0x3c)
OUTPUT_PORT_OFFLINE_DETECT = 80 (0x50)
OUTPUT_PORT_DWIN = 100 (0x64)
```

这与 `Hal_SC_mux_dispatch` 中的 destination 常量（1、10、20、21、
100 等）对应：

- **HDMI3 -> SCALER_MAIN_WINDOW**：输入 port=0x53，输出=1；
- **传入 DIP/DWIN 路径**：输出=`OUTPUT_PORT_DWIN=0x64`；
- `Hal_SC_mux_dispatch` 的 source/port 参数需按实际调用约定
  区分 input port（0x50..0x53）与 source id。

## 3. 对 SC mux 写点的意义

- `Hal_SC_mux_set_mainwin_ip_mux`（0x222b40）写
  `_XC_RIU_BASE+0x205c04` / `+0x201754`，其中 source/dest 字段
  具体取低位 nibble，可能只能容纳端口编号（0..3）而不是 0x50..0x53；
- `Hal_SC_mux_set_dipwin_ip_mux`（0x222f20）写
  `_XC_RIU_BASE+0x205c08` / `+0x201764`；
- 需要继续按 `Hal_SC_mux_dispatch` 的实际调用参数确认
  source=0x53 在 setter 内部的编码方式（可能是 `port index`=3
  而不是 0x53）。

## 4. 下一步

1. 反汇编 `Hal_SC_mux_dispatch` 的 `0x50..0x53` 分支，确认传给
   `Hal_SC_mux_set_mainwin_ip_mux` / `dipwin` 的 w1/w2 实际值；
2. 确认 `MDrv_XC_Mux_GetHDMIPort` 的 source id 0x20 是否对应
   `E_MUX_INPUTPORT` 0x53；
3. 用 mainline `devmem` 将 HDMI3 port 0x53/输出 1 写入 SC mux，
   并结合 DIP/DWIN=0x64 捕获验证；
4. 继续 DIP/MI_CAP 捕获链。

当前 TV mainline #290，`de=1`；HDMI 逆向未完成，mainline 视频捕获
仍未实现。
