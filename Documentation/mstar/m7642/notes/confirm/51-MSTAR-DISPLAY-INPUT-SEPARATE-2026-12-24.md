# 51 · 2026-12-24 输入（遥控/keyboard）是独立移植线，移出显示基础镜像

> 用户澄清：TV 没有键盘/鼠标，只有遥控；输入是另一条移植线。已把为
> uinput/evdev 测试临时打开的 `CONFIG_INPUT_EVDEV/MISC/UINPUT` 关闭并重建
> 基础显示镜像。显示移植不包含输入移植；Flex Launcher 的显示冒烟仍有效。

## 1. 处理

- 临时配置：
  ```text
  CONFIG_INPUT_EVDEV=y
  CONFIG_INPUT_MISC=y
  CONFIG_INPUT_UINPUT=y
  ```
  仅用于测试虚拟键盘/uinput，不属于显示基础镜像；已全部恢复为 `n`。
- 重新构建基础镜像：
  ```text
  out/m7642-disp-gop0win.img
  md5 51d180d7ddbdb9dbdfa617a08ef38cbe
  kernel HEAD b93211bd11b5 (display-base)
  ```
- p26 已安装该无输入配置镜像；stock Android 在线，`sys.boot_completed=1`。
- 基础显示代码/tag 未变：
  - `display-base = b93211bd11b5`
  - `display-aosp-full = f72aad79146a`
  - AOSP patch 仍独立。

## 2. 已完成的显示部分

- Debian/Wayland/Weston 14 在基础显示镜像上运行正常。
- Flex Launcher 2.2（SDL2/Wayland 客户端）在 Weston 上显示全屏 TV 菜单
  （Kodi/Plex/RetroArch/System），证据 `logs/camera/debian-flex2-20261224-1325.jpg`。
- 因为没有输入设备， Weston 使用 `[core] require-input=false`；这只是显示
  冒烟，不代表遥控输入已经移植。

## 3. 后续独立输入线

- TV 遥控按键/红外接收、USB-HID/evdev 设备枚举、Weston/Flex Launcher 的
  输入事件注入，均归入输入移植线，不与显示基础镜像混做。
- 当前 rootfs 中 apt 安装的 `udev`/SDL/Mesa 包留在测试 rootfs，不影响显示
  驱动与基础镜像；真实 Debian 遥控输入后续单独验证。
