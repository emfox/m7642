# m7642 — MStar m7642 / MT9652 主线内核移植

目标设备：**TCL 雷鸟鹤6（`tcl_m7642`，MT9652，4×Cortex-A73，Android 9 / 内核 4.9.118）**。

目标：在最新主线上跑起这台机器 —— 显示、HDMI、蓝牙/遥控、WiFi、声音等子系统逐步移植，
并为 Android TV 保留可叠加的兼容层。

本仓库存放移植研究结论、可复现的取证工具和已整理的补丁系列（不存放完整内核源码树，
也不存设备分区导出的原始镜像）。

## 当前状态（2026-12-24）

| 功能 | 状态 | 说明 |
|---|---|---|
| 显示 / DRM-KMS | ✅ 完成 | 基础 `display-base` + Debian/Wayland（Weston 14、Flex Launcher）已跑通 |
| AOSP 显示对齐 | ✅ patch 保存，用户态暂停 | `display-aosp`；实际 AOSP HWC2 用户态未做 |
| eMMC / FCIE | ✅ 最终 7-patch | `patches/02-fcie/`；当前 no-storage 基线 `base006-ns` |
| Debian 根系统 | ✅ 基线 | `base006`；当前测试用 `base006-ns`（initramfs SSH） |
| WiFi / 以太网 / USB | ✅ 已有成果 | 基线中保留；详见 `CURRENT.md` 与各子系统笔记 |
| 输入（遥控/红外） | 🟡 第一批完成 | MStar M7642 RCA IR 接收驱动已实现；IRQ 路径经 mst-intc FIQ 扩展验证，evdev 和 Weston/Flex Launcher 导航通过；其余输入待做 |
| 声音 | ⏸ 已调研，暂缓 | 厂方 MAD DSP 8k 行驱动/共享 DRAM/mailbox，非短周期可移植 |
| HDMI | ⏸ 已调研，暂缓 | RX/TX 零源码，见 `notes/hdmi.md` |
| 硬件加速 GPU/视频 | 🟡 GPU 初始化/runtime PM 已通，真实 job 待修 | Panfrost probe + Mesa EGL init + runtime PM 已验证；`weston-simple-egl` 实际 job 报 `AS_ACTIVE bit stuck`/reset timeout；视频解码仍属 MAD/voc |
| 硬件加速：GPU | 🟡 初始化/runtime PM ✅，真实 job ❌ | `patches/07-gpu/`；见 `notes/confirm/60-MSTAR-GPU-PANFROST-STRESS-BLOCKER-2026-12-24.md` |
| 其它：RTC | ✅ 已实现 | `patches/05-rtc/`；读取/设置时间、hctosys、alarm/wakealarm 已实测 |
| 其它：Watchdog | ✅ 已启用验证 | `patches/06-watchdog/`；msc313e_wdt 驱动、ping/timeout/magic close 实测 |
| Android TV | 暂缓 | 当前版本只做内核级 AOSP 对齐 patch |

当前基础显示镜像：

```text
out/m7642-disp-base.img / out/m7642-disp-gop0win.img
md5 51d180d7ddbdb9dbdfa617a08ef38cbe
```

## 仓库结构

```text
Documentation/mstar/m7642/   研究文档（结论、证据、待办）
baseline/                    可复现基线（当前 base006-ns、base006；旧 base001..005 为历史）
patches/                     当前有效补丁系列（每个目录有 README.md + TECH.md）
tools/host/                  开发机脚本（构建、启动、回读、功率/IR 等）
tools/device/                推到电视上执行的脚本
probes/                      探针与注入器源码
artifacts/                   少量必需参照物（反汇编清单、活体设备树等）
fw/                          固件分析脚本
drivers/                     计划中的移植代码占位/参考
```

`Documentation/` 只保文档；补丁和基线分别放在根 `patches/`、`baseline/`。

## 当前有效补丁

按累积顺序排列，`01` 基于 Linux 7.4，后续每个目录基于前一个目录应用后的结果：

```text
patches/01-dts/             arm64 DTS v3（基于 v7.4）
patches/02-fcie/            M7642 eMMC/FCIE 最终 7-patch
patches/03-display/         显示 DTS + gflip/pnl + GOP DRM/KMS base
patches/04-input-ir/        MStar M7642 RCA IR 接收驱动
patches/05-rtc/             MStar M7642 PM RTC
patches/06-watchdog/        MSC313e watchdog 的 ARCH_MSTAR Kconfig 依赖
patches/07-gpu/             M7642 Mali-G52 Panfrost support
patches/08-display-aosp/    可选 AOSP/MI_OSD 对齐层
```

每个目录里的 `TECH.md` 记录该补丁的硬件流程、设计原因、已知坑和验证边界。
索引见 `patches/README.md`。

## 重要文档（按顺序）

1. `Documentation/mstar/m7642/CURRENT.md` — 当前交接总览（**先读**）
2. `Documentation/mstar/m7642/RULES.md` — 动手前必读的规则、判读和写盘纪律
3. `Documentation/mstar/m7642/baseline.md` — 当前基线与复现入口
4. `Documentation/mstar/m7642/BASELINE-STANDARD.md` — 基线规范
5. `Documentation/mstar/m7642/index.md` — 文档索引
6. `Documentation/mstar/m7642/notes/confirm/` — 显示等子系统的最终确认记录（如 46~53）

## 显示路线摘要

- 基础路线（Debian/Wayland，不用 AOSP patch）：
  - `display-series` 0001-0004
  - kernel tag `display-base = b93211bd11b5`
  - DRM/KMS、GEM-DMA/CMA、overlay、RGB565/YVYU、PRIME、60Hz software vblank、
    page-flip/out-fence、syncobj、render node、fbdev
  - Weston 14.0.2 + Flex Launcher 2.2 已实机显示
- Android TV / AOSP 路线：
  - 在基础之上加 `display-series/0005`（等于 `display-aosp`）
  - kernel tag `display-aosp-full = f72aad79146a`
  - 只做内核级 MI_OSD 对齐，不是 HWC2 用户态

## 约定

- 文档写**结论 + 证据 + 待办**；拿不到证据写“待确认”，不写推测当结论。
- 补丁放根 `patches/`；基线放根 `baseline/`；不要把这两类目录再放回 `Documentation/`。
- 任何在线实验必须可复现：脚本进 `tools/`，结论给证据文件。
- 触碰 MMIO、写 eMMC 前先读 `Documentation/mstar/m7642/RULES.md` 和
  `INCIDENT-2026-12-11-emmc.md`。

## 维护

Emfox Zhou <emfox@debian.org>，仓库：`git@github.com:emfox/m7642.git`
