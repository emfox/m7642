# 329 · SC mux dispatch 输入路由（真正的 SC/VOP mux 入口）

## 1. MDrv_XC_mux_dispatch

`MDrv_XC_mux_dispatch`（utpa2k 0x175b5c，0x3c）只是转发：

```text
MDrv_XC_mux_dispatch(x0, w1, w2)
 -> Hal_SC_mux_dispatch(x0, w1, w2)
```

## 2. Hal_SC_mux_dispatch

`Hal_SC_mux_dispatch`（0x22323c，0x510）：

- 参数：w1 = source id（低 8 位为 w22），w2 = port/destination（低 8 位 w20）；
- 打印 `[SC] ...` 调试；
- 按 source id 分支：
  - `0x1..0x3` / `0xa..0xc`
  - `0x1e..0x2e`
  - `0x32..0x42`
  - `0x50..0x53`
  - `0x64/0x65`
  - `0x6e`
  - `0x78..0x7a`
- 按 destination `w20` 调用：

```text
Hal_ADC_set_mux
Hal_ADC_set_CVBSOMux
Hal_SC_mux_set_mainwin_ip_mux
Hal_SC2_mux_set_mainwin_ip_mux
Hal_SC_set_subwin_ip_mux
Hal_SC_mux_set_dipwin_ip_mux
Hal_SC_mux_set_dvi_mux
Hal_SC_mux_set_analog_mux
MHal_XC_SetDviMux
```

- 可见 destination 常量包括 1、2、3、7、8、0xa、0x14、0x15、0x64 等。

## 3. Setter 地址

```text
Hal_SC_mux_set_mainwin_ip_mux   0x222b40  size 0x194
Hal_SC_set_subwin_ip_mux        0x222d70  size 0x18c
Hal_SC_mux_set_dipwin_ip_mux    0x222f20  size 0x68
Hal_SC2_mux_set_mainwin_ip_mux  0x222f90  size 0x19c
Hal_SC_mux_set_dvi_mux          0x222600  size 0x398
Hal_SC_mux_set_analog_mux       0x222b28  size 0x18
Hal_ADC_set_mux                 0x2a23c8  size 0x84
```

## 4. Setter 内部特征

`Hal_SC_mux_set_mainwin_ip_mux`、`Hal_SC2_mux_set_mainwin_ip_mux`、
`Hal_SC_set_subwin_ip_mux`、`Hal_SC_mux_set_dvi_mux` 不是简单的
XC 寄存器写：

- 都通过 `UtopiaInstanceGetPrivate` + `MDrv_XC_Resource_Mapping` +
  `UtopiaResourceGetPrivate` 取资源私有数据；
- 调用 `MDrv_XC_OPTEE_IsAnyPipe_Active`；
- 使用 `MsOS_DelayTask` 等延时；
- 真正的 SC mux 写入可能在 resource private 结构或内联寄存器写中。

`Hal_ADC_set_mux` 调 `Hal_ADC_port_mapping`、`Hal_ADC_LoadTable`。

## 5. 相关输入函数

- `MDrv_XC_HDR_SetInputSource`（0x18f14c）调用：
  - `UtopiaInstanceGetPrivate`
  - `MDrv_XC_Resource_Mapping`
  - `UtopiaResourceGetPrivate`
  - 向 resource private `+1824` 写一个值
  - `MDrv_XC_SetInputSourceType`（在 kdrv_xc 中只是返回 1 的 stub）
- 因此 `MDrv_XC_SetInputSourceType` 不是实际硬件输入选择；
- `MApi_XC_EX_SetInputSource` 仍走 `UtopiaIoctl cmd=0x17`；
- 真正 SC 输入路径在 `Hal_SC_mux_dispatch`/`Hal_SC_*_mux_set_*` 这一层。

## 6. 下一步

1. 反汇编 setter 内部（`Hal_SC_mux_set_mainwin_ip_mux`、
   `Hal_SC_mux_set_dvi_mux`、`Hal_SC_mux_set_dipwin_ip_mux`）定位真实
   SC/XC 寄存器与资源私有结构偏移；
2. 匹配 HDMI 输入 source id 与 destination；
3. 与 mainline `mstar-drm`/SC 现有寄存器做对比；
4. 结合 DIP/MI_CAP 捕获链。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
