# 14 · 2026-12-23 显示线根因修正：GOP0 用 MIU 总线地址 + RGB CSC

> **结论：根因不是显存一致性，也不是 Mode1/GOP_MUX/OSD 路由。**
> GOP0 窗口的 `W_RBLK` 字段要求 **MIU 总线地址**，而我们此前写入的是
> ARM CPU 物理地址；同时 `C_CSC=0x0030` 在本板的 ARGB8888 路径上把白色
> 渲染成洋红。改为 `bus = CPU物理 − 0x20000000` 并设 `C_CSC=0x000d` 后，
> 1920×1080 的 simplefb 测试图可全屏稳定显示，且关闭 flip 定时器时
> `/dev/fb0` 写入仍能实时更新。

## 1. 运行期逐步证据（2026-12-23 22:2x–22:5x）

测试 Linux 由 BCB recovery 路启动；手动加载旧的 GOP0 window-only 模块后，
先用 `/dev/mem` 将测试数据写入独立的 `gop_rb` 缓冲（CPU PA `0x2d100000`）。

| W_RBLK 写入值 | C_CSC | 现象 |
|---|---|---|
| `0x24e00000`（CPU PA，旧驱动） | `0x0030` | 不显示 simplefb 图案；仍是旧 bootlogo/雪花 |
| `0x30244000`（放在 CPU PA 的 gop_fb） | `0x0030` | 均匀洋红；写图案无效 |
| `0x2d100000`（CPU PA 的 gop_rb） | `0x0030` | 仍是旧数据/条纹；写图案无效 |
| **`0x0d100000`（= `0x2d100000 − 0x20000000`）** | `0x0030` | **四象限形状出现**，但白色/灰色均偏洋红 |
| `0x0d100000`，再把白图写到 CPU `0x2d100000` | `0x0030` | 整屏仍洋红；说明**地址已对**、颜色不对 |
| 同一缓冲，把 `C_CSC` 改 `0x000d` 并强制一帧 | `0x000d` | 白色正确显示 |
| CPU `0x2d100000` 写四象限图；`W_RBLK=0x0d100000` | `0x000d` | **全屏灰度四象限正确** |
| 把 Mode1/GOP_MUX/OSD 恢复为驱动加载时默认值<br>`0x02/0x0042/0xD800` | `0x000d` | 四象限仍正确 |

结论：
- 对第 1 DRAM 窗口（CPU `0x20200000` 起）的有效关系是
  `MIU bus = CPU physical − 0x20000000`。CPU `0x2d100000` → 窗口
  `0x0d100000`；CPU simplefb `0x24e00000` → 窗口 `0x04e00000`。
- `C_CSC=0x0030` 是 Android 快照的 GOP0 值，但本机这条 ARGB8888 路径实测
  必须用 `0x000d` 才能得到正确 RGB/灰度。CSC 矩阵尚未完整移植，后续仍应
  查明 0x30 与 0x0d 的差异。
- Mode1/GOP_MUX/OSD 的 Android 目标值对首帧显示**不是必需**；窗口地址和
  CSC 修正后，驱动初始状态（`GOP_MUX=0x0042`、`MODE1=0x0002`、
  `OSD_EN=0xD800`）即可显示。

## 2. 正常启动路径下的预置 simplefb 验证

新镜像：`out/m7642-disp-gop0win.img`，md5
`b66a6b1d4f3d96b76ba81b9437b2c09c`，内核 `7.4.0+ #4`（2026-12-23 22:49），
配置未改 DTB/内存策略；内核树提交 `d3e3832285be`。

流程：BCB `boot-recovery` 冷启 → 测试 Linux → 向 `/dev/fb0` 写四象限测试图
（md5 `47e5e7e29448697e2b2ff5a3bc35d493`）→ 加载新
`mstar-gflip.ko enable=1 gop_instance=0 flips_per_sec=0`。

加载前寄存器：
```
W_CTRL0=0091 W_RBLK=24e00000 W_ALPHA=00FF
C_CSC=001D GOP_MUX=0042 OSD_EN=D800 MODE1=0002
```

