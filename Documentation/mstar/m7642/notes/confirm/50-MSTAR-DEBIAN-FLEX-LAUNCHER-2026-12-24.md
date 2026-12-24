# 50 · 2026-12-24 Debian/Wayland: Flex Launcher 2.2 全屏菜单跑起来

> 状态：**在基础 `display-base` 镜像 + Weston 14.0.2（DRM/Pixman）上，
> 通过 chroot 内直接 `apt-get` 安装 Flex Launcher 2.2 的 SDL2 依赖与 Mesa
> 软件 GL 驱动，启动 Flex Launcher（Wayland/SDL2 客户端）成功。相机帧显示
> Kodi/Plex/RetroArch/System 全屏菜单。**
> 这验证了 Debian/Wayland 的完整“合成器 + TV 前端”路径；AOSP 对齐层未参与。

## 1. 直接 apt（解决签名时间问题）

在测试镜像里挂载 Android `/data` 到 `/mnt/data`，chroot 到
`/mnt/data/debian-west`。TV 内核时钟是 1970，apt 报 Debian InRelease
“Not live until 2026-...” 签名验证失败；把测试镜像时钟设为当前时间后：

```text
date -s '2026-12-24 13:17:54'
apt-get update          # OK
apt-get install -y --no-install-recommends /tmp/flex-launcher.deb
```

`flex-launcher_2.2_arm64.deb` 是 arm64 包；apt 自动从 Debian trixie 拉取并安装：

- `libsdl2-2.0-0`
- `libsdl2-image-2.0-0`
- `libsdl2-ttf-2.0-0`
- `libinih1`、`libgl1`、`libglx-mesa0` 等
- 另外安装 `libgl1-mesa-dri`，让 SDL2 的 Wayland/EGL 路径有软件 Mesa 驱动可用。

（因此“能不能直接 apt”可以：只要时钟正确；不需要在 host 上提前手工合并
所有 SDL 包。apt cache 里的包只作为离线备用。）

## 2. 启动 Flex Launcher

Weston 已用 `wayland-test` socket 运行（DRM + pixman，`require-input=false`）。
在 chroot 中启动：

```sh
XDG_RUNTIME_DIR=/run/user/0 WAYLAND_DISPLAY=wayland-test \
SDL_VIDEODRIVER=wayland LIBGL_ALWAYS_SOFTWARE=1 \
/usr/bin/flex-launcher -d -c /root/.config/flex-launcher/config.ini
```

`flex-launcher` 日志仅有 libdecor 插件 warning（fallback no decorations），
SDL2 Wayland 客户端运行正常。

## 3. 视觉证据

- `logs/camera/debian-flex2-20261224-1325.jpg`：
  全屏 Flex Launcher 菜单，Kodi / Plex / RetroArch / System 四个图标可见。
- `logs/flex-run2.log`：flex-launcher 进程与日志。
- 仍无输入设备；`require-input=false` 仅用于显示冒烟。真实遥控/键盘输入要
  后续把 evdev/remote 接进 Debian。

## 4. 当前状态

- 基础驱动镜像仍是 `out/m7642-disp-gop0win.img`
  md5 `7ff033c1c292f1f11bf91385d4b29279`（base HEAD b93211bd）。
- 测试 rootfs 在 Android `/data/debian-west`；`rootfs-west.tar.gz` 也包含
  Weston + Flex Launcher 包（不含运行期 apt 安装的 Mesa 软件驱动，需时可用
  chroot 内 apt 补装）。
- 测试后已 cold powercycle，stock Android 在线，`sys.boot_completed=1`。

## 补记（2026-12-24 13:30）

输入（遥控/键盘）是独立移植线；为 uinput 测试临时打开的
CONFIG_INPUT_EVDEV/MISC/UINPUT 已关闭，基础显示镜像重建为 md5
`51d180d7ddbdb9dbdfa617a08ef38cbe`。Flex Launcher 的显示冒烟结论不变；
`require-input=false` 只用于无输入显示验证。
