# 52 · 2026-12-24 AOSP/MI_OSD patch stack 编译与 recovery 显示验证

> 状态：基础 tag `display-base`（b93211bd）和叠加 AOSP 对齐的
> `display-aosp-full`（f72aad79）分别构建成镜像；AOSP 栈镜像安装到 TV 后
> recovery/GOP0 路径 fbcon 文字正常。测试后已恢复基础镜像与 stock Android。

## 1. 构建结果

基础镜像（display-base，无输入配置）：

```text
out/m7642-disp-base.img
md5 51d180d7ddbdb9dbdfa617a08ef38cbe
kernel HEAD b93211bd11b5 clean
```

AOSP 叠层镜像（display-aosp-full = base + AOSP patch）：

```text
out/m7642-disp-aosp.img
md5 8a2b10198c3e894e7d47aa20d0dfdda4
kernel HEAD f72aad79146a clean
```

补丁：

```text
patches/display-aosp/0001-drm-mstar-aosp-mi_osd-compat.patch
```

补丁仍可干净应用在当前 base 上；AOSP 镜像由 `aosp-stack` 分支构建。

## 2. Recovery 显示验证

- 安装 AOSP 栈镜像 8a2b1019 到 p26，bootcmd 走 recovery/GOP0；
- fbcon 文字正常（非黑屏/非仅亮度），相机帧：
  `logs/camera/aospstack-recovery-20261224-1332.jpg`
- 说明 AOSP 对齐 patch（inactive GOP、vendor-extra、5-mux OSD、Mode1、
  VOPNBL、GOP_INT）在最新 base（render/syncobj）之上可以编译并正常显示。

## 3. 恢复状态

- p26 已恢复基础镜像 51d180d7；
- `out/m7642-disp-gop0win.img` 也已恢复为基础镜像；
- TV 已 cold powercycle 回 stock Android 在线，`sys.boot_completed=1`；
- 输入仍为独立移植线，不在显示基础镜像里。
