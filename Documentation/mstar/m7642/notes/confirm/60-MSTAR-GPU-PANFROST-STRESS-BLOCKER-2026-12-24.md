# 60 · 2026-12-24 GPU 后续：runtime PM 已通，真实 GPU job 仍卡在 AS_ACTIVE/reset

> 继续做 GPU 剩余部分后的结论：
> 1. **runtime PM 电源开关**补齐并验证；
> 2. **真实 GL 工作负载**（weston-simple-egl）会触发
>    `AS_ACTIVE bit stuck` / `gpu soft reset timed out`，说明目前只证明了
>    Panfrost probe + EGL/GL renderer 初始化，**尚未证明真正 GPU 渲染可用**。
>    之前文档把“Mesa GL renderer 出现”作为打通需要降级为“EGL 初始化入口”。

## 1. 本次实现：runtime PM

改动（`patches/gpu-m7642/` 已更新）：

- `CONFIG_PM=y` 打开，才能有 `/sys/bus/platform/devices/1f340000.gpu/power/*`；
- `drivers/gpu/drm/panfrost/panfrost_drv.c` 增加
  `compatible = "mstar,m7642-mali"` 的 compatible data：
  - `pm_features = BIT(GPU_PM_RT)`；
  - 这样 panfrost runtime suspend/resume 会调用我们 GPU clock 的
    `disable`/`enable`，即 MStar `power_off`/`power_on`；
- `drivers/clk/mstar/clk-m7642-gpu.c` 去掉 `CLK_IS_CRITICAL`，否则 clock
  core 不会调用 `.disable`；
- DTS GPU compatible 增加 `"mstar,m7642-mali"` 前缀（保留
  `"arm,mali-bifrost"` fallback）。

验证（不打开任何 3D 工作负载）：

```text
idle runtime=suspended
idle PM 0x1f221000=0x0101  (bit0 power_off)
idle PM 0x1f22110c bit3=1
echo on > power/control
active runtime=active
active PM 0x1f221000=0x0100 (bit0 power_on)
echo auto > power/control
auto runtime=suspended, PM 0x1f221000=0x0101
```

runtime resume 单独发生（不提交 GPU job）时没有 reset timeout/AS_ACTIVE
错误；probe 仍识别到：

```text
panfrost 1f340000.gpu: mali-g52 id 0x7402 major 0x1 minor 0x0 status 0x0
[drm] Initialized panfrost 1.7.0 for 1f340000.gpu on minor 1
```

## 2. 真实工作负载失败

用 TV 上已有 Debian rootfs（`/data/debian-west`，通过 FCIE 模块挂载
`/dev/mmcblk0p26`，**不再上传/解包 rootfs**）做 chroot：

```text
insmod /lib/modules/$(uname -r)/mstar-fcie.ko
mount -o ro /dev/mmcblk0p26 /mnt/data
bind /dev /proc /sys /tmp
chroot /mnt/data/debian-west ...
```

Weston headless + GL renderer 能初始化：

```text
Using rendering device: /dev/dri/renderD129
GL version: OpenGL ES 3.1 Mesa 25.0.7-2+deb13u1
GL renderer: Mali-G52 r1 (Panfrost)
Using GL renderer
```

但一旦运行 `weston-simple-egl`，panfrost 报：

```text
panfrost 1f340000.gpu: AS_ACTIVE bit stuck
panfrost 1f340000.gpu: gpu soft reset timed out, attempting hard reset
（循环）
/proc/interrupts: panfrost-... 计数仍为 0
```

结论：**目前 GPU 仅 probe/初始化/EGL context 可用，真实 GPU job 未成功**。
后续需要继续修 GPU core/job 路径；不能把 Mesa `GL renderer` 字符串当作
硬件渲染验收。

## 3. 已排除/试验过的方向

1. **不设 dma-ranges**（物理地址直接给 GPU MMU）：同样
   AS_ACTIVE/reset timeout。
2. **dma-ranges + dma-coherent**（GPU DMA 地址 = CPU physical +
   0x20000000）：
   - 无 `dma-coherent` 时 io-pgtable 直接报
     `Cannot accommodate DMA translation for IOMMU page tables`；
   - 加 `dma-coherent` 后可以映射，但真实 job 仍 timeout。
3. **仅 dma-coherent**：同样失败。
4. **Amlogic G52 的 `GPU_PWR_OVERRIDE1` quirk**：同样失败。
5. **强制 AArch64 4K page table**（`GPU_QUIRK_FORCE_AARCH64_PGTABLE`）：
   同样失败。
6. **给页表地址也加 +0x20000000** 的实验：直接导致内核 Oops
   `__arm_lpae_map`；原因是 io-pgtable map/unmap 遍历表项时把 bus 地址当
   CPU physical 再 `phys_to_virt`。该实验已回退，未保留。
