# 286 · 后续落实：内核补丁审阅、长测/多 context/PM、音频 HDMI 现状

## 1. 内核树审阅与提交

审阅先前 dirty kernel 树后完成：

- 删除 per-job `JS prehead` / `JS pre` / `JS start` / `job map` 的 `dev_info`
  调试输出；
- 删除未使用的 `mstar_gpu_pm_power_on/resume` extern；
- 删除 `io-pgtable-arm.c` 仅剩的空行改动；
- 删除 CLK 驱动中无调用者的 `mstar_gpu_android_pm_state` 和
  `mstar_gpu_pm_*` 导出；
- 移除“强制 4K 页”`get_pgsize` workaround，并在 #276/#280 上重新验证 GL：
  不需要强制 4K 仍成功；
- 保留已证明必要的修复：
  - 4 级页表 `va_bits=48`；
  - MStar no `IOMMU_CACHE`；
  - MMU fault polling；
  - tiler heap BO `sgts` 按需分配、已有 pages 不重复填充；
  - 上游 JS_CONFIG/flush/job chain；
  - MStar GPU clock/power 序列。

嵌套内核仓库提交：

```text
4903c391f9dc drm/panfrost: enable M7642 MStar GPU hardware acceleration
```

并导出到：

```text
patches/07-gpu/0002-gpu-mstar-hwaccel-4level-mmu.patch
```

`patches/07-gpu/series` 已加入 0002，README 已更新。

## 2. 最终镜像与功能验证

最终 clean kernel 构建：

```text
kernel: Linux 7.4.0+ #280 SMP PREEMPT ... 2026-12-26 08:18:18
image : out/m7642-base007ns.img
md5   : c838cb8599eef336613232dceb98a88c
```

在 #276（去强制 4K）/#280（最终）上的验证：

- 单 client `weston-simple-egl`：`timeouts=0`, `already_owned=0`,
  `soft/hard reset=0`；
- Weston 日志：
  ```text
  GL renderer: Mali-G52 r1 (Panfrost)
  Using GL renderer
  ```
- 3 个并发 `weston-simple-egl`（8-10 秒）：
  `timeouts=0`, `already_owned=0`, `resets=0`；
- runtime PM：
  - `power/control=auto`、`runtime_status=suspended`；
  - 重新启动 Weston/GL 后 `runtime_status=active`；
  - 全程 `timeouts=0`, `already_owned=0`, `resets=0`。

## 3. 音频 / HDMI 现状核对

实测当前 mainline #280：

- `/proc/asound` 不存在；
- `/sys/class/sound` 不存在；
- dmesg 没有 audio/HDMI 驱动消息；
- `mstar-drm` 已注册 card0/fb0，`/sys/class/drm` 有 card0/Unknown-1，
  Panfrost 为 card1/renderD129；
- 音频（MAD DSP/共享内存/mailbox）和 HDMI RX/TX 仍处于调研暂缓状态，
  不属于本轮 GPU 补丁系列；没有新增音频/HDMI 代码或验证结论。

## 4. 后续

- GPU：可继续做更长压测、DVFS/thermal、视频解码等独立工作；
- 音频：需要单独 MAD DSP/共享内存/mailbox 移植；
- HDMI：当前仅有 mstar-drm 输出，HDMI RX/TX 需单独源码/驱动工作。
