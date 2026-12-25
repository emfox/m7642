# 99 · base007-ns：全窗口 diff、mboot/kbase 时序检查与 override 反证

## 1. 全窗口 Android/mainline GPU 寄存器 diff

Android 通过 `probeRW addr=0x1f340000 len=0x3000 op=r32` 取 12 KiB 窗口；
mainline 用 `devmem` 循环取同窗口。共 3072 个 32-bit 寄存器，54 个差异。
差异中最重要的几项：

```text
0x1f340020 GPU_INT_RAWSTAT  Android=0x200        mainline=0x600
0x1f340028 GPU_INT_MASK     Android=0x10581      mainline=0x30081 (after soft_reset)
0x1f340034 GPU_STATUS       Android=0x9          mainline=0x0
0x1f340038 GPU_LATEST_FLUSH_ID Android=0x5e38    mainline=0x00ffffe0
0x1f340058 GPU_PWR_OVERRIDE1 Android=0x0         mainline=0x00200fff
0x1f340240 SHADER_PWRACTIVE Android=1            mainline=0 (post reset)
0x1f340260 L2_PWRACTIVE     Android=1            mainline=0 (post reset)
```

Android 的活动 JS/AS 内容在 mainline 超时 reset 后为 0 是预期的；
`GPU_PWR_OVERRIDE1` 的非零值与 Android 不同，且此前被误留在了我们
所有后续候选里。

## 2. 修正 quirk 位置并做组合

发现两个重要实现问题 / 试验结果：

- `GPU_INT_MASK=0x10581` 之前被误写到了 `panfrost_gpu_amlogic_quirk()`，
  MStar quirk 实际没有启用 Android bit10；
- MStar quirk 里的 `GPU_PWR_KEY`/`GPU_PWR_OVERRIDE1=0x200fff` 是 Amlogic
  风格试验的遗留，Android 的 override1 是 0。

后续候选：

```text
#76: 移除 MStar override1 + 回到无 START_MMU，并把 INT_MASK=0x10581
     正确放进 MStar quirk
#78: 移除 override1 + 保持 Panfrost GPU_INT_MASK=0x30081（避免 bit10）
```

两次上机都先进入 mainline（SSH 可达），随后 TV 失联；冷 powercycle 后
回到 Android。因此 **在当前 mainline power-on 序列下，把
GPU_PWR_OVERRIDE1 从 0x200fff 改成 0 会使系统失去稳定性/挂死**，即使
它匹配 Android 读数；或者必须同时有另一段缺失的 power 序列才能安全为 0。

## 3. mboot / mali_kbase 反汇编检查

- 5 MiB 的 `mboot-now.bin`/`mboot-archive.bin`/`4_mboot_ours.bin` 中
  搜索 `0x1f340000`、`0x1f2c1e0c/10`、`0x1f2c207c/247c`、`0x1f2211xx`
  均无直接地址常量；strings 里只有 GOP/PNL/LPLL/display 相关符号，
  没有 mali/GPU 初始化。mboot 本身不像是在初始化 Mali GPU；
- `mali_kbase` 的 `mstar_platform_init` -> `init_registers`；
  `mstar_pm_resume` -> `init_registers` + `power_on`；
  `power_on` 只有 PM 写、RMW、`__const_udelay`，没有显式读回/轮询；
- `kbase_pm_init_hw` 有 `GPU_STATUS(0x34)` 读和 bit7 检查（bit7 置位会
  brk），还有 0xF08/0xF0C 配置路径；`kbase_pm_wait_for_poweroff_complete`
  是 waitqueue 等待；`kbase_pm_update_state` 是核心状态机。
- 所以目前尚未在 mboot 找到 GPU/PLL 初始化；需要继续围绕
  `kbase_pm_update_state`/`GPU_STATUS`/`GPU_PWR_OVERRIDE` 的互锁和
  vendor kernel 的 PM/clock 驱动查找。

## 4. 现场

TV 经一次冷 powercycle 已恢复到 Android（`sys.boot_completed=1`）；
p8 仍是恢复后的 stock；preflight 上一次为 OK。当前 stable 候选是带
override1 的 #72/#74 路径，但 GPU job 仍 ACTIVE。
