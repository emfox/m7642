# 316 · MPool 映射表结构证据

## 1. PA/BA

```text
HAL_MsOS_MPool_PA2BA: PA + 0x20000000
HAL_MsOS_MPool_BA2PA: BA - 0x20000000
```

## 2. Mapping 表

`MsOS_MPool_Add_PA2VARange` (0xa740) 遍历最多 `0xc8` 个表项，每项
`0x48` 字节；有效表项会填入：

```text
+0x00  valid/type
+0x08  PA/VA
+0x10  ...
+0x18  ...
+0x20  size
+0x40  ...
```

`MsOS_MPool_IsPA2KSEG0Mapped/1Mapped` 也遍历这组 0xc8 项，检查有效位以及
地址范围，说明 MPool 维护的是软件地址映射表，而不是单一硬件寄存器。

`MsOS_MPool_Mapping` / `Mapping_v2` 是包装函数，内部调用
`MsOS_MPool_IsInitialized+0x310` 进行映射，参数包含映射类型（0/1/2）、地址、
大小等。

## 3. 当前结论

- DIP 的 BA 地址需要 MPool 映射表项；仅 `PA+0x20000000` 不足以让 DIP 写入
  物理 buffer；
- MI_CAP 的 MMA/MPool 路径包含：
  - MMA buffer 分配；
  - MPool PA/VA/BA 映射表；
  - MI_DISP/XC 显示输出路由；
  - DIP 捕获配置/触发。
- mainline 若要在不移植完整 MI_SYS/MI_DISP 的情况下使用 DIP，必须复现
  MPool 映射表（或提供等价的 BA/MMU 管理），并补齐显示输入路由。

当前 mainline #290，`de=1`；mainline 视频捕获仍未实现。
