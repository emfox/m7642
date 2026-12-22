# Android vs Linux SC/TG register difference probe (2026-12-22)

Goal: use no-eye register diffs to find what starts STGEN/SC scan.

## Method

- Android: 32-bit LD_PRELOAD probe `tools/host/andprobe/probe_dump.c`, reading
  `0x1F260000..0x1F268000` through `/dev/miomap` (read-only).
- Linux: static `tools/host/reg-dump.c` reading the same RIU range through
  `/dev/mem` on the display test image.

Dumps saved in `m7642-build/analysis/` (not committed binaries):
`android-sc-dump.txt`, `linux-sc-dump.txt`.

## Result

656 of 8192 16-bit words differed between Android running display and Linux
test image (with gflip+pnl loaded).  Key visible differences included:

| Address | Android | Linux | Note |
|---|---:|---:|---|
| `0x1F26000C` | `0x1400` | `0x3400` | bit13 difference |
| `0x1F264004` | `0x0201` | `0x0001` | SC window/config |
| `0x1F264040` | `0x2C01` | `0x2001` | SC main-window enable |
| `0x1F26407C` | `0x40F2` | `0x00E2` | bit14/bit4 difference |
| `0x1F262014` | `0x0FA7` | `0x0001` | PNL `MDrv_XC_3D_LoadReg` overwrote it to 1 |
| `0x1F26201C` | `0x0896` | `0x0000` | same 3D-table overwrite |
| `0x1F262148` | changes (STGEN) | constant `0x2202` | validated Android frame flag |

## Follow-up writes (Linux)

1. Loaded `mstar-pnl` with `apply_3d=0` so the bootloader timing values stayed:
   ```text
   0x1F262014=0x0FA7
   0x1F26201C=0x0896
   ```
   Result: GOP0/GOP2 still ~60 Hz; `0x1F262148` still 0 Hz.
2. Wrote visible SC values:
   ```text
   0x1F260018=0xF800
   0x1F264004=0x0201
   0x1F264040=0x2C01
   0x1F26407C=0x40F2
   0x1F26000C=0x1400
   ```
   Result: system alive; `0x1F262148` still 0 Hz.

## Conclusion

- The 3D load-register table was definitely clobbering bootloader timing values on
  this board, so `apply_3d=0` is an important safe mode for no-eye tests.
- Even with those timing values restored and all obvious Android SC visible-bit
  values matched, STGEN still does not toggle.
- Therefore the missing gate is not a single visible SC/TG register; it is likely
  vendor `MDrv_SC_Open/Activate` / private command-queue state or the
  `MHal_PNL_Init_XC_Clk` startup sequence.
- STGEN `0x1F262148` remains the best no-eye success indicator because Android
  normal display state has periodic changes there.


## 16. 第 7 轮补充：智能卡误命名、FICLK 与可见寄存器差异

### 16.1 `MDrv_SC_Open/Activate` 是智能卡路径，不是显示

反汇编 `_MDrv_SC_Open` 可见它调用：

```text
HAL_SC_Open
HAL_SC_SetUartInt
HAL_SC_SetUartFIFO
HAL_SC_SetSmcModeCtrl
HAL_SC_ReadRxData
```

`_MDrv_SC_Activate` 也只操作智能卡/UART 状态机。因此此前把
`MDrv_SC_Open/Activate` 当作显示启动候选是错误的；后续不要再把它们列为
显示启动动作。

显示侧相关的是 `MDrv_SC_sw_db` / `Hal_SC_sw_db` / `0x1F264xxx` 的显示配置路径。

### 16.2 `MDrv_SC_sw_db` 还调用 `Hal_SC_set_ficlk`

反汇编 `MDrv_SC_sw_db @ 0x1e8010`：

```text
MDrv_XC_MLoad_GetStatus
  -> Hal_SC_sw_db(...) 或 Hal_SC_sw_db_burst(...)
  -> Hal_SC_set_ficlk(...)   ← 当前 mstar-pnl 只回放了 Hal_SC_sw_db 表
```

`Hal_SC_set_ficlk @ 0x2277a0` 会 RMW 一个 16-bit 寄存器（按函数内基址
推导看似位于 `0x1F277xxx` 区），但直接通过 `/dev/mem` 读
`0x1F277E82` 得到 `Bus error`；该推导不可信，不能拿这个地址盲写。

因此 `mstar-pnl` 目前只复刻了 `Hal_SC_sw_db` 的 237 条表，并没有完整复刻
`MDrv_SC_sw_db` 的 FICLK/状态检查调用。这是下一步需要补齐的显示启动链。

### 16.3 可见 SC 差异全部写入后仍无 STGEN

