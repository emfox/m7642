# 111 · vendor kernel 的 power-domain 与 DSP2 初始化边界

## 1. GPU power-domain 检查

vendor kernel ELF 中 `MDrv_SYS_PD_*` 很多，但没有 `MDrv_SYS_PD_GPU`
或类似 Mali 域。看起来最像的 `MDrv_SYS_PD_AEON`：

- 控制 `mstar_pm_base + 0x203c4c` 的 bit6 (0x40)；
- mainline 当前该寄存器读 0；
- `AEON` 在源码/笔记中是 MStar 的 AEON/PM51 复位/固件实体，不是 Mali
  GPU；字符串里有 `MDrv_SYS_LoadAeon`、`Reset Aeon`、`Enable/Disable Aeon`；
- `MDrv_SYS_PD_GOPG2` 是显示 GOP，`MDrv_SYS_PD_Audio` 只切换 audio
  power-domain bit，均不是 GPU。

因此 vendor kernel 里也没有额外的“Mali GPU power domain”可调用；GPU
电源仍应由 `mali_kbase` 的 PM/clock 回调负责。

## 2. DSP2 kernel 边界

vendor kernel 中：

```text
MDrv_SYS_GetMBoxShareMemory -> 仅向用户态粘 16 字节
MDrv_SetDram / MDrv_SetData -> 只保存全局 code/data 地址
_MDrv_PM_SetCodeDramAddr / Data -> 用户 ioctl 入口
MDrv_SYS_PD_Audio -> audio power domain bit
```

没有发现内核写 DSP2 mailbox (0x1f225520 等) 的函数，也没有发现
`MDrv_SYS_LoadAeon` 之外的 DSP2 固件加载函数。结合 Android mailbox 非零、
mainline normal/recovery 均零，最合理解释是厂方用户态 MiTV audio 中间件
通过 ioctl/共享内存写入 DSP2 mailbox；声音线需要用户态固件启动链，而非
简单内核 ALSA 驱动。

## 3. 当前

TV 当前 mainline #72；p8 stock；go2rtc/摄像头 console fallback 仍可用。
下一步 GPU 线应回到 mali_kbase 的 PM 状态机与 override/coherency 初始化
顺序；声音线需要 Android 用户态音频/firmware 资料，当前无可实现闭环。
