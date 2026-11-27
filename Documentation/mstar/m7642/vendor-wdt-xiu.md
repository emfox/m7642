# 厂方内核里的两个"救命块"：WDT 与 XIU timeout（2026-11-27 反汇编所得）

> 来源：把设备上的厂方模块拉下来反汇编（都**带符号**，不用猜地址）：
> `/vendor/lib/modules/utpa2k.ko`（25 MB，WDT/定时器/STR 驱动都在里面）、
> `mik.ko`（MI 层，`MI_WDT_Open` 等）、`misck.ko`。
> 拉取方式（adb pull 常常失败，用 cat 更稳）：
> `adb shell "su -c 'cat /vendor/lib/modules/utpa2k.ko'" > utpa2k.ko`
> 反汇编：`aarch64-buildroot-linux-gnu-objdump -d --start-address=0xADDR --stop-address=0xEND utpa2k.ko`

## 一、WDT：真的存在，而且**能用**（本轮最重要的发现）

厂方用**用户态**喂狗：Android 里有个线程就叫 `WdtHeartBeatTas`（`ps -AT` 可见），
内核日志里还能抓到 `_MI_WDT_GetHandle: Handle is Not open, please Call MI_WDT_Open`
—— 所以 `wdt-beacon.md` 里"WDT 不咬"的结论是**寄存器找错了**，不是没有狗。

### 寄存器图（`utpa2k.ko` 的 `HAL_WDT_*`，基址 = RIU 0x1F000000 + 0x6000）

| 偏移 | 宽度 | 含义 |
|---|---|---|
| `+0x0000` | byte | **喂狗（kick）** —— `HAL_WDT_Clear()` 写 1 |
| `+0x0008` | byte | bit0 = "上次复位是看门狗干的"（只读语义，写 1 清除，`HAL_WDT_ClearRstFlag`） |
| `+0x0010` | u16 | 超时计数**低 16 位**（`HAL_WDT_SetTimer_ms`：`ms * 12000`） |
| `+0x0014` | u16 | 超时计数**高 16 位** |

- `HAL_WDT_IsEnable()` = 读 `+0x10 / +0x14` 拼成 32 位，**非零就算启用**；
- `HAL_WDT_Start()/Stop()` 是空桩（直接 `return 1`）；
- 时基 **12 MHz**（12000 tick = 1 ms）。

实测佐证：Android 运行时读 `0x1F006000` 一带，`+0x10/+0x14 = 0x0e00/0x0727`
⟹ `0x07270e00` tick = **9999.7 ms**，正是厂方 10 s 的狗。

### 用起来的效果（本仓 `probes/initramfs-init.c` 的 `wdt_arm_ms()`）

`/init` 从 `/dev/mem` 写超时（不再喂狗）：

```
w[0x6008/2] = 1;                       /* 清"上次是狗咬的" */
w[0x6010/2] = ticks & 0xffff;          /* 超时低 16 位 */
w[0x6014/2] = ticks >> 16;             /* 超时高 16 位 */
w[0x6000/2] = 1;                       /* 装载计数器，之后不再写 */
```

实测（`wdt1`：5 s；`wdt2`：4 s）：**盒子在超时点自己复位**，约 20–26 s 后回到 Android。
命令行开关 `m7642_wdt_ms=N`（另有 `m7642_wdt_wait` 让它自证"狗没咬"）。

⚠ **代价：WDT 复位会丢 DRAM**（`0x23081000`/`0x23090000` 复位后全零），
和 AEON 软件复位（DRAM 保留）**不一样**。所以：

- 要**数据**（traceback/里程碑）→ 用 AEON 复位（用户态写 RIU，见 `CHANNEL.md`）；
- 要**从硬挂里自己爬回来**（不需要数据）→ 用 WDT。

### 于是硬挂的自动恢复成立（本轮第二次实测）

同一颗镜像、同一套 mt76 模块（一定会硬挂）：

| 镜像 | 命令行 | 结果 |
|---|---|---|
| `mt76xiu` / `mt76xiu2` | 只装 XIU 探测器 | **NO RETURN**（80 W，得人工拔电） |
| `mt76wdt` | `m7642_wdt_ms=20000` | ✅ **RETURNED +44 s / +53 s（2/2）** —— 挂死后自己复位回 Android |

⟹ 以后**挂死一轮 ≈ 1 分钟**，不再需要插座/红外介入。

## 二、XIU（总线）超时：有硬件块，但**救不了这次硬挂**

厂方源码 `drivers/mstar2/drv/xiu/mdrv_xiu.c`（4.9 树里就有）实现了一个总线超时探测器，
**默认关闭**，要命令行加 `xiu_timeout_enabled`（Android 的 cmdline 里没有 ⟹ 没开）。

| 偏移（RIU + ） | 宽度 | 含义 |
|---|---|---|
| `0x200200` | u16 | 使能（写 1） |
| `0x200250/254/264/26c/274` | u16 | 五个口的阈值（厂方全写 `0xffff`） |
| `0x200204` | u16 | 状态 |
| `0x200224` / `0x200228` | u16 | 出错地址高 / 低 |

中断：厂方 DT `xiu_timeout_int { interrupts = <0x0 0x53 0x4> }` ⟹ **GIC SPI 83，高电平**。
厂方 ISR 打 20 行然后 `BUG()`。

本仓实现：`arch/arm64/kernel/m7642-xiu.c` + DT 节点 `xiu-timeout@1f200200`，
开关 `m7642_xiu`（自测另加 `m7642_xiu_test`）。

**实测（两发）**：挂上探测器再跑 mt76 全量加载 —— **仍然 NO RETURN**。
把 ISR 从 `panic()` 改成"只记录"再跑一发，**还是 NO RETURN**。

⟹ 结论（限定条件写清楚）：**按厂方这套配置（26 个 0xffff 阈值 + SPI 83），XIU 超时
既没把卡住的访问变成 abort，也没让内核活下来**。剩下两种可能没排除：
(1) 这颗 UHC 的卡死点不在 XIU 的覆盖范围内（比如 MIU/GIC 侧而不是 RIU 侧）；
(2) 中断号/阈值不对（我们注册时拿到的 virq 是 14，不是直的 115，值得再核对）。
证据不足以下"XIU 无用"的定论，但**当前配置下无效**是两发实测。

## 三、方法学备注

- 厂方模块**带符号**，这是这颗 SoC 上最便宜的情报来源。`readelf -sW` 找函数地址，
  `objdump --start-address/--stop-address` 只看那一段（25 MB 的 .ko 全量反汇编要几分钟）。
- 用 `strings | grep -i wdt` 先定位模块，再 `readelf` 找实现，最后才反汇编 —— 顺序反了会浪费很多时间。
