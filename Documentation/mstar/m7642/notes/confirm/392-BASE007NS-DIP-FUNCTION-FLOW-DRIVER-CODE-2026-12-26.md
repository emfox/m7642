# 392 · mainline 驱动中的 pipe0 DIP 函数流层（编译验证）

## 1. 代码改动

`drivers/misc/mstar_hdmi_rx.c` 增加 DIP pipe0 函数流层，按反汇编实现：

```text
mstar_dip_get_intr_status()
mstar_dip_enable_intr(mask, enable)
mstar_dip_clear_intr(mask)
mstar_dip_set_output_capture(outcap, enable)
mstar_dip_swreset()
mstar_dip_set_miu_sel()
mstar_dip_write_reqnum_480_0()
mstar_dip_set_winproperty1_480()
mstar_dip_capture2_pipe0()
mstar_dip_capture_one_frame()
```

寄存器均使用厂商的 16-bit RIU 访问/RMW：

- `SetOutputCapture`：`0x261f5c |= 0x800`；outcap=0 时
  `0x2669fc = (old & 0x3fff) | 0x8000`；
- `EnableIntr`：读 `0x266c20`，按 mask 置/清后低字节写回；
- `ClearIntr`：`0x266c24` 低字节写 mask；
- `SetMiuSel`：`0x26fe44 |= 0x800`，清 `0x266c08 bit0x2000`、
  `0x266c1c bit0x8000`；
- `WriteReqNum(480,0)`：`0x2660df8=0x0e`、`0x2660dbc=0x3c`；
- `SetWinProperty1`：`0x2660d80=0x1e0`、`0x2660d84=0`；
- `SWReset`：置 bit0 后立即清 bit0，无延时；
- `Cpature2`：按真实 pipe0 分支写
  `0x2669f0/0x266c08/0x266c0c/0x266ca4`；
- `CaptureOneFrame`：100 次轮询 `0x240664`，非零时用该 status
  作为 `ClearIntr` mask，然后返回 1；否则 delay 1ms 重试。

新增 `dip_capture` sysfs 触发上述已实现函数顺序；代码中明确说明
`HAL_XC_DIP_Init`、`SetWindow`、`SetWinProperty`、`SetBase0` 尚未接入。

## 2. 编译验证

```text
make -C kernel/linux-full O=work/base007ns/build ARCH=arm64 \
  CROSS_COMPILE=toolchain/gcc13/.../aarch64-buildroot-linux-gnu- \
  drivers/misc/mstar_hdmi_rx.o
```

结果：编译通过。

内核提交：

```text
f24bee9950c9 misc: mstar_hdmi_rx: add pipe0 DIP function-flow layer
```

## 3. 当前运行状态

新驱动尚未打包/刷入电视；当前电视仍是 mainline #290：

- `de_stable=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧；
- sysfs 中尚无新的 `dip_capture`（需构建新镜像）。

## 4. 下一步

1. 构建新内核 Image 并打包 `m7642-base007ns.img`；
2. 刷入后验证 HPD/EDID/DE 仍为 1，并确认 `dip_capture` 存在；
3. 继续把 `HAL_XC_DIP_Init`、`HAL_XC_DIP_SetWindow`、
   `HAL_XC_DIP_SetWinProperty`、`SetBase0` 的完整函数路径接入驱动。
