# 400 · DWIN 全局状态实测与 Unicorn 仿真环境

## 1. 正确读取 DWIN 状态

DWIN 全局状态指针由代码 literal `utpa2k+0x1728c8` 给出，reloc 为
`.bss+0x4234b8`；之前用“模块基址+0x4234b8”读取到的是错误区域。

Android 一次 MI_CAP 后读到的 20 字节 pipe0 DWIN 状态：

```text
qwords:
0x087000000f000000
0x8002000180020001
0x0000000001e00200
0x0000000000000000

20 bytes:
00 00 00 0f 00 00 70 08 01 00 02 80 01 00 02 80 00 02 e0 01

fields:
+0x00 = 0x0000
+0x02 = 0x0f00 (3840)
+0x04 = 0x0000
+0x06 = 0x0870 (2160)
+0x08 = 0x0001
+0x0a = 0x8002
+0x0c = 0x0001
+0x0e = 0x8002
+0x10 = 0x0200 (512)
+0x12 = 0x01e0 (480)
```

## 2. 仿真工具

在 workspace 建独立 venv：

```text
/home/emfox/coding/m7642-build/analysis/emuvenv
unicorn 2.1.4
capstone 5.0.7
```

目的：`Hal_SC_DWIN_sw_db`（0x2015a0，0xddc）无子函数调用，只有
`_mcount`；可直接加载该函数机器码，设置 x19 状态、x20 DWIN 状态、
`_XC_RIU_BASE`/`_XC_Device_Offset`/`g_bSWDSGenScenario`，在 Unicorn 中
执行并记录它对 RIU 地址的写序列。

## 3. 当前状态

- TV mainline #296，`de=1`；
- `dip_capture` 返回 0、无帧；
- driver CMA/SetBase0 已验证；
- goal active（revision 11），当前按选项 1 移植 SC/DWIN/VOP 显示输入栈。
