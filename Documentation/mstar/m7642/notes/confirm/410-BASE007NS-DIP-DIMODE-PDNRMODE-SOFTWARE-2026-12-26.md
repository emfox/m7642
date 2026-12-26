# 410 · HAL_XC_DIP_SetDIMode / SetPDNRMode 与 Init 链性质

## 1. SetDIMode / SetPDNRMode

```text
HAL_XC_DIP_SetDIMode   0x210530 size 0x468
HAL_XC_DIP_SetPDNRMode 0x2109d0 size 0x4a8
```

反汇编中它们的读写对象是 `x0`（来自 `UtopiaResourceGetPrivate` 的软件状态），
不是 `_XC_RIU_BASE` 硬件：

```text
+32 / +128 / +260 / +1584 的状态位
标志字节 +855 / +856
```

例如：

```text
ldrh w1,[x0,#32]; and ...; strh ...
ldrh w1,[x0,#128]; ...
ldrh w2,[x0,#260]; ...
ldrh w2,[x0,#1584]; ...
strb ..., [x19,#855] / [x19,#856]
```

它们设置的是 DIP 的 DI/PDNR 模式软件状态，不直接写 RIU 硬件，
因此移植这两个函数不会启动 DIP 引擎。

## 2. MDrv_XC_DIP_Init 的完整链

```text
MDrv_XC_DWIN_DisableInputSource   (软件/信号量)
MDrv_XC_DWIN_init_swdb            (调用 MDrv_XC_DWIN_sw_db)
MDrv_XC_DWIN_Disable_IPM_ReadWriteRequest (软件/信号量)
MDrv_XC_DWIN_EnableIPAutoCoast    (软件/信号量)
HAL_XC_DIP_Init                   (SetOutputCapture/SetDIMode/SetPDNRMode)
```

其中 `HAL_XC_DIP_Init` 的直接硬件部分主要是 SetOutputCapture
（当前驱动已实现）；DIMode/PDNR 是软件状态。

## 3. 当前结论

- `HAL_XC_DIP_Enable` 仅用于 pipe2/3；
- `HAL_XC_DIP_SetDIMode/PDNRMode` 仅软件状态；
- `HAL_XC_DIP_Init` 的硬件输出捕获段当前驱动已有；
- mainline 仍缺 DIP 引擎运行所需的 **VOP/SC 显示输入路径**。

当前 TV mainline #304，`de=1`；无 DIP status/帧；goal active（revision 11）。
