# 396 · DIP SetWindow 的 DWIN 函数链分析

## 1. MDrv_XC_DIP_SetWindow

`MDrv_XC_DIP_SetWindow`（0x1720f0，0x718）调用：

```text
HAL_XC_DIP_2P_Width_Check
MDrv_XC_DWIN_set_prescaling_ratio     (0x514)
MDrv_XC_DWIN_set_fetch_number_limit   (0xc8)
MDrv_XC_DWIN_set_capture_window       (0x140)
MDrv_XC_DWIN_sw_db                    (0x74)
```

前三个主要更新 SC/DWIN 的软件窗口状态，最后 `sw_db` 才做 DB 更新。

## 2. 实际硬件更新链

```text
MDrv_XC_DWIN_sw_db (0x170aa8)
  -> Hal_SC_DWIN_sw_db (0x2015a0, size 0xddc)
```

`HAL_XC_DIP_SetWinProperty`（0x214288）本身大小为 **0x6fa0**，包含大量
条件 RMW/窗口位写。

之前测试只覆盖 DIP 端的 `SetOutputCapture`、`WriteReqNum`、
`SetWinProperty1`、`SWReset`、`CpatureOneFrame2` 和 `SetBase0`；
`DWIN` 窗口配置/DB 更新（含 `Hal_SC_DWIN_sw_db`）尚未按函数流执行，
这解释了 DIP 状态/中断仍为 0。

## 3. 当前状态

- TV mainline #296，`de=1`；
- driver CMA `0x9c100000`、SetBase0 已验证（c40/c44=8000/04e0,
  cc0/cc4=bf48/84e0）；
- `dip_capture` 执行成功但返回 0，无帧；
- fcie 未在当前 #296 启动自动加载。

## 4. 下一步

按反汇编继续移植 DWIN 函数链（`MDrv_XC_DWIN_set_capture_window`、
`set_prescaling_ratio`、`set_fetch_number_limit`、`sw_db` 以及
`Hal_SC_DWIN_sw_db`），再接入 `MDrv_XC_DIP_SetWindow`/`SetWinProperty`；
在此之前不把缺失归因于单个寄存器。
