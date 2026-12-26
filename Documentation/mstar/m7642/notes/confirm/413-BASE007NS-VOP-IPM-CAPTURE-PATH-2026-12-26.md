# 413 · VOP/IPM 捕获路径函数

## 1. 新增发现的 VOP 捕获 API

Android `utpa2k` 中存在：

```text
MApi_XC_Rerout_for_Capture_VOP_Data  0x1ade78 size 0x320
MApi_XC_ReadVOPData                  0x17680c size 0xb4
MApi_XC_OP2VOPDESel_U2               0x1cc0b0 size 0xd8
MApi_XC_SetVOPNBL_U2                 0x1b2790 size 0x5c
```

调用关系：

```text
MApi_XC_ReadVOPData
  -> MApi_XC_Rerout_for_Capture_VOP_Data
       -> Hal_SC_set_freezeimg
       -> MApi_XC_Get_Current_Setting
       -> Hal_SC_get_framebuf_Info
       -> MApi_XC_Set_New_Setting
       -> HAL_SC_set_IPM_capture_start
```

`MApi_XC_Rerout_for_Capture_VOP_Data` 是 VOP 数据重路由/IPM 捕获路径，
不同于当前已实现的 XC_DIP 单帧捕获路径。

## 2. HAL_SC_set_IPM_capture_start

`HAL_SC_set_IPM_capture_start`（0x2b4358，0xec）通过
`UtopiaInstanceGetPrivate` 取资源私有指针，并写：

```text
[x1, #1032] 的 bit15 mask 状态
```

即它依赖 vendor 的 SC 私有资源和字段，不是一个可直接写的单寄存器位。

## 3. 当前状态

- TV mainline #304，`de=1`；
- DIP status/帧仍为 0；
- 现有 DIP 路径缺 VOP/SC 显示输入；
- 另一条 VOP/IPM 捕获路径同样依赖 vendor VOP/SC 私有上下文和
  `HAL_SC_set_IPM_capture_start`，不能只靠单个 RIU 寄存器启用。

goal active（revision 11）。
