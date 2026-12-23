# 16 · 2026-12-24 标准 DRM（simpledrm）与 fbdev 路径

> 状态：**同一镜像在 normal（GOP2）与 recovery（GOP0）两条路径上均注册标准 DRM
> `/dev/dri/card0`，`/dev/fb0` 为 `simpledrmdrmfb`，fbcon 文字与 `/dev/fb0`
> 写入都能经 DRM client 更新到 GOP 扫描的 simple-framebuffer 内存。**
> 这仍是 simpledrm 的固定模式和单主平面软件 blit 路径，不是最终的多层硬件 KMS/HWC。

## 1. 配置与结构

`work/disp-gop0win/ws.conf` 的改动（相对 base006-ns）：

```text
CONFIG_DRM_SIMPLEDRM=y
CONFIG_DRM_FBDEV_EMULATION=y
CONFIG_FB_SIMPLE=n
CONFIG_FB_MSTAR_GFLIP=m
```

- `CONFIG_FB_SIMPLE` 必须关掉：`drivers/video/fbdev/Kconfig` 里
  `FB_SIMPLE` 依赖 `!DRM_SIMPLEDRM`。
- **simpledrm 是主 DRM 设备**，按设备树 `chosen/framebuffer@24e00000` 的
  width/height/stride/format 建立固定模式，并将其 shadow plane 的 CPU
  blit 目标映射在 `fb_addr=0x24e00000`。
- **mstar-gflip 仍负责硬件**：它找到同一个 simple-framebuffer 节点，自动选定
  当前 boot-visible GOP，将该固定帧缓冲用 MIU bus 地址交给 GOP 扫描。
  simpledrm 的 fbdev client 更新 `fb_addr` 后，GOP 连续扫描即可看到内容。
- 此组合下内核控制台绑定 `tty0` → `simpledrmdrmfb`。

## 2. 实测（镜像 md5 `bec80df0c8aa8568e06c19e12dba1491`）

构建来源为 kernel git `ec04f91f6761`，工作区配置如 §1。两路启动都观察到：

```text
[drm] Initialized simpledrm 1.0.0 for chosen:framebuffer@24e00000 on minor 0
Console: switching to colour frame buffer device 240x67
simple-framebuffer chosen:framebuffer@24e00000: [drm] fb0: simpledrmdrmfb frame buffer device
```

设备节点与模式：

```text
/dev/dri/card0                      (226:0)
/dev/fb0                            (29:0)
/sys/class/graphics/fb0/name        simpledrmdrmfb
/sys/class/drm/card*-*/modes        1920x1080
```

驱动侧：

- normal 路径：`GOP instance 2 (auto-detected)`，W_RBLK=0x04e00000，
  1920×1080、format5、C_CSC=0x000d；
- recovery 路径：`GOP instance 0 (auto-detected)`，其余同样。

证据：
- `logs/camera/drm-normal-simpledrm-20261224-0110.jpg`（normal，fbcon 文字）
- `logs/camera/drm-recovery-simpledrm-20261224-0112.jpg`（recovery，fbcon 文字）
- `logs/camera/drm-recovery-fbdev-color-20261224-0114.jpg`（recovery 下直接写
  `/dev/fb0` 四色图，经 DRM fbdev client 上屏；画面左侧仍有先前 fbcon 文本残留，
  说明当前 fbcon 与直接 fbdev 写入并存，最终 UI 需要停止 fbcon/切换 console）

## 3. 已知边界 / 下一步

1. **固定 boot 模式**：simpledrm 不真正 modeset GOP/PNL，只使用 bootloader
   给定的 1920×1080×32 固定内存模式；它没有 mstar 硬件 plane/CRTC。
2. **单平面**：没有多 GOP/多层、OSD alpha/composition、原子翻转硬件路径；
   `fb_addr` 更新依赖 simpledrm 的软件 blit 到固定内存。因此还不能承载
   Android HWC/MI_OSD 多层或标准 AOSP UI。
3. **下一步方向（用户已确认“都要，按可行性依次推进”）**：
   - 将 `simpledrm` 的固定模式接口替换/扩展为 mstar 自有 DRM/KMS CRTC/plane，
     复用 `mstar-gflip` 的 GOP 初始化、MIU bus 地址、CSC 与自动实例选择；
   - 之后再接 HWC/MI_OSD 多层路径；最后 AOSP/Android UI。
4. 当前仍依赖 simple-framebuffer 的 boot 内存；真正 KMS 要走 GEM/CMA 及
   page-flip 时，必须把 GOP 的 MIU bus 地址转换与缓冲管理放在 DRM driver 内。
5. `simpledrm` 的 fbdev client 与 fbcon/tty0 已经满足“标准 Linux DRM/fbdev
   基础图形栈”；标准 Android UI 仍未开始。
