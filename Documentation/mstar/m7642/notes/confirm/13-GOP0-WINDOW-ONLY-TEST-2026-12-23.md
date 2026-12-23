# 13 · 2026-12-23 GOP0 window-only 首轮测试（BCB recovery 路）

> **2026-12-23 22:5x 后续更正（见 [14-DISPLAY-MIU-FIX-2026-12-23.md](14-DISPLAY-MIU-FIX-2026-12-23.md)）**：
> 首轮不可见的根因不是显存一致性或路由，而是 (a) GOP0 `W_RBLK` 需要
> **MIU 总线地址**（CPU 物理 − 0x20000000），此前写入的是 CPU 物理地址；
> (b) `C_CSC=0x30` 在该 ARGB8888 路径把白色渲染为洋红。用
> `W_RBLK=0x0d100000`（CPU 0x2d100000）和 `C_CSC=0x0d` 后四象限正常
> 显示。模式 1/GOP_MUX/OSD 目标路由并非首帧显示所必需。本文以下内容作为
> 当时的阴性过程记录保留；其中 §5 将一致性/缓存列为首要嫌疑的结论已被推翻。
> 不写路由（GOP_MUX/Mode1/OSD/SC）的前提下，预置测试图，加载 `mstar-gflip`，
> 读回窗口属性并看屏幕结果。测试完成后板子已冷启回 stock Android。

## 0. 基础设施

- 串口：ESP32-S3 独立桥，HDMI2 针14（TV TX）→ GPIO18、针2（TV RX）← GPIO17、
  针17 GND，115200 8N1。已通过 TCP 发 `\r` 收到 `console:/ $`，双向可用。
  当前 DHCP 地址不固定，用 `m7642-build/esp32-serial/esp32_find.py` 查。
- 摄像头：小米智能摄像机 3 Pro 云台版（`chuangmi.camera.061a01`）经 go2rtc
  `xiaomi` 源接入，`ffmpeg` 转 JPEG；`m7642-build/camera/get_frame.sh <out.jpg>`
  可抓 1920×1080 帧。详细见 `m7642-build/esp32-serial/README.md`。
- 启动方式：**必须走 BCB recovery 路**（Android 写 `boot-recovery` → 冷启）。
  U-Boot 控制台手动 `run recoverycmd` 是另一个显示初始化状态（见 §4），
  不能与本测试混读。

## 1. 操作顺序（本次实际）

1. 板子从 stock Android 通过 tvroot 写 `misc` 的 BCB `boot-recovery`，
   `tools/host/powercycle` 冷启动；`recoverycmd` 自动从 p26 载入
   `/local/root/boot/our.img`（7.4.0+ #2，20:00 构建的 GOP0 window-only 测试镜像）。
2. 测试 Linux 起来后确认 `/proc/modules` 为空、`/proc/fb` 只有 `0 simple`、
   simplefb 1920×1080/32bpp/7680。
3. 把 `exp/gop0win-pattern.bin` 上传到 `/tmp`，md5 与主机一致
   `47e5e7e29448697e2b2ff5a3bc35d493`；写入 `/dev/fb0` 后从 `/dev/fb0`
   回读 md5 仍一致。
4. 摄像头抓图：
   - `logs/camera/bcb-path-before-gflip-20261223-2203.jpg`
5. 加载：
   `insmod /lib/modules/7.4.0+/mstar-gflip.ko enable=1 gop_instance=0 flips_per_sec=0`
   （`insmod_rc=0`；完整 dmesg：
   `logs/testlinux-gop0win-bcb-dmesg-20261223-2203.txt`）。
6. 加载后抓了 `gop0win-bcb-t0/t2-20261223-2203.jpg`，之后又做了
   §3 的运行期寄存器实验并抓图。

## 2. BCB 路读回（加载后）

