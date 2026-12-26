# 398 · MDrv_XC_DIP_SetWindow 参数与资源依赖

## 1. 函数参数

`MDrv_XC_DIP_SetWindow`（0x1720f0）：

```text
x0 = Utopia instance
x1 = DIP_WINDOW 结构指针
w3 = pipe（w22=w3，w20=w3）
```

入口读取窗口结构：

```text
[x1+48]   u8
[x1+49]   u16
[x1+51]   u16
```

在 `UtopiaResourceGetPrivate()` 返回的窗口资源上写软件状态，然后：

```text
HAL_XC_DIP_2P_Width_Check(instance, window, pipe)
MDrv_XC_DWIN_set_prescaling_ratio(instance, ..., pipe)
MDrv_XC_DWIN_set_fetch_number_limit(instance, [x29+112]+pipe*174, pipe)
MDrv_XC_DWIN_set_capture_window(instance, pipe)
MDrv_XC_DWIN_sw_db(instance, sw_state+pipe*20, pipe)
```

`MDrv_XC_DWIN_sw_db` 再调用：

```text
Hal_SC_DWIN_sw_db (0x2015a0, 0xddc bytes)
```

## 2. mainline 依赖缺口

mainline 树中没有：

```text
Hal_SC_DWIN_sw_db / MDrv_XC_DWIN_* / DWIN 窗口状态
UtopiaResourceGetPrivate / DIP_WINDOW 资源结构
VOP/SC 显示输入驱动
```

`Hal_SC_DWIN_sw_db` 的 pipe0/DeviceOffset<=0x34 路径会直接写：

```text
0x2660980 |= 3
0x2660990 = ...
...
```

这些寄存器在 Android active 快照为 0（捕获后清），因此不能用 active
快照补齐；必须执行完整的 SetWindow/DWIN 函数流。

## 3. 当前状态

- TV mainline #296，`de=1`；
- driver CMA `0x9c100000`、SetBase0 已验证；
- `dip_capture` 返回 0，无帧；
- fcie 未在当前 #296 启动自动加载；
- goal active（revision 9）。

## 4. 下一步

按反汇编继续实现 DWIN 窗口链：

```text
MDrv_XC_DWIN_set_prescaling_ratio
MDrv_XC_DWIN_set_fetch_number_limit
MDrv_XC_DWIN_set_capture_window
MDrv_XC_DWIN_sw_db -> Hal_SC_DWIN_sw_db
```

并将 `MDrv_XC_DIP_SetWindow` 接入 `dip_capture` 函数流。
