# 258 · MIU kprotect 排除；PM51 固件是新的本机差异

## 用户提醒

`kernel/mstar-4.9` 是同系列另一个硬件的源码，只可参考，不可当作本机最终标准；
最终以 TV 本机 vendor 4.9 二进制、Android 运行态寄存器和 mainline 实测为准。

## MIU kprotect 实测

Android 与 mainline 的 MIU0 protect 寄存器相同：

```text
0x1f603400 = 0x00001007   (MIU_PROTECT_EN 等)
0x1f603404 = 0x00001000
0x1f603600 = 0x00000000   (MIU1)
```

在 mainline 上把 0x1f603400、0x1f603600 写 0 后：

```text
0x1f603400 = 0
Panfrost null job 仍 JS0_STATUS=0x8 ACTIVE，JOB raw=0
```

因此 MIU kprotect 不是根因。

## PM51 / pm_path 新差异

vendor Android cmdline：

```text
pm_path=/vendor/tvconfig/config/PM.bin
RTPM_INFO=1,0x43FF0000
```

`/vendor/tvconfig/config/PM.bin` 存在（65536 bytes）。vendor 4.9 内核有
`MDrv_PM_CopyBin2Sram`、`MHal_PM_CopyBin2Sram` 等符号，PM51 SRAM 由 BDMA 从
DRAM 拷贝。

mainline cmdline 没有 `pm_path`：

```text
console=tty0 console=ttyS0,115200n8 earlycon m7642_emac_late cma=32M
```

mainline 也没有 MStar PM51 驱动。Android 运行态 PM 0x201210/214 是 BDMA 源地址
状态（0x5200/0x62d），mainline 是 0x1000/0x2640，说明 PM51 固件/BDMA 状态不一致。

PM51 是否管理 GPU 电源/PLL 尚未证明；同系列 4.9 源码 PM 代码未出现 GPU/Mali
字符串，但本机 PM.bin 是二进制，不能据此排除。

## 下一步

优先验证“mainline 缺少 PM51 启动状态”是否导致 GPU job 不执行：可考虑最小
PM51 固件加载/模拟 Android 的 PM.bin+BDMA 流程，或通过能保留 PM51 SRAM 的启动
路径对照。仍需以本机 vendor 二进制/寄存器为准。

TV 当前 Android，full-cap su 保留。
