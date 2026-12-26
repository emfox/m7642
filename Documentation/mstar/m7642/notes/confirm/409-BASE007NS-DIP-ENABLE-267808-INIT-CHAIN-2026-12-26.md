# 409 · HAL_XC_DIP_Enable / 0x267808 与 DIP Init 启动链

## 1. HAL_XC_DIP_Enable

`HAL_XC_DIP_Enable`（0x210158，0x14c）：

- 参数 w1 非 0 直接返回；w1=0 且 `g_bSWDSGenScenario==0` 才执行；
- 根据 `_XC_Device_Offset` 字段写：
  - `0x266c08 |= 0x400`（或 SC alias）
  - `0x267608` 或 `0x267808 |= 0x400`
  - 另一次 `0x267808 |= 0x400` 或 SC alias
- 只在 `MDrv_XC_DIP_ConfigPipe_U2`（0x174760）被调用：
  - pipe2: `w1=0`，实际执行 Enable；
  - pipe3: `w1=1`，直接返回。

因此 **0x267808/7608 的 bit0x400 不是 pipe0 使能**。

## 2. 0x267808 对照

mainline 测试前：

```text
0x1f267808 = 0x0400
0x1f267608 = 0x0400
0x1f266c08 = 0x0400
```

置位后运行驱动 `dip_capture`，读回：

```text
0x1f267808 = 0x0090
0x1f267608 = 0x0090
0x1f266c08 = 0x0090
```

仍无 DIP status/帧。该位不是 pipe0 启动条件。

## 3. 未移植的 Init 启动链

`MDrv_XC_DIP_Init`（0x171c80）完整顺序：

```text
MDrv_XC_DWIN_DisableInputSource
MDrv_XC_DWIN_init_swdb
MDrv_XC_DWIN_Disable_IPM_ReadWriteRequest
MDrv_XC_DWIN_EnableIPAutoCoast
HAL_XC_DIP_Init
```

其中 `HAL_XC_DIP_Init`（0x210eb0，0x26d4）调用
`HAL_XC_DIP_SetOutputCapture`、`HAL_XC_DIP_SetDIMode`、
`HAL_XC_DIP_SetPDNRMode`。当前 mainline 驱动只实现了
`SetOutputCapture`/DWIN `sw_db`/SetBase0/SetWinProperty1/Capture 段，
**没有执行上述 Init 链**。

## 4. 当前状态

TV mainline #304，`de=1`；仍无 DIP status/帧。
下一步应移植 `MDrv_XC_DIP_Init` 的 DWIN 启动函数和 `HAL_XC_DIP_Init`
的 DIP 模式/PDNR/输入初始化，或继续 VOP/SC 显示输入路径。

goal active（revision 11）。