7. 厂商 `mali_kbase.ko` 参考：全模块里 0x20000000 的常量只出现在
   `mem_block_export_dma_buf`；`kbase_mmu_hw_configure` 直接写配置结构里的
   `transtab`，未见通用 +0x20000000 转换；厂商 `dma_map_sg` 使用标准
   swiotlb ops。当前更像是 **MStar GPU 还缺厂商特定 PM/GPU 初始化或
   GPU core 状态未完整恢复**，而不是简单的 page-table dma-ranges。

## 4. 仍需做的事

- 对比 Android/厂方 GPU 初始化寄存器（Android 无 `/dev/mem`，需其它方式
  或查厂方代码/二进制）与我们的 `init_registers`/`power_on` 状态；
- 排查 GPU core 真正上电/时钟：先看 probe 后为何能读 ID 但软 reset/job
  不完成，是否存在未设置的 GPU core power/override/clock gate；
- 检查 MStar 厂商 Mali 的 MMU 表格式/地址约定和 panfrost 的 `ARM_MALI_LPAE`
  路径；
- 在真实 GPU job 可用前，不把 Mesa `GL renderer` 出现作为硬件加速验收。

## 5. 当前产物

- 代码补丁更新：`patches/gpu-m7642/0001-gpu-panfrost-m7642.patch`
- 镜像（runtime PM 版本）：
  `out/m7642-gpu-rpm.img`，md5 `dcafec85ab54a28dde838a9b34c50268`
- 本记录：`notes/confirm/60-MSTAR-GPU-PANFROST-STRESS-BLOCKER-2026-12-24.md`

## 6. Round 2 追加试验

- **NS PTE bit（`IO_PGTABLE_QUIRK_ARM_NS`）**：加上后 EGL 直接无法创建
  panfrost screen，Weston 退回 `llvmpipe`；已回退，非正确方向。
- **禁用 autosuspend（delay=3600000）让 GPU 从 probe 起一直保持 active**：
  `weston-simple-egl` 仍立即触发 `AS_ACTIVE bit stuck` / soft reset timeout，
  证明失败不是 runtime suspend/resume 的电源往返造成。
- 尝试在 Android 厂方内核上用 `probeRW.ko` 读 PM 寄存器做对比时，
  当前 production Android `su` 的 capability bounding set 只有
  `0xc0`（无 `CAP_SYS_MODULE`），`insmod` 返回 EPERM；Android 侧读 PM
  寄存器对照暂时受阻，需要其它 root 通道。
- 当前最终保留的代码仍是 runtime PM 版本（clean commit `07edcf4`），
  没有把上面的实验性 quirk 留进补丁。

## 7. Android 厂内核 PM/GPU 寄存器对照（tvroot + probeRW）

通过 `tvroot.cmd` 守护以系统 root 权限加载 `probes/probeRW/probeRW.ko`
（`op=r32`，Android production build 的普通 `su` 无 CAP_SYS_MODULE），
成功取得 Android 与 mainline 的同一批寄存器窗口，文件保存在：

```text
m7642-build/logs/android-gpu-regs.txt
m7642-build/logs/mainline-gpu-regs.txt
```

主要差异（Android 活动状态 vs mainline 活动状态）：

```text
0x1f221030: 0x7       vs 0x0
0x1f221130: 0xEED9    vs 0xAC7D
0x1f221134: 0x10EF    vs 0x26D7
0x1f2211b0: 0x35      vs 0x37
0x1f2211b4: 0x0FAB    vs 0x4FAB
0x1f2211b8: 0x17      vs 0x37
0x1f2211bc: 0x18A0    vs 0x00A0
0x1f2211c4: 0x3010    vs 0x0010
0x1f2211cc: 0xC0      vs 0x00
0x1f2211dc: 0xFFFF    vs 0x0A00
0x1f2211e0: 0xFFFF    vs 0x0A00
0x1f2c2070: 0x800     vs 0x808
0x1f2c2444..450: 0x808 vs 0
0x1f2c246c: 0x8600    vs 0x8000
```

随后在 fresh mainline 上直接向这些 PM 地址写入 Android 值再跑
`weston-simple-egl`：

- `0x1f2211dc/e0`、`0x1f2211b0` 可写并保留；
- `0x1f2c2070`、`0x1f221030`、`0x1f2211c4`、`0x1f2211cc` 等写入后读回
  仍是原值/被硬件改写；
- 不论哪种写入，真实 GPU job 仍然 `AS_ACTIVE bit stuck` / soft reset
  timeout。

因此问题不是“仅差这几条 PM 寄存器”；下一步需要定位 GPU core/MMU
为什么不能执行 MMU command，或继续从厂方二进制恢复真正 GPU 时钟/
power-on 控制（而不是把 Android 活动态寄存器值简单复制过来）。
