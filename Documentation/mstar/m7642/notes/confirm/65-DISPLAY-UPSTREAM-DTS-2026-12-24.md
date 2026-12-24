# 65 · 2026-12-24 display 上游化第一批：DTS / DT-binding patch series

## 分支与基线

新分支：

```text
display-upstream-dts
base: 87b69755cfd3 (v7.4)
worktree: ~/coding/m7642-build/kernel/display-upstream-dts
```

该分支只包含 DTS/DT-binding 相关改动，不是完整可启动平台树。

## 5 个 patch

```text
0001 dt-bindings: vendor-prefixes: add FFalcon Technology
0002 dt-bindings: arm: mstar: add the M7642 and the FFALCON
0003 arm64: dts: mstar: add the M7642 SoC
0004 arm64: dts: mstar: add the FFALCON 65S535D Pro
0005 arm64: dts: mstar: add display memory and framebuffer console for FFALCON 65S535D Pro
```

- 0001-0004 是已发送的 upstream DTS v3 基座；
- 0005 在干净 upstream v3 板级 DTS 上重放 display 需求：
  - `chosen` 下加入 `simple-framebuffer`；
  - `chosen.bootargs` 改为 `console=tty0 console=ttyS0,115200n8 earlycon cma=32M`；
  - reserved-memory 下加入 `bootlogo`、`gop_rb`、`gop_fb` 三个区域；
  - 使用已有的 generic `simple-framebuffer` binding，不引入私有节点/私有
    `m7642_emac_late` 参数。

## 产物

```text
patches/display-upstream-dts/
  0000-cover-letter.patch
  0001-...patch ... 0005-...patch
  README.md
  series
```

## 验证

本机编译：

```text
ARCH_MSTAR=y
m7642-ffalcon-65s535d-pro.dtb 编译成功
```

未操作电视（tv-quiz 暂停状态保持，Android 在线）。

## 尚未包含

- 还没有新增 MStar display/GOP 专用 dt-binding；当前 0005 用现有
  generic `simple-framebuffer` binding，专用 binding 应在 DRM 驱动 cleanup /
  upstream 系列中设计；
- 不含 display fbdev 驱动、DRM/KMS 驱动和 panel/timing 初始化代码。
