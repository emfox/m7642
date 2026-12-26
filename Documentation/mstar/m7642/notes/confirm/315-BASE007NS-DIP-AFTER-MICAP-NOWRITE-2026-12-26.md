# 315 · MI_CAP 初始化后 DIP BA 探针仍无写入

## 1. 实验

在 Android + HDMI3 上：

1. 先运行 `micap_server --once`，成功抓帧并打开/关闭 MI_CAP：
   ```text
   Capture opened: cap=0x21000003 display=0x36000000
   Captured one 480x270 frame in 20 ms at physical 0x26b3a000
   Frame written to /data/local/tmp/pre.ppm
   ```
2. 立即运行 `probe_dip_ba.so`（目标 BA 0x62300000 / 0x74C00000，即
   PA+0x20000000）：
   ```text
   query=1 get=1 init=1 setr=1 setwin=1 fmt=1 outcap=1 ena=1 capf=1 rel=1
   ```
3. 读回 PA 0x42300000：全 0，无帧写入。
4. `RIU2` 仍返回负值（约 -294809600），历史 probe 的 `/proc/self/maps`
   `dev/miomap` 地址推导不适用于当前 Android/libutopia 布局。

## 2. 结论

- 先做一次 MI_CAP 初始化、让 MI_DISP 建立 HDMI3 显示路径后，DIP 直接用
  物理/BA buffer 仍不能写帧；
- `probe_dip22` 系列基于 `dev/miomap` 的 RIU 地址推导无效，不能作为
  current MI 布局的正确触发路径；
- DIP 必须走 **MI_DISP/XC + MPool/MI_SYS MMA** 路径，仅靠 DIP API 的
  Query/Init/SetWin/OutputCapture/CapOneFrameFast 不足以捕获。

## 3. 下一步

- 修正/放弃历史 probe 的 RIU 映射方式，改用实际 MI_DISP/MI_CAP 路径；
- 继续从 `MsOS_MPool_Mapping` / `MI_SYS_AllocateMmapLayout` / `MI_DISP/XC`
  提取合法映射与输入路由；
- 不再重复 MI_CAP 初始化后 direct-DIP physical 测试。

当前 TV 已恢复 mainline #290，`de=1`；mainline 视频捕获仍未实现。
