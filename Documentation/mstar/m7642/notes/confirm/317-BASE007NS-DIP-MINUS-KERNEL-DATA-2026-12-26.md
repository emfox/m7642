# 317 · DIP PA-0x20000000 探针：命中内核数据而非帧

## 1. 测试

为排除 PA2BA 方向问题，编译 `probe_dip_minus`，将目标从 PA 0x42300000 改为
PA-0x20000000，即 0x22300000（另一个目标 0x54C00000→0x34C00000），在
Android + HDMI3 上运行：

```text
query=1 get=1 init=1 setr=1 setwin=1 fmt=1 outcap=1 ena=1 capf=1 rel=1
```

随后读取 0x22300000：

```text
736/1024 words nonzero
first values: 0x20ff420, 0xffffffc0, 0x4c8c1420, 0xffffffc0, ...
```

## 2. 基线对比

Android 重启后、运行 probe 之前读取同一地址，得到：

```text
736/1024 words nonzero
first values: 0x20ff420, 0xffffffc0, 0x4c8c1420, ...
```

非零数量完全相同；这些是内核/Android 内存中的指针数据（含 0xffffffc0 等
内核地址），不是 DIP 写入的 RGB 帧。probe 前后非零数量不变。

## 3. 结论

- PA-0x20000000 指向的是 Android 内核数据区，不是安全的 DIP 目标；
- DIP 没有在该地址写入帧；
- 目前三种目标形式（PA、PA+0x20000000、PA-0x20000000）均未观察到帧：
  - PA 0x42300000 → 全 0；
  - BA 0x62300000 → 全 0；
  - 0x22300000 → 原本就是内核数据；
- 纯 DIP API + 物理/BA buffer 仍不足以捕获，必须依赖 MPool 映射表/
  MI_DISP/XC 路径。

## 4. 下一步

停止盲试 DIP 物理目标；继续沿：
- MPool 映射表项注册；
- MI_DISP/XC 的 HDMI RX -> VOP 路由；
- `MI_CAP`/`MI_SYS` MMA 分配与实际 active 状态；
三条线找真正的帧地址/捕获路径。

当前 mainline #290，de=1；视频捕获仍未实现。
