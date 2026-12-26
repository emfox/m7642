# 371 · CaptureOneFrame x2 指针内存 dump 不是 DIP 窗口结构

## 1. perf 指针

`MDrv_XC_DIP_CaptureOneFrame`（0x172a38）perf 样本：

```text
x0 = 0xffffffc043bc4e00  (instance)
x1 = 0                   (pipe)
x2 = 0xffffffc043bc4e80  (指针)
x3 = 0xffffff8001248100
x6 = 0xffffffc06ac00000
x7 = 0x180000000
```

同一次 Android boot 中，`xc_memread16` 读取 x2 起 64 个 qword：

- 偏移 0x0：`0x300000000`、若干 0、`0xffffff8009e16000`、
  `0xffffff80029818b0`、3、0xf3、3、`0x82ac622d6` 等；
- 偏移 0x80：首 qword ASCII 为 `__param`，后续为指针
  `0xffffffc043bc4f08` / `0xffffffc0428da600`；
- 偏移 0x100：首 qword ASCII 为 `.rodata`，后续有指针
  `0xffffff800295c6b0`、`0xffffffc056164c80` 等；
- 偏移 0x180：一段二进制/表数据，非窗口几何。

## 2. 判断

- x2 指向的不是 DIP 窗口/帧几何结构，而是疑似内核/模块对象或
  元数据（含 `__param`、`.rodata`、模块段指针）；
- 不能从该区域还原 DIP window/format 或捕获目标；
- 需要重新确认 `MDrv_XC_DIP_CaptureOneFrame` 的 x2 参数含义，
  或转而直接定位 DIP 寄存器中的 frame buffer 地址。

## 3. 已确认 DIP 参数

```text
SetBase0:    x1=0x26b3a000 (帧 PA), x2=0x26bb8900, x3=0
SetMux:      x1=7, x2=0x1c, x3=0
SetWinProperty: 480x270, x5=129600, x6=6
SetOutputCapture: x1=1 (enable), x2=0
CaptureOneFrame/HAL CpatureOneFrame2: pipe=0
```

## 4. 当前状态

- TV mainline #290，`de=1`；
- 重启后 cma_probe 未加载；
- 无 DIP 帧；
- 仍未还原完整 mainline DIP capture 寄存器序列。

## 5. 下一步

- 用 Android 内核模块 ioremap DIP RIU 窗口，读取并搜索包含
  `0x26b3a000` 或 480/270/129600 的寄存器，定位 DIP capture 目标；
- 或继续通过 perf 抓 `HAL_XC_DIP_SetWinProperty` 等函数全部参数，
  反推完整寄存器序列。
