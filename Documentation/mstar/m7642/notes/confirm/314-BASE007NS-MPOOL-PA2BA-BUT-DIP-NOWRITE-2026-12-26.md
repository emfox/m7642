# 314 · MPool PA2BA 线性映射，但 DIP BA 目标仍无写入

## 1. MPool 地址转换

反汇编 `utpa2k`：

```text
HAL_MsOS_MPool_PA2BA:  x0 = PA + 0x20000000
HAL_MsOS_MPool_BA2PA:  x0 = BA - 0x20000000
```

即 MStar 的 PA→BA 是简单的固定偏移 `+0x20000000`，不是硬件页表转换。
但 `MsOS_MPool_IsPA2KSEG0/1Mapped` 仍会扫描 0xc8 个 MPool 映射表项；
`MsOS_MPool_Mapping`/`Mapping_v2` 负责建立映射。

## 2. DIP BA 目标实验

将历史 `probe_dip22.so` 的目标从 PA `0x42300000` 改成 BA
`0x62300000`（PA + 0x20000000），重新编译 `probe_dip_ba.so` 并在 Android +
HDMI3 的 root 环境运行：

```text
query=1 get=1 init=1 setr=1 setwin=1 fmt=1 outcap=1 ena=1 capf=1 rel=1
```

但运行后读取 PA `0x42300000`：

```text
1024 words, 0 diff, 0 nonzero
```

没有帧写入。`RIU2` 仍返回负值（该 probe 的 libutopia RIU 映射推导仍不适用
当前 MI 布局）。

## 3. 结论

- MPool 的 PA2BA 转换本身只是 `+0x20000000`；
- 但只把 DIP buffer 改成 BA 仍不能直接写入物理内存：
  - 还需要 MPool Mapping/MPool 表项注册；
  - 或需要 MI_DISP/XC 先连接/配置捕获路径；
- DIP 物理/BA buffer 的“直接绕过 MMA/MPool”目前仍不成立。

## 4. 下一步

- 不再重复无 MPool 注册的 DIP physical/BA 探测；
- 研究 `MsOS_MPool_Mapping`/`Mapping_v2` 和 `MsOS_MPool_Add_PA2VARange` 的表项
  结构，判断 mainline 是否能建立同样的映射；
- 研究 MI_DISP/XC 的 HDMI RX -> VOP 路由；
- 结合 MI_CAP/MI_DISP 的实际 active 状态，建立 mainline 的 DIP/MPool 最小路径。

当前 mainline #290，de=1；视频捕获仍未实现。
