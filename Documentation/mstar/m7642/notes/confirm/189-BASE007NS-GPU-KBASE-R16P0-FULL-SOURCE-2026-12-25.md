# 189 · 完整 r16p0 kbase kernel 源码已 checkout

通过代理（`http://127.0.0.1:7890`, `http.sslVerify=false`）对 Amlogic
`mali-driver` 做 sparse clone，fetch 到 r16p0 commit
`7c6e2c22d0cb0e39e969e39bdc0398a2c2f205d9`，checkout 了：

```text
analysis/gpu/upstream/mali-r16-full/bifrost/r16p0/kernel  (3.3 MB)
```

包含完整：

```text
drivers/gpu/arm/midgard/backend/gpu/mali_kbase_pm_driver.c
drivers/gpu/arm/midgard/Kbuild
platform/devicetree, platform/meson, platform/vexpress ...
```

MALI_RELEASE_NAME：

```text
r16p0-01rel0
```

与在板 kbase 完全同版。但没有 MStar 平台目录：MStar 的
`mstar_pm_on/off/resume/suspend` 不在通用 r16p0 源码中，是厂方自定义平台
代码；我们已有该部分的 vendor 二进制反汇编（`mali_kbase.ko`）和
`analysis/gpu/vendor-mstar-gpu-power.dis`。

后续路线明确：

1. 以 r16p0 完整 kbase state machine 为源码；
2. 用 vendor 二进制补写 MStar platform hooks；
3. 评估将 r16p0 kbase 模块移植/构建到 7.4，或把缺失状态机完整实现进
   mainline；
4. 不再用寄存器单点/单值试验代替状态机。

TV mainline，p8 stock；目标 active。