```text
InitGopPart: gop0 CTRL0 bit15, VDE, pixel-base, clock enabled
framebuffer 1920x1080 stride 7680 at 0x0000000024e00000, format a8r8g8b8
osd: gop0 serves mux1, raised bit14 (0x1f260018 |= 0x4000)
scaler 1920x1080 -> 3840x2160 (ratios 0x800/0x800)
inst=0 banks=0/1/2
G_CTRL0=c018 G_CTRL1=0002 HS_PIPE=011c GOP_MUX=0042 OSD_EN=d800 MODE1=0002
W_CTRL0=4051 W_RBLK=24e00000 W_HEND=0780 W_VEND=0438 W_PITCH=0780
W_ALPHA=80ff W_SIZE=007e9000 C_CSC=0030 BANK_SEL=1000
```

即窗口属性与 A1 预期一致：blending 位、`W_ALPHA=0x80FF`、`C_CSC=0x30`、
W_RBLK=simplefb 0x24e00000、尺寸/步进/几何均正确；`flips_per_sec=0`，
未启用 timer。加载时尚无路由写入（仍需按 §3 单独实验）。

## 3. 显示结果与运行期单变量实验

### 3.1 加载前（已经能看见 bootloader 旧内容）

`bcb-path-before-gflip-20261223-2203.jpg`：**上半约 1/4 为黑底白色 logo，
下半约 3/4 为青/绿色雪花**。不是黑屏，也不是测试图。该状态在 insmod 前就存在，
是 BCB recovery 路留下的 recovery bootlogo/扫描帧；说明 simplefb 里的图案
不是当前屏幕的内容源。

### 3.2 加载后

`gop0win-bcb-t0/t2-20261223-2203.jpg`：仍是同一个 recovery bootlogo 几何
（上约 1/4 是白底、两个洋红 logo，下约 3/4 洋红雪花），只是整体亮度和色偏
与加载前不同。**没有出现测试图（左上白/右上浅灰/左下深灰/右下黑 + 白边/十字）**。

### 3.3 运行期实验（都在同一次 boot，module 已加载；只写单组寄存器）

| 改动 | 读回/结果 | 画面 |
|---|---|---|
| `0x1F26216C` = `0x00C2`（Mode1，原本 0x0002） | 读回 C2 | 仍 bootlogo/雪花，无测试图 |
| `0x1F2405F8`=0x0081、`0x1F260018`=0xF800、mux trigger | 读回 0x81/0xF800 | 仍 bootlogo/雪花；仅颜色/复制形态变化 |
| W_RBLK → `0x30244000`（只写 0x1F240604/608，并 FWR pulse） | 读回 0x30244000 | **整屏均匀洋红** |
| W_RBLK 回 `0x24E00000` | 读回 0x24E00000 | 回到 bootlogo/雪花（不是测试图） |
| W_RBLK → `0x25000000` | 读回 0x25000000 | 整屏洋红噪声+暗横带，仍不是测试图 |

对应抓图：
- `logs/camera/gop0win-bcb-mode1c2-20261223-2210.jpg`
- `logs/camera/gop0win-bcb-route-gopmux81-osdF800-20261223-2215.jpg`
- `logs/camera/gop0win-bcb-addr30244000-20261223-2218.jpg`
- `logs/camera/gop0win-bcb-addr-restored-24e00000-20261223-2220.jpg`
- `logs/camera/gop0win-bcb-addr25000000-20261223-2223.jpg`
- 测试后最终状态（W_RBLK 恢复到 0x24e00000、Mode1=C2、GOP_MUX=81、OSD=F800）：
  `logs/camera/gop0win-bcb-final-state-20261223-2226.jpg`
- 测试后已冷启回 stock Android。

### 3.4 物理显存/其他窗口检查

- `/dev/fb0` 内容 md5 = 测试图 md5；`/dev/mem` 读 `0x24E00000` 等地址也看到
  测试图数据（例：`0x24E30A00=0xFFAAAAAA`）。