加载后 dmesg：
```
InitGopPart: gop0 CTRL0 bit15, VDE, pixel-base, clock enabled
framebuffer 1920x1080 stride 7680 at 0x0000000024e00000, format a8r8g8b8
osd: gop0 serves mux1, raised bit14 (0x1f260018 |= 0x4000)
scaler 1920x1080 -> 3840x2160 (ratios 0x800/0x800)
GOP0 initial frame: CPU 0x24e00000 bus 0x4e00000
readback: ... W_CTRL0=4051 W_RBLK=04e00000 ... W_ALPHA=80ff
          W_SIZE=007e9000 C_CSC=000d ...
```

相机截图：
- `logs/camera/newimage-fixed-driver-pattern-20261223-2257.jpg`
- `logs/camera/newimage-fixed-driver-pattern-t2-20261223-2257.jpg`
- 颜色验证（红/绿/蓝/白四象限）：
  `logs/camera/fixed-driver-color-quads-20261223-2255.jpg`
- 旧驱动失败对照：
  `logs/camera/gop0win-bcb-t0-20261223-2203.jpg`

画面填满整屏，四个象限的灰阶/颜色和横竖分界正确；`flips_per_sec=0`
时向 `/dev/fb0` 写入新图案后画面自动更新，无需再写 W_RBLK。GOP 在本板
配置完成后会持续扫描缓冲区；此前的“旧帧锁死”主要是扫描地址写错。

## 3. 驱动修改（commit d3e3832285be）

`drivers/video/fbdev/mstar-gflip.c`：
- 新增 `MIU0_BUS_BASE=0x20000000`；所有 W_RBLK 写入（`show` 和 flip
  timer）使用 `CPU物理 − MIU0_BUS_BASE`，`g->addr` 仍保存 CPU 物理地址。
- `C_CSC` 改为 `0x000d`（所有实例），并加实测说明；0x30 的行为保留为
  未闭合项。
- attach 末尾增加一次 bring-up refresh：把缓冲区总线地址移动 64 KiB 再
  恢复，保证首帧取到新缓冲；正常运行时不需要周期 flip。
- 原有 `flips_per_sec` 默认仍为 0；实测 timer off 时 `/dev/fb0` 更新可以
  正常上屏，定时器仅保留为测试旋钮。

## 4. 仍未闭合 / 下一步

1. **Alpha/blending**：当前 W_CTRL0 开 blending，像素 A=0 会透出下层
   （整屏写 0 会显示下层紫色）。终端/桌面应保证 A=0xFF，或决定简单
   fbdev 路径是否关闭 blending；需要按最终 Linux 用户态决定。
2. **CSC 0x30 vs 0x0D**：Android 快照的 GOP0=0x30 在本路径产生洋红；目前
   用 0x0d 得到正确灰度/RGB。应补全 CSC 矩阵的语义或证明 0x30+矩阵可以在
   我们路径复现。
3. **显示内存策略**：当前仍使用 simplefb `0x24e00000`。下一步若改为
   双缓冲/`gop_fb`/`gop_rb`，必须把 CPU 物理地址同样转换为 MIU bus 地址；
   不要直接把 CPU 地址写进 W_RBLK。
4. **fbcon/graphics 验证**：四象限和彩色条纹已通过；还应验证 fbcon 文字、
   X/Wayland 或 DRM 场景，以及 alpha=0/非对齐/部分刷新行为。
5. 下半屏条纹根因已不再是首要嫌疑：在地址/CSC 修正后完整四象限
   没有“下半屏条纹”；之前观察到的“上半 logo/下半雪花”是扫错地址的
   旧 bootloader 画面。仍需在真实 Android/Linux 切换场景复核。

## 5. 方法/文档修正

- `notes/confirm/13-GOP0-WINDOW-ONLY-TEST-2026-12-23.md` 中“显存一致性/
  缓存为第一嫌疑”的结论已被本实验推翻；保留为过程记录，并已加更正指针。
- `notes/confirm/10-PORT-PREP-2026-12-23.md` §2 的 W_RBLK 应从两种地址
  语义理解：Android 寄存器里的值是 MIU bus 地址；Linux 的 CPU 物理缓冲
  必须换算。其“Mode1→GOP_MUX→OSD”顺序在此静态全屏路径上不是必需，但
  对后续多层合成仍可能相关。
