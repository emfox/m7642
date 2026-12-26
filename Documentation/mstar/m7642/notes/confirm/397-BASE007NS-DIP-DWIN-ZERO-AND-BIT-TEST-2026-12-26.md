# 397 · DWIN 窗口寄存器为 0 与单控制位测试

## 1. active 快照里的 DWIN 寄存器

Android MI_CAP 后 active 与 idle 快照中以下 DWIN 窗口寄存器均为 0：

```text
0x1f2660980 = 0
0x1f2660990 = 0
0x1f26609a0 = 0
0x1f26609b0 = 0
0x1f26609c0 = 0
```

而 `Hal_SC_DWIN_sw_db`（0x2015a0）的 pipe0/DeviceOffset<=0x34 路径会写：

```text
0x2660980 |= 3
0x2660990 = ...
0x2660... = ...
```

这说明这些字段在捕获后被清掉，之前的 active 对齐（只写非零差异）没有
覆盖 SetWindow/DWIN 的函数级窗口状态。

## 2. 单控制位测试

在现有 SC/时钟配置后，按 sw_db 第一条写 `0x2660980 |= 3`，然后调用
驱动 `dip_capture`：

```text
SAVED=0x0000
dip_capture -> 0 0
de=1
```

恢复后 `de2=1`；仍无状态/帧。单个 `0x2660980` 位不足以启动 DIP。

## 3. 结论

必须按函数流实现：

```text
MDrv_XC_DIP_SetWindow
  -> DWIN set_prescaling_ratio / set_fetch_number_limit /
     set_capture_window / sw_db
  -> Hal_SC_DWIN_sw_db (0xddc)
```

而不是只补 active 快照或一个控制位。

## 4. 当前状态

- TV mainline #296，`de=1`；
- driver CMA 0x9c100000、SetBase0 已验证；
- `dip_capture` 返回 0，CMA 无帧；
- fcie 未在当前 #296 启动自动加载。