- 但把 W_RBLK 指到 `0x25000000` 时，CPU 读该处为 `0xFFFFFFFF`，屏幕却出现
  洋红噪声；指到 `0x24E00000` 时 CPU 看到测试图，屏幕显示 bootlogo。
- GOP0 windows0–3 读回：win0=0x4051（本次配置），win1=0x0060（bit0=0，
  未 enable），win2/3=0。GOP1/GOP2 windows0–3 全 0。地址 `+0x200` 处是
  CSC bank，不是额外窗口；没有发现第二个活动 GOP 窗口。
- SC1 仍为 `0x1F201754=0`, `0x1F205C04=0`, `0x1F264040=0x2001`；
  Android 目标为 0x0C/0x0630/0x2C01。本次没有写 SC/TCON。

## 4. 启动路径差异（重要）

另一次为了控制台启动测试镜像，走的是 U-Boot 提示符手动 `run recoverycmd`。
同一内核/同一参数下，加载后显示状态完全不同：

```text
GOP_MUX=0088 OSD_EN=8000 MODE1=0000 HS_PIPE=0000
scaler 1920x1080 -> 1x1 (ratios 0x780000/0x438000)
屏幕：黑（未显示测试图）
```

因此显示实验必须固定走 BCB/recoverycmd 自动路径；手动 `run recoverycmd`
不能用于与 Android 目标 A 对比。该次日志：
`logs/testlinux-gop0win-dmesg-20261223-2200.txt` 及
`logs/camera/gop0win-after-insmod-t0-20261223-2200.jpg`。

## 5. 结论 / 下一步

1. **A1（window-only 属性）已在有效启动路径上完成**：寄存器读回与预期一致，
   但屏幕不出现预置 simplefb 测试图。因此“只配 GOP0 window 属性就能出图”
   在本平台的 BCB recovery 路不成立。
2. 当前屏幕上的 recovery bootlogo 并非本模块加载后才出现；W_RBLK 改变能让
   画面明显变化，说明 GOP0 窗口配置确实参与输出。可是在 `0x24E00000`
   （CPU 看到测试图）和 `0x25000000`（CPU 看到 FFFFFFFF）处，屏幕分别显示
   bootlogo/噪声，**显示引擎看到的内存与 CPU 看到的内存不一致**。
   首要怀疑：显示引擎读到了缓存/旧帧，或 GPU/GOP 侧需要显式的 cache
   clean/invalidate 或 DMA-coherent/flush 后重取；其次是引擎只接受特定
   commit/flip 路径。SC/TCON 路仍待查。
3. 下一步建议（按优先级）：
   a. 做一个可控的 **coherency 实验**：用 DMA-coherent 缓冲或经过显式
      cache clean 的缓冲，把已知图案交给 GOP0；或在驱动中设置
      W_RBLK 后重取（并在写入前后做 cache 操作），再抓图。
   b. 试验最小 **per-frame 地址更新**（A2，`W_RBLK` 每次变化 + FWR/fire），
      确认是否只是本次一次写入未被引擎接受；不要用旧定时器 XOR4 当作 A2。
   c. 若 a/b 仍无图，再进入 SC1/TCON/IPSel2SC 路由排查；先不要盲抄
      0x0C/0x0630，需先确认 SC1 源是否就是 GOP OSD。
4. 下半屏条纹根因仍未解决；本次只完成首轮窗口属性诊断。

## 6. 本次未提交/可复现状态

- 内核树 `m7642-build/kernel/display-phase1` 的
  `drivers/video/fbdev/mstar-gflip.c` window-only 诊断修改已提交为
  `c345cafa0a8f`（`WIP: display: target-A GOP0 window-only diagnostic`），树已干净；
  测试镜像为 `out/m7642-disp-gop0win.img`（md5
  `a32b5c376a10aa08cafd6c450062d776`，由这份修改构建）。
- 测试后板卡已冷启回 stock Android 9；测试 Linux 的临时寄存器改动都已随
  断电消失。测试用 `our.img` 仍在 Android `/data/local/root/boot/our.img`。
