# 168 · mstar_pm_on 回调确认与当前 MStar PM 最终值

## 回调确认

`analysis/mali_kbase.ko` 的 `platform_funcs`（0x438）重定位：

```text
platform_funcs+... -> mstar_pm_off
platform_funcs+... -> mstar_pm_on
platform_funcs+... -> mstar_pm_suspend
platform_funcs+... -> mstar_pm_resume
platform_funcs+... -> mstar_platform_init/term
```

所以 `kbase_pm_clock_on` 的 `[x19+672]` 平台回调确实是
`mstar_pm_on`，没有另一个隐藏的 MStar GPU power 回调。

## 当前 mainline MStar PM 值

```text
0x1f221030=0x0003    Android note60: 0x0007
0x1f221130=0x59BC    Android: 0xEED9
0x1f221134=0x88F7    Android: 0x10EF
0x1f2211b0=0x0035    Android: 0x35
0x1f2211b4=0x4FBB    Android: 0x0FAB
0x1f2211b8=0x0037    Android: 0x37
0x1f2211bc=0x18A0    Android: 0x18A0
0x1f2211c4=0x0010    Android: 0x3010?（note60 以 Android/mainline 顺序记录）
0x1f2211cc=0x0000    Android: 0x00
0x1f2211dc=0x0A00    Android: 0xFFFF
0x1f2211e0=0x0A00    Android: 0xFFFF
0x1f2c2070=0x0808    Android: 0x0800
```

这些差异大多不在 vendor `init_registers`/`mstar_pm_on` 中，可能来自其他
MStar PM/clock 驱动或 bootloader 状态；note60 的运行时写值试验也没有
修复 job。当前 JS_CONFIG 已与 Android 完全一致（0x7b00/0x7b01），仍
`status=0x8 ACTIVE`、`SHADER_PWRACTIVE=0`。

TV mainline，p8 stock；目标 active。