结合 Android 只读 dump，把可见的 Android 值写入 Linux 后：

```text
0x1F260018=0xF800
0x1F264004=0x0201
0x1F264040=0x2C01
0x1F26407C=0x40F2
0x1F26000C=0x1400
mstar-pnl apply_3d=0 -> 0x1F262014=0x0FA7, 0x1F26201C=0x0896
```

结果：

```text
GOP0/GOP2 INT 正常 ~60 Hz
0x1F262148 STGEN 仍 0 Hz
```

说明当前缺的不是这些可见状态位，而更可能是：

- `MDrv_SC_sw_db` 中 FICLK/MLoad 状态相关调用；
- 或者私有 SC 命令队列/提交状态；
- 或 `MHal_PNL_Init_XC_Clk` 的安全子序列。

下一步应静态定位 `Hal_SC_set_ficlk` 的真实基址/寄存器，并在确认安全后
用串口/reg-poll 验证是否使 STGEN 变化。


## 17. FICLK 地址探测（2026-12-22 19:4x）

继续核对 `Hal_SC_set_ficlk` 的寄存器地址。

- 按 `Hal_SC_sw_db` 的绝对地址表反推基址后，得到候选地址
  `0x1F277E82`；但 Linux 测试镜像直接读该地址得到 **Bus error**，不可使用。
- 误按另一个基址计算的 `0x1F275E82` 可读为 0；写 `0x0004` 后读回仍为 0，
  写入未生效。
- 因此目前不能把 FICLK 作为可直接写入的普通 MMIO；需要进一步从
  `MDrv_SC_sw_db` 的私有状态/寄存器基址关系或 Android 注入环境中确认，
  不能继续盲写 `0x1F277xxx` 区间。

当前显示测试仍停在：

```text
GOP0/GOP2 帧节拍约 60 Hz
STGEN 0x1F262148 0 Hz
GOP 与 SC 可见状态已尝试匹配
```

待解决的关键仍是找到让 `0x1F262148` 出现周期变化的启动动作。


## 18. FICLK 16-bit 访问结果（2026-12-22 19:5x）

修正地址访问宽度后重新测试：

- 基址推导：`Hal_SC_init_riu_base` 保存的是 **PM base `0x1F000000`**（由资源 ID 300
  对应的 PM bank 提供，`Hal_SC_sw_db` 的 `0x262564` 才能落到 Android dump 的
  `0x1F262564`）。
- 因此 `Hal_SC_set_ficlk` 的 16-bit 寄存器地址是：

  ```text
  0x1F000000 + 0x277000 + 0xE82 = 0x1F277E82
  ```

- 在 Linux 测试镜像中按 **16-bit** 读写：

  ```text
  read 0x1F277E82 -> 0x0000
  write 0x0000 -> read 0x0000
  write 0x0004 -> read 0x0000
  ```

  写入没有改变读回值（不是之前 32-bit 访问造成的 Bus error）；该寄存器当前表现为
  不可写/无响应，且 STGEN 仍为 0 Hz。

结论：FICLK 调用本身不是当前 STGEN 不启动的唯一/充分原因；`MDrv_SC_sw_db` 的
`MDrv_XC_MLoad_GetStatus`、`Hal_SC_sw_db_burst` 分支和 SC 私有命令队列仍需继续确认。


## 19. ★ 找到让 STGEN 启动的单一位（2026-12-22 19:5x）

用 Android dump 值对 Linux 的 `0x1F262000` 页做分组回写并逐次 poll
`0x1F262148`，结果收敛到 **单个寄存器 `0x1F262094` 的 bit7**：

```text
Android 0x1F262094 = 0x08DB
Linux   0x1F262094 = 0x085B
差异               0x0080 (bit7)
```

实测：

```text
恢复 Linux 旧值 0x085B -> STGEN 0 Hz
写入 Android 值 0x08DB -> STGEN 约 55 Hz（800k 采样）
```

其他候选全部为否定：

- `0x1F262098=0x06E9`：单独写不启动；
- `0x1F262020/024/028/02c`（TG H/V timing）：不启动；
- `0x1F262140..0x1F262FFF` 等页内其余差异：不启动。

因此目前可以明确：

> **当前 Linux 显示链缺少的关键启动位是 `0x1F262094` bit7；
> 置位后 STGEN 帧事件开始出现（~55-60 Hz）。**

它对应 Android 正常显示态的值；该位在 `mstar-pnl` 现有表中没有写入。
下一步应把这一位做成安全的 test 模块参数，并观察在置位后 GOP 窗口/SC mux
是否真正送到面板，以及补齐 mux/命令队列是否有必要。
