# 224 · 两阶段 RMW 下 Android 11 个 PM 状态仍不能使能 IRQ

在修复 vendor 两阶段 RMW 后，重新加入 Android GPU 活跃时的 11 个 PM
状态值（含 0x221030=0x7），仍无 reset IRQ：

```text
GPU identified as 0x2 arch 7.4.0 r1p0 status 0
Reset interrupt didn't reach CPU
Late backend initialization failed
```

因此这 11 个 PM runtime 状态值不是 GPU IRQ 输出缺失根因。已撤掉临时状态，
恢复 exact vendor power_on/init_registers 路径。

当前镜像：

```text
out/m7642-base007ns.img       md5 6893d2f653957b73269e86db5fdd1c57
out/m7642-base007ns-kbase.img md5 6d850bf62c18d4d5a6212cdb9ec8e9ea
```

TV 正常 mainline，Panfrost/DRM 正常，GPU IRQ 计数仍为 0。目标 active。
