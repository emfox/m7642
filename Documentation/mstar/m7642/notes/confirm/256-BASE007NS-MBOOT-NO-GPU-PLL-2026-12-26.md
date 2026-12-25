# 256 · MBOOT 中未找到 GPU PLL 初始化

## MBOOT 拉取

Android bootloader 分区：

```text
/dev/block/mmcblk0p1   MBOOT
size 5,242,880 bytes
```

已拉取到：

```text
analysis/vendor-boot/MBOOT.img
```

`file` 识别为 raw data。字符串/代码特征：

```text
MBOOT: 5MB，包含 U-Boot 数据（0x2.7M 附近字符串）
ARM32 MStar boot 代码（0xb0000 附近，objdump -m arm 可正常解码）
大量 GOP/PNL/HDMI/eMMC PLL 代码
未发现 mali/GPU En 字符串或 GPU clock 模块
```

`0x1f201000` 在 MBOOT 中出现 3 次：

```text
file offsets 0xb2ce4, 0xb2d50, 0xb2d64
```

但 ARM32 反汇编中它们只是数据字面量（显示为 svc），没有找到引用它们的
`ldr`/`movw` 代码，也没有 GPU PLL 相关字符串。

## 当前结论

- MBOOT 不包含可见的 Mali/GPU PLL 初始化；
- vendor 内核也没有 GPU PLL/clock 符号或 0x20104c 直接引用；
- vendor 平台 glue/power_on 与 mainline 一致；
- mainline 写入 vendor 全部 PM 0x201/0x221 状态仍无法使 GPU job 执行；
- 两套 mainline 驱动都卡在同一 JS0 ACTIVE。

剩余可能是 vendor PM/secure 固件或 MStar PM 硬件的不可见初始化，而不是可读的
MBOOT/kernel 代码。继续盲改 Panfrost/kbase 已无依据。

TV 当前 Android，full-cap su 保留。
