# 169 · mainline MStar PM 0x221000..+0x200 完整窗口

已从 mainline 保存：

```text
analysis/gpu/mainline-pm221000-0x200.bin  (512 bytes)
```

其中当前关键值：

```text
0x221030=0x0003
0x221130=0x59BC
0x221134=0x88F7
0x2211b0=0x0035
0x2211b4=0x4FBB
0x2211b8=0x0037
0x2211bc=0x18A0
0x2211c4=0x0010
0x2211cc=0x0000
0x2211dc=0x0A00
0x2211e0=0x0A00
0x2c2070=0x0808
```

Android 侧本次受 root loop 卡住/`probeRW` 旧参数影响，未取到新的
`0x221000..+0x200`；只能参考 note60 的旧 Android/mainline 对照。

这些差异不在 vendor `init_registers`/`mstar_pm_on` 中；`mstar_pm_on`
回调已由 `platform_funcs` 重定位确认。当前 job `JS_CONFIG` 已与 Android
一致为 `0x7b00/0x7b01`，但仍 `ACTIVE`、`SHADER_PWRACTIVE=0`。

TV Android，p8 stock；需等 root loop 恢复后才能继续做 PM 全窗口 diff。
