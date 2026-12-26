# 313 · 路线1：DIP 物理 buffer 直接测试失败

## 1. 测试

在 Android + HDMI3 源、MI_CAP 未运行时，加载已有历史探针：

```text
/data/local/tmp/probe_dip22.so
```

其流程：

```text
dlopen(libutopia.so)
MsOS_Init/UtopiaInit
MApi_XC_DIP_QueryResource/GetResource/InitByDIP
MApi_XC_DIP_SetDIPRProperty(rp with 0x42300000/0x54C00000)
MApi_XC_DIP_SetWinProperty_Ex(... 0x42300000/0x54C00000 ...)
MApi_XC_DIP_SetOutputDataFmt(2,0)
MApi_XC_DIP_SetOutputCapture(1,0,0)
MApi_XC_DIP_Ena(1,0)
MApi_XC_DIP_CapOneFrameFast(0)
```

运行结果：

```text
[dip13] begin
query=1
get=1
init=1
setr=1
setwin=1
fmt=1
outcap=1
ena=1
RIU2 -243699712
wrote F8
capf=1
rel=1
[dip13] done
```

运行后读取 `0x42300000`（probeRW r32）：仍全为 0，没有帧写入。
`RIU2` 为负值，说明该探针通过 `/proc/self/maps` 推导的 RIU 映射地址也不适用
当前 MI 布局。

## 2. 结论

- `MApi_XC_DIP_*` 的查询、初始化、窗口、格式、输出捕获、Ena、trigger、
  release 返回均成功，但物理 buffer 0x42300000/0x54C00000 没有收到帧；
- 这与 MI_CAP 通过 **MMA/MPool** 管理帧 buffer、DIP 配置依赖 MI_DISP/MMA 的
  结论一致；
- **DIP 直接使用普通物理地址（绕过 IOMMU/MMA）目前不成立**；
- 历史 `probe_dip22` 的 `RIU2` 地址也不适合当前 libutopia/MI 布局，不能作为
  mainline 地址基础。

## 3. 下一步

1. 不再重复纯 DIP 物理 buffer 探测；
2. 聚焦 `MsOS_MMA/MPool` 的物理地址映射，或找 DIP 所需的最小 MMA/IOMMU；
3. 同时继续查 `MI_DISP/XC` 的 HDMI RX -> VOP 输入路由，这是 MI_CAP 屏幕捕获
   的前提；
4. 待这两条具备后，才可能形成 mainline 视频捕获驱动。

当前 TV 已恢复 mainline #290，`de=1`；mainline 视频捕获仍未实现。
