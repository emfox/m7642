# 399 · 选项 1：DWIN 窗口状态链（set_capture_window）

用户批准（选项 1）完整逆向移植 SC/DWIN/VOP 显示输入栈。goal 已从
blocked 恢复 active（revision 11）。

## 1. MDrv_XC_DWIN_set_capture_window 实际流程

`MDrv_XC_DWIN_set_capture_window`（0x1711b0，0x140）：

```text
x0 = Utopia instance
w1 = pipe
```

流程：

```text
UtopiaInstanceGetPrivate(instance)
UtopiaResourceGetPrivate(instance, ...)
state = resource_private + pipe*0xae
if state[+16] != 0:
    height = state[+10] >> 1
    width  = state[+14] >> 1
else:
    height = state[+10]
    width  = state[+14]

dwin_state = literal_1712f8 + pipe*0x14
dwin_state[+0] = state[+8]   (u16)
dwin_state[+2] = state[+12]  (u16)
dwin_state[+4] = height      (u16)
dwin_state[+6] = width       (u16)
```

这个函数**不写硬件**；它只从 DIP resource window state 更新 DWIN 软件
capture window，硬件刷新由后面的

```text
MDrv_XC_DWIN_sw_db -> Hal_SC_DWIN_sw_db (0xddc)
```

完成。

## 2. 依赖窗口状态

`MDrv_XC_DIP_SetWindow` 会先：

- 从 `DIP_WINDOW` 结构读取 `[+48]`、`[+49]`、`[+51]`；
- 写入 `UtopiaResourceGetPrivate` 的窗口资源状态；
- 调 `HAL_XC_DIP_2P_Width_Check`；
- 调 DWIN 的 set_prescaling_ratio / set_fetch_number_limit /
  set_capture_window / sw_db。

因此必须完整移植：

```text
DIP_WINDOW / UtopiaResourceGetPrivate 窗口状态
DWIN 全局软件窗口状态
MDrv_XC_DWIN_set_capture_window
MDrv_XC_DWIN_set_prescaling_ratio
MDrv_XC_DWIN_set_fetch_number_limit
MDrv_XC_DWIN_sw_db
Hal_SC_DWIN_sw_db
```

## 3. 当前状态

- TV mainline #296，`de=1`；
- driver CMA 0x9c100000、SetBase0 已验证；
- `dip_capture` 返回 0、无帧；
- fcie 未在当前启动自动加载；
- goal active（revision 11），当前工作是选项 1 的 SC/DWIN/VOP 移植。
