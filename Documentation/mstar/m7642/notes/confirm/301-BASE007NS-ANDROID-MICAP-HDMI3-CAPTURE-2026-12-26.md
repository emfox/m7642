# 301 · 建议逐条核实：Android MI_CAP 可捕获 HDMI3；mainline 仍无 VSS/MI_CAP

## 1. Android VSS/libmtal 路线

TV Android 信息：

```text
ro.product.model       tcl_m7642
ro.build.version.release 9
ro.product.cpu.abilist armeabi-v7a
/vendor/lib/libmtal.so 834924 B, md5 c9e170e54a4fba83af5a77fe29cc1b4c
sha256 6db5dbc4ab78810eda06b9dd57a06adddab060fba1e1e1dc3cbdf7da45114589
```

符号存在：

```text
MTAL_Init
MTVSS_Init
MTVSS_CaptureOne
MTVSS_DisconnectEx
MTVSS_CaptureAndShowToOSD
MTVSS_ConnectAll/DisconnectAll
MTVSS_GetFrameBuffer...
```

使用 UAL v2.6.0 full release APK 中的预编译
`lib/armeabi-v7a/libmstar_vss_server.so`（7,408 B，NDK r28c）直接以
root 运行：

```text
LD_LIBRARY_PATH=/vendor/lib:/system/lib \
  /data/local/tmp/mstar_vss_server 0 0 1920 1080 320 180 5
```

结果：Android 重启（uptime 归 0），`vss.rgb/vss.err` 均未生成。因此
**MTVSS 直接 server 在 M7642 上不能直接使用**（可能为 MT5889/MTL 版本 ABI 或
初始化方式不同），VSS 路线暂不采用。

## 2. Android MI_CAP 路线（成功）

确认本机存在：

```text
/vendor/lib/libmi3.so 765468 B
MI_SYS_Init
MI_CAP_Init/Open/CaptureOne/ProcessBufDone/ConnectInput
MI_DISP_Init/GetHandle
MI_OS_Pa2NonCachedVa
```

使用 UAL APK 中 `lib/armeabi-v7a/libmtk_micap_capture_server.so`
（来源：`app/src/main/jni/micap_capture_server.c`）以单帧模式运行：

```text
LD_LIBRARY_PATH=/vendor/lib:/system/lib \
  /data/local/tmp/micap_server --once /data/local/tmp/frame.ppm \
  480 270 480 270 1 0
```

结果：

```text
run_rc=0
Capture opened: cap=0x21000003 display=0x36000000
Captured one 480x270 frame in 29 ms at physical 0x26b3a000
Converted to 480x270 in 6 ms
Frame written to /data/local/tmp/frame.ppm
```

PPM 388815 字节；画面是 Android 主画面（截图
`logs/micap-frame-1.png`）。**Android MI_CAP 路径在 M7642 上工作**。

## 3. HDMI3 输入选择与捕获

`input keyevent 185`（Android HDMI3 keycode）没有切换信号源。

通过 Mi Home IR 遥控器按键：

```text
INPUT
NAVIGATE_DOWN ×3
OK
```

（电视遥控器没有独立 HDMI3 键，只有 INPUT 信号源键；键表 58 项已核实。）
选择后 MI_CAP 抓到电视盒子画面（DJA影视节目及“遥控器对码”叠层，
`logs/micap-hdmi3-confirm.png`）；重复一次结果相同。`BACK` 后抓帧回到
Android 桌面（`logs/micap-hdmi3-clean.png`）。

因此：

- **Android 侧 MI_CAP 可以捕获 HDMI3 外接电视盒子画面**；
- MI_CAP 抓取的是当前显示输出，需要先切换 TV 输入源；
- MI_CAP 路线依赖 stock Android + `/vendor/lib/libmi3.so` + vendor kernel，
  **仍不是 mainline 实现**。

## 4. 其他建议的核实

- **MST3367**：上游 patch 已确认是 I2C 外置 HDMI 接收/Component ADC 的
  V4L2 subdevice，不是 M7642 集成 HDMI RX，也不提供帧 DMA 捕获；不适用。
- **TM9700 源代码**：网页是 16.12M、2 积分的付费下载，只看到文件树
  (`monitor_ap/DRIVER/9700/mdrv_hdmiRx.c` 等)，未取得代码；从其目录看是
  monitor/固件源码，不含 VSS/MI_CAP，也不是 Linux mainline。可作为 HDMI RX
  状态机参考，但不能直接使用。
- **Rockchip / Synopsys HDMIRX**：开源 V4L2/HDMI RX 架构参考，但寄存器/硬件
  不兼容 M7642，不能直接移植。

## 5. 当前结论

- **Android 侧已有可行的 HDMI3 抓帧方案：MI_CAP**
  （`libmi3.so` + UAL `micap_capture_server`）；VSS/`libmtal` 直接 server 不行；
- **mainline 仍没有 HDMI 视频捕获实现**；`MI_CAP` 的 kernel 侧（mik/MI）和
  `libmi3` 闭源且是 4.9 ABI，不能直接用于 7.4；仍需要 vendor 源码/接口文档；
- 当前 TV 已恢复 mainline #290，`en=0x800f`，`de_stable=1`，HDMI3 盒子仍连接。

## 6. 产物

```text
logs/ual-v2.6.0.apk
logs/libmtal-m7642.so
logs/ual-apk/lib/armeabi-v7a/libmstar_vss_server.so
logs/ual-apk/lib/armeabi-v7a/libmtk_micap_capture_server.so
logs/micap-frame-1.png       （Android home）
logs/micap-hdmi3-confirm.png （HDMI3 box）
logs/micap-hdmi3-clean.png   （BACK 后 Android home）
```
