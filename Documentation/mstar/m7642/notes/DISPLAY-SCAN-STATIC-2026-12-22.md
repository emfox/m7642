# Display/TCON 静态分析（phase 0，2026-12-22）

目标：先在不写寄存器、不上板的前提下，找出“GOP/SC 没有开始扫描/没有输出”
最可能缺少的初始化步骤，并给出下一次有边界的实验。

依据：

- 实际 M7642 vendor HAL 源码：
  `reference/m7642-hal/mhal_graphic.c`,
  `reference/m7642-hal/mhal_graphic_reg.h`,
  `reference/m7642-hal/mhal_gflip.c`,
  `reference/m7642-hal/mhal_gflip_reg.h`
- 实际 M7642 Android 模块：
  `tools/tv/kernel-lab/vendor-modules/modules/utpa2k.ko`
- 当前 Linux 显示代码：
  `m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-gflip.c`,
  `mstar-pnl.c`, `mstar-pnl-tables.h`
- 既有实测结论：
  `notes/DISPLAY-CONCLUSION-2026-12-07.md`,
  `notes/display-android-flow.md`,
  `notes/RUNBOOK-display.md`

## 1. 当前已知状态

- mboot 能点亮面板并留下 logo 帧；面板/TCON 本身不是坏的。
- `mstar-pnl` 可以回放 `Hal_SC_ip_Init_for_internal_timing` 和
  `Hal_SC_sw_db`，能令 GOP_INT 出现 60 Hz 节拍；但屏幕内容仍未变成
  Linux 的 framebuffer。
- `mstar-gflip` 已经实现了 `_HAL_GOP_Init`、窗口显示、scaler、commit、
  mux trigger、OSD mux enable 的一部分，但还没有让 GOP 进入“取数并输出”
  的完整 vendor 初始化。
- DWIN/DIP capture 在厂方 HAL 中是空桩，因此没有软件闭环；显示验证目前
  仍依赖屏幕/串口观测。

## 2. 最强候选：当前驱动缺少 `MHal_GRAPHIC_InitGopPart` 的写序列

vendor M7642 源码 `mhal_graphic.c:603` 的
`MHal_GRAPHIC_InitGopPart(u8GOPNum)` 在 `_HAL_GOP_Init` 之后执行：

1. 对目标 GOP 实例的 `GOP_4G_CTRL0` 置 bit15；
2. 对目标 GOP 实例的 `GOP_4G_MULTI_ALPHA` 置 `GOP_OP_VDE_SEL`（bit10）；
3. 对目标 GOP 实例的 `GOP_4G_BANK_FWR` 置 `GOP_PIXEL_BASE_EN`（bit7）；
4. 解除目标 GOP 的时钟 disable：
   - GOP0：`GOP_GOP0CLK` bit0 清零；
   - GOP1：`GOP_GOP0CLK` bit8 清零；
   - GOP2：`GOP_GOP2CLK` bit0 清零；
5. 调用 `MHal_GOP_SetPipeDelay()`，最后按 GOP_MUX 映射调用
   `MHal_GOP_SetOSDBEnable()`。

当前 `mstar-gflip.c` 的 `mstar_gflip_init()` 只复刻了 `_HAL_GOP_Init`；
`mstar_gflip_osd_mux_enable()` 对应第 5 步的 OSD enable，但没有复刻
第 1–4 步，也没有写 GOP clock 和 `GOP_4G_MULTI_ALPHA`。`mstar_gflip_show()`
只设置窗口寄存器，不能替代这两条全局/实例级使能。

特别注意：

- 源码里的 GOP 时钟是 **GOP 实例自己的 clock gate**（`GOP_GOP0CLK` /
  `GOP_GOP2CLK`），不是 panel 的时序时钟；
- `GOP_4G_BANK_FWR` 的 `GOP_PIXEL_BASE_EN` 在源码注释中直接写着
  “enable pixel mode”；
- `GOP_4G_CTRL0` bit15 与 `MULTI_ALPHA` 的 VDE select 也都在
  `InitGopPart` 中，不在 `_HAL_GOP_Init` 中。

这组缺失项与“window 寄存器已经写了、时钟/像素基址模式却没打开”的症状
最吻合，应作为第一个最小实验。

## 3. 实际 `utpa2k.ko` 里还有更新的 GOP→SC 使能路径

实际 M7642 模块比参考源码新，除了上面的 `InitGopPart` 序列，还包含：

- `HAL_GOP_SetGOPEnable2SC` @ `0x387918`；
- `HAL_GOP_SetGOPEnable2Mode1` @ `0x386c70`；
- `MDrv_GOP_SetGOPEnable2SC` @ `0x376560`。

调用关系（由 `utpa2k.ko` 反汇编得到）：

```text
Ioctl_GOP_Init @ 0x35a238 -- call MDrv_GOP_SetGOPEnable2SC (gop, 1) @ 0x35ab0c
Ioctl_GOP_SetDst                    -- call MDrv_GOP_SetGOPEnable2SC
Ioctl_GOP_SetProperty               -- call MDrv_GOP_SetGOPEnable2Mode1
```

`MDrv_GOP_SetGOPEnable2SC` 的参数是 GOP index（0–4）和 enable 值，
底层 `HAL_GOP_SetGOPEnable2SC` 按每个 GOP 分支读写 GOP 的 16 位寄存器。
当前 Linux `mstar-gflip.c` 没有对应的调用。

因此第二候选不是“窗口地址不对”，而是：

> GOP 的 window/初始化虽然已写，但没有把 GOP 输出接到 SC，或者没有打开
> GOP 的 pixel/output enable。

这一条需要继续静态解码 `HAL_GOP_SetGOPEnable2SC` 的实际寄存器 bit，不能
凭函数名直接写寄存器。

## 4. `HAL_SC_SetDisplay_Start_Mode` 不是第一优先

实际 `utpa2k.ko` 中：

```text
HAL_SC_SetDisplay_Start_Mode @ 0x233248
  写 0x1F26407C bit5（0x20）
```

但调用者只有：

```text
MDrv_XC_Set420ModeUserEnable
_MDrv_XC_SVP_MirrorModeDetection
```

它看起来属于 420/mirror 模式路径，而不是正常启动扫描路径。因此先不改
`0x1F26407C`，避免把“模式切换”误当“扫描启动”。

## 5. 下一次上板实验的最小顺序

所有实验前确认板子能回 Android，串口可用；每次只开一个变量。

### 实验 0：基线

- 不加载 `mstar-pnl`、不加载 `mstar-gflip`，记录 `GOP_INT`、屏幕状态；
- 只加载 `mstar-pnl`（其 timing + sw_db 已能产生 60 Hz 节拍），记录 GOP_INT；
- 仍应只是已有 logo/静态画面，不能据此说 GOP 内容已输出。

### 实验 1：补 `InitGopPart` 的四个缺失项

在 `mstar-gflip` 的初始化 sequence 后增加：

```text
CTRL0 bit15
MULTI_ALPHA bit10
BANK_FWR bit7
GOP clock disable bit clear
```

不先改 `HS_PIPE`，不先改 `0x1F26407C`、不先改 mux 数量。
判据：

1. GOP_INT 是否仍有 60 Hz；
2. 屏幕是否从 logo 变为我们 framebuffer 的内容；
3. 若挂机，记录“写到哪一项”前停止，回 Android。

如果 GOP clock/像素模式就是这个缺口，这一组应该产生第一个可见变化。

### 实验 2：再补 GOP→SC enable

若实验 1 仍无内容，再静态解码并加入：

```text
MDrv_GOP_SetGOPEnable2SC(index, 1)
  -> HAL_GOP_SetGOPEnable2SC
```

必须先把它展开成具体寄存器 bit，再上板；可以先在用户态探针/安全只读
工具中读取前后值，不直接做盲写。

### 实验 3：最后才考虑 SC start bit / HS_PIPE

- `0x1F26407C bit5` 只在确认 420/mirror 路径之外仍需要时测试；
- `HS_PIPE` 当前 `mstar-gflip` 有意不写，因为 vendor 公式在本板与
  bootloader 的 `0x1FF2` / `0x011C` 不一致；先保持 bootloader 值；
- 任何新寄存器写前先读旧值并保存，避免重现 60 Hz 盲脉冲导致的挂机。

## 6. 结论

phase 0 的静态证据把最可能的缺口排成：

```text
第一：mstar-gflip 缺少 MHal_GRAPHIC_InitGopPart 的
      CTRL0 bit15 / MULTI_ALPHA bit10 / BANK_FWR bit7 / GOP clock enable
第二：实际 utpa2k 中的 GOP->SC enable 路径
第三：SC 的 Display_Start_Mode bit5（当前证据显示不是正常启动路径）
```

下一步是准备一个 **只增加实验 1 四项** 的测试 patch，在不改其它显示
mux/格式/时序的前提下上板验证。暂不在本次静态阶段修改运行中内核。


## 7. Phase 1 测试 patch（2026-12-22 晚）

已在临时 worktree `kernel/display-phase1`（分支 `display-phase1`，基于
`serial-console-20261220`）准备第一个最小实验 patch：

- 在 `mstar_gflip_probe()` 的 `mstar_gflip_init()` / `SetDstPlane` / blending
  之后，按 vendor `MHal_GRAPHIC_InitGopPart()` 增加：
  - `G_CTRL0` bit15；
  - `G_MULTI_ALPHA` `G_OP_VDE_SEL`（bit10）；
  - `G_BANK_FWR` `G_PIXEL_BASE_EN`（bit7）；
  - 清除目标 GOP 的 clock disable bit（GOP0/GOP1：0x1F201700 bit0/bit8；
    GOP2：0x1F201704 bit0）。
- 通过 `mstar-gflip.init_gop_part=0/1` 可单独关闭/打开这组写，方便做 A/B。
- 编译对象通过；尚未上板，未改 `HS_PIPE`、`0x1F26407C`、mux 或几何。


## 8. Phase 1 首次上机记录（2026-12-22 18:4x）

- 用 `base006-ns` + `display-phase1` worktree 构建了模块化测试镜像
  `m7642-disp-phase1.img`（md5 `09e533b5e6e6f091cbb42f58fd0b9910`；kernel
  `5ceeca6e2330`），配置为 `CONFIG_FB_MSTAR_GFLIP=m`、
  `CONFIG_FB_MSTAR_PNL=m`。
- 首次加载发现 `mstar-gflip` 的 `devm_ioremap_resource()` 返回 `-EBUSY`：
  `platform_device_register_simple()` 已把 `0x1f200000-0x1f27ffff`
  插入 iomem resource tree，driver 再请求同一区就是双重申请。
  测试分支用 `devm_ioremap()` 改为不重复 claim（commit `5ceeca6e2330`）。
- 重新构建后启动 base006-ns，SSH 正常；先加载 `mstar-gflip enable=1`：

  ```text
  mstar-gflip ... InitGopPart: gop2 CTRL0 bit15, VDE, pixel-base, clock enabled
  mstar-gflip ... framebuffer 1920x1080 stride 7680 at 0x24e00000
  mstar-gflip ... osd: gop2 serves mux0, raised bit15 (0x1f260018 |= 0x8000)
  mstar-gflip ... scaler 1920x1080 -> 3840x2160 (ratios 0x800/0x800)
  ```

  再加载 `mstar-pnl.ko`，系统仍可 SSH；`GOP_INT` 在
  `0x000040bb` 与 `0x000000bb` 之间变化，`STGEN` 读到 `0x00002002`，
  未出现 panic/Unable。

- 当前状态：driver 已进入 `InitGopPart` 并保持系统运行；**屏幕最终内容
  尚未由人眼确认**。下一步需要观察屏上是 mboot logo 还是 framebuffer
  内容；若仍为 logo，再进入 GOP→SC enable / HS_PIPE 候选。


## 9. Phase 1 结果：无可见变化（2026-12-22 18:5x）

- 使用修复资源冲突后的镜像，在 base006-ns 上启动成功并保持 SSH；
- 先加载 `mstar-gflip enable=1`，再加载 `mstar-pnl`；
- gflip 成功打印 `InitGopPart` 四项使能、framebuffer、OSD mux、scaler；
- GOP_INT 在 `0x40bb` 与 `0x00bb` 间变化；
- **屏幕仍是用户描述的一半 mboot logo、一半雪花残留，内容未改变**。

因此：单独补 `MHal_GRAPHIC_InitGopPart` 的 CTRL0/TINT/VDE/pixel-base/clock
四项不足以让面板显示 Linux framebuffer。下一步按报告进入 GOP→SC enable / SC
端口使能候选，而不是继续改格式/窗口。

附加发现：

- `mstar-gflip` 用 `devm_ioremap_resource()` 会因 `platform_device_register_simple`
  已插入 resource 而返回 `-EBUSY`；实验分支已改用 `devm_ioremap()`。
- 读当前寄存器：`GOP_MUX=0x42`、`GOP_MUX2?@0x1f2405f4=0`、
  `0x1f260018=0xd800`、`0x1f264040=0x2001`、`0x1f26407c=0xe2`；
  `0x1f260088..94` 全 0。`0x1f26407c bit5` 已为 1，故不是第一候选。


## 10. SC mux 与 PNL XC clock 结果（2026-12-22 19:0x）

### SC main-window 路由写入

在 gflip + pnl 已加载、系统 SSH 正常的测试镜像上，写入 Android 运行态值：

```text
0x1F201754 = 0x0000000C
0x1F205C04 = 0x00000630
0x1F264040 = 0x00002C01
```

写后系统仍 SSH 可达；屏幕用户复核仍为 **一半 mboot logo、一半雪花残留**。
因此单纯写这三项不足以接通 GOP 到面板的可见帧。

### PNL 时钟表

为验证缺失的 `MHal_PNL_Init_XC_Clk`，在临时模块中让
`mstar-pnl.apply_clock=1` 时先应用 93 条时钟表；模块已编译并传输到板子上。
加载该模块后 SSH 立刻失联，确认了此前的风险记录：

```text
apply_clock=1 -> 板子不可达
```

随后 powercycle 回 Android，板子恢复正常；该参数保持默认 0，不再在未准备
好的状态下单独执行。

### 当前候选更新

- InitGopPart 四项：无变化；
- SC main-window 三寄存器：无变化；
- PNL XC clock 表：会挂机，暂不单独用；
- 下一步优先做 **SC 输入源/mux 槽位与显示引擎启动状态** 的静态/受控分析，
  先确认哪个 GOP 实例/SC mux 槽真正接到面板，再决定是否写入其它时钟配置。


## 11. SC main-window mux 静态解码（2026-12-22 19:2x）

`utpa2k.ko`：

```text
Hal_SC_mux_set_mainwin_ip_mux @ 0x222b40
   参数 w1 = window，w2 = mux
   -> 0x1F205C04 byte: 低位保留，bits[7:4] = window
   -> 0x1F201754 byte: 保留其它位，bits[5:2] = mux
   同时写 SC instance private queue state:
     private+0x5442 命令下标递增
     private+0x5446/0x544A/0x544C 等命令/状态字段
     command word 0x102e02
```

`Hal_SC_mux_dispatch @ 0x22323c` 按 source 类型分派到：

```text
mainwin  -> Hal_SC_mux_set_mainwin_ip_mux
SC2      -> Hal_SC2_mux_set_mainwin_ip_mux
subwin   -> Hal_SC_set_subwin_ip_mux
DIP      -> Hal_SC_mux_set_dipwin_ip_mux
ADC      -> Hal_ADC_set_mux
```

结论：

- `0x1F201754[5:2]` 是 mux 槽位，`0x1F205C04[7:4]` 是窗口号；
- 但 vendor 函数不是只写这两个字节，它还把 **SC 私有命令队列** 推进一格并写入
  `0x102e02` 命令/状态；
- 当前 Linux 直接写这两个寄存器，虽然读回值正确，但没有对应的 SC 私有命令队列
  状态和后续消费动作。Android 运行态 `0x0C/0x0630` 的直写实验无变化，与“仅写
  寄存器不等于完成 vendor 的 SC mux 请求”一致；
- 因此下一步若继续 SC 路径，应查明该命令队列是纯软件状态还是硬件 mailbox；
  如果只是软件状态，就改用 `MDrv_SC` 的激活/提交路径，而不是继续盲写寄存器。
  **（2026-12-23 12:1x 细化见 §99：队列只在 MDrv_XC_OPTEE_IsAnyPipe_Active 为真时
  写入；为假时 vendor 函数本身也只写寄存器。因此“缺队列”不能单独解释直写无效。）**


## 12. 无需肉眼的寄存器测试（2026-12-22 19:1x）

编译了静态 `reg-poll`（`tools/host/reg-poll.c`，aarch64）并在测试镜像上读取
显示状态。关键结果：

```text
测试镜像：base006-ns + gflip/pnl 模块
```

- 加载 `mstar-gflip enable=1` 后：
  - `0x1F240420`（GOP_INT）有周期性变化；
  - `0x1F262148`（STGEN 帧标志）在 2M 次采样中 0 次变化；
  - `0x1F262004/014/018/01c`、`0x1F264004/07c`、`0x1F260018`
    在 2M 次采样中均 0 次变化。
- 加载 `mstar-pnl` 后：
  - `GOP_INT` 在 2M 次采样中约 14 次变化；
  - `0x1F262148` 仍 0 次变化；
  - 其它 timing/SC 寄存器均保持不变。
- 卸载 `mstar-pnl`、保留 `mstar-gflip` 后：
  - `GOP_INT` 仍变化（约 13 次/2M）；
  - `0x1F262148` 仍 0 次变化。

结论：

1. **GOP_INT 有活动不等于 SC/STGEN 已经在扫描**；
2. 当前状态下 `0x1F262148` 没有帧节拍，说明 display engine/STGEN 仍未进入
   扫描状态；
3. 后续验证应优先使用 `0x1F262148` 的周期性变化作为无需人眼的判据，
   而不是只看 GOP_INT；
4. 需要继续查 `MDrv_SC_Open/Activate`、SC 私有命令队列和 `STGEN` 启动寄存器，
   而不是继续调窗口内容。


## 13. no-eye 判据修正（2026-12-22 19:3x）

`reg-poll` 加入采样时间/速率统计后重新测量，结果修正了前面的一个推论：

- 未加载任何显示模块时，`0x1F240420`（GOP0_INT）已在
  `0x00bb <-> 0x40bb` 间变化，实测约 **61.5 Hz**；
- 加载 `mstar-gflip` 后，`0x1F241020`（GOP2_INT）也约 **58-64 Hz**；
- 卸载/加载 `mstar-pnl` 不改变 GOP_INT 的 60 Hz 左右节拍；
- 与此同时 `0x1F262148`（STGEN 状态）始终为 `0x2202`，**0 Hz**。

因此：

1. **GOP_INT 60 Hz 不是 mstar-pnl 特有的启动证据**；它可以是 bootloader 已有的
   GOP 帧节拍。不能用它单独证明面板正在接收新帧。
2. `0x1F262148` 不变化，说明当前状态不能确认 STGEN/面板扫描在输出新帧；它适合作为
   后续 no-eye 判据之一，但仍需和 GOP 帧节拍分开看。
3. 之前“mstar-pnl 把 GOP_INT 从 idle 变成 60 Hz”的结论要回收；当时看到的
   `0x1F240420` 是 GOP0，而我们的 gflip 驱动的是 GOP2。GOP0 baseline 本来就在跳。
4. 真正的目标仍是让 **STGEN/SC 输出新帧**；GOP 内部帧节拍不是充分条件。

下一步 no-eye 验证应同时记录：

```text
0x1F240420 / 0x1F241020  GOP 帧节拍
0x1F262148               STGEN 状态
0x1F262004/014/018/01c   timing 状态
SC mux 与 OSD enable 值
```


## 14. UART 无眼状态心跳（2026-12-22 19:2x）

在 `mstar-pnl` 中加入可选 `status_probe=1`：1 ms hrtimer 采样 GOP0/GOP2/STGEN，
每 1000 个样本按真实经过时间输出一次到内核日志/串口。`sw_db` 的逐帧日志降为
`pr_debug`，避免刷屏。

串口捕获（不依赖 SSH、不看屏幕）：

```text
mstar-pnl: status GOP0=0x40bb GOP2=0x00bb STGEN=0x2202 changes=240/240/0 ms=3997 hz=60/60/0
mstar-pnl: status GOP0=0x40bb GOP2=0x00bb STGEN=0x2202 changes=240/240/0 ms=4008 hz=59/59/0
```

即：

```text
GOP0/GOP2 约 60 Hz
STGEN 0 Hz
```

这确认了 UART 可以作为**无需人眼**的观测通道；后续每次候选改动都可以只抓
串口日志看 GOP0/GOP2/STGEN 的变化率，同时记录是否出现 panic。
仍不能从 UART 直接读出“像素内容”，只能判断事件/状态是否变化。


## 15. Android 侧只读探针：验证 STGEN 判据（2026-12-22 19:3x）

使用 32-bit freestanding Android probe（`tools/host/andprobe/probe_stgen.c`）
经 `LD_PRELOAD` 注入 Android 的用户态进程，拿到与 Linux 侧同样的寄存器：

```text
Android:
0x1F240420 GOP0_INT  changes > 0
0x1F241020 GOP2_INT  changes > 0
0x1F262148 STGEN      changes > 0   （约 0x51 次/采样窗口）
0x1F262004            constant 0xF81D
0x1F262014            constant 0x0FA7
0x1F264004            constant 0x0201
0x1F264040            constant 0x2C01
0x1F260018            constant 0xF800
```

Linux 侧把对应 Android 差异值也写入后：

```text
0x1F260018=0xF800 | 0x1F264004=0x0201 | 0x1F264040=0x2C01
0x1F201754=0x000C | 0x1F205C04=0x0630
```

系统仍存活，但：

```text
0x1F262148 STGEN 0 Hz（0x2002 恒定）
```

结论：

- **`0x1F262148` 是已由 Android 正常显示态验证过的 no-eye 判据**：
  Android 有变化，我们的 Linux 无变化；
- `0x1F260018` bit13、`0x1F264004` bit9、SC mux 等表中差异**不是**
  让 STGEN 启动的充分条件；
- 现在可以把“STGEN 是否出现周期变化”作为候选修改是否真正推进显示引擎的
  第一道无眼判据，而不需要人眼看屏幕。


## 16. `start_tg` 集成与 UART/no-eye 验证（2026-12-22 19:5x）

已在测试分支 `mstar-pnl` 增加参数：

```text
mstar-pnl.start_tg=1
```

加载时在 timing/sw_db 回放后执行：

```text
0x1F262094 |= 0x0080
```

实测（测试镜像 kimage md5 `427b6b...`, 镜像 md5 `4b592e...`）：

```text
insmod mstar-gflip enable=1
insmod mstar-pnl apply_3d=0 start_tg=1 status_probe=1

0x1F262094 = 0x08DB
STGEN 0x1F262148: 约 53-71 Hz（短采样）
UART heartbeat:
  GOP0=60 Hz GOP2=60 Hz STGEN=60 Hz
```

这是第一次让 Linux 侧 STGEN 连续运行，且不依赖人工看屏幕。

同时把 Android 可见的 OSD/SC 值写入后：

```text
0x1F260018=0xF800
0x1F264004=0x0201
0x1F264040=0x2C01
0x1F26407C=0x40F2
0x1F201754=0x000C
0x1F205C04=0x0630
0x1F26000C=0x1400
```

STGEN 保持运行；`0x1F260438` 仍为 `0x0001`（Android 为 `0x8010`），
说明这仍不是已验证的“面板内容正确”判据。

下一步需要在 STGEN 运行的基础上确认 GOP/SC 内容是否真正到达面板；
无眼判据目前只能确认时序运行，内容仍需视觉或未来可用的 capture。


## 17. 用户视觉交叉验证与两个面板半区（2026-12-22 20:0x）

本轮在无眼寄存器结果之外，用户报告了关键视觉结果：

1. 写完 Android 的 `0x1F262000` 整页差异，并且 STGEN 运行：
   **仍是半 logo 半雪花**。
2. 写入 Android 的 SC mux/OSD 可见值后：
   **仍是半 logo 半雪花**。
3. 把 `0x1F260000..0x1F267000` 全部剩余差异写入后：
   **仍是半 logo 半雪花**。
4. 改用 `gop_instance=0`、`flips_per_sec=30`、STGEN 运行：
   **黑屏**。
5. 再把 0x24e00000 的 32bpp 四象限图案写入：
   **雪花面积扩大并伴频闪**。
6. 将 GOP0 window0 设成 16bpp（CTRL0=0x0091，即 YUV422）：
   **logo 背景从黑变全屏紫红**。
7. 把 GOP0 的 CTRL0 改成 0x0011（RGB565 fmt1）：
   **画面不变，但整屏像加粉红/紫红滤镜**。
8. 只开 OSD bit15（GOP2 mux0）：
   **黑屏**。
9. 只开 OSD bit14（GOP0 mux1），GOP0 window0 为 RGB565、0x24e00000：
   **仍是半 logo 半雪花，但雪花颜色由粉白变成绿白混杂**。

结论：

- GOP0 window0 确实影响可见面板，且是重要的显示输出路径；GOP2 单独只有黑屏。
- 0x24e00000 的图案会改变雪花区域颜色，说明至少下半/部分区域正在读这块 buffer。
- 像素格式是核心问题之一：vendor GFLIP 枚举中 `RGB565=1`、`YUV422=9`，
  旧代码把 16bpp 写成 9 是错的；已修正测试分支为 fmt=1。
- 画面仍不是干净的四象限，说明还需要解决：
  - GOP 实际扫描的 buffer/stride/geometry；
  - 是否只有下半屏由 GOP0 window0 驱动（此前 §22 的结论）；
  - 上半屏 logo 来源（可能仍是锁存/另一条输出路径）；
  - OSD mux 选择与窗口/缩放参数。

此外，STGEN 基线修正：

```text
无模块启动：0x1F262148 约 58-64 Hz（bootloader 已在跑）
加载 mstar-gflip 后：仍约 59 Hz
加载 mstar-pnl（apply_3d=0）：变成 0 Hz
写 0x1F262094 bit7（start_tg=1）：恢复约 55-60 Hz
```

所以 bit7 的意义是 **pnl 回放后重新启动 TG**，不是从系统上电开始唯一的运行条件。


## 18. 无模块基线与 GOP0 窗口（2026-12-22 20:1x）

重新冷启动测试镜像、不加载任何显示模块时读取 GOP：

```text
GOP_MUX = 0x42
OSD enable 0x1F260018 = 0xD800

GOP0 window0:
  CTRL0       = 0x0091  (enable=1, fmt=9, 16 bpp)
  RBLK        = 0x24E00000
  HEND/VEND   = 1920 / 1080
  PITCH       = 1920
  SIZE        = 0x003F4800

GOP2 window0 = 全 0（所有字段）
```

因此 **bootloader 基线使用 GOP0 window0**，不是 GOP2；
GOP0 指向 `0x24E00000`，格式字段是 0x91（16bpp）。

在这种基线状态下：

- 向 `0x24E00000` 写入 16bpp 四象限图案；
- 连续 kick `0x1F240604`（RBLK_L 0↔4）触发；
- 屏幕仍为半 logo 半雪花。

这进一步说明：

1. 仅写 GOP0 window0 的地址/缓冲并不足以让面板更新；
2. bootloader 的 GOP0 虽然窗口寄存器使能，但还需要 GOP 初始化/提交动作；
3. `mstar-gflip` 加载后才会改变可观测行为：`gop_instance=0` + `flips_per_sec=30`
   会让雪花区域变化，`gop_instance=2` 单独则黑屏。

## 19. 4K 全屏窗口测试（2026-12-22 20:2x）

尝试绕开 1080p→4K 缩放：

- 使用 `gop_instance=0`（GOP0 window0）；
- buffer 改到 `0x30000000`，写入 3840x2160、32bpp 四象限；
- window 设为 3840x2160、ARGB8888、pitch 3840、1:1 缩放；
- OSD 仅开 GOP0 mux bit14。

结果用户报告：**“扩大化的雪花”**，仍不是四象限。

因此当前问题不只是 1080p/4K 缩放，至少还包括：

- GOP0 实际取数/像素解释仍与预期不符；
- 可能只驱动了面板的部分区域（此前观察到的面板半区现象）；
- 仍需确认 GOP 输出与 SC/TCON 的完整对应关系。


## 20. ⚠ 启动路径差异：最近测试的是 recovery 路径（2026-12-22 20:2x）

重新对照两种启动路径的基线窗口：

| 路径 | bootloader 可见窗口 | 地址 |
|---|---|---|
| 正常启动路径（p8，旧文档 §27/§35） | `0x1F241200` = GOP2 window0 = `0x0091` | `0x24E00000` |
| 最近测试镜像（BCB=`boot-recovery`） | `0x1F240600` = GOP0 window0 = `0x0091` | `0x24E00000` |

当前板子 cmdline 含：

```text
recovery_fbaddr=0x2D100000
m7642_load_mods
...
```

且启动方式是通过 `printf boot-recovery | dd ... misc`，可以确认最近所有
GOP0/GOP2、STGEN、SC/TG 测试都运行在 **recovery 路径**。

这带来两个重要修正：

1. `mstar-gflip` 默认 `gop_instance=2` 对应的是**正常启动路径**的 bootlogo 实例；
   在 recovery 路径上 bootloader 的窗口在 **GOP0**，所以两者行为不可直接混用。
2. 旧文档中“gflip 在 boot 路径能显示我们的内容”指的是 p8 正常路径；
   最近在 recovery 路径上看到的“只影响下半屏/半 logo 半雪花”不能直接代表正常路径。

下一步若要验证“正常启动路径是否能显示”，必须用 `flash-bootslot.sh` 把测试镜像
写入 p8（先备份 boot 分区并确认可恢复），或改 bootcmd/env 做同路径加载；
在此之前不要再把 recovery 路径的半屏现象当作正常路径的结论。

在 recovery 路径无模块基线直接写 `0x24E00000` 并 kick RBLK_L 也不改变画面，
说明该路径还需要 gflip/提交动作；反复手动写窗口不能替代正确启动链。


## 21. p8 正常路径测试准备与阻塞（2026-12-22 20:3x）

经用户允许，准备把测试镜像临时刷到 p8 后验证正常启动路径。

已核实：

```text
当前 Android/stock p8 md5 = 6272b10dcaf5e9efa40491d87f2c1289
本地 backup boot-stock-backup.bin 同 md5
```

但发现两个阻塞：

1. `flash-bootslot.sh` 依赖 `scp`，当前镜像没有 sftp-server，传输失败；
2. 即使改用 SSH stdin 把镜像送到 `/tmp`，测试镜像内也**没有 `/dev/mmcblk0p8`**
   （`/proc/partitions` 为空、`/sys/class/block` 为空），无法从该镜像执行 p8 写入；
   加载 `mstar-fcie.ko` 后也只是卡在 FCIE 轮询（`int=0 sts=ff00`），没有生成块设备。

因此如果从 Android 侧刷 p8，正常路径启动后没有已验证的恢复通道可把 stock p8 写回；
在确保恢复路径之前不执行 p8 刷写。当前 p8 仍是 stock 镜像（再次读回 md5
`6272b10d...`）。

可行的下一步是：

1. 给测试镜像补一个能工作的 eMMC/FCIE 路径（单独加载 mstar-fcie 目前失败）；
2. 或使用 recovery 路径模拟正常路径的 GOP2 初始状态做对照；
3. 或准备 bootloader/串口可恢复方案后再做 p8 正常路径验证。

在此之前 p8 保持 stock，板子恢复 Android。


## 22. FCIE 在测试镜像中即使冷启动也无法工作（2026-12-22 20:4x）

为 p8 正常路径测试准备恢复能力，重新冷启动测试镜像（不加载任何显示模块），
再加载 `mstar-fcie.ko`。结果仍然没有块设备：

```text
/proc/partitions 空
/sys/class/block 空
mstar-fcie 1f222600.mmc: dw 11400 ... int=0000 sts=ff00 ctl=020e ...
```

驱动卡在数据等待循环，无法发现 eMMC，自然也没有 `/dev/mmcblk0p8`。因此测试镜像
**不能作为 p8 恢复环境**；要从 Android 侧刷 p8 仍需先解决 eMMC 驱动或准备
bootloader/串口/U 盘恢复方案。p8 继续维持 stock，刷写测试暂缓。


### 23. 失败原因定位方向：测试镜像的 FCIE 驱动早于最终 FCIE 分支

对比 FCIE 驱动文件：

```text
display-phase1 分支：drivers/mmc/host/mstar-fcie.c
  hash a2467e6e…，最后相关提交 25594325c229
  内容早于最终的 FCIE 系列

fcie-upstream-v14 分支：
  hash 6fb3680c…，最新驱动提交 6af4ad9ad8dd
```

因此测试镜像中的 eMMC 失败很可能是**使用了旧版 FCIE 驱动**，不是显示实验导致的。
下一步应把显示模块移植到最新 `fcie-upstream-v14` 所代表的 FCIE 内核上，
再验证 `/dev/mmcblk0p8` 是否恢复，随后才具备安全的 p8 正常路径测试与恢复能力。


## 24. ★ 重基到无 eMMC 问题的 FCIE 树并完成正常路径测试（2026-12-22 20:4x）

以 `base006-ns`（含最终 FCIE + serial console）为基础创建测试分支 `display-ns`，
合入最新显示驱动文件，并为 `m7642-ffalcon-65s535d-pro.dts` 添加 simple-framebuffer
和 bootlogo reserved memory：

```text
kernel branch: display-ns
kernel tip:    1a5620a5b6da
image:         m7642-disp-phase1.img
image md5:     3a66204852095a1969e1e6b37e38b9c0
```

冷启动修复后的测试镜像后：

```text
insmod /lib/modules/7.4.0+/mstar-fcie.ko
/proc/partitions 出现完整的 mmcblk0p1..p26
/dev/mmcblk0p8 出现
p8 md5 = 6272b10dcaf5e9efa40491d87f2c1289（stock 备份一致）
```

随后把测试镜像写入 p8 并验证读回 md5：

```text
p8 = 3a66204852095a1969e1e6b37e38b9c0
```

断电重启后成功进入 **正常启动路径**：

```text
cmdline 不再含 recovery_fbaddr
GOP0 window0 全 0
GOP2 window0 = 0x0091, RBLK = 0x24E00000
GOP_MUX = 0x42
OSD = 0xA000
```

这验证了：

1. 测试镜像现在可访问 eMMC，可作为 p8 的正常恢复环境；
2. 正常启动路径使用的确实是 **GOP2 window0**（与 recovery 路径的 GOP0 不同）；
3. 板子可在 p8 测试镜像与 stock Android 之间安全往返。

## 正常路径显示实测

加载：

```text
gflip.enable=1 gop_instance=2 flips_per_sec=30
pnl.apply_3d=0 start_tg=1
```

后：

```text
0x1F262094 = 0x08DB
0x1F262148 STGEN 约 53-59 Hz
GOP2_INT 约 59 Hz
```

用户视觉结果：

- 默认 32bpp + 1920x1080 窗口：**黑白竖条并伴频闪**；
- 改成 16bpp fmt1（RGB565）+ 16bpp 图案：**全屏紫红，logo 似乎被盖住**；
- 再改回 32bpp 并重新写入 32bpp 四象限：**仍是黑白竖条/雪花/频闪**；
- 改成 fmt9（YUV422）+ CSC bit4=1、16bpp 图案：**原始黑底 logo，带频闪**。

已经确认正常路径上 GOP2 会影响整屏（不再是 recovery 的半屏现象），
但当前仍存在像素格式/取数地址/窗口格式不匹配；“黑白竖条”与“全屏紫红”是不同格式
解释同一片 buffer 的结果，需要继续用正常路径做小步测试。

测试结束后已把 stock p8 写回并读回验证：

```text
p8 md5 = 6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


### 25. 正常路径 YUV422 灰度测试仍显示原 logo（2026-12-22 21:0x）

重新在正常路径加载：

```text
mstar-fcie.ko（用于恢复）
mstar-gflip.ko enable=1 gop_instance=2 flips_per_sec=1
mstar-pnl.ko apply_3d=0 start_tg=1
```

把 GOP2 window0 设为 bootloader 的原格式：

```text
CTRL0 = 0x0091 (fmt9 YUV422, 16bpp)
CSC   = 0x1D   (bit4 set for YUV422)
HEND/VEND = 1920x1080
PITCH = 1920
SIZE  = 0x003F4800
RBLK  = 0x24E00000
```

把 `0x24E00000` 的 1920x1080 16bpp 全部填成：

```text
0x8080  (Y=128, U=128, V=128 的中性灰度)
```

并在设备上回读确认：

```text
0x24e00000 = 0x80808080
0x24e00f00 = 0x80808080
0x24e3f000 = 0x80808080
```

但用户报告屏幕是：

> **原始 logo**

也就是说，即使缓冲已经是均匀灰度，面板仍显示原始 logo。结合前面的现象：

- 正常路径 GOP2 默认 32bpp 时出现黑白竖条/频闪；
- 16bpp fmt1 时全屏紫红；
- fmt9 + CSC1D + 均匀灰度时回到原始 logo。

说明面板上仍可能存在独立的 logo/旧层，或者 GOP2 输出并未按预期覆盖最终显示；
下一步需要分清“GOP2 输出层”和“logo 层”以及 GOP ring/地址布局。

测试结束后已从正常路径镜像写回 stock p8，验证：

```text
p8 md5 = 6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 26. 正常路径 OSD=0 黑屏；Linux 可直接写 p8（2026-12-22 21:0x）

在正常启动路径、无显示模块的状态下读取：

```text
0x1F260018 = 0xA000
```

写入：

```text
0x1F260018 = 0x0000
```

用户报告：**黑屏**。随后恢复 `0xA000`，说明面板输出确实受 OSD enable
控制；原 logo 并不是完全不受 SoC 控制的静态残影。

另外，重基后的测试镜像加载：

```text
insmod /lib/modules/7.4.0+/mstar-fcie.ko
```

即可得到 `/dev/mmcblk0p8`。已经从 Linux 侧直接验证：

```sh
dd if=/tmp/next.img of=/dev/mmcblk0p8 bs=1M conv=fsync
sync
```

并读回 md5 确认。恢复 stock p8 同样不需要回到 Android：

```text
stock p8 md5 = 6272b10dcaf5e9efa40491d87f2c1289
```

因此后续正常路径迭代流程改为：当前 Linux 测试镜像 → load mstar-fcie →
SSH 传新镜像 → 直接写 p8/读回校验 → powercycle；只有最终或异常恢复才回 Android。


## 27. 正常路径缓冲填充仍不改变画面（2026-12-22 21:1x）

正常启动路径、只加载 `mstar-gflip`（不加载 pnl）：

```text
gflip enable=1 gop_instance=2 flips_per_sec=30
GOP2 window0: CTRL0=0x51 (ARGB8888), RBLK=0x24E00000
```

- 用 `/dev/mem` 把 `0x24e00000` 的整个 32bpp 缓冲填成 0xFFFFFFFF；
- 再用 `/dev/fb0` mmap（simplefb 的写合并映射）把 1920x1080x32 全填成 0xFFFFFFFF；
- 用户报告仍是 **黑白竖条/雪花/频闪**，没有变成全白；
- `/dev/fb0` ioctl 显示 simplefb 为 1920x1080 32bpp stride 7680，正常。

因此问题不是单纯的 CPU 缓存一致性；GOP2 的窗口寄存器虽然指向 `0x24E00000`，
面板实际显示仍不是该 buffer 的最终内容。可能原因进一步收敛为：

1. 正常路径的显示输出来自另一条 layer 或 GOP2 的另一个 offset/ring；
2. GOP2 的窗口格式/缩放/OSD 组合虽然改变颜色形态，但没有选中我们写入的 buffer；
3. 需要继续确认 GOP2 ring/地址语义和 OSD 层选择。

测试结束已从 Linux 直接恢复 stock p8：

```text
p8 md5 = 6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 28. GOP RBLK_EX 与“全白仍竖条”的后续结论（2026-12-22 21:2x）

静态核对参考 HAL：

```c
#define GOP_4G_DRAM_RBLK_L(id)   GOP_REG(GOP_4G_OFST+1, 0x01 + ...)
#define GOP_4G_DRAM_RBLK_H(id)   GOP_REG(GOP_4G_OFST+1, 0x02 + ...)
#define GOP_4G_DRAM_RBLK_EX(id)  /* 由 REG_GOP_DRAM_RBLK_STR_EX 写入 */
```

正常路径 dump 中 `0x1F24120C`（window0 的 RBLK_EX/相邻字段）为 0，
所以 0x24E00000 地址本身没有被高位扩展位改写；gflip 虽未写 RBLK_EX，
但当前基址下不是根因。

正常路径“先写整个 32bpp 缓冲为 0xFFFFFFFF，再经 `/dev/fb0` 写合并映射
写满 16 MB”仍显示黑白竖条，说明：

- 不能只用“CPU 写 0x24E00000 的缓存/DMA 一致性问题”解释；
- 面板最终看到的并不是我们假设的 `0x24E00000` 这片 CPU 物理缓冲内容，
  或者 GOP2 输出当前处于无效/错误状态。

下一步候选是直接验证 **0x2D100000（vendor recovery_fbaddr）** 与
**0x30000000（fb4k）** 作为实际 scanout/TLB 目标；如果任一地址全白后画面变白，
就能确定正常路径的真实取数基址。继续在 0x24E00000 上试图改变颜色不再有收益。


## 29. BAK_SEL bank0 修复仍未改变黑白竖条（2026-12-22 21:1x）

对照 vendor `MHal_GFLIP_Fire()` 和 `_HAL_GOP_UpdateReg()` 发现：
GOP 的 FWR/WAIT_ACK 位应写入 **GOP bank0** 的 `BAK_SEL`（0x1F2405FC），
而不是实例自己的 global bank。此前 gflip 对 gop2 写的是 0x1F2411FC，属于错误地址。

测试分支已修正：

```text
commit: bc6aedca7324
mstar_gflip_fire()/commit(): 统一使用 bank0 G_BANK_SEL/G_BANK_SEL_EX
flip_tick: 先写 RBLK 地址，再 fire ack（按 MHal_GFLIP_SetFlipToGop）
```

重新加载修正后的 `mstar-gflip.ko` 到正常路径（gop2，32bpp 四象限缓冲，
flips=30，OSD 仅 GOP2）后：

```text
0x1F2405FC (bank0 BAK_SEL) 读回 0
0x1F2411FC (gop2 BAK_SEL) 读回 0
GOP2 window0 = 0x51, RBLK=0x24E00000
```

用户报告仍是：

> 黑白竖条/雪花/频闪

说明除了 latch 地址，GOP2 窗口寄存器/时序本身仍未让面板接收新的内容。
修正本身是按 vendor 源码来的，应保留，但还不是最终缺口。

测试后从 Linux 成功恢复 stock p8：

```text
6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 30. 0x2D100000 确认控制上半屏（2026-12-22 21:2x）

在正常启动路径、GOP2 为 32bpp、使用 bank0 BAK_SEL flip 后：

1. 将 `0x2D100000` 起 1920x2160 16-bit 区域全部填成 `0xFFFF`；
2. 用 `fb-flip-bank0` 把 GOP2 RBLK 设为 `0x2D100000` 并触发；
3. 用户报告：

   > **上半屏全白，下半屏灰黑斜条纹**

这证明：

- 正常路径中 GOP2 window0 实际读取 `0x2D100000` 时能影响显示；
- **0x2D100000 是上半屏的 scanout 目标**；
- bank0 BAK_SEL flip 是生效的（此前写 0x24E00000 不显示，是因为地址不对）。

进一步测试：

- 配置 GOP0 window0 指向同一块 `0x2D100000` 并 fire：下半屏仍是斜条纹；
- GOP2 window1 寄存器（0x1F241280..）写入后读回全 0，窗口1 未生效；
- 因而下半屏的供数路径仍未知，不是 GOP0 window0，也不是 GOP2 window1。

当前可确定的分层：

```text
正常路径上半屏：GOP2 window0 ← 0x2D100000（本次已证实）
正常路径下半屏：仍未知（不是 GOP0、不是 GOP2 window1）
```

测试结束已从 Linux 恢复 stock p8：

```text
6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 31. 上半屏确认来自 0x2D100000；下半屏继续排除（2026-12-22 21:2x）

正常路径 GOP2 指向 `0x2D100000` 并填充后，用户确认：

```text
上半屏全白
下半屏灰黑斜条纹
```

继续验证下半屏候选：

| 候选 | 结果 |
|---|---|
| 填满 0x2D100000..0x2E0FFFFF（16 MB GOP ring，已加 reserved-memory） | 仍上半白、下半斜条纹 |
| 填 0x30000000（fb4k 8 MB）全白 | 下半不变 |
| 配置 GOP0 window0 指向 0x2D100000 全白并 fire | 下半不变 |
| 配置 GOP1 window0 指向 0x2D100000 全白并 fire，OSD bit13 打开 | 下半不变 |
| 写 GOP2 window1（0x1F241280..） | 读回仍全 0，窗口1未生效 |

因此目前可以确定：

```text
上半屏：GOP2 window0 <- 0x2D100000（已证实）
下半屏：不是 GOP0 window0、不是 GOP1 window0、不是 GOP2 window1，
        也不是 0x2D100000 的第二半 8 MB / 0x30000000；
        其供数路径仍未知。
```

另外，测试前已把 `0x2D100000..0x2E100000` 加为 reserved-memory，
避免该 ring buffer 与内核普通内存重叠。

测试结束已从 Linux 恢复 stock p8：

```text
6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 32. 图层/α 假设与下半屏继续排除（2026-12-22 21:3x）

用户提出假设：屏幕有一层正常显示层 + 一层 OSD 叠加层，叠加层可能带 alpha。

针对该假设做了以下验证：

- GOP2 window0 blending 打开（CTRL0 bit14）并把 W_ALPHA 从 0xFF 改成 0x80：
  画面不变，仍上白下斜条纹；
- 尝试写 `GOP_SC_OCMIXER_ALPHA`（0x1F205EA0，SC_REG 基址 0x1F205E00 + 0x28）：
  读回 0，写入不生效（读回仍 0）；
- `0x1F205EDC` OCBANKSEL 也读回 0；
- OSD enable `0x1F260018=0` 为黑屏，`0x8000` 为上半白下半斜条纹。

下半屏继续排除：

- 将 GOP2 VEND 从 1080 改为 2160：仍上半白、下半斜条纹；
- 将 0x2D100000 起完整 16 MB 填白：仍只上半白；
- 填 0x30000000 8 MB 白：下半不变；
- 正确重新初始化 GOP0（恢复 CTRL0=0xC009、MULTI_ALPHA=0x0400、BANK_FWR=0x80，
  window0 指向 0x2D100000 全白，OSD 开 bit15+bit14，fire）：下半仍斜条纹；
- GOP1 window0 指向同一白色 buffer 并 fire：下半仍斜条纹。

所以如果叠加层假设成立，它不由这些 GOP/SC alpha 寄存器控制；
下半屏供数也仍不是 GOP0/1/2 的窗口，且不是 0x2D100000 的后 8 MB 或 0x30000000。
更可能是 **第二路面板端口/输出路径**（旧注记的面板双 1920 通道）或 TCON 侧状态。

测试结束从 Linux 恢复 stock p8：

```text
6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 33. GOP0 完整 RMW 初始化仍不驱动下半屏（2026-12-22 21:4x）

在正常启动路径、GOP2 已使上半屏全白的基础上，对 GOP0 做完整 RMW 初始化：

```text
GOP0 global CTRL0       : 0x4009 -> 0xC009
GOP0 MULTI_ALPHA        : 0x1310 -> 0x1710（保留原值并置 bit10）
GOP0 GOP_INT            : bit1 VS_EN
GOP0 BANK_FWR           : bit7 PIXEL_BASE_EN
GOP0 clock              : clear disable
GOP0 window0            : CTRL0=0x51, RBLK=0x2D100000, 1920x1080, pitch=1920,
                          CSC=0x0D, 32bpp
GOP0 scaler             : 960/1080, ratios 0x800/0x800
OSD                     : 0xC000（GOP2+GOP0）
BAK_SEL bank0           : 0x5000（gop0+gop2 WR_ACK）
```

用户报告：

> **上半屏仍白，下半屏仍是斜条纹。**

因此下半屏不是 GOP0 window0（也不是之前排除的 GOP1、GOP2 window1）。
此外：

- GOP2 `VEND=2160`、16MB 白色 ring、`0x30000000` 白色 fb4k 都不能改变下半屏；
- `GOP_SC_OCMIXER_ALPHA` 寄存器不可写，GOP2 blending/alpha 不改变画面；
- OSD enable=0 时黑屏，说明最终输出被这一级控制，但具体哪一路供下半屏仍未识别。

当前最可能的剩余方向：

1. 面板/TCON 的第二条 V-by-One 输出/端口；
2. 不在 GOP0/1/2 窗口里的另一条 SC/DIP 输出通路；
3. 需要读取比 GOP 更高的 SC 输出配置，而不是继续调整 GOP 实例。

测试结束已从 Linux 恢复 stock p8：

```text
6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 34. GOP2 3840x2160 窗口与用户补充的启动瞬态（2026-12-22 21:4x）

用户补充：正常路径每次开机时，先显示上一次的“半雪花半 logo”，随后
上半白、下半黑白条纹高速切换，2-3 秒后才稳定成上半白、下半斜条纹。

这支持：

- 面板/TCON 先保留上一帧锁存内容；
- 随后只有一路/一部分收到有效新帧，另一部分在锁定前是黑白交替的无效信号，
  锁定失败后显示稳定的斜条纹无效图案；
- 更像是**第二个面板端口/输出路径没有有效供数**，而不是 GOP 层带 alpha 的覆盖。

进一步把 GOP2 window0 改为：

```text
CTRL0 = 0x0011 (RGB565, 16bpp)
HEND = 3840, VEND = 2160
PITCH = 3840
RBLK = 0x2D100000
scaler HSZ=1920 VSZ=2160 ratios=0x1000/0x1000
```

用户报告：

> 上 1/3 白，下 2/3 高速切换黑白条纹，两三秒后固定成斜条纹。

把窗口从 1920x1080 改成 3840x2160 后，白色区域比例从约 1/2 变成约 1/3，
说明 GOP2 输出的有效区域确实随窗口/缩放参数变化，但仍只有部分面板区域收到
有效内容；其余区域进入无效信号图案。

测试结束已从 Linux 恢复 stock p8：

```text
6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 35. 0x24E00000 内容对下半屏无影响；下半屏继续未知（2026-12-22 21:5x）

保持 GOP2 指向 `0x2D100000` 全白，把另一块 `0x24E00000` 从全白改为全黑：

- 用户报告下半屏的黑白竖条纹**没有明显变化**；
- 因此下半屏不是读取 `0x24E00000` 的内容，之前条纹形态变化来自窗口/几何参数变化。

用户补充的开机瞬态也继续支持：面板先保留上一帧，随后一路收到有效帧，
另一路进入黑白切换的无效信号并最终固定为斜/竖条纹；更像第二输出端口/TCON
通道没有被供数，而不是普通 GOP/OSD alpha 层。

当前可复现状态：

- 上半屏有效：GOP2 window0 指向 `0x2D100000`；
- 下半屏：始终由无效/未识别通路产生条纹；已排除 GOP0/GOP1/GOP2 窗口、
  0x2D100000 后半、0x30000000、0x24E00000、GOP alpha、SC OCMIXER_ALPHA。

测试结束从 Linux 恢复 stock p8：

```text
6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 36. OSD=0xF800 出现整屏粉红底 + 下半黑灰斜条纹（2026-12-22 21:5x）

在正常路径、GOP2 指向 `0x2D100000` 全白、GOP2 设为 Android 形态的
32bpp + blending + alpha=0x80 后，把 OSD enable 从 `0xA000` 改为 Android 的：

```text
0x1F260018 = 0xF800
```

用户报告：

> **整屏粉红底，下半覆盖黑灰斜条纹。**

相比 `OSD=0x8000` 时的“上半白、下半斜条纹”，新增的 bit14/12/11 明显改变了
整屏背景合成（白色变成粉红底），说明 OSD 的其他位确实参与另一层/背景合成；
但下半黑灰斜条纹仍在，说明下半有效供数问题仍未解决。

下一步应在正常路径逐个测试：

```text
0xF800 vs 0xB800 (去 bit14) vs 0xB000 (去 bit14+bit13) etc.
```

以确定：

- 哪一位让整屏出现粉红底/背景层；
- 哪一位控制下半条纹是否可见；
- 是否存在可由这些位选通的第二输出/叠加层。

测试结束从 Linux 恢复 stock p8：

```text
6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 37. Android GOP0 配置复刻仍显示黑底 logo（2026-12-22 22:0x）

通过 Android 只读探针拿到 Android 正常显示态的 GOP 配置：

```text
GOP_MUX = 0x81
GOP0 window0:
  CTRL0 = 0x4051 (32bpp ARGB + blending)
  RBLK  = 0x30244000
  HEND/VEND = 1920/1080
  PITCH = 1920
  ALPHA = 0x80FF
  SIZE  = 0x7E9000
GOP0 window1 / GOP1 / GOP2 = 未使能 (CTRL0=0x0060)
```

随后在正常路径上完整复刻 GOP0 全局块/CSC/window0（buffer 暂用保留的 `0x2D100000` 全白，
GOP_MUX=0x81、OSD=0xF800、GOP0 window0=0x4051、ALPHA=0x80FF）并 fire GOP0：

- 用户报告：**正常黑底 logo**（不是白屏，也不是条纹）；
- 再把 `0x1F24047C` 的 AFBC bit12 从 Android 的 `0x1000` 清成 `0` 后重新 fire：
  仍是黑底 logo。

说明即使复刻 Android GOP0 配置：

1. 不使用 Android 的 `RBLK=0x30244000` 而是 `0x2D100000` 仍不能显示；
2. AFBC 位清 0 也不是唯一缺口；
3. Android GOP0 可能依赖 TLB/实际地址 `0x30244000`，或还有未复刻的 MIU/SC 状态。

测试结束已从 Linux 恢复 stock p8：

```text
6272b10dcaf5e9efa40491d87f2c1289
```

板子已恢复 Android。


## 38. 精确复刻 Android GOP0 + 连续 flip 仍只显示黑底 logo（2026-12-22 22:0x）

为排除地址与单次 fire 的影响，将 Android GOP0 的原始地址 `0x30244000` 加入 reserved-memory，
并精确复刻：

```text
GOP_MUX = 0x81
OSD     = 0xF800
GOP0 global/CSC = Android 探针值
GOP0 window0:
  CTRL0 = 0x4051
  RBLK  = 0x30244000（0x7E9000 全白）
  HEND/VEND = 1920/1080
  PITCH = 1920
  ALPHA = 0x80FF
  SIZE  = 0x7E9000
  AFBC   = 0x1000（Android 值），随后又清 0 再测
```

并分别：

- 单次 fire GOP0；
- 连续 3 秒 30Hz GOP0 flip（bank0 BAK_SEL bit12）。

用户报告均为：

> 正常黑底 logo

因此：

1. 精确 Android GOP0 全局/CSC/window 配置 + 原地址 + 连续 flip，仍不能让 GOP0 显示白缓冲；
2. AFBC 开/关都不是唯一原因；
3. 说明 Android 的 GOP0 显示还依赖其它状态（可能 MIU/TLB、SC/OSD 输出、Android 合成器持续配置或 TCON 状态），
   不是仅靠 GOP0 寄存器组和单块 framebuffer 能复刻。

测试结束已恢复 stock p8 和 Android。


## 39. Android SC/TG 635 处差异回放后出现右侧粉红竖条（2026-12-22 22:1x）

正常路径下先 dump 本机 `0x1F260000..0x1F268000`，和 Android dump 比较得到
**635 处差异**，按页回放（0x1F260000..0x1F267000）。

随后再精确复刻 Android GOP0 配置（GOP0 window0=0x4051、RBLK=0x30244000 全白、
ALPHA=0x80FF、OSD=0xF800、GOP_MUX=0x81、AFBC 清 0）并 fire。

用户报告：

> 仍黑底 logo，但屏幕最右边出现约 10 像素宽、上下贯通的粉红色竖色带。

这是第一次在 GOP0 路径上出现任何新画面元素（而不是纯 logo/条纹），说明：

1. Android 的 SC/TG 配置确实参与 GOP0 输出使能/位置；
2. 但仍只出现边缘窄条，说明输出窗口/缩放/偏移或某个 SC 几何寄存器仍不匹配；
3. 下一步应二分 635 处 SC/TG 差异，找到使右侧粉红竖条出现的最小集合，
   再调整窗口几何使其扩展为全屏。

测试结束已恢复 stock p8 和 Android。


## 40. 右侧粉红竖条缩减到 0x1F262000 的低地址 29 个差异（2026-12-22 22:2x）

对 635 处 SC/TG 差异做页级二分：

- 只有 `0x1F264000` 页差异 + GOP0：**仍黑底 logo，无粉红竖条**；
- 只应用 `0x1F260000..0x1F263000` 四页差异 + GOP0：**右侧粉红竖条出现**；
- 只应用 `0x1F262000` 一页差异 + GOP0：**右侧粉红竖条出现**；
- 只应用该页低地址 `0x058..0x3BC` 的 29 个差异 + GOP0：**右侧粉红竖条出现**；
- 只写 `0x1F262094=0x08DB`（STGEN start bit）+ GOP0：**仍黑底 logo**。

这 29 个寄存器主要是 TG/DE 时序相关值：

```text
0x1F262058 = 0xF580    0x1F262064 = 0x0032    0x1F262070 = 0x0100
0x1F26208C = 0x0DC0    0x1F262094 = 0x08DB    0x1F262098 = 0x06E9
0x1F26209C = 0x047D    0x1F2620A4 = 0x1DF2    ...
0x1F2623BC = 0x000E
```

说明：

- STGEN start bit 只是部分条件，还必须配合 Android 的 TG/DE 时序寄存器组；
- 这组生效后 GOP0 路径开始输出，但当前仅显示右缘约 10 像素粉红竖条；
- 下一步仍需在该 29 个差异上继续二分（并配合 0x260/261/263 的窗口几何），
  找到使竖条扩展为全屏的最小配置；
- 这也解释了此前仅用 GOP0 配置不生效：缺少 TG/DE 时序页的低地址组。

测试结束已恢复 stock p8 和 Android。


## 41. 右侧粉红竖条不是 GOP0 内容（2026-12-22 22:3x）

对照测试：

1. 只应用 0x1F262000 低地址 29 个差异，不配置 GOP0：
   用户报告 **仍黑底 logo，无粉红竖条**。
2. 同时配置 Android GOP0 并把 `0x30244000` 缓冲填白：
   右侧出现约 10px 粉红竖条。
3. 保持时序/配置，把 `0x30244000` 缓冲从白改成绿色：

   用户报告：**竖条仍是粉红**。

因此右侧粉红竖条不是 GOP0 缓冲内容，而是：

- 由低 29 个时序差异 + GOP0 配置共同触发的一个 SC/OSD/时序伪影或固定背景条；
- GOP0 缓冲从白变绿不改变它，说明 GOP0 画面仍未进入面板；
- 这也进一步支持“存在独立的 OSD/背景层或第二输出状态”，而不是 GOP 窗口本身的像素。

下一步应：

1. 在 29 个时序差异中继续二分，找到产生该粉红条的寄存器；
2. 确认它是 SC/OSD 的可见背景条、测试图，还是错误时序导致的右侧边界伪影；
3. 不要把它当作 GOP0 内容已显示的证明。

测试结束已恢复 stock p8 和 Android。


## 42. SC2 第二 Scaler 寄存器对照（2026-12-22 22:4x）

从 `Hal_SC2_mux_set_mainwin_ip_mux` 反汇编确认 SC2 的 mux/window 寄存器：

```text
SC2 mux    : 0x1F201594，bits[5:2] = mux
SC2 window : 0x1F205D84，bits[7:4] = window
```

Android 运行态与 Linux 正常路径基线对照：

| 寄存器 | Android | Linux 正常基线 |
|---|---:|---:|
| `0x1F201754` (SC mux) | `0x000C` | `0x0000` |
| `0x1F205C04` (SC window) | `0x0630` | `0x0000` |
| `0x1F201594` (SC2 mux) | `0x0021` | `0x0021` |
| `0x1F205D84` (SC2 window) | `0x0000` | `0x0000` |
| `0x1F264040` | `0x2C01` | `0x2001` |
| `0x1F260018` (OSD) | `0xF800` | `0xA000` |
| `0x1F2405F8` (GOP_MUX) | `0x0081` | `0x0042` |

可见：

- **SC2 mux/window 在 Android 与 Linux 正常基线中相同**（0x21/0），不是当前最直接的差异；
- 主要差异仍是主 SC 的 mux/window（0x0C/0x0630 vs 0/0）、SC window 使能、
  OSD 和 GOP_MUX；
- 之前把 Android 主 SC/TG 全部差异回放后只出现右侧粉红竖条，且竖条颜色不随 GOP0
  buffer 改变（白→绿仍是粉红），说明该竖条不是 GOP0 内容，而是 SC/OSD/时序伪影。

因此目前仍无法让 GOP0/GOP2 的内容完整进入面板；剩余问题仍集中在
SC2/第二输出端口的真实供数状态、或 TCON/面板第二通道，而不是 GOP window 寄存器。
板子已恢复 Android，p8 为 stock。


## 43. SC 测试图 8 条位操作复测（2026-12-22 22:5x）

正常路径、不加载 GOP 模块，按旧记录应用：

```text
0x1F262004 &= ~0x2000
0x1F262064 &= ~0x0002 / ~0x0080
0x1F26208C &= ~0x0200 / ~0x0080
0x1F2621C0 &= ~0x0200 / ~0x0080
0x1F2620BC = 0x0104
```

写前/写后读回：

```text
写前: 0x262004=0xF81D, 0x262064=0x0010, 0x26208C=0x0C80,
      0x2621C0=0x0040, 0x2620BC=0x0000, 0x260018=0xA000
写后: 0x262004=0xD81D, 0x262064=0x0010, 0x26208C=0x0C00,
      0x2621C0=0x0040, 0x2620BC=0x0104, 0x260018=0xA000
```

用户报告：

> **全黑屏**

未复现历史记录中的“整屏淡草绿色”。可能原因：

- 8 条位操作是特定调用路径/状态下的结果，不是完整测试图入口；
- 需要 `Hal_SC_vop2_Set_TestPattern` 的完整参数/触发（包含 FSS bank transfer/内部状态），不只是这 8 个 MMIO 位；
- 或当前正常基线/OSD 状态与该历史复测条件不同。

本结果不能用来判断 SC/TCON/第二端口是否正常。已恢复 stock p8 和 Android。


## 44. GOP2 HS_PIPE 实测（2026-12-22 23:1x）

正常路径、GOP2 window0 指向 `0x2D100000` 全白、2 秒 30Hz flip，
依次修改 GOP2 `HS_PIPE`（`0x1F24103C`）：

```text
基线值       0x0120 -> 上半白、下半斜/竖条纹
0x012C -> 上 1/3 黑白横条、下 2/3 半秒一闪的雪花
0x0124 -> 完全没变化（同上 1/3 横条/下雪花）
0x011C -> 仍上 1/3 横条、下 2/3 雪花/条纹
```

Android 只读值：
```text
GOP0 HS_PIPE=0x011C
GOP1 HS_PIPE=0x0116
GOP2 HS_PIPE=0x012C
```

结论：

- HS_PIPE 会明显改变上半屏取数/位置，值得保留为配置项；
- 但 0x012C/0x0124/0x011C 都没有把显示扩展为整屏，反而比原值 0x0120 更差；
- 单纯把 GOP2 HS_PIPE 改成 Android GOP0/GOP2 值不是根因；
- 取数位置/第二路输出问题仍存在。

测试结束已恢复 stock p8 和 Android。


## 45. DIP capture API 首次打通到触发成功（2026-12-23 00:0x）

本轮的突破不是显示内容，而是 DIP capture API 调用链走通：

### 45.1 必须的初始化

在 Android 的 `LD_PRELOAD` 探针中，只调用 `MDrv_MMIO_Init` 后直接调
`MApi_XC_DIP_QueryResource` 会段错误；必须按顺序：

```text
MsOS_Init()      -> 1
UtopiaInit()     -> 0
MApi_XC_DIP_QueryResource(0) -> 1
MApi_XC_DIP_GetResource(0)   -> 1
MApi_XC_DIP_InitByDIP(0)     -> 1
```

之后：

```text
MApi_XC_DIP_SetDIPWinProperty(27-byte prop, 0) -> 1
MApi_XC_DIP_SetOutputDataFmt(2, 0)             -> 1   (ARGB8888)
MApi_XC_DIP_SetOutputCapture(1, 0, 0)          -> 1
MApi_XC_DIP_Ena(1, 0)                          -> 1
```

### 45.2 关键结果：CapOneFrameFast 成功

- `MApi_XC_DIP_CapOneFrame(0)` 一直返回 0；
- `MApi_XC_DIP_CapOneFrameFast(0)` 返回 **1**；
- 在 window 0/1/2 上 `CapOneFrameFast` 都返回 1。

这说明：

1. 至少已经进入 DIP 的 one-shot/fast trigger 路径；
2. 之前把 `CapOneFrame` 返回 0 当作整体失败是不准确的，必须使用 `CapOneFrameFast`；
3. DIP 资源/窗口/源配置这一步没有像之前认为的那样“HAL 是空桩”。

### 45.3 仍未完成：捕获内存的读回

目前设置的目标 buffer 尝试过：

```text
0x24E00000  和  0x2D100000
```

但还没有拿到可读取的捕获图像：

- `/dev/miomap` 自己映射 0x24E00000 会挂/异常，不能用于读回；
- ION 只有 `ion_system_heap` 和 RETURN/OTHERS_RETURN，没有可用 CMA heap；
  对 system heap 调 `ION_IOC_GET_CMA_BUFFER_INFO` 会导致 Android 重启/异常；
- `MsOS_AllocateMemory` 返回 0（未找到可用 pool）；`MsOS_MPool_Init` 成功但分配仍为 0；
- DIPR buffer 地址尚未在 `0x1F067xxx`、`0x1F607xxx` 中观察到与配置一致的值；
- 直接调用 `MDrv_XC_DIP_EnableCaptureStream` 或 `HAL_XC_DIP_EnableCaptureStream`
  （传入 `UtopiaOpen(11)` 的 instance）会段错误，暂不能作为安全路径。

因此 DIP capture 目前的状态是：

```text
配置/资源/one-shot fast trigger：成功
从目标 DRAM 读回帧：未解决
```

下一步优先级：

1. 确认 `CapOneFrameFast` 实际把帧写到哪个物理地址（dump DIPR/相关块，或找一处可读的 DMA buffer）；
2. 找到稳定的物理内存读回方式（MMA/MPool/ION 或 Linux `/dev/mem`）；
3. 一旦读回成功，就可以把 DIP capture 做成后续显示实验的闭环判据。

测试过程无 p8 写入，板子仍为 stock Android，bank 状态正常。


## 46. DIP capture warm-reboot/readback 尝试（2026-12-23 00:0x）

按 DIP API 配置目标 `0x2D100000` 并调用 `MApi_XC_DIP_CapOneFrameFast(0)`（返回 1），
随后把 display 测试镜像写入 p8，并用 Android `adb reboot` 做 warm reboot，
试图让 Linux 测试镜像从 `/dev/mem` 读取 0x2D100000。

结果：

- warm reboot 后网络/SSH 未恢复，无法确认是否进入测试镜像；
- 最终只能 powercycle；powercycle 后进入 7.4.0+，但 `devmem 0x2D100000` 读回
  `0xFFFFFFFF`，且 `dd if=/dev/mem skip=721` 无有效数据；
- 由于 warm reboot 失败、powercycle 清掉内存，本轮不能判断 DIP 是否真正写入 0x2D100000。

已从 Linux 恢复 stock p8（`6272b10dcaf5e9efa40491d87f2c1289`）并回到 Android。
DIP 目前仍停留在“配置/fast trigger 成功，但读回未成功”的状态。


## 47. 使用 probeRW 直接读回 DIP 目标内存（2026-12-23 00:1x）

用户提醒后重新使用仓库已有的 `probes/probeRW/probeRW.ko`：
它在 Android 上通过 `insmod ... addr=... len=... op=r` → `rmmod` 触发，
输出 `/data/local/tmp/probeRW.out`，可直接读取物理地址。

### 47.1 先验证 probeRW

- 0x2D100000：读到非零内核数据；
- 0x24E00000：读到非零 Android 数据（并非空闲 bootlogo 区）；
- 0x54400000（Android memblock reserved `0x54400000..0x553fffff`）：读到全 0，
  是较安全的捕获目标候选；
- 0x2D100000 在 Android 的 memblock 中并非 reserved，不能当安全捕获缓冲。

### 47.2 DIP 配置后读目标

使用 `MsOS_Init` + `UtopiaInit` + DIP API，配置：

```text
目标 0x54400000
width/height/pitch = 1920/1080/1920
source = 6 (OP_CAPTURE)
SetDIPRProperty(...) + SetWinProperty_Ex(...)
SetOutputCapture(1, 0, 0)
Ena(1, 0)
CapOneFrameFast(0) -> 1
```

随后用 probeRW 读 0x54400000：**仍全 0，没有任何写入**。
另外试过 source=0..7、op=0..3、window=0..2 以及目标 0x24E00000；读回都没有
可确认为图像的数据（0x24E 后续读到的内容是 Android 运行期数据，不能当捕获帧）。

### 47.3 结论

- probeRW 已经解决“Android 侧读物理内存”的问题；
- 在 DIP 侧，“资源/init/trigger”路径是通的（`CapOneFrameFast=1`），
  但当前配置下**没有观察到对目标 buffer 的捕获写入**；
- 仍需确认：
  1. `SetWinProperty_Ex`/`SetDIPRProperty` 的 buffer 字段是否正确；
  2. OP capture 在 M7642 上是否真的支持（字符串里有 `OP capture source not support`）；
  3. 是否需要走 `SC1_SCMI`/其他输出 capture 路径，而不是 OP_CAPTURE。

板子仍为 stock Android，p8 未改。


## 48. DIP 目标 buffer 始终未写：源/窗口/缓存排查（2026-12-23 00:2x）

在 probeRW 可读物理内存后，用真正未被 Android 使用的候选 buffer 复核：

- `0x54400000`（Android reserved，16MB）基线全 0；
- `0x42300000`（memblock 两段 RAM 之间的空洞，probeRW 用 ioremap，读路径不经过
  CPU cache）基线全 0；
- `0x54C00000`（reserved 区后半，未预先读过）基线全 0。

分别配置 DIP（含 `SetDIPRProperty` 的 packed 字段 6/10/14/18 全设目标地址、
`SetWinProperty_Ex`、`SetOutputCapture`、`Ena`、`CapOneFrameFast`，返回均成功），
用 probeRW 读目标：

- `0x54400000`：仍全 0；
- `0x42300000`：仍全 0；
- `0x54C00000`：仍全 0。

又逐一试了 source=0..7、op=0..3、window=0..2，并换用 uncached DRAM-hole 地址
0x42300000；仍没有任何目标写入。

另外在 DIP/DIPR 可能的寄存器窗口（0x1F067000、0x1F242000、0x1F267000、0x1F607000）
中搜索配置的目标地址，也未发现对应值。

当前结论是：DIP 的 resource/init/trigger API 能返回成功，但 **没有可观察到
OP_CAPTURE 写入目标 buffer**；最可能的是该 SoC/固件不支持显示 OP 输出 capture，
或者 buffer 地址必须通过另一条未确认的 DIPR/SC1_SCMI 路径设置。probeRW 已解决
Android 侧读回问题，下一步可继续测试 SC1_SCMI/DMS capture，而不是再依赖
warm reboot 读回。


## 49. DIP trigger 后直接置 F8 仍未写入目标（2026-12-23 00:2x）

在 DIP 配置、`Ena` 之后，通过 `MDrv_MMIO_Init` 的 RIU 映射直接写
`0x1F2670F8 = 1`（旧文档认为这是 `HAL_XC_DIP_EnableCaptureStream` 的写点），
再调用 `MApi_XC_DIP_CapOneFrameFast`。

结果：目标 `0x42300000` 仍全 0；前一轮设置 target `0x54400000`/`0x54C00000`
也全 0。结合此前 source 0..7、op 0..3、window 0..2 的扫描，当前更倾向的结论是：

> M7642 该固件的 DIP OP_CAPTURE 路径没有实际写回目标内存，可能不支持
> 显示输出 capture，或者还需要未确认的 SC1_SCMI/DMS 级配置。

probeRW 已解决 Android 端物理内存读回；后续若继续 DIP，应优先做
`SC1_SCMI`/DMS 路径，而不是继续在 OP_CAPTURE 寄存器上盲试。

当前板子：stock Android，p8 未改。


## 50. SC1_SCMI HAL 为桩；DIP OP capture 进一步判断（2026-12-23 00:3x）

检查 `libutopia.so` 中的 SC1_SCMI 路径：

```text
HAL_XC_DIP_SC1_SCMI_ENABLE = 0x177d7c -> mov r0,#1; bx lr  （空桩）
```

即 SC1_SCMI 这一路在当前库中**没有实际实现**；此前看到的
`HAL_XC_DIP_SC1_SCMI_ENABLE` 名称不能作为可用输出 capture 路径的依据。
`HAL_XC_DIP_EnableCaptureStream` 虽有实体实现，但通过 `UtopiaOpen(11)` 的
instance 直接调用会段错误，且没有公开的 `MApi_XC_DIP_EnableCaptureStream` 包装。

结合 probeRW 的验证结果：

```text
DIP Query/Get/Init/SetWin/SetDIPR/OutputCapture/Ena/CapOneFrameFast：返回成功
目标 0x42300000 / 0x54400000 / 0x54C00000：读回全 0
SC1_SCMI：HAL 空桩
```

目前更倾向于：M7642 该固件的 **DIP OP_CAPTURE 没有可用的显示输出 capture 通路**；
若仍需硬件捕获，需要厂商 DIP/SC1_SCMI 实现或另一条 DMS/IMI 路径。
probeRW 已解决 Android 物理内存读回；后续显示实验仍可继续，但不应再把
DIP OP capture 当作必然可用的闭环手段。


## 51. 强行导入 4.9 厂模块到 7.4 内核（2026-12-23 04:5x）

目标：把 4.9.118 Android 内核的显示模块二进制拿到 7.4.0+ 主线内核直接加载。

原始 4.9 模块均标记：

```text
vermagic=4.9.118+ SMP preempt mod_unload modversions aarch64
```

目标内核配置：

```text
# CONFIG_MODVERSIONS is not set
# CONFIG_MODULE_FORCE_LOAD is not set
# CONFIG_MODULE_SIG is not set
```

### 测试对象

以 `kdrv_xc.ko`（XC ioctl display driver）为最小无依赖对象。
直接 `insmod` 的演进错误：

1. 原始模块：`invalid module format`（vermagic/struct module 不匹配）；
2. 只把 `.modinfo` 的 vermagic 改为 `7.4.0+ SMP preempt mod_unload aarch64`：
   ` .gnu.linkonce.this_module section size must match ...`
3. 把 `.gnu.linkonce.this_module` 从 0x300 裁到目标 0x2c0，并把
   init/cleanup relocation 从 0x160/0x2e8 改到目标 0x130/0x288：
   `module PLT section(s) missing`；
4. 添加空 `.plt` / `.init.plt`：
   `kdrv_xc: no flags for exported symbols`；
5. 添加 `__kflagstab`：
   终于通过模块格式/PLT/flags 检查，但进入符号解析后失败：

```text
kdrv_xc: Unknown symbol getnstimeofday64
kdrv_xc: Unknown symbol lx_mem4_addr
kdrv_xc: Unknown symbol kmalloc_order_trace
kdrv_xc: Unknown symbol __stack_chk_fail
kdrv_xc: Unknown symbol usleep_range
...
```

静态统计：

```text
kdrv_xc: 117 undefined, 39 missing (System.map)
utpa2k:  403 undefined, 288 missing
mstar_fbdev_mi: 82 undefined, 50 missing
mdrv_ldm: 102 undefined, 52 missing
```

缺失不仅是 API 改名，还包含 4.9 厂内核内置的 `Chip_*`、`MIU1_BASE`、
`MIU2_BASE`、`lx_mem*`、`MDrv_MIU_*` 等私有符号，其他 vendor 模块也
没有定义它们。`utpa2k` 另有大量 `__crc_*` / 厂商内部符号。

### 结论

- **通过二进制修补可以越过 4.9→7.4 的 module loader 格式检查**：
  vermagic、struct module 大小/init/exit offset、PLT、`__kflagstab`；
- 但仅靠“强行导入”无法运行原厂模块：**符号 ABI 和私有 kernel 内建符号缺失**，
  且 `utpa2k`/fbdev 等更大的显示模块缺口更多；
- 要让原厂显示栈在新内核运行，需要做完整的 **vendor 符号/ABI 兼容层**，而不是
  简单 insmod。

测试后已从 Linux 恢复 stock p8 并回到 Android。


## 52. 静态分析显示线：Android xcker 的面板输出/TCON 初始化（2026-12-23 05:0x）

对 4.9 vendor 模块做静态符号/调用图分析，显示线比之前多了几个明确对象：

### 52.1 xcker 是 Android 侧 MI_DISP 面板初始化层

`xcker.ko` 导出（并调用了大量）：

```text
MI_DISP_IMPL_XC_InitPanel
MI_DISP_IMPL_XC_InitDisplayOut
MI_DISP_IMPL_XC_SetPanelTiming
MI_DISP_IMPL_XC_EnableMiscOutput
MI_DISP_IMPL_VE_EnableCaptureMode
MI_DISP_IMPL_VE_EnableMiscOutput

MI_DISP_IMPL_XC_InitPanel 调用
  -> MI_DISP_IMPL_XC_EnableOverDrive+0x560

该函数内部调用：
  MApi_PNL_MOD_OutputConfig_User
  MApi_PNL_MOD_OutputChannelOrder
  MApi_PNL_Mod_OutputConfig_User
  MApi_PNL_TCONMAP_DumpTable
  MApi_PNL_Init_Ex / MApi_PNL_Init_MISC
  MApi_PNL_SetFilePath / SetLPLLTypeExt / SetPanelTiming ...
```

`MApi_PNL_MOD_OutputConfig_User` 在 xcker 中的实参出现：

```text
0x5555, 0x555, 0x55, 0x5, 0x1, 0x0
```

`OutputChannelOrder` 使用 panel 结构体 offset 154/156/158/160 的 4 个 u16，
也就是 panel lane/channel order 配置。结合 xcker 里的：

```text
VB1 Link Type: LINK_VBY1_10/8BIT_16LANE
VB1 Link Type: LINK_VBY1_10/8BIT_8LANE
VB1 Link Type: LINK_VBY1_10/8BIT_8LANE, but turn on 16LANE
```

可以确定 Android 侧的 panel init 不只是 GOP/SC/TG；它还会设置
**V-by-One 输出 lane config、channel order、TCON map**。

### 52.2 utpa2k 内的 PNL/VBY1 核心实现

`utpa2k.ko` 内找到：

```text
MDrv_PNL_VBY1_Handshake
MDrv_PNL_VBY1_OC_Handshake
MDrv_PNL_VBY1_Hardware_TrainingMode_En
MHal_PNL_VBY1_Handshake
MHal_PNL_VBY1_Hardware_TrainingMode_En
MDrv_PNL_TCON_Init / MHal_PNL_TCON_Init
MDrv_PNL_SetOutputType / SetOSDCOutputType
MDrv_PNL_Is_SupportTCON
MDrv_PNL_CheckOutputConfig
MDrv_PNL_TCON_Set_PanelConig
```

其中：

- `MHal_PNL_TCON_Init` 在 M7642 的 utpa2k 中直接返回，基本是空实现；
- `MHal_PNL_VBY1_Handshake` 做实际 VBY1 握手/训练，操作
  `0x1F206400..0x1F2065xx` 一带；
- `MHal_PNL_VBY1_Hardware_TrainingMode_En` 会向
  `0x1F206580` 写 `0xAAE`/`0xAA6`；
- xcker 调用的 PNL 初始化最终应由这些 `MApi_PNL`/`MDrv_PNL` 实现。

### 52.3 Android/Linux 运行态寄存器对比

用 probeRW/Android 和 Linux `/dev/mem` 读取：

| 寄存器 | Android normal | Linux normal |
|---|---:|---:|
| `0x1F206580` | `0x0AAE` | `0x0AAE` |
| `0x1F206400` | `0x0FF0` | `0x0000` |
| `0x1F206588` | `0x8000` | `0x8000` |
| `0x1F223D1C` | `0x0100` | `0x0900` |

> 后续更正（§85、confirm/05）：`0x0FF0` 实际在 `0x1F206404`，`0x1F206400=0`；
> 本表 `0x1F206400=0x0FF0` 是旧读取/地址记录错误。

`0x1F206400` 在 Linux 上手工写 `0x0FF0` 后读回仍为 0，说明它不是可直接
写的 lane mask；从 `MHal_PNL_VBY1_Hardware_TrainingMode_En` 的代码看，它在
访问其它 PNL 寄存器前会先写这个地址作为间接访问/使能控制，因此 Android 的
`0x0FF0` 很可能是**最后一次间接访问留下的 side effect**，不能单独当成第二端口
配置。`0x1F206580=0xAAE` 在 Android/Linux 相同，也说明 VBY1 训练模式状态本身
不是差异点。

### 52.4 当前静态结论

正常 Linux 路径缺少的仍是：

1. Android `xcker` 的 `MI_DISP_IMPL_XC_InitPanel`/`EnableOverDrive` 级 panel init；
2. 该 sequence 里的 `MApi_PNL_MOD_OutputConfig_User`/`OutputChannelOrder`/
   `TCONMAP` 等 panel lane/TCON 配置；
3. 不能指望直接加载 4.9 xcker/utpa2k 模块；需要从 `utpa2k` 的
   `MHal_PNL_VBY1_*`/`MHal_PNL_*` 函数中提取可移植的寄存器序列。

这解释了为什么只启用 GOP2/STGEN 只能得到上半屏：Android 侧在启动后会走
xcker 的 panel/TCON/V-by-One 初始化，而当前 Linux 的 `mstar-pnl` 只处理
TG/clock，没有这段 panel output init。

板子已恢复 stock Android；p8 已恢复 stock。


## 53. 静态追到面板双口使能位：VOP_21[8] / MOD_4A[1]（2026-12-23 05:1x）

面板 ini `ID183_UD_VB1_8LANE_CSOT_URSA.ini` 明确写：

```text
m_ePanelLinkType    = 10        # LINK_EXT
m_ePanelLinkExtType = 51        # 比旧 apiPNL.h 枚举更新
m_bPanelDualPort    = 1
m_bPanelDoubleClk   = 1
m_bPanelSwapPort    = 0
m_ucOutputFormatBitMode = 0     # 10-bit
```

而 `ref/mstar-mboot` 的 `apiPNL.h` 对 `m_bPanelDualPort` 的寄存器注释只有
一行，但非常关键：

```text
m_bPanelDualPort :1;  ///< VOP_21[8], MOD_4A[1], PANEL_DUAL_PORT
m_bPanelSwapPort :1;  ///< MOD_4A[0], PANEL_SWAP_PORT
```

即双口并不是 GOP/SC 的普通窗口参数，而是：

```text
VOP_21 bit8  +  MOD_4A bit1
```

`m_bPanelDoubleClk=1` 也与这个 bit 配套。`m_bPanelSwapPort=0` 不需要
MOD_4A[0]。当前 Linux 的 `mstar-pnl.c`/`mstar-gflip.c` 中没有任何
`VOP_21`、`MOD_4A`、`DualPort`、`PanelDualPort`、`OutputConfig_User`、
`OutputChannelOrder` 的代码；也就是说当前 Linux 显示驱动没有观察到设置这组
双口使能位的路径。

结合上一节：

- Android xcker 的 `MI_DISP_IMPL_XC_EnableOverDrive` 调用
  `MApi_PNL_MOD_OutputConfig_User` / `OutputChannelOrder`；
- `m_bPanelDualPort=1` 对应 VOP_21[8] + MOD_4A[1]；
- `m_bPanelDoubleClk=1` 对应双口时钟配置；
- 当前 Linux 没有对应实现。

这给出了比“第二路输出未知”更具体的静态目标：

> 先确认 bootloader 是否已经设置 VOP_21[8] 和 MOD_4A[1]；若没有，当前
> Linux 缺的正是这两位的双口使能，而不是 GOP/SC 图层。

限制：这两个名字是 TCON/PNL 寄存器位名，手上还没有 M7642 的
`VOP_21`/`MOD_4A` 物理地址/TCON 访问接口；`MHal_PNL_TCON_Init` 在 utpa2k
里为空，`TCON183.bin` 的记录格式此前也未完全解析。下一步静态工作是：

1. 从 mboot/utpa2k 的 `MHal_PNL_Read_TCON_SubBank`/`Switch_TCON_SubBank`/`MOD_*`
   路径里找出 `VOP_21`/`MOD_4A` 的访问基点；
2. 在 Android normal 与 Linux normal 下读取/对比这两位；
3. 若 Linux 缺少，优先在 mstar-pnl 启动路径补 `VOP_21[8]` 和 `MOD_4A[1]`。

板子保持 stock Android。


## 54. dual-port 静态排查：MIU/DualAID 不是主路，仍指向 PNL/TCON（2026-12-23 05:2x）

继续从 utpa2k 里找“第二路/双口”相关实现：

```text
MDrv_XC_EnableMiuDualMode                 -> 固定返回 0（空实现）
MDrv_XC_SetDualFrameBufferAddress         -> 固定返回 0（空实现）
MDrv_XC_SetDualFrameBufferAddressSilently -> 同为空实现
mvideo_pnl_is_dualport                    -> 读取 PNL 私有结构 offset 0x3944 的字节
MHal_XC_EnableDualAIDSource               -> 设置 0x1F205CFC bit0
MHal_XC_SetDualAID                        -> 设置 0x1F205CFC 相关的 bitmask
```

调用图：

```text
MHal_XC_EnableDualAIDSource <- MDrv_XC_Set420ModeUserEnable
MHal_XC_SetDualAID          <- GE (TrapezoidBlit)
```

也就是说：

1. **MIU dual mode / dual framebuffer 在 M7642 的 utpa2k 里是空的**，不是下半屏的供数来源；
2. DualAID 是 4:2:0 / GE 的路径，不是正常 4K 面板的双口使能；
3. Android 运行态 0x1F205CFC = 0xF001，bit0 为 1；Linux 仍需对比，但这属于 420/GE 路径，优先级低于 panel dual-port。

前面找到的 panel 配置仍然是唯一明确的显示双口开关：

```text
m_bPanelDualPort = 1  -> VOP_21[8] + MOD_4A[1]
```

`mvideo_pnl_is_dualport` 读取 PNL 私有状态 0x3944，没有找到直接调用者；它更像是供上层查询
的 status，不是寄存器设置点。

另外，MDrv_XC_EnableMiuDualMode 和 SetDualFrameBufferAddress 的空实现也解释了为什么
只改 GOP/SC 或试图 SetDualFrameBufferAddress 没有结果：SoC 这一层的 dual FB/MIU 路径
在当前代码里没有实现。

下一步仍然优先定位 `VOP_21`/`MOD_4A` 的 TCON 访问路径和 Android/Linux 值；MIU dual
和 DualAID 可以先排除。


## 55. TCON 子 bank/补丁入口确认（2026-12-23 05:3x）

继续看 PNL/TCON 访问实现：

```text
MHal_PNL_Read_TCON_SubBank
MHal_PNL_Switch_TCON_SubBank
MHal_PNL_TCON_Patch
MHal_PNL_TCON_GPIOPatch
MDrv_PNL_TCON_Init
MDrv_PNL_TCON_Set_PanelConig
```

关键地址/行为：

```text
MHal_PNL_Read_TCON_SubBank:
  读取 0x1F206000 的低字节

MHal_PNL_Switch_TCON_SubBank:
  写 0x1F206000 的低字节（高字节保持）

MHal_PNL_TCON_Patch:
  写 0x1F206000 低 4 位 = 8
  写 0x1F20600C bit1

MHal_PNL_TCON_GPIOPatch:
  写 0x1F206000 低字节 = 0x0A
  写 0x1F206140 bit1

MDrv_PNL_TCON_Init:
  直接调用 MHal_PNL_TCON_Init；后者在 M7642 中直接 return

MDrv_PNL_TCON_Set_PanelConig:
  取 PNL resource，调用 MHal_PNL_Init_XC_Clk
```

这说明 `0x1F206000` 是 **PNL/TCON 的子 bank/控制寄存器**，不是
`VOP_21`/`MOD_4A` 本身；`MHal_PNL_TCON_Patch`/GPIOPatch 只改 sub-bank
选择和 GPIO patch 位，也没有看到 `VOP_21[8]`/`MOD_4A[1]`。

结合前几节：

- `MDrv_XC_EnableMiuDualMode`、`SetDualFrameBufferAddress` 是空实现；
- `MHal_XC_EnableDualAIDSource` 只属于 420/GE 路径；
- `mvideo_pnl_is_dualport` 只读取 PNL 私有状态；
- `0x1F206400` 是 PNL 间接访问/控制寄存器，不是可直接写的 lane mask；
- `MHal_PNL_TCON_Init` 为空，TCON 表更可能由 mboot 初始化，或需要单独的
  TCON 表编程路径。

因此当前还没有从 4.9 模块中找到 `VOP_21`/`MOD_4A` 的直接写入点；仍需：

1. 在 `MHal_PNL_Init_MOD` / `MHal_PNL_SetOutputType` 中寻找以 PNL 间接
   寄存器写入 `MOD_4A`/`VOP_21` 的序列；
2. 反查 `TCON183.bin` 表项与 PNL 间接访问的对应关系；
3. 比较 Android/Linux 的 `0x1F206000`、`0x1F206400`、`0x1F223D1C`
   和相关 VOP/PNL 页，确认双口 bit 是否在 Linux 被清掉。

板子保持 stock Android。


## 56. mboot/TCON 表的静态入口（2026-12-23 05:4x）

从 `utpa2k` 看，TCON 子 bank 访问只在 `0x1F206000`：

```text
MHal_PNL_Read_TCON_SubBank  : read 0x1F206000 low byte
MHal_PNL_Switch_TCON_SubBank: write low byte, high byte preserved
MHal_PNL_TCON_Patch         : 0x1F206000 low nibble = 8, 0x1F20600C bit1
MHal_PNL_TCON_GPIOPatch     : 0x1F206000 low byte = 0x0A, 0x1F206140 bit1
```

`MDrv_PNL_TCON_Init` 仍只是调用空的 `MHal_PNL_TCON_Init`，
`MDrv_PNL_TCON_Set_PanelConig` 调用 `MHal_PNL_Init_XC_Clk`；这些路径都没有
出现 `VOP_21`/`MOD_4A`。

另一方面，mboot 的原始镜像/反汇编里能找到：

```text
MDrv_PNL_TCON_DumpMODRegTab       字符串引用 VA 0x2754235c
PNL_DBG:u8TConBinVersion          字符串引用 VA 0x27544a08
_parseAndDump_TCON_bin            字符串；在 0x2747473c 有代码引用
Load_TConToFlash                  多个代码引用
```

其中 `MDrv_PNL_TCON_DumpMODRegTab` 的调试字符串确认 mboot 有
`MDrv_PNL_TCON_DumpMODRegTab`/TCON MOD 表逻辑；`_parseAndDump_TCON_bin`
则说明 mboot 内确实有 TCON183 解析/转储路径。下一步应：

1. 从 `0x2747473c` 回溯 `_parseAndDump_TCON_bin` 的调用者，定位真正的 TCON183
   解析循环；
2. 在该循环里找对 `MOD_4A`/`VOP_21`（或 TCON MOD/VOP 子表）的写入；
3. 验证 Android normal 与 Linux normal 的双口 bit 差异。

当前 Linux 的 `mstar-pnl.c` 仍没有任何 `VOP_21`/`MOD_4A` 设置；
`MDrv_XC_EnableMiuDualMode` 等 MIU 路线继续排除。板子保持 stock Android。


## 57. mboot TCON 表代码的进一步静态定位（2026-12-23 05:5x）

用 mboot 反汇编（基址 0x27400000，文件到 VA 映射已按 mboot-an.py）看
`MDrv_PNL_TCON_DumpMODRegTab`/TCON 表字符串附近：

- `0x2754235c` 是 `MDrv_PNL_TCON_DumpMODRegTab` 的调试字符串引用；
- 其前后代码不是纯打印，存在以 `0x300000` 为基址偏移的 TCON 寄存器
  load/strh 序列，例如：

```text
sub r5, r5, #0x300000
ldr r1, [base]
add r5, r1, r5, lsl #1
ldrh ...
bic/orr ...
strh ... [r5]
```

说明 mboot 里确实有 TCON 寄存器块访问/补丁逻辑，而不是只有名字。

- `_parseAndDump_TCON_bin` 的代码字符串引用在 `0x2747473c`；附近有按
  6 字节记录循环、读取 16 位字段并比较 `0x54` 的代码。该处更像
  TCON 表/结构解析或转储逻辑，需要在下一轮定位其函数边界。
- `_parseAndDump_TCON_bin`、`Load_TConToFlash` 的字符串和引用证明 TCON
  初始化路径在 mboot 侧，而不是当前 Linux `mstar-pnl`。

当前限制：

1. 仍未能从该段直接读出 `VOP_21[8]`/`MOD_4A[1]`；
2. 需把 mboot 的 TCON 表解析结果与 `TCON183.bin` 及 PNL 间接寄存器访问
   （0x1F206000/0x1F206400）对应；
3. 还需比较 Android normal 与 Linux normal 的 TCON/PNL 实际值。

板子保持 stock Android。


## 58. TCON183 的 6 字节记录与 VOP 输出配置候选（2026-12-23 06:0x）

继续对照 mboot 代码和 TCON183 数据：

- mboot 在 `0x274746b4` 附近按 **6 字节**步进解析记录；
  `ldrh` 读第一个 16 位，随后比较 `#0x54`，再取后面的 16 位字段；
- 这与 `TCON183.bin` 的多个子表吻合，例如 `0x2558` 开始：

```text
1e 11 ff 2c 00 11    -> reg 0x111e, mask 0x2cff, value 0x1100
1e 12 ff 2c 00 11    -> reg 0x121e, mask 0x2cff, value 0x1100
...
```

即 6 字节记录很可能是：

```text
{ u16 reg, u16 mask, u16 value }
```

在 TCON183 偏移 `0x27f0` 找到一条非常关键的记录：

```text
1e 11 ff ff 55 55
-> reg=0x111e, mask=0xffff, value=0x5555
```

`0x5555` 与 xcker 的 `MApi_PNL_MOD_OutputConfig_User` 实参一致，而且
`0x5555` 的 bit8 为 1；结合面板配置注释：

```text
m_bPanelDualPort -> VOP_21[8], MOD_4A[1]
```

这条 **`reg=0x111e, value=0x5555`** 很可能是 TCON183 中 VOP/panel 输出配置
对应的记录（是否就是 `VOP_21` 还需要按 M7642 的 TCON 寄存器编号映射确认）。

同时检查 TCON183 未找到简单的 `0x0094`/`0x4A`（MOD_4A 可能使用了不同的
寄存器编号/子 bank 编码），所以 `MOD_4A[1]` 还不能从该文件直接定位。

下一步：

1. 用 mboot 的 TCON 解析函数/表，把 `0x111e` 映射到 TCON 寄存器编号；
2. 在 TCON183 的其他子表（尤其 0x21fc/0x2214/0x27ea 附近）寻找 MOD_4A；
3. 对比 Android normal 与 Linux normal 写入 TCON183 表的差异；
4. 若 Android 确实写 `{0x111e,0xffff,0x5555}` 而 Linux 不写，可以作为双口
   使能缺失的直接证据。

板子保持 stock Android。


## 59. 实测排除 panel dual-port 配置差异（2026-12-23 06:1x）

根据 `MHal_PNL_SetOutputType` 的静态结果，输出配置写在：

```text
MHal_PNL_SetOutputType:
  mov w1,#0x5555
  add x0,x0,#0x223<<12
  strh w1,[x0,#3072]    -> base + 0x223C00
```

于是用 Android probeRW 与 Linux normal `/dev/mem` 对比：

| 寄存器 | Android | Linux normal |
|---|---:|---:|
| `0x1F223C00` | `0x00005555` | `0x00005555` |
| `0x1F223C04` | `0x00000055` | `0x00000055` |
| `0x1F223D1C` | `0x00000900`（本次） | `0x00000900` |

`0x1F223C00`/`C04` 正好是 `0x5555`/`0x55`，与 xcker 的
`MApi_PNL_MOD_OutputConfig_User(0x5555,0x55,0)` 一致；Android 和 Linux 相同。

这推翻了“Linux 完全没有设 VOP_21/MOD_4A 双口配置”的假设：
`OutputConfig_User` 的 0x5555/0x55 以及 `0x1F223D1C=0x900` 在 Linux 已经存在。
之前 Android 读到 `0x1F223D1C=0x100` 是运行时变化值，不能作为静态差异。

因此需要把焦点从“panel output config 缺失”转移到：

1. **SC1/SC2 的 mux/window/输出路由**；
2. 第二路输出是否由 **SC1/SC2/TCON** 供数，而不是 GOP0/1/2 窗口；
3. 已知 Android/Linux 的 SC1 差异（旧注记：Android SC mux=0x0C,
   SC window=0x0630；Linux normal 两者为 0），需要重新按当前测试镜像核对。

本轮已恢复 stock p8 与 Android。


## 60. SC1 mux/window 不是简单寄存器差异：还有 SC 命令队列（2026-12-23 06:2x）

回看旧实验：S1/S2 已经试过直接写 Android 的值：

```text
0x1F201754 = 0x000C
0x1F205C04 = 0x0030/0x0630
```

结果画面没有变化（见 gop-enable-protocol.md 的 S1/S2）。
所以“SC mux/y 值不同”本身不是缺失点。

进一步静态看 `Hal_SC_mux_set_mainwin_ip_mux`：

```text
base = resource private
check MDrv_XC_OPTEE_IsAnyPipe_Active
0x1F201754 bits[5:2] = mux
0x1F205C04 bits[7:4] = window
同时：
  private +0x5000 + 0x442  -> 命令计数
  private +0x5000 + 0x446  -> 写入 0x102e02 类型的命令
  private +0x5000 + 0x448  -> 命令队列/窗口数据
```

`Hal_SC2_mux_set_mainwin_ip_mux` 也有一样的 SC private 命令队列写入，
并检查 `MDrv_XC_OPTEE_IsAnyPipe_Active`。也就是说：

- 直接写 `0x1F201754`/`0x1F205C04` 只复制了寄存器可见值；
- vendor 的 SC mux 操作还会把命令压入 **SC 私有命令队列**，由 pipe/SC
  处理路径消费；
- 当前 Linux 没有 SC 队列/SC 驱动路径，所以单独写两个寄存器不足以复现
  Android 的 SC 状态（这也解释了 S1/S2 无变化）。

新的排查重点：

1. `MDrv_XC_OPTEE_IsAnyPipe_Active` 与 SC 命令队列由谁驱动；
2. Linux 需要移植的是 SC 命令队列/GOP_SC 连接，而不只是 mux/window 两个
   寄存器；
3. 旧注记提到 `GOP_SC_IP2SC` / `GOP_SC1_GOPEN`（GOP→SC 打开）不在当前头文件，
   需要从 vendor 二进制/其他头文件补出。

板子已恢复 stock Android/p8。


## 61. GOP→SC 使能入口找到：HAL_GOP_SetGOPEnable2SC（2026-12-23 06:3x）

继续查 `GOP_SC_IP2SC`/`GOP_SC1_GOPEN`，在 `utpa2k` 里找到对应的
硬件/驱动实现：

```text
HAL_GOP_SetGOPEnable2SC
MDrv_GOP_SetGOPEnable2SC
HAL_GOP_SetGOPEnable2Mode1
HAL_GOP_MIXER_SetGOPEnable2Mixer
```

代码关系：

```text
Ioctl_GOP_Init        -> MDrv_GOP_SetGOPEnable2SC
Ioctl_GOP_SetDst      -> MDrv_GOP_SetGOPEnable2SC
Ioctl_GOP_SetProperty -> MDrv_GOP_SetGOPEnable2Mode1
MDrv_GOP_SetGOPEnable2SC -> HAL_GOP_SetGOPEnable2SC
```

`HAL_GOP_SetGOPEnable2SC` 的行为：

- 读取 GOP 寄存器 `0x1FFC` 和 `0x2F0C`；
- 按 GOP 实例检查 destination/使能状态；
- 写入一组 **GOP 地址 0x402F42..4A**（4A/48/46/44/42 这些偏移）
  的位，完成 GOP→SC 的连接/使能。

这很可能更清楚解释了为什么此前：

```text
 「直接改 GOP0/GOP1 窗口：下半屏不变」
 「GOP2 -> 0x2D100000：上半屏白，下半屏条纹」
```

因为 Linux 的 `mstar-gflip` 只实现了填入 GOP window/CTRL，没有调用
vendor 的 `HAL_GOP_SetGOPEnable2SC`/对应 GOP_SC 位；GOP0/GOP1 即使
窗口和地址改了，也没有真正建立到 SC/输出的连接。GOP2 的上半屏
可能是另一条已存在的直接路径。

当前 Linux 驱动中搜不到 `GOP_SC`、`Enable2SC`、`2F4x` 等实现，
说明这条 GOP→SC 使能路径需要移植/模拟。这也是比 mux/window 值更
上游的缺失层。

下一步：

1. 在 `mstar-gflip` 中补出 GOP_SC 使能（或直接调用/模拟
   `HAL_GOP_SetGOPEnable2SC` 的 0x402F4x 位）；
2. 对比 Android normal 与 Linux normal 的 GOP_SC 寄存器；
3. 观察 GOP0/GOP1 窗口在补齐 GOP→SC 使能后是否开始影响下半屏。

板子恢复 stock Android/p8。


## 62. GOP→SC 的具体寄存器实现与 Linux 缺口（2026-12-23 06:4x）

`HAL_GOP_SetGOPEnable2SC` 的具体访问还可以进一步拆开：

```text
HAL_GOP_Read16Reg 0x1FFC
HAL_GOP_Read16Reg 0x2F0C
HAL_GOP_Write16Reg 0x402F42 / 44 / 46 / 48 / 4A ...
```

`HAL_GOP_Write16Reg` 会按地址高位识别 GOP 内部 bank：

```text
0x1200, 0x2800, 0x2F00, 0x1F00, 0x0600 ...
```

`HAL_GOP_SetGOPEnable2SC` 对 GOP0..4 的 destination 位做 RMW，最后
把结果写进 GOP 的 `0x402F4x` 组；这些寄存器就是当前 Linux
`mstar-gflip` 没有触碰的 GOP→SC 连接层。

调用链：

```text
Ioctl_GOP_Init -> MDrv_GOP_SetGOPEnable2SC -> HAL_GOP_SetGOPEnable2SC
Ioctl_GOP_SetDst -> MDrv_GOP_SetGOPEnable2SC
```

当前 `mstar-gflip.c` 只有 GOP window/CTRL/bank 提交，没有
`GOP_SC`、`Enable2SC`、`0x402F4x` 代码。因此：

- GOP0/GOP1 的窗口虽然可以写入，但没有真正进入 SC/输出；
- 之前直接改 SC mux/window 也没有用，因为 SC 的 GOP 输入连接本身未建立；
- GOP2 的上半屏白可能是另一条已存在的直接路径，需要后续用实际寄存器验证。

下一步是移植/模拟 `HAL_GOP_SetGOPEnable2SC` 的 GOP→SC 位，并对比
Android normal 与 Linux normal 的 `0x402F4x`。


## 63. GOP_SC 的实测候选地址为零（2026-12-23 06:5x）

用 `HAL_GOP_Write16Reg` 的地址规则推导 `HAL_GOP_SetGOPEnable2SC` 的
`0x402F4x` 落到 RIU：

```text
0x402F4A -> RIU 0x1F268094
0x402F42 -> RIU 0x1F268084
...
```

在 Android normal、probeRW 读 `0x1F268080..0x1F26809C`：

```text
全部 0
```

这与原先“Android 会通过 0x402F4x 设置 GOP_SC”的假设不一致，说明：

- `Ioctl_GOP_Init` / `Ioctl_GOP_SetDst` 这条路径在 M7642 Android 当前显示态
  **可能没有调用**，或者 `0x402F4x` 的 RIU 映射/访问被其它逻辑屏蔽；
- 因而不能把 `HAL_GOP_SetGOPEnable2SC` 当成已确认的缺失层；
- 需要检查 Linux normal 同样的 `0x1F268080..` 值，并与 Android 的
  `Ioctl_GOP_Init` 调用路径对照。

目前 GOP→SC 仍然是一个候选，但“Android 已设置、Linux 未设置”没有证据。
下一步应优先检查：

1. Android 当前运行的 GOP 路径是否真的调用 `Ioctl_GOP_Init`/`SetDst`；
2. `0x1F2680xx` 是否是 GOP_SC 的真实物理映射；
3. 如果不是，应回到 `GOP_SC` 原始寄存器定义/其它 RIU bank 查找。

板子为 stock Android。


## 64. SC_REG/GOP_SC 当前 Android 值也为 0（2026-12-23 07:0x）

继续核对 `SC_REG` 基址：

```text
SC_REG(0) = 0x1F205E00  (GOP_SC_GOPEN / BANKSEL)
```

旧注记记录过 Android 的 `SC_REG(0)=0xFF00`（后更正为 `0xFF`）；
本轮 Android 现态用 probeRW 读：

```text
0x1F205E00 = 0
0x1F205E04 = 0
0x1F205E08 = 0x1400
```

因此当前 Android 正常态的 `GOP_SC_GOPEN` 也并非 `0xFF00`；它与
`0x1F2680xx` 的 GOP_SC 候选同为 0。这说明：

- `HAL_GOP_SetGOPEnable2SC` 的 0x402F4x 路径在 Android 当前态没有明显启用；
- `SC_REG` 的 GOP_SC_GOPEN 也不像一直在开启；
- 不能把 0x402F4x 或 SC_REG0 当作已确认的缺失层。

另外，xcker 只 import `MApi_GOP_SetConfigEx`，没有 import
`MApi_GOP_Init`/`MApi_GOP_SetGOPEnable2SC`；`Ioctl_GOP_Init`/`Ioctl_GOP_SetDst`
可能由其他 Android 服务调用，需要继续追踪，而不能直接从 xcker 推断。

当前要接受的限制：

```text
GOP->SC 使能路径：代码存在，但 Android 当前寄存器不显示启用
SC mux/window：直接写无效，且 SC 私有命令队列未实现
TCON/PNL 双口：Android/Linux 的 OutputConfig 0x5555/0x55 已相同
MIU dual/DualAID：空/无关路径
```

所以目前仍没有一条被证实能解释下半屏的显示线；下一步需要
Android 实际调用栈或 vendor 源码/更准确的寄存器映射。板子 stock Android。


## 65. Android GOP 初始化来自 libimgdisp，而非 xcker（2026-12-23 07:1x）

在 Android vendor libs 中搜索 GOP init 调用者，找到：

```text
/vendor/lib/libimgdisp.so:
  MApi_GOP_InitByGOP
  MApi_GOP_InitByGOP fail!
```

`xcker.ko` 只使用 `MApi_GOP_SetConfigEx`；它没有 `MApi_GOP_InitByGOP`。
`libmmdisp`/`libmi3`/libutpa 相关库也没有找到 GOP Init 调用。

libutopia 中的实现：

```text
MApi_GOP_InitByGOP:
  pthread_mutex
  UtopiaOpen(8, ...) / UtopiaIoctl(cmd 31)
  UtopiaIoctl(...)
```

而 `Ioctl_GOP_Init` 的反汇编里能看到：

```text
MDrv_GOP_SetGOPEnable2SC
MDrv_GOP_SetIPSel2SC
MDrv_GOP_InitMux
MDrv_GOP_SetIOMapBase
...
```

因此在 Android 上，GOP 初始化/SC 连接很可能是由
`libimgdisp` -> `MApi_GOP_InitByGOP` 这条 **用户态 HAL 路径**触发的，
而不是 xcker 或 `MApi_GOP_SetConfigEx` 单独完成。

当前 Linux 只有 kernel-side `mstar-gflip`，没有 Android 的
`libimgdisp`/`MApi_GOP_InitByGOP` 初始化层。这给了一个新的候选缺失层：

```text
Android: libimgdisp -> MApi_GOP_InitByGOP -> GOP init/SC enable
Linux:   缺失
```

但前面 `0x1F2680xx` 读回为 0，说明还需确认这条路径在 M7642 当前显示态
是否真的写 GOP_SC；下一步需要：

1. 反汇编 `libimgdisp.so`，确认它调用的 `MApi_GOP_InitByGOP` 参数及 GOP 实例；
2. 跟踪 `MApi_GOP_InitByGOP` 的 ioctl 号与 `Ioctl_GOP_Init` 的关系；
3. 对比 Android/Linux 的 GOP init 结果与 0x402F4x 值；
4. 只有确认这条 HAL 路径与下半屏相关，才在 Linux 重实现它。

板子保持 stock Android。


## 66. 修正：libimgdisp 中的 MApi_GOP_InitByGOP 没有找到直接调用（2026-12-23 07:2x）

上一节把 `libimgdisp.so` 的 `MApi_GOP_InitByGOP` 当作 Android GOP
初始化入口。进一步检查发现：

```text
libimgdisp.so:
  import MApi_GOP_InitByGOP
  string "MApi_GOP_InitByGOP fail!"
  但 disassembly 中没有 bl 到该 PLT stub
  readelf -r 只有 JUMP_SLOT，没有 ABS32 函数指针引用
```

也就是说，`MApi_GOP_InitByGOP` 可能是死 import/未使用，不能据此断言
Android 当前通过 `libimgdisp` 初始化 GOP。之前 0x1F2680xx 的 GOP_SC
候选读数也为 0，进一步说明这条路径没有确认。

当前能够确认的只有：

```text
utpa2k 中存在 HAL_GOP_SetGOPEnable2SC / MDrv_GOP_SetGOPEnable2SC
Ioctl_GOP_Init / Ioctl_GOP_SetDst 调用它们
Android 当前 0x1F2680xx、0x1F205E00 等候选寄存器为 0
xcker 不调用 MApi_GOP_InitByGOP
```

下一步应检查 `ImageDisp_init` / `ImageDisp_displayByGOP` 的真实调用链，
确认是否有通过函数指针或间接路径调用 `MApi_GOP_InitByGOP`；若没有，
则这条 libimgdisp 线索也应排除。板子 stock Android。


## 67. mboot 反汇编的符号/函数定位限制（2026-12-23 07:3x）

针对用户提出的“mboot 参考代码/反汇编/显示库静态分析应该能得出”的质疑，
重新核对：

- mboot 源码 `MsAppRegister.c` 中有 `MsDrvGOP_Init()` 调用；
- mboot 二进制中存在 `MsDrvGOP_Init` 名称字符串，VA `0x2768411d`，
  代码引用出现在 `0x2744f45c`/`0x2744f498`/`0x2744f4f4`；
- 反汇编该处是 bootlogo/命令路径的字符串/调试引用，未直接看到对
  `MsDrvGOP_Init` 的函数调用；具体函数体/地址仍未被唯一确定。
- `libapiGOP.a`：
  ```text
  k2 / emerald    archive 可被 ar 解析
  celtics/clippers archive 报 malformed
  ```
  `libapiPNL.a` 多个 BSP 也报 malformed。也就是说，参考源码只提供了一部分，
  预编译库并不总能直接反汇编。
- `libimgdisp.so` 的 `MApi_GOP_InitByGOP` 仍然只有 import、无不带间接调用的
  直接调用；不能仅凭 import 认为它会调用。
- mboot 的符号名表（0x252.../0x286...）有函数名字符串，但未找到对应的
  “名字 → 地址”表；需要借助调用点/命令表/签名反向定位。

所以答案不是“静态分析不能”，而是：

```text
mboot 的参考源码不完整 + 部分预编译 archive malformed + 无符号地址表
       ↓
需要用反汇编锚点/已知源码/编译器特征恢复函数边界
       ↓
然后再与 utpa2k/libutopia/Android libs 的静态调用图对齐
```

这项工作尚未做完；之前 “必须拿 Android 实际调用栈/vendor 源码” 的 blocked
结论应撤回。下一步继续静态反汇编，优先：

1. 在 mboot 命令表/调用点恢复 `MsDrvGOP_Init`/`MsDrv_PNL_Init` 的函数地址；
2. 用 `k2`/`emerald` 的 libapiGOP.a 对照 `MApi_GOP_InitByGOP`/GOP_SC；
3. 追踪 `libimgdisp` 的间接/函数指针调用，确认是否真的使用 GOP init。


## 68. 静态材料限制：参考 BSP 是 MIPS，不是 M7642 的 ARM mboot（2026-12-23 07:5x）

继续检查 `libapiGOP.a` 后确认：

```text
k2 / emerald 的 libapiGOP.a 能 ar 解析
但里面的 apiGOP.o 是：
  ELF 32-bit LSB relocatable, MIPS, MIPS32
而 M7642 的 mboot.bin 反汇编是 ARM32
```

因此 k2/emerald 的 GOP 库不能拿来直接对应 M7642 mboot；
`celtics`/`clippers` 的 libapiGOP.a/libapiPNL.a 又报 malformed。
这解释了为什么当前参考库不能直接给出 `MsDrvGOP_Init`、`MApi_GOP_InitByGOP`
的真实实现。

另外 `MsDrvGOP_Init` 的源码调用只在 `MsAppRegister.c` 里出现，
mboot 二进制中的名称字符串也没对应“名称→地址”表；现在需要在
实际 ARM mboot 里按调用点/命令表/签名恢复函数地址。

所以回答“能否通过 mboot 参考代码和静态分析得出”：

- **能得出 mboot 的调用关系、寄存器访问实现、GOP/PNL/TCON 算法**，
  但必须基于 **M7642 自己的 ARM mboot 和 ARM/ARM64 库**；
- 当前参考的 k2/emerald 库架构不匹配，celtics/clippers archive malformed，
  不能直接用作反汇编源；
- Android libimgdisp 的 `MApi_GOP_InitByGOP` 仍是未证实调用；
- 下一步应先确定正确的 M7642 ARM BSP 库，或直接从 ARM mboot 恢复
  `MsDrvGOP_Init`、`MsDrv_PNL_Init` 的函数边界，再做调用图。

板子保持 stock Android。


## 69. 纠正：celtics/clippers 的 BSP 库是 ARM，可从 malformed archive 抽取 ELF（2026-12-23 08:0x）

上一条只测试了 k2/emerald：
MIPS32，不能用于 M7642 ARM mboot。

现在检查 celtics/clippers：

```text
libapiGOP.a / libapiPNL.a 虽然 ar 报 malformed
但文件内部有 ELF magic，抽出来是：
  ELF 32-bit LSB relocatable, ARM, EABI5
```

已从 archive 中按 ELF magic + section table 抽出 ARM object，例如：

```text
celtics/libapiGOP.a:
  obj00.o: MApi_GOP_InitByGOP
  obj03.o: MDrv_GOP_SetGOPEnable2SC
  obj05.o: HAL_GOP_SetGOPEnable2SC
celtics/libapiPNL.a:
  obj03.o: MDrv_PNL_TCON_Init
```

`clippers` 也有相同的 ARM object。

`MApi_GOP_InitByGOP` 的 ARM 反汇编确认：

```text
UtopiaOpen(5, ...)
UtopiaIoctl(... GOP init ...)
```

这与 libutopia 中 `MApi_GOP_InitByGOP` 的接口一致；真正的寄存器使能由
`Ioctl_GOP_Init` / `MDrv_GOP_SetGOPEnable2SC` / `HAL_GOP_SetGOPEnable2SC`
完成。

因此之前的“参考库不能用于 M7642”说法需要修正为：

```text
k2/emerald：MIPS，不匹配
celtics/clippers：ARM，虽然 ar malformed，但可以手动抽 ELF object
```

这给出一条实际的静态路线：

1. 从正确的 ARM BSP（celtics 或 clippers）抽取 GOP/PNL/TCON object；
2. 反汇编 `MApi_GOP_InitByGOP`、`MDrv_GOP_SetGOPEnable2SC`、`MDrv_PNL_TCON_Init`；
3. 与 utpa2k 和实际 M7642 mboot 二进制比对函数/寄存器；
4. 继续补出 MsDrvGOP_Init 的调用参数和 boot 初始化顺序。

板子保持 stock Android。


## 70. ARM BSP 反汇编：celtics 更接近 M7642 utpa2k；MApi_GOP_InitByGOP 接口（2026-12-23 08:1x）

从 celtics/clippers 抽取的 ARM object 继续反汇编：

- `MApi_GOP_InitByGOP`：
  ```text
  UtopiaOpen(5, ...)
  UtopiaIoctl(..., GOP init info, 0x18)
  ```
  它是 mboot 用户态 GOP 初始化接口，不直接写 RIU；
- mboot 的 `MDrv_GOP_SetGOPEnable2SC`/`HAL_GOP_SetGOPEnable2SC` 已经能找到；
- celtics 与 clippers 的 HAL 有差异：

```text
celtics HAL_GOP_SetGOPEnable2SC: 主要写 0x402F4x
clippers HAL: 还额外写 0x2F6E / 0x2F70 组
```

而当前 M7642 的 `utpa2k` HAL 反汇编中没有 `2F6E/2F70` 组，
更接近 **celtics** 的版本。因此后续 M7642 静态分析优先使用
**celtics 的 ARM BSP object**，而 clippers 可能属于另一种芯片修订。

此外：

```text
celtics/libapiPNL.a obj03:
  MDrv_PNL_TCON_Init -> MHal_PNL_TCON_Init
```

PNL TCON 初始化仍需继续沿 `MHal_PNL_TCON_Init` 和 mboot 的
`Init_TCON_Panel`/`_parseAndDump_TCON_bin` 路径恢复。

结论：之前“参考库不能用于静态分析”需要修正为：

```text
k2/emerald: MIPS，不能用
celtics/clippers: ARM，可从 malformed archive 抽 ELF
M7642 utpa2k 与 celtics 的 GOP HAL 更接近
```

下一步优先反汇编 celtics 的 GOP/PNL/TCON object，并与 mboot 调用点对齐。


## 71. celtics ARM 对象反汇编结果（2026-12-23 08:2x）

继续从 celtics/clippers 的 ARM object 反汇编：

```text
MHal_PNL_TCON_Init:
  celtics: bx lr
  clippers: bx lr
```

即这两个 ARM BSP 的 PNL TCON_Init 都是空实现；`MDrv_PNL_TCON_Init` 只是跳到
`MHal_PNL_TCON_Init`。因此 TCON 表初始化不在 `libapiPNL.a` 的这一层。

`libapiGOP.a` 中：

```text
MApi_GOP_InitByGOP:
  UtopiaOpen(5, ...)
  UtopiaIoctl(..., 0x18)
```

`HAL_GOP_SetGOPEnable2SC`：

```text
celtics  写 0x402F4x 为主
clippers 另写 0x2F6E / 0x2F70
```

M7642 的 utpa2k HAL 没有 `2F6E/2F70`，因此当前更接近 **celtics**；
后续使用 celtics ARM 对象作为参考实现。

当前找不到的：

```text
Init_TCON_Panel
_parseAndDump_TCON_bin
MDrv_PNL_Update_Ini_Para
MsDrvGOP_Init
```

它们不在已抽出的 `libapiGOP.a`/`libapiPNL.a` 对象中，可能在
`MstarApp`/mboot 主二进制或其它预编译库里；需要继续定位
`MstarApp` 的 object/库或直接在 ARM mboot 中按调用点反汇编。

板子保持 stock Android。


## 72. mboot panel_init 命令的实际反汇编路径（2026-12-23 08:3x）

通过 mboot 命令表找到：

```text
panel_pre_init 0x2743fc70
panel_init     0x2743fd90
```

反汇编 `panel_init` 命令：

- 检查面板参数；
- 调用 `0x2743f698`（panel init 辅助函数）；
- 该辅助函数检查面板分辨率是否为 **3840x2160**（`cmp #0xf00` / `#0x870`）；
- 调用 `0x27473acc`（返回值 5）和 `0x27474b00`；
- 最终调用 `0x27474b28`。

`0x27474b28` 的实际代码包含：

```text
0x5555 / 0x555 参数
调用 0x2753b64c(0x5555, 0x555, 0)
调用 0x27538918
调用 0x2753bf34
检查 panel 结构 offset +8 的 field
```

`0x2753b64c(0x5555,0x555,0)` 与 Android/Linux 的：

```text
0x1F223C00 = 0x5555
0x1F223C04 = 0x55
```

以及 xcker 的 `MApi_PNL_MOD_OutputConfig_User(0x5555,0x555,0)` 完全对应。
这说明 mboot 的 `panel_init` 已经执行过 panel output config，和 Android/Linux
寄存器相同的 `0x5555/0x555` 不是 Linux 独缺的配置。

同时 `panel_pre_init` 的辅助函数是：

```text
0x2743f8ac:
  清栈缓冲
  调用 0x2740d020
  ...
```

`panel_init` 的辅助函数 `0x2743f698` 与 `panel_pre_init` 的
`0x2743f8ac` 属于两个不同阶段；后续继续反汇编它们可确定：

1. TCON183 表解析/写入在哪一步；
2. `MsDrvGOP_Init` 是否由哪条路径调用；
3. mboot 是否初始化 GOP0/GOP1/GOP2 哪些实例；
4. Linux 启动时 mboot 留下了哪些 GOP/PNL/TCON 状态。

当前板子保持 stock Android。


## 73. panel_init 的两段 helper 与 0x5555 输出配置（2026-12-23 08:4x）

继续反汇编 mboot 的 `panel_init`：

```text
panel_pre_init (0x2743fc70) -> 0x2743f8ac
panel_init     (0x2743fd90) -> 0x2743f698
```

`0x2743f698` 的实际行为：

```text
调用 0x27538918
检查 panel 分辨率 3840x2160
  cmp #3840 / #2160
调用 0x27473acc（返回 5）
调用 0x27474b00
调用 0x27474b28
```

`0x27474b28` 内出现：

```text
0x5555 / 0x555
0x2753b64c(0x5555, 0x555, 0)
0x27538918
0x2753bf34
0x2740f658
```

`0x2753b64c` 的三参数与 xcker/kernel 的
`OutputConfig_User(0x5555,0x555,0)` 形态一致；因此
`0x27474b28` 是 bootloader 面板输出配置/初始化段的强候选。
它与 Android/Linux 已测得的 0x1F223C00/C04 相同，说明这段 boot 配置
不是 Linux 独缺项。

`0x2743f8ac`（panel_pre_init 路径）是另一段：

```text
0x2743f8ac:
  清栈缓冲
  0x2740d020
  ...
```

下一步需要做的是：

1. 确定 0x2743f698 / 0x27474b28 的函数名（是否为
   `Init_TCON_Panel` / `MsDrvGOP_Init` / `MsDrv_PNL_Init`）；
2. 从 0x27474b28 的 callee（0x27538918、0x2753bf34、0x2740f658）
   找到 GOP/PNL/TCON 的实际写寄存器序列；
3. 在 `panel_pre_init`/`panel_init` 路径中定位 TCON183 解析和写入；
4. 对比 Linux 的 mstar-pnl/gflip 初始化顺序。

板子 stock Android。


## 74. mboot 函数名锚点：MsDrv_PNL_Init 与 Init_TCON_Panel（2026-12-23 08:5x）

用 mboot 字符串引用定位函数：

```text
MsDrv_PNL_Init  string VA 0x276841bd
  refs: 0x27474c68, 0x27474fa0, 0x27474fd4, 0x2747501c,
        0x2747505c, 0x27475080, 0x27475404
```

这些引用落在 **0x27474b28** 开始的函数内，因此：

```text
0x27474b28 = MsDrv_PNL_Init
```

该函数内部确实包含：

```text
0x5555 / 0x555
0x2753b64c(0x5555,0x555,0)
MsDrv_PNL_Init ...
```

这与 Android/Linux 的 `0x1F223C00=0x5555`、`0x1F223C04=0x55`
一致，确认 bootloader 的 `MsDrv_PNL_Init` 会设置这两个值。

`Init_TCON_Panel` 字符串没有代码引用；但 `panel_init` 命令的 helper
`0x2743f698`：

```text
检查 3840x2160
调用 MsDrv_PNL_Init (0x27474b28)
```

因此 **0x2743f698 很可能是 `Init_TCON_Panel`**（待其它字符串/符号交叉验证）。
`panel_pre_init` 的 helper 为 0x2743f8ac，调用 0x2740d020。

`MsDrvGOP_Init` 的字符串引用在 0x2744f45c/0x2744f498/0x2744f4f4，
对应函数与 panel_init 路径不同，需继续恢复。

结论：mboot 的 PNL 初始化路径已经和 Android/Linux 的 0x5555/0x555 对应；
尚未确定的是 TCON183 表和 GOP0/GOP1/GOP2 实例初始化。

板子保持 stock Android。


## 75. MsDrvGOP_Init 函数入口（2026-12-23 09:0x）

`MsDrvGOP_Init` 的字符串引用在：

```text
0x2744f45c
0x2744f498
0x2744f4f4
```

反汇编回溯发现它们位于 **0x2744f350** 开始的函数内。该函数：

```text
push {r4,r5,r6,r7,lr}
...
调用 0x274fb390
调用 0x274fb438
调用 0x274fb4dc
...
调用 0x274f9c48
调用 0x274fb974
调用 0x274fa4d8
...
```

因此：

```text
0x2744f350 = MsDrvGOP_Init（强候选）
```

`MsDrvGOP_Show` 的引用在 0x2744f8cc/0x2744f900/0x2744f94c，
属于后续另一函数。

下一步反汇编 `0x274fb390/0x274fb438/0x274fb4dc` 等功能，检查它们是否
最终调用 HAL/MDrv 的 GOP_SC 使能或直接写 GOP 寄存器。

另外已经确认：

```text
0x27474b28 = MsDrv_PNL_Init
0x2743f698 = panel_init 的 Init_TCON_Panel 强候选
```

目前 mboot 的 main panel/GOP init 入口已经可以按地址定位。
板子保持 stock Android。


## 76. MsDrvGOP_Init 的 callee 不是直接的 GOP RIU 写入（2026-12-23 09:1x）

`0x2744f350`（MsDrvGOP_Init 强候选）调用：

```text
0x274fb390
0x274fb438
0x274fb4dc
0x274f9c48
0x274fb974
0x274fa4d8
```

检查这些 callee：

```text
0x274fb390 / 0x274fb438 / 0x274fb4dc：
  通过 0x274bc370 发送 0xC01 命令
  参数中有 GOP 数据/索引
0x274f9c48 / 0x274fb974 / 0x274fa4d8：
  也主要是 MsOS/命令封装（0xC03 等）
```

所以 `MsDrvGOP_Init` 本身更像是 MStarApp/MsOS 的 GOP 初始化接口，
而不是直接写 GOP RIU；实际 `MDrv_GOP`/`HAL_GOP` 寄存器操作仍在更下层。

这与前面：
```text
MApi_GOP_InitByGOP -> UtopiaOpen/UtopiaIoctl
HAL_GOP_SetGOPEnable2SC -> 0x402F4x
```
一致：mboot/Android 的上层通过命令/Utopia 进入下层，真正寄存器值要在
MDrv_GOP/HAL_GOP 以及 GOP_SC 层观察。

下一步需要继续跟进 0x274fb390 等 callee 的 0xC01 命令到哪个 MsOS/GOP
处理函数，并与 celtics/clippers ARM 对象中的 `MDrv_GOP_SetGOPEnable2SC`
做调用图对照。板子 stock Android。


## 77. MsDrvGOP_Init 确认调用 MApi_GOP_InitByGOP（2026-12-23 09:2x）

继续按字符串定位 `MsDrvGOP_Init` 的 callee：

```text
0x274fb974 -> 引用 MApi_GOP_InitByGOP
0x274f9c48 -> 引用 MApi_GOP_GWIN_SetForceWrite
0x274fa4d8 -> 引用 MApi_GOP_GWIN_SwitchGOP
0x274fb438 -> 引用 MApi_GOP_RegisterXCGetCapHStartCB
```

在 `MsDrvGOP_Init`（0x2744f350）中可见：

```text
0x274f9c48  (SetForceWrite)
0x274fb974  (MApi_GOP_InitByGOP)
0x274fa4d8  (MApi_GOP_GWIN_SwitchGOP)
```

因此：

```text
MsDrvGOP_Init (0x2744f350)
  -> wrapper 0x274fb974
     -> MApi_GOP_InitByGOP
```

这确认了 mboot 的 GOP 初始化流程确实会进入 `MApi_GOP_InitByGOP`，
而不是只初始化 PNL。

调用点：

```text
0x2744123c   (r0 = r6)
0x2744237c   (r0 = r5)
```

两个调用点的 r0 值仍需追到上层 caller 才能确定初始化的 GOP 实例
（GOP0/GOP1/GOP2）。

`0x274fb390` / `0x274fb438` / `0x274fb4dc` 是其他 MApi GOP wrapper
（包括 `MApi_GOP_RegisterXCGetCapHStartCB` 和 `[Utopia][GOP API] Ioctl fail`
日志），不是直接写 GOP RIU。

板子为 stock Android。


## 78. MsDrvGOP_Init 调用点的参数追踪（2026-12-23 09:3x）

`MsDrvGOP_Init` 候选函数 `0x2744f350` 的调用点在：

```text
0x2744123c   r0 = r6
0x2744237c   r0 = r5
```

对应的 caller：

```text
0x2744123c 位于函数 0x27441184
  入口: r6 = r0

0x2744237c 位于函数 0x2744235c
  入口: r5 = r0
```

再往上一层，`0x2744235c` 被 `0x27426284` 调用；其后：

```text
0x27426278  mov r0, r4
0x27426284  bl 0x2744235c
```

而 `r4` 来自 `0x2742623c` 附近：

```text
0x2740f658(sp+...)
0x2742623c  ldrb r4,[sp,#4]
```

因此还需要继续追 `sp+4`（面板/GOP 配置字段）和 0x274262... 的上层调用，
才能确定 MsDrvGOP_Init 实际初始化的 GOP 是 0、1 还是 2。

已经确认：

```text
MsDrvGOP_Init (0x2744f350)
  -> wrapper 0x274fb974
     -> MApi_GOP_InitByGOP
```

同函数还调用：

```text
0x274f9c48 -> MApi_GOP_GWIN_SetForceWrite
0x274fa4d8 -> MApi_GOP_GWIN_SwitchGOP
```

所以 bootloader 的 GOP 初始化路径确实存在，且会进入 MApi_GOP API；
目前剩下的静态问题是将 GOP 实例号从面板配置追出来。

板子保持 stock Android。


## 79. 定位到 GOP 实例参数：m_u8LogoGopIdx（2026-12-23 09:4x）

沿 `0x2744f350`（MsDrvGOP_Init 强候选）的调用链回溯：

```text
0x27426234: mov r0, sp
0x27426238: bl 0x2740f658
0x2742623c: ldrb r4, [sp, #4]
...
0x27426278: mov r0, r4
0x27426284: bl 0x2744235c
```

`0x2740f658` 里的调试字符串明确显示：

```text
misc_data->m_u8LogoGopIdx
```

也就是说：

```text
sp+4 = m_u8LogoGopIdx основной (misc_data field +4)
r4   = m_u8LogoGopIdx
```

随后 `0x2744235c`：

```text
r5 = r0
bl  MsDrvGOP_Init (0x2744f350)
```

因此 bootloader 的 GOP init 使用的是 **m_u8LogoGopIdx**，而不是固定某个
GOP 实例。

这给出一条重要线索：bootloader 很可能只点名初始化 `m_u8LogoGopIdx`
对应的 GOP 实例；如果该值不是 0，那么 GOP0/GOP1 可能没有经过 mboot 的
`MsDrvGOP_Init` 初始化。这对解释“Linux 只有 GOP2 上半屏”非常关键。

下一步：

1. 从 misc 设置中读取 `m_u8LogoGopIdx` 的实际值；
2. 若为 2/1 等，确认 mboot 没有初始化其它 GOP；
3. 在 Linux 中分别用 `gop_instance=0/1/2` 或补 GOP 初始化测试；
4. 观察下半屏是否随 GOP 实例初始化而变化。

板子保持 stock Android。


## 80. m_u8LogoGopIdx 的存储位置排查（2026-12-23 09:5x）

由 mboot 反汇编确认：

```text
0x2740f660/0x2740f658 附近 = Read_MiscSetting_ToFlash
misc_data->m_u8LogoGopIdx 位于 sp+4
```

读取 Android 的 `/dev/block/by-name/misc`（前 64 KB）：

```text
000000: 62 6f 6f 74 2d 61 64 62 00 ...  ("boot-adb")
其余全 0
```

Android 的 `misc` 只有 boot-adb 标志，没有看到 MStar `misc_data` 字段；
因此不能直接从 Android misc 的 offset4 得到 `m_u8LogoGopIdx`。

可能情况：

1. MStar `misc_data` 存在另一个存储位置（MBOOT/env/nvram/私有分区）；
2. 该字段没有写入，bootloader 使用默认值；
3. Android 的 misc 被 boot-adb 覆盖，MStar 设置已在其它分区保存。

下一步：

1. 继续反汇编 `Read_MiscSetting_ToFlash` 的读取路径，确认实际存储位置；
2. 检查 MBOOT/env/nvram 中是否存在 `gstSysMiscSetting.m_u8LogoGopIdx`；
3. 若默认值是 0，bootloader 可能只初始化 GOP0，这就能解释 Linux 使用 GOP2
   时只有部分路径工作。

板子保持 stock Android。


## 81. `bootlogo_gopidx` env 优先于 `m_u8LogoGopIdx`；recovery 强制 GOP0（2026-12-23 10:2x）

继续从 `do_create_osdlayer` / `showLogo` 追 gopidx 的来源，确认实际优先级是
**env `bootlogo_gopidx` 优先，`m_u8LogoGopIdx` 只是 fallback**：

- `do_create_osdlayer`（0x27425f7c；该函数内含字符串 "do_create_osdlayer"）：
  - 0x27426228 `getenv("bootlogo_gopidx")`；
  - 有 env → `simple_strtoul` 得到 r4；
  - 无 env → 0x27426238 `Read_MiscSetting_ToFlash(sp)`，0x2742623c
    `ldrb r4,[sp,#4]`（= `m_u8LogoGopIdx`）；
  - 0x27426284 用 r4 调 0x2744235c；后者 0x2744237c 调
    `MsDrvGOP_Init`（0x2744f350）。
- `showLogo`（"showLogo" 字符串被引用于该函数）：
  - 0x274028cc `getenv("bootlogo_gopidx")`；
  - 无 env → 0x274028dc `Read_MiscSetting_ToFlash(sp+0x1c)`，取 `[sp+0x20]`；
  - 0x274028fc 调 0x2741c470（`isBootToRecovery`，函数内字符串见
    0x2741c4a4/0x2741c4dc）；
  - 0x27402908 `movne r5,#0`：**recovery 时强制 gopidx=0**；正常时 r5 继续
    传给 `MsApiDisplay_Logo`（0x27441184）；`MsApiDisplay_Logo` 在 0x2744123c
    再调 `MsDrvGOP_Init`。

因此实际规则：

```text
正常启动（delaylogo=true、非 recovery）:  bootlogo_gopidx env -> m_u8LogoGopIdx -> ...
recovery:                                  isBootToRecovery() 为真 -> showLogo 强制 GOP0
```

本机 mboot env dump（`~/coding/m7642-build/logs/boot-file/readback.bin` 等）：
`bootlogo_gopidx=2`、`db_table=1`；`bootargs` 含 `delaylogo=true`。
正常 p8 启动因为 `delaylogo=true` 且不是 recovery，使用 **GOP2**；recovery 的
`showLogo` 被强制为 **GOP0**。这正好解释 §20 观察到的 normal=GOP2 / recovery=GOP0 基线差，
不是硬件或两个版本 mboot 的差异。

同代源码也支持这一点（`~/coding/rastack/web/mboot/`）：

- `MstarCore/src/drivers/gop/MsDrvGop.c:368` 的 `MsDrvGOP_Init`：
  `g_logoGopIdx` 默认 0（:103），只有 `bDelayLogo` 为真时才从
  `getenv("bootlogo_gopidx")` 设置（:387-393），然后只对 `g_logoGopIdx`
  调 `MApi_GOP_InitByGOP`（:401）；
- `MstarApp/src/bootlogo/MsBootLogo.c:635`：`bDelayLogo = TRUE` 的条件是
  `bootargs` 含 `delaylogo=true` 且 `!isBootToRecovery()`；
- `MstarApp/src/MsBoot.c:534`：`isBootToRecovery()` 按 `stBootMode` 判断。

注意：如果以后启动时不带 `delaylogo=true`（或走 recovery），`g_logoGopIdx`
会落回 0，GOP 基线也会随之改变；测试记录必须带启动路径与 bootargs。

板子保持 stock Android。


## 82. mboot 每次只初始化一个 GOP（2026-12-23 10:3x）

`MsDrvGOP_Init`（0x2744f350）对 API wrapper 0x274fb974
（→ `MApi_GOP_InitByGOP`）只有 **0x2744f440 一处**调用；
`MsDrvGOP_Init` 的调用点也只有：

```text
0x2744123c  MsApiDisplay_Logo
0x2744237c  do_create_osdlayer 使用的 wrapper
```

同代源码同样只做一次 `MApi_GOP_InitByGOP(&pGopInit, g_logoGopIdx)`（:401）；
第二实例（`g_logoGopIdx_SC`）只在 `ENABLE_MSTAR_KAISER` 条件编译下（:469），
不适用于 m7642 当前配置。

结论：

- 正常 logo 路径只初始化 **GOP2**；recovery 的 `showLogo` 只初始化 **GOP0**；
- 没有遍历 GOP0/1/2 的初始化循环，未选中的 GOP 实例没有经过 mboot 的
  `MsDrvGOP_Init`；
- Linux 若使用 GOP0/GOP1，需要自己补上实例初始化，不能只写 window 寄存器；
  但注意正常路径的 GOP2 是 mboot 已初始化的，所以“GOP2 下半屏缺失”不能仅由
  “缺其它 GOP 初始化”直接解释，仍需和 SC/TCON 双口路径一起看；
- 当前 `~/coding/m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-gflip.c`
  只注册一个 pdev、`gop_instance` 单值（默认 2），仅对该实例调用
  `mstar_gflip_init()`；做多 GOP 实验需要先扩成多实例/多 pdev，或加一次性
  初始化序列。

板子保持 stock Android。


## 83. `m_u8LogoGopIdx` 的存储：E_DB_MISC（dbtable idx 10），不是 Android misc（2026-12-23 10:4x）

`Read_MiscSetting_ToFlash`（0x2740f658）的开头是：

```text
0x2740f664  mov r2, #0xb4
0x2740f668  bl  memset
0x2740f674  mov r1, #0xa
0x2740f678  bl  0x2740bc70   ; Read_FlashDataToAddr
```

0x2740bc70 的日志函数名是 `Read_FlashDataToAddr`；它用 12 字节记录索引
`gstDbtable.dbdata[idx]`：

```text
0x2740bce4  mov r2, #0xc
0x2740bd04  ldr r2, [r6, r2]       ; offset
0x2740bd08  ldr r3, [r3, #4]       ; size
0x2740bd28  bl  低层 flash read
```

名称表（VA 0x276b3b20，文件 0x2b5f20）第 10 项是 `E_DB_MISC`。因此：

- `m_u8LogoGopIdx` 来自 E_DB_MISC 这个 DB 记录（由 mboot 的
  dbtable/raw_io 配置解析），**不是 Android 的 misc 分区**；
- 读取前先 `memset 0xb4`，所以记录缺失或 size=0 时字段就是 0；
- 本机 env 已有 `bootlogo_gopidx=2`，正常路径与 recovery（强制 0）都不会
  读这个字段；所以“读 m_u8LogoGopIdx 的数值”不是当前显示线的阻塞项；
- 仍没解出 E_DB_MISC 在 flash 中的具体偏移（运行期 `gstDbtable` 由
  dbtable/raw_io 初始化）；只有在确实要读/改 `m_u8LogoGopIdx` 时才需要继续。

板子保持 stock Android。


## 84. 面板 PNL 初始化：8-lane VBY1 分支与 `m_bPanelDualPort`（2026-12-23 11:0x）

面板 ini 已确认：

```text
m_ePanelLinkType    = 10   -> LINK_EXT
m_ePanelLinkExtType = 51   -> LINK_VBY1_10BIT_8LANE
m_bPanelDualPort    = 1
m_bPanelDoubleClk   = 1
```

在源码 `~/coding/rastack/web/mboot/MstarCore/src/drivers/panel/MsDrvPanel.c`
里，`MsDrv_PNL_Init()` 的 LINK_EXT 分支（595-658）对 link-ext 51
（`LINK_VBY1_10BIT_8LANE`）走的是 CELTICS 分支（632-656）：

```text
MApi_PNL_SetLPLLTypeExt(51)                          ; 600
MApi_PNL_MOD_OutputConfig_User(0x5555, 0x0055, 0)    ; 650（CELTICS；FRC 分支是 0x5500）
MApi_BD_LVDS_Output_Type(4)                          ; 652，LVDS_SINGLE_OUTPUT_B
MApi_PNL_ForceSetPanelDCLK(panelDCLK * 2, TRUE)      ; 653，VBY1 8-lane 4K 的 2x DCLK
MApi_PNL_Init_MISC(E_APIPNL_MISC_4K2K_ENABLE_60HZ)   ; 654
```

观测到的 `0x1F223C00=0x5555`/`0x1F223C04=0x55` 与 CELTICS 分支的
`0x5555/0x0055` 一致（FRC 分支会写 `0x5500`），支持这条分支判断。

关键点：**这个 LINK_EXT/51 分支不检查 `m_bPanelDualPort`**。
`m_bPanelDualPort` 在这个源文件里只出现在：

- LINK_LVDS 分支的 `MApi_BD_LVDS_Output_Type(panel_data->m_bPanelDualPort ? 0 : 4)`（:592）；
- `BD_MB100_120814R1` 的板级 MFC 块（:696 附近，不是本板默认分支）。

因此“Linux 漏设 VOP_21[8]/MOD_4A[1] 双口位”目前**不能当作下半屏的已证实原因**；
若这些位确实由 mboot 设置，设置点只可能在更下层的 `MApi_PNL_Init()` 库或
TCON 表里，而不是上述顶层 `MsDrv_PNL_Init()` 分支。

进一步看 utpa2k 的 PNL HAL：

- MOD 寄存器页基址是 `0x1F206400`（`MHal_PNL_Init_MOD` 里先写
  `0x1F206000 + 0x400`）；`MOD_4A` 即 `0x1F206494`（偏移 1172）。
- 整个 PNL 范围里对 `0x1F206494` 的写在 `MHal_PNL_Init_MOD` 的
  **0x3396c0 / 0x33a1f0** 两处，都是把低 11 位写成 `0x5A0`（保留 bit15:11）；
  这两处属于较深的其它分支，不能仅凭地址断定与哪个 link-ext 对应。
- 重新解 `MHal_PNL_Init_MOD` 的 link-ext 0x2d..0x3b 短跳表
  （`0x338908` 引用的 `.rodata+0x23f90`）后：**0x33/0x34 实际跳到
  0x3392d4，不是 0x33891c**。0x3392d4 检查 panel[+12]==0xf00 后写
  `0x1F2064B0=0x22`，再回 0x338984；该路径不写 `0x1F206494`。所以
  “51 分支不写 MOD_4A[1]”的结论成立，但路径是 **0x3392d4**。
  注意：Android/Linux 实测 `0x1F2064B0` 都是 `0x000D`，不是该路径会写的
  `0x22`；说明 `panel[+12]==0xf00` 的条件在本机未成立（该字段不一定是
  3840），或该值随后被覆盖。**2026-12-23 11:5x 更正**：该函数对 0x4B0 另有
  0x10/0x45 两个分支和动态除法写点，见 §96；且 x20 是 pResPrivate+0x2eaa 的
  内部资源结构，不能直接按公开 PanelType 的 +12 字段解释。

另一个缺口：Linux 的 `mstar-pnl.c` 目前只回放 SC/TG（
`Hal_SC_ip_Init_for_internal_timing`、`Hal_SC_sw_db`），没有实现
`MsDrv_PNL_Init` 里的 PNL 层序列（DCLK 2x、`Init_MISC(4K2K_60HZ)`、
`OutputConfig`、LPLL 等）。但这些状态在 mboot 启动时可能还保留，所以它不是
下半屏的直接证明。

已核对 Linux 回放表 `mstar-pnl-tables.h` 的实际地址页：

```text
0x1F201000  93 项   MHal_PNL_Init_XC_Clk
0x1F260000-0x1F267000  SC/TG/3D 各表（共约 1,200 项）
```

没有 `0x1F206xxx`（PNL/TCON）或 `0x1F223xxx`（PNL output config）页；因此
**当前 Linux 回放不会覆盖 mboot 的 PNL/TCON 输出配置**。如果 Android/Linux
`0x1F206494`（MOD_4A）或 `0x1F223C00` 的值不同，就不是这段 replay 改的；
需另找写点。下一份静态/实测目标：

1. 在 Android/Linux 正常态读 `0x1F206494`，确认 MOD_4A[1] 实际值（现有
   只有 `0x1F223C00/04` 对比，没有这一项）；
2. 继续追 `MApi_PNL_Init`/`MHal_PNL_Init` 对 link-ext 51 的寄存器序列，
   看 VOP_21/MOD_4A 是否在其中；
3. 确认 `ForceSetPanelDCLK(2x)` 与 `Init_MISC(4K2K_60HZ)` 在 mboot→Linux
   过渡后是否仍有效；如果被清，优先在 `mstar-pnl` 补这两项而不是硬猜双口位。



板子保持 stock Android。


## 85. Android 实测 MOD_4A=0；低层 PNL init 确实消费 dual-port 位（2026-12-23 09:2x）

板子现已恢复可访问（`192.168.10.61:5555`，stock Android 9 / 4.9.118+，
`sys.boot_completed=1`）。注意：`/factory/su -p` 虽然 euid=0，但 `CapEff=0`，
不能 `insmod`；用 `tvroot` init 服务（CapEff=0x3fffffffff）运行 probeRW 才成功。

Android 正常态实测（probeRW）：

```text
0x1F206494 = 0x0000   ; MOD_4A，bit1 (m_bPanelDualPort) = 0
0x1F206400 = 0x0000
0x1F206404 = 0x0FF0
0x1F206000 = 0x0007   ; 当前 TCON sub-bank/selector
0x1F223C00 = 0x5555
0x1F223C04 = 0x0055
0x1F223D1C = 0x0900
```

原始 dump：`notes/static/display-android-pnl-2026-12-23.txt`。

结论：**Android 正常全屏时 MOD_4A 的 bit1 为 0**。因此“缺 MOD_4A[1]”不能作为
Linux 下半屏原因；Android 也不是靠这一位实现双口。另：旧 §52.3 表里写
`0x1F206400=0x0FF0`，本次实测 `0x0FF0` 在 `0x1F206404`（`0x1F206400=0`）；
疑为旧读取的地址偏移记录误差，后续引用以本次原始 dump 为准。

补充 §84：顶层 `MsDrv_PNL_Init` 的 LINK_EXT/51 分支不读 `m_bPanelDualPort`，
但低层 `MApi_PNL_Init` 会读：

- `MApi_PNL_Init_U2`（0x316118）在 0x3161d4 调静态 helper 0x313c80；
- helper 在 0x314078 `ldrb w1,[x19,#8]`、0x31407c `ubfx x1,x1,#5,#1`
  （bit5 = `m_bPanelDualPort`），0x314080 把它作为 w1 调
  `_MAPI_PNL_SetMFTMode`（0x313a88）；
- `_MAPI_PNL_SetMFTMode` 读 `[resource_private+0x2EC8]`（与 link-ext 的
  0x33/0x65/0x3a 比较），结合 dualport 位返回 mode 2..5；helper 把返回值存到
  `resource_private+0x2000+0xF6E = +0x2F6E`（0x314084）；
- 0x33891c 另有一个分支读 `[private+0x2F6E]`（mode），mode 2..5 时经
  0x3391cc 的 jump table 继续；但 link-ext 0x33/0x34 的短跳表实际落到
  0x3392d4，不经过这里。
- 按 `_MAPI_PNL_SetMFTMode` 的短跳表（`.rodata+0x23588`）推：若
  `[private+0x2EC8]==0x33`，dualport=1 返回 mode 2，dualport=0 返回 mode 5。
  该模式值存在 private+0x2F6E；51 的主路径（0x3392d4）不读它。

- 另一读取点是 `MHal_Output_Channel_Order`（0x327d70，0x327ec8 / 0x328014）：
  它按 MFT mode 2..5 跳转，写 `0x1F206420/424/428/42C`（通道顺序）。
  解出的 mode 2 常量路径写 `0x6420/0x7531/...`，mode 5 路径写
  `0x3210/0x7654/...`；但 Android 实测 `0x1F206420..42C` 为
  `0x89ab/0x4567/0x0123/0x00dc`，与常量路径都不符（疑似 USER/其它入口或
  后续被覆盖）。这需要继续追 xcker 的 `MApi_PNL_MOD_OutputChannelOrder`
  实参（panel 结构 offset 154/156/158/160）与该 mode 路径的关系。

因此目前只能说：`m_bPanelDualPort` 会被低层 PNL 初始化读取并算出 MFT mode，
它在 `MHal_Output_Channel_Order` 中影响通道顺序选择，但在 link-ext 51 主路径
中最终驱动哪个硬件寄存器仍未完全定位，且 MOD_4A 实测为 0。

附加探测：尝试把 `0x1F206000` 低字节从 7 写 0x10 以切换 TCON sub-bank，
读回变成 0；恢复成 7 后读回 7，且 `0x1F206400` 页内容与之前相同。
该寄存器不是本机可直接切到 VOP bank 的简单 selector（0x10 可能越界/自清），
据此没有定位到 VOP_21。

板子保持 stock Android。


## 86. 实测 Linux（recovery 启动、未加载显示模块）PNL 寄存器与 Android 完全一致（2026-12-23 09:3x）

为了验证 §84/§85 的静态判断，实际启动了一次 Linux：

- 用 `tvroot` 把 `boot-recovery` 写入 `/dev/block/by-name/misc`；注意
  `/system/bin/dd` 不支持 `conv=notrunc`（报 `dd: conv option disabled`），
  必须用 `/vendor/bin/busybox dd`；写后回读确认前 16 字节为
  `boot-recovery`，原来为 `boot-adb`。
- 断电重上电后，`recoverycmd` 正常从 `/local/root/boot/our.img` 启动
  Linux 7.4.0+ #20（`2026-12-22 20:47` 构建），SSH 可达；
  `/proc/modules` 为空，**没有加载 `mstar-pnl`/`mstar-gflip`/`mstar-fcie`**。
- 用 `busybox devmem` 按 16 位读，原理由只需读 `0x1F206494`，但顺带读了
  同一组 PNL/TCON 寄存器。

| 地址 | Android | Linux（recovery，无模块） |
|---|---:|---:|
| `0x1F206000` | `0x0007` | `0x0007` |
| `0x1F206400` | `0x0000` | `0x0000` |
| `0x1F206404` | `0x0FF0` | `0x0FF0` |
| `0x1F206420` | `0x89AB` | `0x89AB` |
| `0x1F206424` | `0x4567` | `0x4567` |
| `0x1F206428` | `0x0123` | `0x0123` |
| `0x1F20642C` | `0x00DC` | `0x00DC` |
| `0x1F206480` | `0x4005` | `0x4005` |
| `0x1F206488` | `0x0F00` | `0x0F00` |
| `0x1F206494` | `0x0000` | `0x0000` |
| `0x1F206498` | `0x0F00` | `0x0F00` |
| `0x1F2064B0` | `0x000D` | `0x000D` |
| `0x1F2064D0` | `0x8800` | `0x8800` |
| `0x1F206580` | `0x0AAE` | `0x0AAE` |
| `0x1F206588` | `0x8000` | `0x8000` |
| `0x1F223C00` | `0x5555` | `0x5555` |
| `0x1F223C04` | `0x0055` | `0x0055` |
| `0x1F223D1C` | `0x0900` | `0x0900` |
| `0x1F223CE0` | `0x001F` | `0x001F` |

原始 Linux dump：`notes/static/display-linux-pnl-2026-12-23.txt`。

结论：

- 至少在这 19 个 PNL/TCON/output 配置寄存器上，**Linux 启动后原样继承了
  mboot 的状态，与 Android 完全相同**；`mstar-pnl` 没加载也没有改这些页。
- 因此下半屏问题**不在 PNL/TCON 基线寄存器**（MOD_4A、通道顺序、0x5555/0x55、
  VBY1 锁定状态都相同），要在 **GOP/SC/TG 的运行时配置**或**加载显示模块后
  的变化**里找。
- 本次 Linux 启动走的是 recoverycmd（`boot-recovery` BCB）⇒ 基线的 GOP 是
  GOP0，不是正常 p8 的 GOP2；不要把这次 state 当正常 p8 的结论。

测试结束后已回到 stock Android（`sys.boot_completed=1`，fingerprint 同前；
`probeRW` 未停留）。


## 87. Android normal ↔ Linux recovery（无模块）SC/TG/OSD 差异（2026-12-23 09:5x）

同一轮里另外读了几组 SC/VOP/OSD 寄存器，比较结果是“PNL 全同、SC/OSD 不同”：

| 寄存器 | Android normal | Linux recovery（无模块） |
|---|---:|---:|
| `0x1F201754`（SC1 mainwin mux） | `0x000C` | `0x0000` |
| `0x1F205C04`（SC1 window，32 位读） | `0x0630` | `0x0000` |
| `0x1F201594`（SC2 mainwin mux） | `0x0021` | `0x0021` |
| `0x1F205D84`（SC2 window） | `0x0000` | `0x0000` |
| `0x1F264040`（SC window enable/base） | `0x2C01` | `0x2001` |
| `0x1F260018`（OSD enable） | `0xF800` | `0xD800` |
| `0x1F2405F8`（GOP_MUX） | `0x0081` | `0x0042` |
| `0x1F261F18`（VOP mux） | `0x0000` | `0x0000` |
| `0x1F26216C`（VOP path select） | `0x00C2` | `0x0002` |
| `0x1F206494`（MOD_4A） | `0x0000` | `0x0000` |
| `0x1F223C00`（PNL output config） | `0x5555` | `0x5555` |
| `0x1F206420`（Channel order） | `0x89AB` | `0x89AB` |
| `0x1F206498` | `0x0F00` | `0x0F00` |

原始数据：

```text
notes/static/display-android-scmux-2026-12-23.txt
notes/static/display-android-sctg-2026-12-23.txt
notes/static/display-linux-scmux-2026-12-23.txt
```

结论与限制：

1. **PNL/TCON 和与面板输出直接相关的寄存器完全相同**（含 MOD_4A、channel order、
   0x5555/0x55、SC2 mux/window）。差异集中在 **SC1 mainwin mux/window、SC window
   enable、OSD、GOP_MUX、VOP path**，也就是 Android xcker/display init 在启动后
   建立的输出路由层。
2. 这正是之前 §39-§42 那组差异的复现；当时把这些 Android 值写进 Linux 并没有
   得到完整画面，因此它们不是“单独补一个值就能修好”的已证实原因，但现在可以看出
   缺的是**整组输出路由初始化**，而不是某个 GOP 窗口。
3. **路径不对称**：本次 Linux 是 recoverycmd（GOP0 基线），Android 是 normal
   （GOP2 基线）。`0x1F2405F8`/OSD 的差异可能部分来自路径，而不是 xcker。
   要严格分离“Android xcker 写了什么”和“recovery 路径本来是什么”，需要：
   - 正常 p8 下的 Linux 基线（需要改 p8/env，风险高，目前未做）；或
   - Android 走到 recovery 状态下的对照。

下一步静态重点：追 xcker 的 `MI_DISP_IMPL_XC_InitPanel` / `EnableOverDrive`
（或 utpa2k 的 `MApi_XC_Set_New_Setting` / `Hal_XC_Set...` 调用）对
`0x1F201754`、`0x1F205C04`、`0x1F264040`、`0x1F260018`、`0x1F2405F8`、
`0x1F26216C` 这组寄存器的完整写序，区分哪些是 normal 必设、哪些只是恢复路径
默认值。


## 88. xcker 输出路由/PNL 调用图与目标寄存器归属（2026-12-23 10:0x）

为了继续解释 §87 的差异，对 `xcker.ko` 做了一次静态调用图（`nm` + `.rela.text`
重定位偏移按函数区间归类）。结论如下。

### 88.1 `MI_DISP_IMPL_XC_InitPanel` 是薄包装，PNL 初始化在隐藏 helper

- `MI_DISP_IMPL_XC_InitPanel`（`0xfee0`，仅 `0x30` 字节）在 `0xfefc` 直接
  `bl 0xeac8`。
- `0xeac8` 没有符号（objdump 标为 `EnableOverDrive+0x560`），还被：
  - `MI_DISP_IMPL_XC_Init_EX`（`0x2a2b8`）在 `0x2a738` 调用；
  - `MI_DISP_IMPL_XC_Init2_EX`（`0x24740`）在 `0x2497c` 调用。

  即它是 `InitPanel` / `Init_EX` / `Init2_EX` 共用的 PNL init helper。
- 这个 helper 的 PNL API 调用序列（按地址）：

```text
MApi_PNL_SetSTRInfo
MApi_PNL_EX_SetDbgLevel
MApi_PNL_EX_SkipTimingChange
MApi_XC_GetPanelSpec + MApi_PNL_EX_Init_Ex
MApi_PNL_EX_ForceSetPanelHStart / DCLK（多处）
MApi_PNL_IOMapBaseInit
MApi_PNL_SetFilePath
MApi_PNL_TCONMAP_DumpTable
MApi_PNL_Init_MISC
MApi_PNL_SkipTimingChange
MApi_PNL_ForceSetPanelDCLK
MApi_PNL_Init_Ex
MApi_PNL_SetLPLLTypeExt
MApi_BD_LVDS_Output_Type
MApi_PNL_Setting
MApi_PNL_SetSSC_En
MApi_XC_HDR_Control
MApi_PNL_OverDriver_Setting
MApi_PNL_TCONMAP_DumpTable
MApi_PNL_OverDriver_Enable
MApi_PNL_SetSSC_Fmodulation / Rdeviation / En
```

- `MI_DISP_IMPL_XC_EnableOverDrive`（`0xe568`..`0xeac8`）在调用上面的 helper 前
  走 PNL 输出配置：`MApi_PNL_OverDriver_Enable` +
  `MApi_PNL_MOD_OutputConfig_User`（多处）+
  `MApi_PNL_MOD_OutputChannelOrder`（两处）。这正对应 §85/§86 的 PNL 输出配置和
  通道顺序寄存器；Android 与 Linux 基线已经相同，所以这条路径不是当前差异来源。

### 88.2 xcker 的窗口/OSDC/GOP 路由函数

由重定位直接可见：

| xcker 函数 | 调用 |
|---|---|
| `MI_DISP_IMPL_XC_Init_EX`（0x2a2b8） | `MApi_XC_EX_Mux_Init`（0x2a82c）及 PCMonitor/BW/HDCP 等 |
| `MI_DISP_IMPL_XC_Init2_EX`（0x24740） | `MApi_XC_EX_Mux_Init`（0x249cc）及同样的子系统 init |
| `MI_DISP_IMPL_XC_SetConnect_EX`（0x2af40） | `Mux_GetPathInfo` / `DeletePath` / `CreatePath` / `EnablePath`（0x2b070..0x2b1b4） |
| `MI_DISP_IMPL_XC_SetWin_EX`（0x32f60） | `MApi_XC_EX_EnableWindow`（0x330e4/0x335e4）、`MApi_XC_EX_EnableSubWindow`（0x33628） |
| `MI_DISP_IMPL_XC_EnableWindow_EX`（0x12998） | `MApi_XC_EX_EnableSubWindow`（0x12a0c/0x12a90）、`MApi_XC_EX_EnableMainWindow`（0x12a5c） |
| `MI_DISP_IMPL_XC_Init_OSDC`（0x16ee8） | `MApi_XC_OSDC_Control`（0x16efc）；同组还调用 Mux periodic handler |
| `MI_DISP_IMPL_XC_SetOSDLayer_EX`（0x2d6b0） | `MApi_XC_EX_SetOSDLayer`（0x2d718） |
| `MI_DISP_IMPL_XC_InitDisplayOut`（0x34918） | `MI_DISP_IMPL_XC_Init_DAC_Panel_EX`、`MI_DISP_IMPL_XC_SetWin_EX`（参数 0）、`MApi_XC_SetScaling` 等 |

注意：这些 `MApi_*` 很多本身是 `UtopiaIoctl` 包装，要把 xcker 调用的 API 号映射到
utpa2k 的实际 HAL 才能完全闭环。

### 88.2.1 包装 API 的 UtopiaIoctl 命令号

从各 `MApi_*` 包装体的 `mov w1,#...` 提取（实际实现是另一侧的 `*_U2` 或
`_XCIoctl` 分发）：

| 包装 API | 命令 |
|---|---:|
| `MApi_XC_EX_EnableWindow` | `0xbc` |
| `MApi_XC_EX_EnableMainWindow` | `0xee` |
| `MApi_XC_EX_EnableSubWindow` | `0xef` |
| `MApi_XC_EX_Mux_Init` | `0x57` |
| `MApi_XC_EX_Mux_CreatePath` | `0x59` |
| `MApi_XC_EX_Mux_DeletePath` | `0x5a` |
| `MApi_XC_EX_Mux_EnablePath` | `0x5b` |
| `MApi_XC_EX_Mux_GetPathInfo` | `0x5f` |
| `MApi_XC_OSDC_Control` | `0x11e` |
| `MApi_XC_EX_SetOSDLayer` | `0xe1` |
| `MApi_XC_EX_SetWindow` | `0x14` |
| `MApi_XC_SetIPMux` | `0x89` |
| `MApi_GOP_GWIN_SetMux` | `0x8` |
| `MApi_GOP_SetConfigEx` | `0x2` 和 `0x4` 两次 |

`_XCIoctl`（0x145748）本身不是普通 switch：它把命令 1..0x180 用 `.rodata`
的 16 位偏移表跳到各个 thunk，每个 thunk 再从 XC private 表的某个固定偏移取
函数指针调用（例如 `add x19,x19,#0xbc4; ldr x2,[x19]; blr x2`）。这些函数指针
由驱动初始化填入，因此“命令号 → 实际 handler”还需要解析 XC private 函数表；
不能直接当成静态函数调用链。`xcker` 的 SetConnect_EX 走 0x57/0x59/0x5b/0x5f
这组 Mux 命令，和直接写 `0x1F201754` 的 `MApi_XC_Set_New_Setting` /
`MApi_XC_SetIPMux_U2` 不是同一组命令；这也解释了为什么仅凭 xcker 调用图
还不能把 0x0C/0x0630 归给它。

#### 88.2.2 命令 → U2 handler（按跳表 slot 与静态函数指针表对照）

`_XCIoctl`（0x145748）查 16 位表得到 thunk，thunk 的 `add x19,x19,#slot`
就是 XC private 里函数指针表的下标。将它与 `utpa2k.ko` `.text` 内一组
`R_AARCH64_ABS64` 函数指针表（各 `MApi_*_U2` 的地址）按顺序对齐，得到：

| 命令 | slot | 对应 U2 handler（顺序匹配） |
|---:|---:|---|
| `0x57` | `0x2c4` | `MApi_XC_Mux_Init_U2`（0x1c5d40） |
| `0x59` | `0x2d4` | `MApi_XC_Mux_CreatePath_U2`（0x1d7fb8） |
| `0x5a` | `0x2dc` | `MApi_XC_Mux_DeletePath_U2`（0x1c6470） |
| `0x5b` | `0x2e4` | `MApi_XC_Mux_EnablePath_U2`（0x1c6208） |
| `0x5f` | `0x304` | `MApi_XC_Mux_GetPathInfo_U2`（0x1c7968） |
| `0x89` | `0x464` | `MApi_XC_SetIPMux_U2`（0x1b36f8） |
| `0xbc` | `0x624` | `MApi_XC_EnableWindow_U2`（0x1fc598） |
| `0xee` | `0x7c4` | `MApi_XC_EnableMainWindow_U2`（0x1fc728） |
| `0xef` | `0x7cc` | `MApi_XC_EnableSubWindow_U2`（0x1fc8b0） |
| `0xe1` | `0x75c` | `MApi_XC_SetOSDLayer_U2`（0x1cc280） |
| `0x11e` | `0x944` | `MApi_XC_OSDC_Control_U2`（0x1d14f8） |

说明：0x57/0x59/0x5a/0x5b/0x5f 的 Mux 组和 0x89 与静态指针表完全按相同相对
偏移对齐（base 0x144364）；窗口/OSD 组（0xbc/0xee/0xef/0xe1/0x11e）同样
内部完全对齐，但整体相对 0x144364 偏移 0x10（base 0x144354）。这不影响命令
到函数名的顺序匹配，但精确的表的复制/base 逻辑仍标记为“顺序强匹配，待直接
验证”。

由此可直接追出两条链：

- `MApi_XC_EX_EnableWindow`（cmd 0xbc）→ `MApi_XC_EnableWindow_U2`
  （0x1fc598，0x1fc610 调 `MDrv_XC_EnableWindow`）→ `Hal_SC_enable_window`
  （0x260da0）→ `0x1F264040`；Main/SubWindow（0xee/0xef）同样落到
  `MDrv_XC_EnableWindow`。所以 **§87 的 0x2C01 vs 0x2001 属于 xcker 窗口
  使能路径**，不是未识别的写口。
- `MApi_XC_SetIPMux`（cmd 0x89）→ `MApi_XC_SetIPMux_U2`（0x1b36f8，0x1b3780
  调 `HAL_SC_ip_set_ipmux`）→ `0x1F201754` / `0x1F205C04`。而 xcker 的
  SetConnect_EX 用的是 Mux 组 0x57/0x59/0x5a/0x5b/0x5f：
  `MApi_XC_Mux_Init_U2`（只写 SC private 软件 mux 表，不写硬件）、
  `MApi_XC_Mux_EnablePath_U2`（只做软件 path 状态）、`CreatePath_U2`
  （只调 `MHal_XC_SetOfflineSource`/检查 FSS），均没有直接调用
  `HAL_SC_ip_set_ipmux`。**但 §91 的运行时 ftrace 证明：**
  `MApi_XC_Mux_CreatePath_U2` 会经 `MDrv_XC_Mux_GetPort` → `MDrv_XC_mux_dispatch`
  → `Hal_SC_mux_dispatch` → `Hal_SC_mux_set_mainwin_ip_mux` 写
  `0x1F201754` / `0x1F205C04`（不是 `HAL_SC_ip_set_ipmux`）。因此先前
  “xcker Mux 命令不写 0x0C/0x0630”的结论作废；运行时触发者见 §91
  （`mi_disp_SetFreeze` / `MI_DISP_ApplySetting`）。

### 88.3 §87 各差异寄存器对应的写者链

| 寄存器 | utpa2k 内的直接写者 | 上游/说明 |
|---|---|---|
| `0x1F201754` / `0x1F205C04` | `HAL_SC_ip_set_ipmux`（0x2b2820）、`Hal_SC_mux_set_mainwin_ip_mux` | `HAL_SC_ip_set_ipmux` 的直接调用者是 `MApi_XC_Set_New_Setting`（0x1adc38）和 `MApi_XC_SetIPMux_U2`（0x1b36f8）。`xcker.ko` 没有 import `MApi_XC_SetIPMux*` 或 `MApi_XC_Set_New_Setting`；它只 import `MApi_XC_EX_Mux_*`。**但 §91 运行时 ftrace 证实** `MI_DISP_IMPL_XC_SetConnect_EX` → `MApi_XC_EX_Mux_CreatePath`（cmd 0x59）→ `MApi_XC_Mux_CreatePath_U2` → `MDrv_XC_Mux_GetPort` → `MDrv_XC_mux_dispatch` → `Hal_SC_mux_dispatch` → `Hal_SC_mux_set_mainwin_ip_mux` 会写这两处；触发源为 `mi_disp_SetFreeze` / `MI_DISP_ApplySetting`（见 §91）。 |
| `0x1F264040` | `Hal_SC_enable_window`（0x260da0）/ burst（0x2335b0） | `MDrv_XC_EnableWindow`（0x1fc448）调用；直调者为 `MApi_XC_EnableWindow_U2`（0x1fc598）、`EnableMainWindow_U2`（0x1fc728）、`EnableSubWindow_U2`（0x1fc8b0）。xcker 的 `SetWin_EX`/`EnableWindow_EX` 正是这些窗口使能的语义层（经 EX API）。0x2C01 vs 0x2001 对应 xcker 多开了窗口/窗口号。 |
| `0x1F26216C` | `MHal_GOP_VOP_Path_Sel`（0x389d88） | `MDrv_GOP_VOP_Path_Sel`（0x382278）→ 由 `Ioctl_GOP_SetProperty`（0x35b718，调用点 0x35bcd0）调用；`GOPIoctl` 会调到 `Ioctl_GOP_SetProperty`。xcker 只 import `MApi_GOP_SetConfigEx`（内部走 UtopiaIoctl），是否落到此 ioctl 还需命令号对照。 |
| `0x1F2405F8` | `MDrv_GOP_GWIN_SetMux` → `HAL_GOP_GWIN_SetMUX`；`MDrv_GOP_MIXER_SetMux` → `HAL_GOP_MIXER_SetMux` | xcker **没有 import** `MApi_GOP_GWIN_SetMux`/`MApi_GOP_MIXER_SetMux` 等直接 mux API。GOP 实例初始化层（`libimgdisp`/vendor GOP）或其它模块负责。 |
| `0x1F260018` | `MHal_GRAPHIC_InitGopPart`（vendor 源码/旧反汇编的 `0x88f4778`） | 对每个已初始化 GOP 实例按 `GOP_MUX` 映射置 `bit(15−mux)`。Android 0xF800 比 Linux recovery 基线 0xD800 多 bit13，和“少初始化 GOP 实例”一致；这是多 GOP init 缺口的一个直接寄存器表现。 |
| `0x1F262148` STGEN | （状态位，非目标写者） | Android 正常态已被注入探针验证会周期变化；Linux 无模块基线 bootloader 已让 STGEN 跑、加载 `mstar-pnl` 后需 `0x1F262094 bit7` 重启 TG。它是目前已验证的 no-eye 判据。 |

### 88.4 结论

§87 的差异至少横跨三层，不能用一个写口解释：

1. **xcker 的 PNL 输出配置**：`EnableOverDrive` + 隐藏 helper；
   状态已与 Linux 基线相同；
2. **xcker 的窗口/OSDC/Mux 路由**：`Init_EX`/`SetConnect_EX`/`SetWin_EX`/
   `EnableWindow_EX`/`Init_OSDC`，其中 `0x1F264040` 直接归到窗口使能；
3. **GOP 实例初始化/mux 映射层**：`GOP_MUX`、`OSD 0x1F260018`、VOP path
   （`Ioctl_GOP_SetProperty`）以及 `libimgdisp` 的 `MApi_GOP_InitByGOP` 不在
   xcker 的直接 import 里；这一层与当前“只初始化一个 GOP”的静态结论一致，
   要继续在 `libimgdisp`/vendor GOP init 中找 `InitGopPart` 和 `SetOSDEnable` 的完整序列；
4. **SC IP mux/window 的 0x0C/0x0630**：§91 运行时 ftrace 已抓到真实路径：
   xcker `MI_DISP_IMPL_XC_SetConnect_EX` → `MApi_XC_EX_Mux_CreatePath` → ...
   → `Hal_SC_mux_set_mainwin_ip_mux`，由 32-bit Android 用户态 ioctl
   (`mi_disp_SetFreeze` → `MI_DISP_ApplySetting`) 在 UI 切换时触发。
   `HAL_SC_ip_set_ipmux` 是另一条直写路径，不是本次观测到的路径。

下一步静态工作（按优先级）：

1. 解 `MApi_XC_EX_Mux_Init`/`EnablePath`/`Mux_CreatePath` 的 ioctl handler，确认它们是否
   间接调用 `HAL_SC_ip_set_ipmux`，以及是否覆盖 0x1F201754/0x1F205C04；
2. 对照 `MApi_GOP_SetConfigEx` 的 UtopiaIoctl 命令号与 `Ioctl_GOP_SetProperty`/
   `MDrv_GOP_VOP_Path_Sel`，确认 VOP path 是否属于 xcker 的 GOP config；
3. 在 Android 用户态或 `libimgdisp`/`mstar` 内核代码中找 `MApi_XC_Set_New_Setting`/
   `MApi_XC_SetIPMux` 与 `MHal_GRAPHIC_InitGopPart` 的调用点，补全
   `GOP_MUX`/OSD/GOP0-2 初始化；
4. 在 Linux 中把 `0x1F262148` 的周期变化作为每次改动的 no-eye 判据；
   仅当画面内容验证仍不足时，才再回到输出路由寄存器。

### 88.5 libutopia 用户态侧（初查，2026-12-23 10:0x）

`tools/tv` 侧拿到 `/vendor/lib/libutopia.so`（32-bit ARM，18 MB），并静态查了
`MApi_XC_SetIPMux` / `Set_New_Setting` 的用户态去向：

- `MApi_XC_SetIPMux`（0x48dd50）是 220 字节包装，`mov r1,#0x89` 后调
  `UtopiaIoctl`（0x48dd88/0x48dd8c），与内核侧命令号 0x89 一致；
  `MApi_XC_SetIPMux_U2`（0x48dc48）是直调实现。
- `MApi_XC_Set_New_Setting`（0x488234）在 libutopia 内部通过 PLT 被
  `MApi_XC_Rerout_for_Capture_VOP_Data`（0x488490）在 0x488664 / 0x4886c8
  调用；该函数先保存当前 setting，冻结/改写 capture 字段，调用
  `Set_New_Setting`，脉冲 `HAL_SC_set_IPM_capture_start`，再恢复原 setting。
  它是 capture/reroute 路径，不是正常启动设置的直接证据。
- `MApi_XC_Rerout_for_Capture_VOP_Data` 在 libutopia 内只被
  `MApi_XC_ReadVOPData`（0x4af660，调用点 0x4af6c8）调用。
- 在 Android `/vendor/lib/*.so` 与 `/system/lib/*.so` 的字串搜索中，
  `MApi_XC_SetIPMux` / `Set_New_Setting` 只命中 `libutopia.so`，没有看到
  其它用户态库显式 import。Android normal 的 SC1 mux 0x0C/0x0630 后续已由
  §91 的运行时 ftrace 抓到：不是走 `MApi_XC_SetIPMux`，而是走
  `mi_disp_SetFreeze`/`MI_DISP_ApplySetting` → `MI_DISP_IMPL_XC_SetConnect_EX` →
  `MApi_XC_EX_Mux_CreatePath` → `MApi_XC_Mux_CreatePath_U2` →
  `MDrv_XC_Mux_GetPort` → `MDrv_XC_mux_dispatch` → `Hal_SC_mux_dispatch` →
  `Hal_SC_mux_set_mainwin_ip_mux`。

附加：已拉取 `libmmdisp.so`、`mstar.hardware.hwcomposer.composer@2.3.so`、
`mstar.hardware.imgdisp@1.0-impl.so`、`mstar.hardware.mmdisp@1.0-impl.so` 到
`m7642-build/analysis/android-libs/`；它们没有直接引用上述 API 名，符合
“经 libmi3/libutopia 的高层接口转发”的结构，但高层调用点仍需继续追。

## 89. GOPIoctl cmd 4 / VOP path 与 mik.ko 的 OSD 分工（2026-12-23 10:1x）

继续追 `0x1F26216C`（VOP path，Android 0x00C2 vs Linux 0x0002）：

- `GOPIoctl`（0x361fd8）cmd 4 分支（0x362474）调用 `Ioctl_GOP_SetProperty`
  （0x35b718）；参数依次为 `w1=[pkt+4]`、`w2=[pkt+8]`、`x3=[pkt+12]`、
  `w4=[pkt+20]`。
- `Ioctl_GOP_SetProperty` 入口把 w4 保存到 w19（0x35b740）；VOP path 分支
  （0x35bcac）先检查 **w4(w19)==4**，然后才 `bl MDrv_GOP_VOP_Path_Sel`
  （0x382278）→ `MHal_GOP_VOP_Path_Sel`（0x389d88）→ `0x1F26216C`。
  已解属性跳表：0x35c080 指向 .rodata+0x2469c，base 0x35b7c0；
  **property id 0x25 的目标正是 0x35bcac**。
- xcker 里唯一的 `MApi_GOP_SetConfigEx` 调用在 `MI_DISP_IMPL_XC_Get_CFD_Control`
  0x1d078：`w0=1, w1=2`。`MApi_GOP_SetConfigEx` 的 type 2 分支生成
  cmd=4、packet property id `0xE`、**w4=1**；因此它不可能进入 w4==4 的
  VOP path 分支。**xcker 不是 0x1F26216C 的写者。**
- `mik.ko` 同时 import `MApi_GOP_GWIN_SetMux` 和 `MApi_GOP_SetConfigEx`
  （xcker 只 import SetConfigEx）。mik 的 SetConfigEx 调用点分布在
  `MI_OSD_GetLayerHandle`、`MI_OSD_LayerSetCustomSize`、`MI_OSD_LayerDestroy`、
  `_MI_OSD_SurfaceReSize`、`_MI_OSD_WindowReSize`、`MI_OSD_LayerCreate`；
  参数类型包含 2、9、0x401。其中 **type 9** 在 `MApi_GOP_SetConfigEx` 里生成
  cmd=4、property id `0x25`、**w4=4**；结合上一条的 property 0x25 → 0x35bcac，
  得到已确认的静态链：
  `MApi_GOP_SetConfigEx(type 9)` → GOPIoctl cmd 4 → `Ioctl_GOP_SetProperty`
  (prop 0x25, w4==4) → `MDrv_GOP_VOP_Path_Sel` → `MHal_GOP_VOP_Path_Sel`
  → `0x1F26216C`。
  type 9 调用实际出现在 `MI_OSD_LayerDestroy`（0x172938）和
  `_MI_OSD_WindowReSize`（0x17cc70/0x17cc94）。即 Android 的 OSD layer/window
  管理路径会写 VOP path；xcker 的 type 2 调用不是该写者。
- `mik.ko` 的 `MApi_GOP_GWIN_SetMux` 调用点（0x174ef0/0x174f3c）**更正见 §95**：
  它们不在 `MI_OSD_WindowDisableScroll`，而在独立的无名 helper 0x174e80 中；该 helper
  由 `MI_OSD_LayerCreate`/`_MI_OSD_DisableBootLogo` 等调用，第二参数 0xD 是
  `sizeof(GOP_MuxConfig)`。全局 `0x1F2405F8` 的写者链已定位到
  `MI_OSD`/fbdev 层（详见 §95）。`MHal_GRAPHIC_InitGopPart` 是 built-in 内核
  符号（`/proc/kallsyms` 可见），不在 vendor `.ko` 里。

当前分工候选：

```text
0x1F264040  SC window enable  <- xcker 窗口使能路径
0x1F26216C  VOP path         <- mik OSD type 9 → cmd4/prop 0x25/w4=4（已确认静态链）
0x1F2405F8  GOP_MUX          <- 未定位（mik SetMux 是窗口级；built-in GOP init 也要查）
0x1F260018  OSD enable       <- MHal_GRAPHIC_InitGopPart（built-in，按 GOP 实例置位）
0x1F201754/0x1F205C04 SC mux <- xcker SetConnect_EX→Mux_CreatePath_U2→Hal_SC_mux_dispatch→Hal_SC_mux_set_mainwin_ip_mux（§91 实测）
```

## 90. Android ftrace 可用性（2026-12-23 10:1x）

在 stock Android 上只读检查（经 `tvroot`）：

- `/proc/sys/kernel/kptr_restrict = 2`，所以 `/proc/kallsyms` 中地址均为
  `0000000000000000`，但符号名仍可见；`/sys/kernel/debug` 已 mount，
  `/sys/kernel/debug/tracing` 存在。
- `/proc/kallsyms` 中有 `MHal_GRAPHIC_InitGopPart`（built-in）以及
  `MApi_XC_Set_New_Setting`、`MApi_XC_SetIPMux`、`MApi_XC_SetIPMux_U2`、
  `MApi_XC_Rerout_for_Capture_VOP_Data`、`Hal_SC_mux_set_mainwin_ip_mux`
  （utpa2k）。
- `/sys/kernel/debug/tracing/available_filter_functions` 有 73,947 条，包含
  `MHal_GRAPHIC_InitGopPart`、`MApi_XC_Set_New_Setting [utpa2k]`、
  `MApi_XC_SetIPMux*`、`Hal_SC_mux_set_mainwin_ip_mux`、
  `Hal_SC_enable_window*` 等，说明可用 ftrace 按函数名做无眼动态追踪
  （不需要 kallsyms 地址）。
- 当前 `tvroot` init 服务每 2 秒轮询 `/data/local/tmp/tvroot.cmd`，执行后
  `rm -f` 该文件。为了捕获开机初始化顺序，需要在启动期留下 hook（尚未改
  init/env/系统文件）；否则只能对运行时可重新触发的操作（OSD layer/window
  创建/修改、显示模式切换等）用 ftrace 抓调用栈。本轮没有做持久 hook，板子
  保持 stock Android。

下一步可用 ftrace + `options/func_stack_trace`（或 function_graph）抓
`MApi_GOP_SetConfigEx` / `MDrv_GOP_VOP_Path_Sel` / `MApi_XC_SetIPMux` /
`Hal_SC_enable_window` 在运行时触发时的调用者；需先找到能重新触发对应路径的
Android 操作，或设计一个可回滚的开机 hook。

板子仍为 stock Android。

## 91. 运行时 ftrace：SC mux 实际由 xcker SetConnect_EX/Mux_CreatePath 写入（2026-12-23 10:2x）

**（2026-12-23 12:3x 更正：下方栈中的 `MDrv_XC_Mux_GetPort` 行实际是无符号 helper 0x1c5628 的符号解析结果；真正的 `MDrv_XC_Mux_GetPort` 由该 helper 调用。见 §103。）**

在 stock Android 上做了无眼运行时 ftrace：

- 用 `tvroot` 脚本配置 `function` tracer + `options/func_stack_trace`，过滤
  `MDrv_GOP_VOP_Path_Sel`、`HAL_SC_ip_set_ipmux`、`Hal_SC_mux_set_mainwin_ip_mux`、
  `MHal_GRAPHIC_InitGopPart`、`MApi_XC_Set_New_Setting`、`MApi_XC_SetIPMux`、
  `MApi_XC_EX_Mux_Init`、`MDrv_XC_EnableWindow`、`Hal_SC_enable_window`、
  `MApi_GOP_GWIN_SetMux`、`MDrv_GOP_GWIN_SetMux`。
- 在 trace 打开期间，同一脚本用 `/system/bin/input` 和 `/system/bin/monkey`
  执行 HOME → `com.tcl.tvsmartalbum` → HOME → `com.kookong.tvplus` → HOME 切换。
  `trace_marker` 打了 RUNTIME_START / RUNTIME_END。
- 抓到 1 条目标事件（另有若干 vendor.ipel 的 trace_printk）：

```text
binder_server-13850 ... Hal_SC_mux_set_mainwin_ip_mux <-Hal_SC_mux_dispatch
<stack trace>
=> Hal_SC_mux_set_mainwin_ip_mux
=> Hal_SC_mux_dispatch
=> MDrv_XC_mux_dispatch
=> MDrv_XC_Mux_GetPort
=> MApi_XC_Mux_CreatePath_U2
=> _XCIoctl
=> XCIoctl
=> UtopiaIoctl
=> MApi_XC_EX_Mux_CreatePath
=> MI_DISP_IMPL_XC_SetConnect_EX
=> mi_disp_SetFreeze
=> mi_disp_SetFreeze
=> MI_DISP_ApplySetting
=> MI_DEV_CIPHER_GetOp
=> MI_DEV_UserCopyIoctl
=> MI_DEV_CIPHER_GetOp
=> MI_DEV_CIPHER_GetOp
=> compat_SyS_ioctl
=> el0_svc_naked
```

原始 trace：`notes/static/android-ftrace-runtime-2026-12-23.txt`。

结论与更正：

1. **§88.2.2 的旧结论必须更正**：SC1 mux/window `0x1F201754` / `0x1F205C04`
   不是只能由 cmd 0x89 `SetIPMux` 写。xcker 的
   `MI_DISP_IMPL_XC_SetConnect_EX` → `MApi_XC_EX_Mux_CreatePath`（cmd 0x59）→
   `MApi_XC_Mux_CreatePath_U2` → `MDrv_XC_Mux_GetPort` →
   `MDrv_XC_mux_dispatch` → `Hal_SC_mux_dispatch` →
   `Hal_SC_mux_set_mainwin_ip_mux` 会写这两个寄存器。它不经过
   `HAL_SC_ip_set_ipmux`，所以之前只按 `HAL_SC_ip_set_ipmux` 的调用者追踪漏掉了
   这条路径。
2. **触发者是 32-bit Android 用户态 ioctl 的 ApplySetting 路径**：
   `compat_SyS_ioctl` → `MI_DEV_UserCopyIoctl` → `MI_DISP_ApplySetting` →
   `mi_disp_SetFreeze` → `MI_DISP_IMPL_XC_SetConnect_EX`。其中
   `MI_DISP_ApplySetting` / `mi_disp_SetFreeze` / `MI_DEV_UserCopyIoctl` 都在
   `mik.ko`；`MI_DISP_IMPL_XC_SetConnect_EX` 在 `xcker.ko`（`mik.ko` 也 import
   了它，多处直接调用）。栈里的 `MI_DEV_CIPHER_GetOp` / `mi_disp_SetFreeze`
   重复帧可能来自 unwind/内联近似，但 `MI_DISP_ApplySetting` →
   `MI_DISP_IMPL_XC_SetConnect_EX` → ... → `Hal_SC_mux_set_mainwin_ip_mux`
   这一段完整、连续。
3. 这就是 Android 正常显示时建立 SC mux 的“动作”之一：在 UI/应用切换/冻结
   设置时，由 mik 的 ApplySetting 调 xcker 的 SetConnect/Mux_CreatePath，
   `MDrv_XC_Mux_GetPort` 内部再走 mux_dispatch 写 SC mux。Linux `mstar-gflip`
   没有这条 ApplySetting/SetConnect 路径，单纯把 `0x1F201754=0x0C`、
   `0x1F205C04=0x0630` 写进去不等于执行了这条动作（也就不经过
   `Hal_SC_mux_set_mainwin_ip_mux` 里的私有队列/OPTEE 状态操作）。
4. 本次 13 秒窗口内没有抓到 `MDrv_GOP_VOP_Path_Sel`、`HAL_SC_ip_set_ipmux`、
   `MApi_XC_SetIPMux`、`MDrv_XC_EnableWindow`、`Hal_SC_enable_window`、
   `MApi_GOP_GWIN_SetMux` 等；说明这段 UI 切换只触发了 SC mux 路径。VOP path
   （§89 的 mik OSD type 9）和其他路由仍需别的触发条件或开机 trace。

板子仍为 stock Android。


## 92. `MI_DISP_ApplySetting` / `mi_disp_SetFreeze` 的调用规模（2026-12-23 10:3x）

沿 §91 的运行时栈继续反查 mik.ko 中的两个上层函数：

- `MI_DISP_ApplySetting`（mik.ko 0xd6cf8）直接调用：
  `MI_DISP_IMPL_XC_SetOutputTimingFrameRate`、`ForceSetPanelTiming`、
  `ChangeOutputResolution_EX`（多处）、`CheckInitStatus`、`SetWin_EX`
  （多处）、`SetPanelTiming`、`mi_dispout_SetAttr`、`mi_disp_NviewSetWin`
  等。
- `mi_disp_SetFreeze`（mik.ko 0xd4198）直接调用：
  `MI_DISP_IMPL_XC_SetConnect_EX`（0xd4900，§91 栈中的那一处）、
  `SetPanelTiming`、`SetWindowInfo`、`GetConnect_EX`、`SetVideoMute_EX`、
  `SetCommand`、`CFD_Control`、`SetPqBypass`、`SetSourceOffset`、`SetWin_EX`、
  `GetGameModeStatus_EX`、`EnableGameMode_EX`、`SetLowLatency_EX`、
  `SetLockPoint_EX`、`SetPictureQuality`、`SetHdrGRule`、`SetQualityDemoMode_EX`
  等。

所以 Android 在 UI 切换/冻结 setting 时走的是 **一次大规模的 ApplySetting /
SetFreeze 配置动作**：它同时改时序、分辨率、窗口、连接（SetConnect）、PQ、
game mode 等，SC mux 的 `Hal_SC_mux_set_mainwin_ip_mux` 只是其中一个可寄存器
观察到的结果。Linux 的 `mstar-gflip`/`mstar-pnl` 只负责帧缓冲窗口和部分 SC/TG
回放，没有这条上层 ApplySetting 动作，这也解释了为什么只抄最终寄存器值不能
复现 Android 画面。

§91 的栈中 `MI_DEV_*` / 重复帧的具体 unwind 可能受内联影响，但
`MI_DISP_ApplySetting` / `mi_disp_SetFreeze` → `MI_DISP_IMPL_XC_SetConnect_EX`
这条关系由 mik.ko 的 `nm -u` 和直接调用点（0xd4900 等）独立确认。

板子仍为 stock Android。


## 93. function_graph 观测 `mi_disp_SetFreeze`（2026-12-23 10:2x）

在同一轮启动/应用切换窗口内又用 function_graph 把 `mi_disp_SetFreeze` 设为
graph root（`max_graph_depth=1`）并抓了一次。trace 中出现 4 次 root 调用，
耗时分别约 `#9601 us`、`@282222 us`、`@133914.5 us`、`#3340.833 us`，并伴随
`vendor.-3093`、`binder_-13150`、`HDMI Rx-3651`、`tvhmgr-3746`、`sh-15258`
之间的任务切换注释。max_graph_depth=1 这次没有列出子调用，子调用清单以上述
§92 静态反汇编为准；原始 trace：

`notes/static/android-ftrace-applygraph-2026-12-23.txt`

这说明 `mi_disp_SetFreeze` 不是一次轻量的单寄存器写，而是会阻塞/切换的
高成本 ApplySetting 动作；在正常应用切换/服务活动期间会被多次调用。

板子仍为 stock Android。


## 94. 运行时覆盖：OSD LayerSetAttr / wm size / force-stop（2026-12-23 10:2x–10:3x）

又做了两组运行时 ftrace，目的是触发 OSD layer/window 与 VOP path：

### 94.1 route2：应用启动 + `wm size 1280x720` / reset

过滤函数：`MDrv_GOP_VOP_Path_Sel`、`MApi_GOP_SetConfigEx`、
`MI_DISP_IMPL_XC_SetConnect_EX`、`MI_DISP_IMPL_XC_SetWin_EX`、
`MDrv_XC_EnableWindow`、`Hal_SC_enable_window`、`Hal_SC_mux_set_mainwin_ip_mux`、
`MDrv_GOP_GWIN_SetMux`。脚本内依次 HOME → 打开 `com.tcl.tvsmartalbum` →
`wm size 1280x720` → `wm size reset` → HOME → 打开 `com.kookong.tvplus` → HOME。

实测事件计数（完整 2781 行 trace）：

- `MApi_GOP_SetConfigEx`：**209 次**，全部 `<- _MI_OSD_WindowReSize`；
  抽查栈为 `_MI_OSD_WindowReSize` → `MI_OSD_LayerSetAttr` →
  `MI_DEV_UserCopyDoSetAttr` → `MI_DEV_UserCopyIoctl` → ... →
  `compat_SyS_ioctl`，任务 `graphic_mi_work`。即 Android OSD layer 属性设置
  会高频调用 GOP SetConfigEx。
- **`MDrv_GOP_VOP_Path_Sel`：0 次**。因此这 209 次 SetConfigEx 没有走
  §89 的 type 9 / property 0x25 / w4==4 分支，`0x1F26216C` 在这轮没有被写。
- `MI_DISP_IMPL_XC_SetConnect_EX`：26 次；多数来自 `HDMI Rx` 内核线程的循环，
  以及 `mi_disp_SetVRRHighFrameRateMode` → `mi_osd_CheckLayerExist` →
  `mi_pipe_DisconnectInput` → `MI_DISP_DisconnectInput` 路径。
- `Hal_SC_mux_set_mainwin_ip_mux`：1 次，仍来自
  `mi_disp_SetFreeze` → `MI_DISP_ApplySetting` 的 SetConnect_EX 路径
  （出现在打开 `com.kookong.tvplus` 之后），再次复现 §91。
- `MI_DISP_IMPL_XC_SetWin_EX`、`MDrv_XC_EnableWindow`、`Hal_SC_enable_window`、
  `MDrv_GOP_GWIN_SetMux`：**均 0 次**。常规应用切换和 `wm size` 没有触发
  窗口使能 / GOP GWIN mux / VOP path。

### 94.2 route3：force-stop 应用

过滤 `MI_OSD_LayerDestroy`、`MI_OSD_LayerCreate`、`MDrv_GOP_VOP_Path_Sel`、
`MDrv_XC_EnableWindow`、`Hal_SC_enable_window`、`MI_DISP_IMPL_XC_SetWin_EX`、
`MApi_GOP_GWIN_SetMux`、`MDrv_GOP_GWIN_SetMux`。触发：
打开 `com.tcl.tvsmartalbum` → `am force-stop` → HOME → 打开
`com.kookong.tvplus` → `am force-stop` → HOME。

结果：**上述函数全部 0 次**，trace 只有 marker 和少量 ipel trace_printk。
即 `am force-stop` 这两种 app 没有走到 OSD LayerDestroy/Create 或被过滤的
VOP/window/GOP mux 路径。

原始 trace：

- `notes/static/android-ftrace-routing2-2026-12-23.txt`（94 KB）
- `notes/static/android-ftrace-routing3-2026-12-23.txt`（3.7 KB）

结论：

1. 常规 OSD 属性更新（`MI_OSD_LayerSetAttr`/`_MI_OSD_WindowReSize`）会频繁
   调用 `MApi_GOP_SetConfigEx`，但现在观测到的是非 type 9 的分支，不会写
   VOP path。
2. VOP path 的 type 9 分支、窗口使能、GOP_GWIN_SetMux 在普通 app 切换/wm size/
   force-stop 中都没有触发；这些路径更可能只在**开机初始化或特定的
   video/3D/窗口模式变更**中触发。要继续抓它们的调用者，需要 boot-time hook
   或找到对应的特殊操作。
3. SC mux 的 `mi_disp_SetFreeze` 路径仍可稳定复现（本轮又命中 1 次）。

板子仍为 stock Android。


## 95. GOP_MUX 全局写者链：MI_OSD helper → MApi_GOP_GWIN_SetMux → HAL_GOP_GWIN_SetMUX（2026-12-23 11:4x）

针对 §89 遗留的 `0x1F2405F8`（GOP_MUX）全局写者，重新按函数边界看了 `mik.ko`
的 SetMux 调用点。**发现 §89 的函数边界归属有误**：

- `MI_OSD_WindowDisableScroll`（0x174c08，size 0x228）结束于 **0x174e30**。
  `0x174ef0` / `0x174f3c` 的 `MApi_GOP_GWIN_SetMux` 调用**不在它里面**。
- 0x174e80 起是一个**独立的无名 helper**（GOP 映射表→SetMux）：
  1. 调 `MApi_GOP_GWIN_GetMaxGOPNum`（call 0x174ea8）。
  2. 对 i=0..max-1：从 `.bss+c440b8+0x50+4*i` 读 32 位表项，填
     `GopMux[i].u8GopIndex`、`u8MuxIndex=i`、最后 `u8MuxCounts=max`
     （0x174eb4..0x174edc）。
  3. 调 `MApi_GOP_GWIN_SetMux(&cfg, 0xD)`（0x174ef0；失败时 0x174f3c 再试）。
     **0xD 是 `sizeof(GOP_MuxConfig)=6*2+1=13`，不是 mux 号。**
- helper 的调用者（mik.ko，直接 `bl`）：
  - `_MI_OSD_SetGopMux` 0x17bfa0（内部在 0x17bfc0 调用；先检查 BSS 的 +0x48 字节为 0）；
  - `MI_OSD_LayerCreate` 0x180128（同 flag）；
  - 无名函数 0x1809f8 / 0x180a14；
  - `_MI_OSD_DisableBootLogo` 0x1810d4（0x1810cc 先把 BSS 的 +0x48 置 0）；
  - 公共 `MI_OSD_DisableBootLogo` 0x181130 在 +0x48==1 时调用
    `_MI_OSD_DisableBootLogo`（0x1811bc），因此也会走上述路径。
- boot 模块侧的调用点：
  - `mstar_fbdev_mi.ko`：`mstar_FB_LayerCreate`（0x37e0）→ `MI_OSD_LayerCreate`；
    `mstar_FB_DisalbeBootlogo`（0x4380）→ `MI_OSD_DisableBootLogo`。
  - `dtv_driver.ko`：`MTGOSD_PLA_FlipTo`（0xf9470）/`MTGOSD_PLA_Enable`（0xf9908）
    → `MI_OSD_LayerCreate`；`MTGOSD_BASE_DisableLoaderLogo`（0xfa3d4）
    → `MI_OSD_DisableBootLogo`。
- 寄存器写者链（utpa2k）：
  - `MApi_GOP_GWIN_SetMux`（0x367890）→ `UtopiaIoctl` cmd 8
    → `MDrv_GOP_GWIN_SetMux`（0x3761f0）→ `HAL_GOP_GWIN_SetMUX`（0x386700）。
  - `HAL_GOP_GWIN_SetMUX` 在 0x386884 分支计算 3-bit field
    （mask `7<<(3*idx)`、value `<<(3*idx)`），以 `HAL_GOP_Write16Reg(reg=0x1ffc,...)`
    写入。
  - `HAL_GOP_Write16Reg`（0x385598）对 `w1=0x1ffc` 走 0x1f00 bank 分支，算出
    `((0x120000 + (0x1ffc&0xff) + 0x200) & 0xfffff) * 2 = 0x405f8`；RIU base
    为 0x1F200000 时就是实测的 **0x1F2405F8 GOP_MUX**。
  - 这正是全局 GOP_MUX，而非窗口级 mux；`GOP_MuxConfig` 的 13 字节尺寸与
    `napoli/apiGOP.h` 一致。

与两个实测快照的对应：

- mboot 的 env `GOP_SET_MUX=2:0:1:3` 由 `MsDrvGOP_Init` 调同一
  `MApi_GOP_GWIN_SetMux`（见 `MstarCore/src/drivers/gop/MsDrvGop.c:431-448`），
  产生 mboot 的 GOP_MUX=0x42。
- Android normal 快照 GOP_MUX=0x81 = mux0→gop1、mux1→gop0、mux2→gop2；若上述
  helper 从 BSS+0x50 读到的表为 `[1,0,2]`（max GOP=3），正好组装出 0x81。
- **BSS+0x50 表的填充点也已定位（2026-12-23 11:5x 续）**：`MI_OSD_Init`（0x1818b0）
  在 0x1818f0 调用内部初始化函数 0x181330；该函数先把 `base+0x50..0x7B` 清零
  （0x181364..0x181380），再调 `mi_sys_GetConfigData(0x900, base+0x50)`（0x181384）
  填入 0x2C 字节。`mi_sys_GetConfigData`（0x214bf4）的 0x900 case（0x2172c4）
  从系统配置对象 `[sys_cfg]+0x16e94` 复制 0x2C 字节到目标。
- `MI_OSD_Init` 的 boot 侧调用者：`mstar_fbdev_mi.ko` 的 `mstar_FB_InitContext`
  （0x37b0）、`dtv_driver.ko` 的 `MTGOSD_Init`（0xf896c）和
  `MTGPHOTO4K_Init`（0xfb568）。
- 因此 BSS+0x50 不是零默认，而是由 `MI_OSD_Init` 从系统配置 0x900 填充。静态链已
  闭合到“配置项 0x900 → 表 → helper → SetMux → GOP_MUX”。
- **配置 0x900 的值来源（2026-12-23 11:5x 续2，TV config 备份）**：只读备份
  `m7642-build/backups/tvconfig.img` 中的 `config/OSD/OsdConfig.ini` 有：
  - `LAYER_ZORDER0..4 = [1,0,2,3,4]`
  - `LAYER_DST0..4 = [0,0,0,0,16]`
  - `VQ:BUFFER_SIZE = 0`
  共 11 个整数 = **44 字节**，正好等于 `mi_sys_GetConfigData(0x900)` 的 0x2C 字节。
  `mik.ko` 同时含 `LAYER_ZORDER:LAYER_ZORDER%d`、`LAYER_DST:LAYER%d_DESTINATION`、
  `VQ:BUFFER_SIZE`、`sys_config:gOSDConfigINI` 等键/文件字符串。
  该 44 字节块按“5 项 zorder + 5 项 dst + 1 项 VQ”排列已由 §97 的冷解析函数确认；
  前 3 项 `[1,0,2]` 经 helper（MaxGOP=3）正好得到实测 `GOP_MUX=0x81`。
  **配置值来源闭合到 OsdConfig.ini。**
- 相关配置见同一备份：
  - `config/OSD/OsdDefine.ini` 的 `[MI]`：`UI_HD=3, UI_SD=2, SUBTITLE=0,
    STILLIMAGE_HD=3, STILLIMAGE_SD=4, CAP_HD=2, CAP_SD=3`，`BOOTLOGO_GOPINDEX=2`；
  - `config/dfbrc.ini` 的 `DFBRC_MUX0..4_GOPINDEX = [3,1,0,2,4]`、
    `DFBRC_LAYER0..4_GOPINDEX = [3,0,2,1,4]`（计数 5）。
  utpa2k 内有字符串警告 “GOP no OPMux double buffer, so layer configuration
  (dfbrc.ini & OsdConfig.ini) need to match with each other”。实测 GOP_MUX 跟的是
  OsdConfig 的 z-order `[1,0,2]`，不是 dfbrc 的 `[3,1,0]`；这份 dfbrc/OsdConfig 映射
  不一致是否影响显示，值得单独核查。**注：该字符串实际是能力告警，不是对两份配置的
  比较结果，见 §98。**
- `config/mik_init.ini` 的 `[MI_OSD] MI_OSD_INIT=0`（不在 insmod 时自动 init），与
  mstar_fbdev_mi/dtv_driver 显式调用 `MI_OSD_Init` 的分工一致。
- 可能的上游影响：`MHal_GRAPHIC_InitGopPart` 会按 `GOP_MUX` 的 mux→GOP 映射置
  OSD enable（0x1F260018 的 bit(15−mux)）。Android normal 的 0x81（mux2→GOP2）与
  Linux recovery 基线的 0x42（mux1→GOP0）至少会把该位指向不同 mux；这与实测
  Android 0xF800 vs Linux 0xD800 的 bit13 差异方向一致。但 OSD 的全部置位还取决于
  实际初始化了哪些 GOP 实例，尚不能仅凭这条链解释全部差异。

结论：

1. 全局 GOP_MUX 写者已定位到 **MI_OSD/fbdev 层的 SetGopMux helper**；xcker 不是
   写者，旧说“mik 的 SetMux 只在 `MI_OSD_WindowDisableScroll`，可能是窗口级”
   **作废**（§89 的对应 bullet 已改为更正说明）。
2. 该链的候选执行阶段是 Android boot / first layer / DisableBootLogo；它解释了 Android
   normal 与 mboot/recovery 的 GOP_MUX 差异，也解释了为什么 §94 的 app 切换/ftrace
   过滤不到 `MDrv_GOP_GWIN_SetMux`（当时层已建好、未再走 LayerCreate）。
3. 由于此前实测把 0x42 与 0x81 互换屏幕无可见变化，本条目前更应归类为
   “Android 启动动作对齐/缺失”，而不是下半屏唯一根因。
4. 当前板子正处于 boot ftrace hook 事故后的恢复等待期；本节全部为静态结果，
   尚未做运行时确认。恢复后可专门抓 helper（0x174e80）、`MI_OSD_LayerCreate`、
   `MI_OSD_DisableBootLogo` 来闭环。


## 96. 更正：`0x1F2064B0` 的四个写点与 0x0D 候选（2026-12-23 11:5x）

§84 只记了 `MHal_PNL_Init_MOD` 的一个写点（`0x3392f8` 写 0x22），与实际
反汇编不符。完整扫过 `MHal_PNL_Init_MOD`（utpa2k `0x338560`，size `0x1ec4`）
后，0x4B0 至少有以下写点：

| 写点 | 写入值 | 条件/路径 |
|---|---|---|
| `0x3388f0` | 动态计算 | 候选（有前置门）：`ldrh [base+0x262010]` 除以 helper `0x327ab0([x20+0x22]) & 0xfe`，再减 1；见下 |
| `0x33897c` | `0x10` | 0x338958：`[x20#0xc]==0xf00`，由 link-ext **0x3a/0x3b** 跳入 |
| `0x3392f8` | `0x22` | 0x3392d4：`[x20#0xc]==0xf00`，由 link-ext **0x33/0x34** 跳入（本机 51=0x33） |
| `0x339328` | `0x45` | 0x339304：`[x20#0xc]==0x780`，由 link-ext **0x2e/0x31** 跳入 |

link-ext 跳表 `.rodata+0x23f90`（base `0x33891c`）解码确认：

```text
0x2e/0x31 -> 0x339304   0x33/0x34 -> 0x3392d4
0x3a/0x3b -> 0x338958   其余 -> 0x339334 或 0x338984（无立即 0x4B0 写入）
```

### 96.1 动态写点

`0x3388a0` 处 `x0 = [x19] + 0x262000`、`ldrh w26,[x0,#0x10]` 读的是
`0x1F262010`（运行时实测 0x00A8=168，TG HStart）。随后：

```text
w27 = [x20+0x22]                 ; link-ext type
factor = 0x327ab0(w27) & 0xfe    ; helper 按 link-ext 返回 0x10/0x8/0x4/0x2/0x1
w26 = w26 / factor - 1
strh w26, [0x1F206400 + 0x4b0]
```

- helper 0x327ab0 对 link-ext `0x33/0x34` 返回 **8**；对 `0x3a/0x3b` 返回 16；
  `0x2e/0x31` 返回 2；`0x2d/0x30/0x37/0x38` 返回 4；`0x2f/0x32` 返回 1。
- 动态写点在 link-ext 跳表**之前**执行；随后 link-ext 对应的立即写点若条件成立，
  会覆盖它。该动态写点前还有一道门：0x338890 取 `[x24+4]`，若 >0x10 则跳转
  0x3390e0（跳过本段）；x24 指向的对象/字段尚未确认。
- 若 `0x1F262010` 此时已是运行时的 168，且 link-ext=0x33/0x34，则动态结果是
  `168/8 - 1 = 0x14`，不是实测的 0x0D。
  要得到 0x0D，输入须为 `0x70`（112，factor=8）或当时选用的 factor 不同。这提示：
  1. `MHal_PNL_Init_MOD` 调用时 0x1F262010 尚未变成最终的 0x00A8；或
  2. 0x0D 是在 mboot/其它初始化阶段留下，而本路径没有执行/覆盖；或
  3. x20 的内部结构字段与公开 PanelType 不是同一版本/布局。下面一条支持“内部结构”：
- 调用点 `MDrv_PNL_SetPanelType`（0x3221d0）在 0x322450 传入的 x1 是
  `UtopiaResourceGetPrivate(...) + 0x2eaa`，即资源私有区里的内部结构，不是公开
  `PanelType*`。因此 `[x20+0xc]`、`[x20+0x22]` 的具体字段不能直接按公开
  PanelType 头文件解释；§84 的“panel[+12] 大概不是 3840”判断缺少字段身份依据。

结论：0x1F2064B0 的 0x22 写点是 **link-ext 0x33/0x34 条件下**才发生的，且同一
函数另有 0x10/0x45 两个立即写点和一个除以 link-ext factor 的动态写点。实测
0x0D 不能只拿 0x22 分支去对；它可能就是动态写点（在 0x1F262010 还是 0x70 时）
留下的。要彻底闭环，需要确认：
- `MDrv_PNL_SetPanelType` 填到 pResPrivate+0x2eaa 的字段值，特别是 +0xc 和 +0x22；
- `MHal_PNL_Init_MOD` 调用时 0x1F262010 的值与调用先后；
- 0x0D 最后写入来自 mboot 还是 utpa2k。

板子仍在 boot ftrace hook 事故恢复等待期，本节全是静态结果。


## 97. 确认 OSD 配置 0x900 的 44 字节块布局（2026-12-23 12:0x）

§95/§96 的“字段顺序待确认”现已闭环。`.text.unlikely` 的无符号冷函数
**0x186c8** 通过 iniparser 读取 OsdConfig 键，并把 11 个 u32（44 字节）从栈上
复制到系统配置对象 `[.bss+c4bef8] + 0x16e94`，即 `mi_sys_GetConfigData(0x900)`
返回的块。栈上布局为：

```text
local+0x00..0x13  LAYER_ZORDER0..4  ← "LAYER_ZORDER:LAYER_ZORDER%d"
local+0x14..0x27  LAYER_DST0..4     ← "LAYER_DST:LAYER%d_DESTINATION"
local+0x28..0x2b  VQ:BUFFER_SIZE    ← "VQ:BUFFER_SIZE"
```

代码证据：

- 0x186ec..0x187a0 循环 i=0..4：`snprintf` 生成 key 后调用
  `iniparser_getunsignedint(dict, key, 0)`，分别写入 `local+4*i` 与
  `local+0x14+4*i`；循环后 0x187a4..0x187b4 读 `VQ:BUFFER_SIZE` 写
  `local+0x28`。
- 键格式串位于 `.text.unlikely` 0x18858/0x18868/0x18870（对应
  `.rodata.str1.8` 的 `LAYER_ZORDER...`/`LAYER_DST...`/`VQ...`）。
- 0x187b8 取 `[.bss+c4bef8]`（系统配置对象基址）；非空时 0x187f8..0x18820
  将 0x2C 字节复制到 `syscfg+0x16e94`。字典指针为全局+0x38（0x18748/0x18780）。
- `.text` 0x2113d8 的 CALL26 目标正是 `.text.unlikely + 0x186c8`；其所在
  0x20fb28 函数同时引用 `sys_config:gOSDConfigINI`/`gOSDDefineConfigINI`。因此
  0x900 块就是 OSD 配置 INI 解析结果，没有第二套布局。

带入 tvconfig 备份的 OsdConfig.ini：

```text
LAYER_ZORDER0..4 = [1,0,2,3,4]
LAYER_DST0..4    = [0,0,0,0,16]
VQ:BUFFER_SIZE   = 0
```

前 3 项 `[1,0,2]` 被 `MI_OSD` 的 MaxGOP=3 helper 当作 GOP 索引，得到
`GOP_MUX=0x81`，与 Android 实测完全一致。至此 **GOP_MUX=0x81 的输入来源与
字段顺序都已确认**：OsdConfig.ini → syscfg+0x16e94 → config 0x900 →
MI_OSD BSS+0x50 → helper → SetMux → GOP_MUX。

仍待后续核查：dfbrc.ini 的 GOP 映射与 OsdConfig.ini z-order 不一致（§95），
以及 Linux/Android 在 `MHal_GRAPHIC_InitGopPart` 之后对 OSD enable 位的实际使用。


## 98. DFBRC/OsdConfig 告警的真实触发点（2026-12-23 12:0x）

§95 里看到的字符串“GOP no OPMux double buffer, so layer configuration
(dfbrc.ini & OsdConfig.ini) need to match with each other”不是程序比较两个配置文件后
报的错。它在 utpa2k 的 **Ioctl_GOP_SetMux（0x35dc50）** 和
**Ioctl_GOP_SetLayer（0x3619a0）** 中各打印一次，触发条件是模块内部能力/状态：

- 两者在设置完 GOP mux 后检查 `[private+0xc9]`：
  - 若为 1，调用 `MDrv_GOP_GWIN_Trigger_MUX`（0x382d1c）提交 MUX；
  - 否则（不走 Trigger 路径）检查全局 `.bss+0x436fd0` 的 `+8` 字段，若 >1 就打印该告警。
- 告警本身使用固定函数名字符串（Ioctl_GOP_SetMux / Ioctl_GOP_SetLayer），没有任何
  读取/比较 `dfbrc.ini` 或 `OsdConfig.ini` 内容的代码；utpa2k 里也没有 dfbrc.ini
  解析函数，只有这条告警字符串。
- 所以它是“本平台没有 OPMux double buffer，改动立即生效，因此两份 layer 配置必须
  保持一致”的模式提示，不是检测结果；两台不同配置的机器即使配置一致也会打印。

另外确认了一条独立的 GOP_MUX 写者路径：

- `Ioctl_GOP_SetLayer` 对请求中的每个 layer 调
  `MDrv_GOP_MapLayer2Mux`（0x376d78）得到 mux，再调
  `MDrv_GOP_GWIN_SetMux`（0x3761f0）。
- `MDrv_GOP_MapLayer2Mux` 从资源私有区的 layer→mux 表（`[handle+0x1000+0xb13]`
  指向的对象 + `layer*4` + `0x6d`）取出 mux。这只影响经由该 ioctl 的 layer 请求；
  它与已知 MI_OSD helper 直接写 GOP_MUX 的路径不同。

对当前问题的意义：

1. “dfbrc.ini 的 `[3,1,0,2,4]` vs OsdConfig 的 `[1,0,2]`”仍可能造成 layer 与 mux
   配置不一致，因为本平台无 OPMux double buffer；但该告警不能证明发生了不一致，也
   不能当作已捕获的运行时错误。
2. Utpa2k/内核模块没有直接解析 dfbrc.ini；若该文件确实影响 layer→mux，则读取和
   下发发生在用户态或其它组件，当前未定位。
3. `Ioctl_GOP_SetLayer` 是 GOP_MUX 的另一条可能写者；Android 正常态的 0x81 是否
   最终由 MI_OSD 路径写入，仍待恢复后抓这两个 ioctl 的运行时调用。


## 99. SC 私有命令队列的真相：OP-TEE pipe active 时的窗口 RMW（2026-12-23 12:1x）

§60 把 SC 私有命令队列列为“直接写 SC mux/window 无效”的首要候选。继续追
`MDrv_XC_OPTEE_IsAnyPipe_Active` 与队列后，结论需要收窄。

### 99.1 队列不是无条件的

`Hal_SC_mux_set_mainwin_ip_mux`（0x222b40）/`Hal_SC2_mux_set_mainwin_ip_mux`
（0x222f90）都在写寄存器前调用 `MDrv_XC_OPTEE_IsAnyPipe_Active`（0x1d6620）。

- 该函数从 OP-TEE 相关资源私有区读取两个 per-pipe 标志：
  `[private+0x5000+0x176]` 和 `[private+0x5000+0x2da]`（两 pipe 间隔 0x164），
  任一为 1 返回 1。
- 返回 0 时，`Hal_SC_mux_*` 直接跳到 0x222cb8 / 0x2230a8，**只写目标寄存器**
  （0x1F201754、0x1F205C04；SC2 为 0x1F201594、0x1F205D84），不碰队列。
- 只有返回 1 时，路径才等待 `[private+0x5000+0x4c6]`（最多 0xc8 次
  `MsOS_DelayTask(1)`），并在 `[private+0x5000+0x442]` 队列计数 <16 时追加条目。

也就是说：**在没有 OP-TEE pipe active 的情况下，vendor 函数的行为与 Linux
直接写寄存器完全相同**（两个寄存器都直接写）。因此 S1/S2 直写无变化不能归因于
没实现队列，除非正常 UI 时 OP-TEE pipe active 标志实际为 1；这需要动态读该标志
确认。

### 99.2 队列是 OP-TEE 命令块中的寄存器 RMW 描述符

队列位于 `private+0x5000+0x438` 起的一个 0x8f 字节 OP-TEE 命令块内：

```text
+0x442   u32 队列计数（0..15）
+0x446   entry[0].cmd (u32)       ; 主 SC=0x102e02，SC2=0x102ec2
+0x44a   entry[0].data           ; 窗口字节（window<<4 | ...）
+0x44c   entry[0].mask           ; 主 SC=0xff；SC2=0xf0
         每个 entry 8 字节，共 16 项
```

- `0x102e02 << 1 = 0x205c04`，`0x102ec2 << 1 = 0x205d84`。
  `MDrv_XC_OPTEE_Mux`（0x1d7e08）在 w1=8 路径对每个条目做
  `_XC_RIU_BASE + (cmd*2)` 的 16 位 RMW：读取旧值、按 mask/data 改位、写回。
  即队列只是 **0x1F205C04 / 0x1F205D84 窗口寄存器** 的延迟写描述符；
  0x1F201754 / 0x1F201594 的 mux 位不在队列中，始终直接写。
- `MDrv_XC_OPTEE_Mux` 的 w1=7 路径设置 busy 标志 `private+0x5000+0x4c6=1`，
  调 `_MDrv_XC_TEE_Send_Cmd(handle, 8, private+0x5000+0x438, 0x8f, 1)`，然后清队列
  计数和 busy。OP-TEE 相关路径还会调用 `Hal_SC_update_to_shm` /
  `_MDrv_XC_TEE_Send_Cmd`（见 `MDrv_XC_OPTEE_Update` 0x1d7cc8）。
- 因此它是给 OP-TEE 共享命令块用的**延迟窗口提交**，不是通用 SC mux 提交引擎。

### 99.3 对下半屏排查的影响

- 非 OP-TEE-active 路径下，直写 SC mux/window 寄存器已经等价于 vendor 行为；
  下半屏仍有问题说明缺的更可能是 **GOP/SC 输出路由/使能及时钟/窗口初始状态**，
  不是 SC 私有队列。
- 若正常 Android UI 时 `[private+0x5000+0x176]=1` 或 `+0x2da=1`，则应先研究
  OP-TEE pipe active 的来源以及 Linux 是否需要对应；这需要板子恢复后读这两个字节
  或抓 `MDrv_XC_OPTEE_IsAnyPipe_Active` 返回值。
- 之前 S1/S2 只写 `0x1F201754`/`0x1F205C04` 的实验未设置队列，但在无 active pipe
  时本来也不需要队列；实验失败不能给队列定罪。

### 99.4 active 标志的置位来源与正常 UI 的关系（2026-12-23 12:1x 续）

扫描 utpa2k 所有对 `+0x176` 的 store 后，确认 PC 增量为 0x164 的两个 pipe 标志
都由 **`MDrv_XC_OPTEE_Control`（0x1d66d0，size 0x12e8）** 置位/清除；其余 `+0x176`
写点属于 TMDS/HDMI/HVD 等其它结构（`_Hal_tmds_SetRSCCValue`、
`Hal_HDMI_SCDCIsr`、`MDrv_HVD_EX_GetFrmInfo`）：

- 置 1：`0x1d6ee4`、`0x1d6f10`、`0x1d6f94`（均先按 `w21[6]` pipe index 乘 0x164，
  再写 `[private+0x5000+0x176]`）；
- 清 0：`0x1d6e3c`、`0x1d70d4`（以及 0x1d6f… 分支中的清除路径）。

而：

- `xcker.ko` 的符号表里没有任何 `OPTEE` 符号；
- `mik.ko` 的符号表里也没有任何 `OPTEE` 符号；
- 该组 API 只由 utpa2k 导出，`libutopia.so` 中提供
  `MApi_XC_OPTEE_Control/U2`、`MApi_XC_OPTEE_Mux/U2` 给用户态 OP-TEE/TEE client。

结论：**常规 MI_DISP/GOP/PNL 显示链（xcker/mik）不会设置这两个 OP-TEE pipe active
标志**；只有通过 OP-TEE control 接口启动 secure pipe 的客户端（典型是安全视频/DRM
路径）才可能置位。因此普通 Android UI 上 `MDrv_XC_OPTEE_IsAnyPipe_Active` 静态上
很可能为 0，SC mux/window 走的是“仅直接写两个寄存器”的分支，SC 私有队列与普通
UI 的下半屏问题基本无关。要最终确认普通 UI 是否 accidentally 置位，仍需板子恢复后
读 `[private+0x5000+0x176]` / `+0x2da`（或抓 `MDrv_XC_OPTEE_IsAnyPipe_Active`
返回值）。


## 100. 0x1F2064B0 的第五个写点与 PNL 内部 panel 字段（2026-12-23 12:1x）

§96 枚举了 `MHal_PNL_Init_MOD` 内的四个 0x1F2064B0 写点。对整个 utpa2k 的
direct `strh [reg, #0x4b0]` 再扫后，另有一个同地址写点：

```text
MHal_PNL_Haps_Patch (0x32c020, size 0x4bc)
  0x32c378: strh w2, [x0, #0x4b0]，w2=0x20
```

连同原来的四个：

```text
0x3388f0  MHal_PNL_Init_MOD 动态除法
0x33897c  MHal_PNL_Init_MOD 0x10 (link-ext 0x3a/0x3b, [+0xc]==0xf00)
0x3392f8  MHal_PNL_Init_MOD 0x22 (link-ext 0x33/0x34, [+0xc]==0xf00)
0x339328  MHal_PNL_Init_MOD 0x45 (link-ext 0x2e/0x31, [+0xc]==0x780)
0x32c378  MHal_PNL_Haps_Patch 0x20
```

扫描没有找到直接向该地址写常数 `0x0D` 的指令；`str`/`strb` 的其它 `#0x4b0`
命中属于非 PNL 结构。因此实测 `0x0D` 只能来自动态写点、未建模的外部/固件写入
或该寄存器未被本次初始化改写（保留默认/power-on 值）。

### 100.1 PNL 内部 panel 结构的字段

`MDrv_PNL_SetPanelType`（0x3221d0）传给 `MHal_PNL_Init_MOD` 的 x20 是
`PnlResourcePrivate + 0x2eaa`。这不是公开 PanelType 的原始布局；helper
0x320570 的读法给出了关键字段：

```text
[x21+0x8], [x21+0xc] -> w23 = [0x8] + [0xc] - 1
[x21+0xa], [x21+0xe] -> w22 = [0xa] + [0xe] - 1
```

这与 DE timing 的 `HStart + Width - 1`、`VStart + Height - 1` 完全对应，
可判断该结构的四个连续 u16 是：

```text
+0x8  HStart   +0xa VStart   +0xc Width   +0xe Height
```

其中 `[x20+0xc]` 正是 MHal_PNL_Init_MOD 里与 0xf00/0x780 比较的字段（Width）；
`[x20+0x22]` 是送入 helper 0x327ab0 的 link-ext 类值，同时用于 0x2d..0x3b
跳表。按 TV 规格 Width=3840(0xF00)、link-ext=51(0x33) 时，若
`MHal_PNL_Init_MOD` 正常执行，应走 0x3392d4 分支并写 0x22；实测 0x0D 说明：

1. 该 init/分支在实测的启动状态下没有执行（0x0D 是默认/上次 boot 或其它写入），或
2. 调用时内部 Width/link-ext 字段并非 0xf00/0x33（不同 timing/编码），或
3. 之后被其它路径/固件覆盖。

静态上不存在直接写 0x0D 的 PNL 代码，不能再把“应写 0x22”当作已证实矛盾；
需要恢复后抓 `MDrv_PNL_SetPanelType`/`MHal_PNL_Init_MOD` 是否被调用以及当时
`[private+0x2eaa+0xc]/[+0x22]` 的值。该项不是下半屏的首要嫌疑（PNL 19 项基准
两边一致），但可避免后续误判。


## 101. XC mux 端口查找是运行时表驱动（2026-12-23 12:2x）

§91 的运行时链路进入 `MDrv_XC_Mux_GetPort`（0x1c5550）后，最终才到
`MDrv_XC_mux_dispatch` → `Hal_SC_mux_dispatch` → SC mux 寄存器。继续解析
`MDrv_XC_Mux_GetPort` 发现 SC mux 的端口映射不是 UTPA2k 里的固定常量。
（2026-12-23 12:3x 更正见 §103：`MDrv_XC_Mux_GetPort` 0x1c5550 本身不调用
`MDrv_XC_mux_dispatch`；中间有无符号 helper 0x1c5628。此处“port 索引”应读作
source id；表项首字段是 count，后两 u32 是 dispatch source id。）

### 101.1 GetPort 的 12 字节记录

`MDrv_XC_Mux_GetPort(handle, w1, out2, out3)`（w1 为端口索引）内部：

```text
private = UtopiaResourceGetPrivate(...)
entry   = private + 0x3000 + 0x61c + 12*w1   // 即 private+0x361c，12 B/项
w4      = *(u32 *)(entry+0)  -> *out3 (低字节)
out2[0] = *(u32 *)(entry+4)
out2[1] = *(u32 *)(entry+8)
```

即 port index 查的是一张 **3 个 u32/项的私有表**（0x361c）。该表不是
`MApi_XC_Mux_Init_U2` 里写入的常量：

- `MApi_XC_Mux_Init_U2`（0x1c5d40）只清零 8 条约 0x2d 字节的 path 记录
  （private+0x3436 起）和 45 个 u16（private+0x359a 起），并把参数 x1 存到
  private+0x342a；没有给 private+0x361c 表写常量。
- `MApi_XC_Mux_GetPortMappingMatrix_U2`（0x1c5360）在 0x1c53dc..0x1c53ec 执行
  `memcpy(dst=private+0x361c, src=arg1, n=arg2)`，随后把 arg2/3 存入
  private+0x3874。**函数名虽是 Get，实际 memcpy 方向是把调用方数据写入
  private 表**；其调用约定/语义需再和 xcker/ioctl 调用方核对，但至少这张表
  会被运行时传入的数据覆盖，不是编译期常量。
- `MApi_XC_Mux_GetPortMappingMatrix`（0x1c5480）客户端包装只带
  `(handle, w1)` 并在栈上打包后发 UtopiaIoctl（cmd 0x64）；U2 侧缓冲参数由
  分发层补入。因此端口表的最终值取决于运行时调用方提供的 matrix。

### 101.2 对显示线的影响

- 运行时 Android 正常路径的 `MApi_XC_Mux_CreatePath_U2` 会调用
  `MDrv_XC_Mux_GetPort`，所以 `0x1F201754`/`0x1F205C04` 的最终字段（实测
  3/3）是在查表之后由 dispatch 生成的；**仅从 UTPA2k 静态代码无法把 port
  3 映射到某个 GOP**，必须知道运行时那张端口映射表的内容。
- 这也说明 Android 的 SC mux 路由比“写两个最终寄存器”多了一层运行时
  matrix；Linux 的 mstar-gflip/mstar-pnl 完全没有 XC port/matrix 与
  Mux_CreatePath 这条层。之前把 0x0C/0x0630 直接写进 Linux 不生效，除了
  缺少 xcker 动作外，还缺少这张端口映射表对应的输入配置。
- 下一步静态方向：找 `MApi_XC_Mux_Init_U2` 的调用者以及
  `GetPortMappingMatrix` 的客户端/配置来源（xcker/用户态），确认该 matrix
  的值从哪里来，再考虑在 Linux 侧等价实现。

板子仍不可达；本节全是静态结果。


## 102. xcker 的 XC mux 初始化：input-source→port 回调与 port matrix 调用（2026-12-23 12:2x）

承接 §101，继续查 xcker 里谁调用 `MApi_XC_EX_Mux_Init` /
`MApi_XC_Mux_GetPortMappingMatrix`。在 xcker 的 XC Init 路径找到两处关键调用。

### 102.1 启动时的 input-source→port 回调

xcker 的 `MI_DISP_IMPL_XC_Init2_EX`（0x24740）和
`MI_DISP_IMPL_XC_Init_EX`（0x2a2b8）都在 boot 初始化时调用
`MApi_XC_EX_Mux_Init`：

```text
Init2_EX 0x249cc: x1 = 0x24d58 -> _msAPI_XC_InputSource_InputPort_Mapping
Init_EX  0x2a82c: x1 = 0x2ae88 -> _msAPI_XC_InputSource_InputPort_Mapping
```

`_msAPI_XC_InputSource_InputPort_Mapping`（xcker 0x6248，0xc8 字节）是一个
callback，参数为输入 source（w0）和两个输出指针（x1=port, x2=valid）：

```text
source 0x17 -> port 0x50
source 0x1c -> port 0x64
source 0x25 -> port 0x65
source 0x28 -> port 0x6e
0x17..0x28 中其余 source -> valid=0
```

（由 0x6310 处字面量指向 .rodata+0x3c60 的 18 字节跳表解出。）
这些输出值不是 SC mainwin 的 4-bit mux 字段（0..3），而是
input-source 侧的 port/route 枚举，不能直接解释 §87 的 `0x1F201754=0x0C`
（mux 字段 3）。

### 102.2 xcker 在 Init_EX 里调用 GetPortMappingMatrix

`MI_DISP_IMPL_XC_Init_EX` / `Init2_EX` 还通过无名 helper **0x18fe8**
（调用点 0x2a744 / 0x24988）准备一个 12 字节/项的矩阵：

- helper 0x18fe8 用 `kmalloc(count*12)` 分配 x28（0x191e4），随后
  `memset(x28,0,count*12)`（0x191fc）；在 `count` 来自 [x29+0x76] 的循环中，
  它把 x28 的 12 字节项整理到栈上 x8，并在 0x192d4..0x192e0 调用 xcker 中
  唯一的：

```text
0x192e0: MApi_XC_Mux_GetPortMappingMatrix(x0=x8, w1=count*12)
```

- 代码顺序上，x28 在 memset 之后、进入读它的 loop 之前没有显式写入；
  若没有被调函数经全局间接填充，则此次调用送出的矩阵是全 0。因此该调用
  可能是 **初始化时的清零/复位**，也可能是 Get 方向（读内核表到 x8），
  需结合 U2 调用约定与运行时确认；但它确实是 xcker 在 XC Init 路径中唯一
  一处 `GetPortMappingMatrix` 调用。
- 之后该 helper 还调用 `MApi_XC_GetCapability(0x100)`、`MApi_XC_EX_Init`、
  `MApi_XC_EX_SetFrameColor`、`MApi_XC_EX_SetDispWindowColor`，说明它属于
  XC 初始化/freerun 初始化段，而不是普通 app 切换。

### 102.3 现在能确定的部分

- **xcker 是 XC port/mux 初始化的上游**：启动时通过
  `MApi_XC_EX_Mux_Init` 注册 input-source→port callback，并在 Init_EX 中经
  helper 0x18fe8 调用 port matrix API。
- UTPA2k 中 `MDrv_XC_Mux_GetPort`（§101）读的 private+0x361c 表，其输入与
  xcker 这条 Init 链相关；Linux 的 mstar-gflip 没有 xcker/XC Init 层，缺少的
  不只是最终 SC mux 值。
- 仍有两点需要继续：
  1. 0x18fe8 中 x28 的真实填充来源/`GetPortMappingMatrix` 的 Get-Set 方向；
  2. callback 的 4 个 port 枚举 (0x50/0x64/0x65/0x6e) 如何转成
     `0x1F201754` 的 mux 3 以及 SC window=3。
  这些都需要继续静态追 xcker/Mux 路径或等板子恢复后抓 XC Init 的实际参数。


## 103. 更正运行时栈：`MDrv_XC_Mux_GetPort` 行其实是无名 helper 0x1c5628（2026-12-23 12:3x）

§91 的 ftrace 栈把 SC mux 调用链写成：

```text
MApi_XC_Mux_CreatePath_U2
  -> MDrv_XC_Mux_GetPort
  -> MDrv_XC_mux_dispatch
  -> Hal_SC_mux_dispatch
  -> Hal_SC_mux_set_mainwin_ip_mux
```

但静态反汇编表明 **`MDrv_XC_Mux_GetPort`（0x1c5550，size 0xc8）并不调用
`MDrv_XC_mux_dispatch`**；它只读取表项并写三个输出（一个计数/字节、两个 u32），
然后返回（0x1c5550..0x1c5618）。真正位于两者之间的是一个**没有 FUNC 符号的
helper**：

- 0x1c5628 处是它的函数入口；`readelf -sW utpa2k.ko` 在该地址没有 FUNC 符号，
  前一个 FUNC 是 `MDrv_XC_Mux_GetPort`（0x1c5550），所以 ftrace 的 kallsyms
  符号解析把 helper 的帧显示成了 `MDrv_XC_Mux_GetPort`。
- helper 的真实流程（0x1c5628..0x1c5854）：
  1. 0x1c56b4：调真正的 `MDrv_XC_Mux_GetPort(x0, w1=source_id,
     out2=&count/IDs, out3=&count)`，得到 `out3` 计数和 `out2[0..1]` 两个 u32；
  2. 对每个 `i<count`，0x1c5720 调 `MDrv_XC_mux_dispatch(handle,
     w1=out2[i], w2=原 w2)`；
  3. 0x1c5770/0x1c5828 还会按 source 类型调
     `MDrv_XC_MUX_MapInputSourceToVDYMuxPORT` /
     `MDrv_XC_mux_set_sync_port_by_dataport`。
- helper 的直接调用者：
  - 0x1d8310（在 `MApi_XC_Mux_CreatePath_U2` 内）直接 `bl 0x1c5628`；
  - 0x1e0f98（另一个调用者）。
  因此真实链应为：

```text
MApi_XC_Mux_CreatePath_U2
  -> unnamed helper 0x1c5628
       (内部先调 MDrv_XC_Mux_GetPort)
  -> MDrv_XC_mux_dispatch
  -> Hal_SC_mux_dispatch
  -> Hal_SC_mux_set_mainwin_ip_mux
```

### 103.1 表项语义的修正

`MDrv_XC_Mux_GetPort(handle, w1, out2, out3)` 中：

- `w1` 是 **source id**（helper 传入的 w22，按 source 范围分支判断），不是
  “SC mux 的 port/3”；
- `out3`（表项首字段低字节）被 helper 当作 **count**；
- `out2[0]`、`out2[1]`（表项 +4/+8）被 helper 当作最多两项的 **dispatch
  source id 列表**；这些 ID 再经 `MDrv_XC_mux_dispatch`/`Hal_SC_mux_dispatch`
  映射成最终的 SC mux/window 字段。
- 所以最终 `0x1F201754`/`0x1F205C04` 的字段（实测 3/3）**不是表项里的 port 索引**，
  而是 `Hal_SC_mux_dispatch` 根据 source id 和第二个目的参数生成的。之前把
  “port 3”直接对到 table index/字段的表述作废。

### 103.2 影响

- §101 的 0x361c 表应按“source id → 1~2 条 dispatch source id + count”理解；
  §102 的 xcker 回调（输出 0x50/0x64/0x65/0x6e）与这张表的使用关系仍需继续
  分层确认，不能把它们直接等同。
- 运行时 ftrace 的 `MDrv_XC_Mux_GetPort` 行是缺失符号造成的**帧名伪影**，不是
  “GetPort 调用 Mux_dispatch”。CURRENT 和后续分析改用 helper 0x1c5628 的真实链。


## 104. 反推实测 SC1 mainwin 3/3 的 dispatch 条件（2026-12-23 12:3x）

§103 修正后的真实调用链给了 source id（`Hal_SC_mux_dispatch` 的 w1）和目的
参数（w2）。继续解码 `Hal_SC_mux_dispatch` 内所有对
`Hal_SC_mux_set_mainwin_ip_mux` 的调用，可以反推实测寄存器值 3/3 的来源。

### 104.1 实测 3/3 只匹配一个调用点

Android normal 读到的 SC1 mainwin：

```text
0x1F201754 bits[5:2] = 3   ; mux 参数 = 3
0x1F205C04 bits[7:4] = 3   ; window 参数 = 3
```

`Hal_SC_mux_dispatch` 内对 SC1 mainwin writer（0x222b40）的调用点及参数：

| 调用点 | window(w1) | mux(w2) | 条件/来源 |
|---|---:|---:|---|
| 0x2234ec | 0 | 0 | 某些 source 分支 |
| 0x223578 | 2 | 2 | w20==? 的 mainwin 分支 |
| 0x2235d4 | 8 | 8 | w20==1、w22!=0x64 |
| 0x223634 | 7 | 7 | 某个 source 分支 |
| **0x22365c** | **3** | **3** | **w20==1 且 w22==0x64** |
| 0x223724 | 1 | 1/可变 | w20==1 的 ADC/source 分支 |

其中 **只有 0x22365c 能写出 window=3、mux=3**。其分支路径：

```text
w22 == 0x64  (source id)
  -> 0x22351c: cmp w20,#1 -> b.eq 0x2235c0
  -> 0x2235c0: cmp w22,#0x64 -> b.eq 0x223650
  -> 0x223650: mov w2,#3; mov w1,w2; bl Hal_SC_mux_set_mainwin_ip_mux
```

因此，如果实测 0x1F201754/0x1F205C04 的 3/3 来自 §91 捕获的这条
`Hal_SC_mux_set_mainwin_ip_mux` 调用，则进入 `Hal_SC_mux_dispatch` 的参数必须是：

```text
w1 (source id) = 0x64
w2 (destination) = 1
```

（w2=1 在 dispatch 内被解释为 mainwin 目的。）

### 104.2 与 xcker 输入源回调的数值闭合候选

§102 已解出 xcker 的 `_msAPI_XC_InputSource_InputPort_Mapping`：

```text
source 0x17 -> port 0x50
source 0x1c -> port 0x64   <-- 与 dispatch 的 source id 0x64 相同
source 0x25 -> port 0x65
source 0x28 -> port 0x6e
```

于是出现一条数值上完全闭合的候选链：

```text
input source 0x1c
  -> callback -> port 0x64
  -> Hal_SC_mux_dispatch(w1=0x64, w2=1)
  -> Hal_SC_mux_set_mainwin_ip_mux(3,3)
  -> 0x1F201754=0x0C / 0x1F205C04=0x0630
```

这还解释了为什么此前把 `0x1F201754` 的 mux 字段数字“3”当作端口索引不对：
3 是 `Hal_SC_mux_dispatch` 在该分支写死的窗口/mux 参数，而入口 source id 是
0x64，目的参数是 1。

仍待确认的点：

1. xcker callback 的 port 输出是否真的成为 `Hal_SC_mux_dispatch` 的 source id
   0x64（目前是数值吻合，尚未在 `GetPort` 表项/运行栈参数中验证）；
   **2026-12-23 12:3x 补：§105 发现 callback 的保存字段在 UTPA2k 无直接读者，
   且 xcker 的 GetPortMappingMatrix 调用使用 memset 0 的缓冲，此候选进一步降级。**
2. 目的参数 1 从哪里传（应为 Mux_CreatePath 请求中的 destination/main path）；
3. 其余 source 0x50/0x65/0x6e 走哪个分支、对应什么 SC window/mux 3/7/8 等，
   可以按同样方法继续展开。

板子仍不可达，本节是静态支路推断。


## 105. 静态反证：xcker 的 input-source 回调在 UTPA2k 中无直接读者（2026-12-23 12:3x）

§104 把 `source 0x1c → port 0x64`（xcker 回调）与 dispatch 中所需的
`source id=0x64` 做了数值闭合。继续检查这条链，发现静态证据不足，需要降级为
“未证实候选”。

### 105.1 回调指针被存入但无人读取

- xcker 对 `_msAPI_XC_InputSource_InputPort_Mapping` 的引用只有两个数据字面量：
  0x24d58、0x2ae88，均作为 x1 传给 `MApi_XC_EX_Mux_Init`；xcker 自身没有
  `bl 0x6248` 之类的直接调用。
- UTPA2k 客户封装 `MApi_XC_EX_Mux_Init`（0x12eb50）把 x1 作为数据放在
  0x12eba8 处调用 `UtopiaIoctl` cmd 0x57。
- U2 handler `MApi_XC_Mux_Init_U2`（0x1c5d40）在 0x1c5dc4 计算
  private+0x342a、在 0x1c5dd4 把 x1 存入该字段。
- 对 utpa2k `.text` + `.text.unlikely` 全扫 `#0x42a`/`#0x342a` 访存：只有上述
  初始化 store（以及少量其它结构的无关命中），**没有对 private+0x342a 的直接读取**。
  即 UTPA2k 内核路径可静态看到的代码没有调用这个回调。

因此仅凭“xcker 传了 callback”不能推出 callback 的输出被写入 port 表或进入
`Hal_SC_mux_dispatch` 的 source id。0x64 的数值相同可能只是巧合，或由另一条
未看到的配置/调用路径建立。

### 105.2 port matrix 的真实填充者仍未知

- xcker 中 `MApi_XC_Mux_GetPortMappingMatrix` 的唯一调用点是 helper 0x18fe8 的
  0x192e0；该 helper 的 x28 在 0x191fc 被 `memset(0)`，代码顺序上没有显式填充，
  所以这次调用更像“清零/复位”或方向待确认，不是已证实的真实矩阵来源。
  **（2026-12-23 12:3x 补：§106 已由 XCIoctl 命令分发证实 cmd0x64 进入
  GetPortMappingMatrix_U2 的 memcpy 写表方向，故这里应读作“清零该表”。）**
- 全模块扫描显示，只有 xcker.ko import 了 `MApi_XC_Mux_GetPortMappingMatrix`，
  其它内核模块（mik/xcker/...）没有直接引用；但该 API 的 U2 命令也可由用户态经
  libutopia/ioctl 调用，当前板子不可用、完整 /vendor/lib 也不在本机，因此还不能
  定位其真实调用者。
- 由 §103 的 helper 逻辑，运行时的 MDrv_XC_mux_dispatch 只有在 GetPort 返回
  count>0 时才会被调用；所以 0x1F201754/0x1F205C04 的 3/3 所需的表项在运行时
  确实是“非零”的。xcker 这一次全 0 的 Init 调用不可能是那组非零表项的唯一来源。

结论：

1. §104 的分支映射仍然成立：`Hal_SC_mux_dispatch` 收到 source id=0x64、目的=1
   才会写出 mainwin 3/3；
2. 但 source id=0x64 **不是**已证实的 xcker callback 输出。xcker callback 被保存
   到 UTPA2k private+0x342a 后，在 UTPA2k 中未见直接读者；xcker 的矩阵 API 调用
   传入的是清零缓冲；
3. 后续唯一能闭合的方向是找到运行时调用 `MApi_XC_Mux_GetPortMappingMatrix`
   （cmd 0x64）或其它方式设置 private+0x361c 表的真实调用者（很可能是用户态
   服务/库，或尚未识别的内核初始化路径），或板子恢复后直接读取该表内容。


## 106. XCIoctl 命令分发确认：cmd 0x63/0x64 换位，cmd 0x64 是写表 setter（2026-12-23 12:3x）

§105 中“`MApi_XC_Mux_GetPortMappingMatrix_U2` 名字是 Get、memcpy 却把数据写进
private 表”的语义疑问，现由 `_XCIoctl` 的命令分发表证实。

### 106.1 命令 0x63/0x64 实际跳转

`_XCIoctl`（0x145748）对命令 `w23-1` 使用 16 位相对跳表，表地址由
0x1489a8 的 ABS64 指针给出（`.rodata+0x17178`）；跳表基准为 0x145810。
0x63/0x64 的解码结果：

```text
cmd 0x63 -> entry 2357 (0x935) -> 0x147ce4
  add x19,x19,#0x32c ; ldr w1,[x22] ; ldr x2,[x19] ; blr x2 ; strb w0,[x22+4]

cmd 0x64 -> entry 2349 (0x92d) -> 0x147cc4
  add x19,x19,#0x324 ; ldr w2,[x22+8] ; ldr x1,[x22] ; ldr x3,[x19] ; blr x3
```

静态 U2 函数指针表的 Mux 组基址为 0x144364（cmd0x57 槽 0x2c4 →
0x144628 的 `MApi_XC_Mux_Init_U2`，已知对应）：

```text
0x144364 + 0x32c = 0x144690 -> MApi_XC_MUX_MapInputSourceToVDYMuxPORT_U2
0x144364 + 0x324 = 0x144688 -> MApi_XC_Mux_GetPortMappingMatrix_U2
```

客户端命令号（从 client wrapper 中直接解出）：

```text
MApi_XC_MUX_MapInputSourceToVDYMuxPORT -> cmd 0x63
MApi_XC_Mux_GetPortMappingMatrix       -> cmd 0x64
MApi_XC_Set_NR                          -> cmd 0x65
```

因此分发代码是**显式换位**的：命令 0x63 走 MapInputSource handler，命令 0x64
走 GetPortMappingMatrix handler；这不是客户端/服务端错位。U2 函数指针表本身的
相邻顺序（GetPortMapping 在前、MapInputSource 在后）与命令号顺序不同，不能
只按表顺序推断命令映射；§88 的“按 slot 顺序线性对齐”在 0x63/0x64 处不成立。

### 106.2 写表方向被确认

`MApi_XC_Mux_GetPortMappingMatrix_U2`（0x1c5360）在 0x1c53e8..0x1c53ec：

```text
x0 = private + 0x361c
x1 = arg1 (cmd 数据里的第一个字段，xcker 传的是栈/矩阵地址)
x2 = arg2 (cmd 数据里的第二个字段，xcker 传的是 count*12)
memcpy(x0, x1, x2)
```

`_XCIoctl` 的 cmd0x64 stub 也恰好在 0x147cc4 取出 `x1=[x22]`、`w2=[x22+8]`，
说明命令确实把 buffer/size 传给 `GetPortMappingMatrix_U2`。所以：

- 该 API 虽然名字是 Get，但在 UTPA2k 内核实现中方向明确为**用调用方缓冲覆盖
  private+0x361c 的 source→dispatch 表**（span 视为 setter）。
- 结合 §105：xcker helper 0x18fe8 的唯一调用（cmd0x64）如果缓冲确为 memset 0，
  则它会在 Boot 初始化时**清零**该表；运行时出现的非零表项只能来自之后另一个
  cmd0x64 调用者（或未看到的另一条写入路径）。
- 之前 Get/Set 方向的不确定性已消除。

### 106.3 仍未解

- 运行时是谁在 xcker 清零之后用真实数据调用 cmd0x64 / 写 private+0x361c？
  可用模块中只有 xcker 有该调用点，而用户态可经 libutopia 发 cmd0x64；完整
  Android vendor 库不在本机，仍需后续找用户态调用者，或恢复板子后直接读表。
- xcker 保存到 private+0x342a 的 input-source→port 回调是否被其它（非
  UTPA2k）路径消费，仍未找到直接读者。


## 107. 真正的 source→port 规则：MapInputSourceToVDYMuxPORT（2026-12-23 12:4x）

§102 中 xcker 传入的 `_msAPI_XC_InputSource_InputPort_Mapping` 与 UTPA2k 的
source→dispatch 表关系未确认。本轮解出内核真正使用的 source→port 函数
**`MDrv_XC_MUX_MapInputSourceToVDYMuxPORT`（0x175d80）**，并发现其中包含直接
返回 **0x64** 的硬编码分支。

### 107.1 函数流程

`MDrv_XC_MUX_MapInputSourceToVDYMuxPORT(handle, w1=source)`：

1. 在 0x175ddc 调 `MDrv_XC_Mux_GetPort(handle, source, out2=&x29+0x38,
   out3=&x29+0x37)`；
2. 按 source 分类返回：

```text
source 0x02..0x13  或 0x17..0x1b  -> out2[0] 的低字节
source 0x00, 0x14..0x16, 0x29,0x2a -> out2[1] 的低字节
source 0x22, 0x24, 0x26            -> 硬编码 0x64
其余 source                         -> 0
```

具体分支：0x175de0 检查 0x17..0x1b、0x175dec 检查 0x02..0x13，命中则
0x175e34 取 `[x29+0x38]`；0x175df8/0x175dfc/0x175e08 命中
0x00/0x29/0x2a/0x14..0x16 则 0x175e64 取 `[x29+0x3c]`；
0x175e14 的 `and w0,w19,#~4; cmp w0,#0x22` 与 0x175e20 的 `cmp w19,#0x24`
命中 0x22/0x24/0x26 时在 0x175e2c 令 `w19=0x64`。

这个函数**没有调用 xcker 的 `_msAPI_XC_InputSource_InputPort_Mapping` 回调**，
也不读取 private+0x342a；因此 xcker 回调里 `source 0x1c -> port 0x64` 的映射
不是此内核函数的规则（源 0x1c 落入“其余 source”，返回 0）。在 U2 侧
`MApi_XC_MUX_MapInputSourceToVDYMuxPORT_U2`（0x1c7808）通过 0x1c785c 调用这个
函数；它也不读上述回调。

### 107.2 对 0x64 来源的意义

- 运行时 `Hal_SC_mux_dispatch` 所需的 source id=0x64，至少有一个不依赖
  xcker 回调和矩阵表的来源：输入 source 为 **0x22/0x24/0x26** 时，
  `MDrv_XC_MUX_MapInputSourceToVDYMuxPORT` 直接返回 0x64。
- 其余 source 的 port 值则来自 `MDrv_XC_Mux_GetPort` 的 `private+0x361c`
  表项两个低字节；也就是说这张表的**已知消费者**不只是 helper 0x1c5628 的
  dispatch source 列表，还包括该 source→port 函数（同一表项字段在不同调用点
  被当作不同数值使用）。
- 需注意：这里得到的是 `MapInputSource...` 的返回值；它如何进入
  `Hal_SC_mux_dispatch` 的 w1=0x64 还需要运行时/另一条调用链确认。它目前比
  xcker callback 0x1c→0x64 更有静态依据，因为 function body 明确写死了 0x64。

### 107.3 小结

- xcker callback 不作为 UTPA2k 内核 source→port 规则；
- 内核 source→port 规则是“source 落在 0x02..0x13/0x17..0x1b 取表项 0，
  落在 0/0x14..0x16/0x29..0x2a 取表项 1，0x22/0x24/0x26 硬编码 0x64，其余 0”；
- 运行时 0x1F201754/0x1F205C04 的 3/3 分支仍要求 dispatch source=0x64、
  destination=1（§104）；0x64 可能来自 0x22/0x24/0x26 的硬编码映射，也可能来自
  private+0x361c 表的内容，尚不能区分。


## 108. 端口矩阵填充链闭合：board.ini `[BOARD_INPUT_MUX_TABLE]`（2026-12-23 12:5x）

§105/§106 曾认为 xcker 的 `MApi_XC_Mux_GetPortMappingMatrix` 调用传入的是
memset 0 的缓冲，因此可能只是清表，真实 source 表填充者未知。复核 xcker
helper 0x18fe8 的完整流程后，这个结论需要更正：传入的缓冲在调用前会被一个
注册的配置回调填满，数据来源是 `/vendor/tvconfig/config/board.ini` 的
`[BOARD_INPUT_MUX_TABLE]`。

### 108.1 xcker 在调用 GetPortMappingMatrix 前先取回整张表

`MI_DISP_IMPL_XC_Init_EX` / `Init2_EX` → 无名 helper 0x18fe8：

1. helper 先构造 `{config_id=0x11, out=&count}`，经 **0x6b28** 的索引回调表
   调用注册的 provider，取回 u16 `count`。
   - provider 是 mik `.text+0xd9218`（无 FUNC 符号；objdump 显示为
     `mi_disp_SetVRRHighFrameRateMode+0x38`），由 `MI_DISP_Init` 在 0xc847c
     以 type 0、mask 0x977 注册。
   - 该 provider 对 mask bit0 的处理（0xd94fc）就是
     `mi_sys_GetConfigData([x22], [x22+8])`。
2. 按 `count*12` 分配缓冲并 `memset 0`；随后把结构改为 `{config_id=0,
   out=buffer}`，再次走同一个 provider，取回 `count*12` 字节。
3. 把缓冲整理成 12 B/项的栈副本，再调用
   `MApi_XC_Mux_GetPortMappingMatrix(x8, count*12)`。

所以 `cmd0x64` 的 U2 写表方向没有错，但它的**输入在正常启动路径并不是零**：
上面第 2 步已经把 board.ini 的表填进缓冲。`memset 0` 只是分配后的清零。

### 108.2 两个 config id 在 mik 中的实际含义

`mi_sys_GetConfigData`（0x214bf4）用全局上下文指针
`*(void **)(mik.bss+0xc4bef8)`；其 jump table 解出：

```text
config id 0x11 -> 0x2156a4: 取 u16  [ctx + 3108]  (ctx+0xc24)
config id 0x00 -> 0x214ff4: memcpy(dst, ctx+0xc28, *(u16 *)(ctx+3108) * 12)
```

即 0x11 是 `BOARD_INPUT_MUX_NUM`，0x00 是表本身的 12 B/项数组：
每项 `{ENABLE_PORT, PORT0, PORT1}`。

写这两个字段的解析代码在 0x20ce04 起（mik 的无符号函数）：

```text
snprintf("BOARD_INPUT_%d_ENABLE_PORT"); iniparser_getint
  -> entry+0
snprintf("BOARD_INPUT_%d_PORT0");       -> entry+4
snprintf("BOARD_INPUT_%d_PORT1");       -> entry+8
strh count -> ctx+0xc24
```

mik 的字符串表同时有 `/vendor/tvconfig/config/board.ini` 与
`BOARD_INPUT_MUX_TABLE:BOARD_INPUT_MUX_NUM` / `..._%d_ENABLE_PORT` /
`..._%d_PORT0` / `..._%d_PORT1`。因此表项不是编译器常量，而是 tvconfig 的
board.ini。

### 108.3 本机 board.ini 的实际值

`backups/tvconfig.img` 的 `/config/board.ini`（以及 `/config/customer/board.ini`、
`/config/board_tconless.ini`、根 `/board.ini`，四份此段相同）有：

```text
[BOARD_INPUT_MUX_TABLE]
BOARD_INPUT_MUX_NUM = 42;

BOARD_INPUT_16_ENABLE_PORT = 1; #Component 1  PORT0=1
BOARD_INPUT_23_ENABLE_PORT = 1; #HDMI 1       PORT0=80  (0x50, DVI0)
BOARD_INPUT_24_ENABLE_PORT = 1; #HDMI 2       PORT0=81
BOARD_INPUT_25_ENABLE_PORT = 1; #HDMI 3       PORT0=82
BOARD_INPUT_28_ENABLE_PORT = 1; #DTV          PORT0=100 (0x64, MVOP)
BOARD_INPUT_34_ENABLE_PORT = 1; #Storage      PORT0=100 (0x64, MVOP)
BOARD_INPUT_35_ENABLE_PORT = 1; #KTV          PORT0=100 (0x64, MVOP)
BOARD_INPUT_36_ENABLE_PORT = 1; #JPEG         PORT0=100 (0x64, MVOP)
BOARD_INPUT_37_ENABLE_PORT = 1; #DTV 2 input  PORT0=101 (0x65, MVOP2)
BOARD_INPUT_38_ENABLE_PORT = 1; #Storage 2    PORT0=101 (0x65, MVOP2)
BOARD_INPUT_39_ENABLE_PORT = 1; #DTV 3 input  PORT0=102
BOARD_INPUT_40_ENABLE_PORT = 1; #SCALER_OP    PORT0=110 (0x6e)
```

这里 source index 就是 `MDrv_XC_Mux_GetPort` 的表索引；对应：

```text
source 0x1c = 28 (DTV)     -> ENABLE_PORT=1, out2[0]=100=0x64
source 0x22 = 34 (Storage) -> ENABLE_PORT=1, out2[0]=100=0x64
source 0x23 = 35 (KTV)     -> ENABLE_PORT=1, out2[0]=100=0x64
source 0x24 = 36 (JPEG)    -> ENABLE_PORT=1, out2[0]=100=0x64
```

### 108.4 对 §104/§107 的闭合

- helper 0x1c5628 的 `MDrv_XC_mux_dispatch` 参数 `w1` 来自
  `MDrv_XC_Mux_GetPort` 的 `out2[0]/out2[1]`（§103），不是来自
  `MDrv_XC_MUX_MapInputSourceToVDYMuxPORT` 的硬编码分支。§107 的硬编码 0x64
  属于另一条 API/ADC 判定路径；它不再是 runtime dispatch source 的候选解释。
- `private+0x361c` 在启动时由 board.ini 的表覆盖，前面的清表仅存在于
  “未知填充者”假设中；§105/§106.3 的“填充者未知/可能用户态 cmd0x64”不再成立。
- 由此数值闭合：

```text
board.ini source 0x1c/0x22/0x23/0x24
  -> GetPort: count=1, out2[0]=0x64
  -> helper dispatch(0x64, w2=1)
  -> Hal_SC_mux_dispatch 的 0x22365c 分支
  -> Hal_SC_mux_set_mainwin_ip_mux(3,3)
  -> 0x1F201754=0x0C / 0x1F205C04=0x0630
```

### 108.5 对显示线的影响（重要）

至少在静态上，0x64 是 **INPUT_PORT_MVOP**（主视频输入端口），上述 3/3 是
SC mainwin 的**主视频输入**路由；能产生它的 source 全是 DTV / Storage / KTV /
JPEG 这类视频/媒体源，不是 OSDC/GOP 的图形 layer。因此：

- SC1 mainwin 的 3/3 不是 GOP/OSD overlay 的配置，Linux 直接写
  `0x1F201754=0x0C` / `0x1F205C04=0x0630` 没有可见变化与这条路径的语义一致：
  它选中的是主视频输入 MVOP，不是 GOP 图层。
- 下半屏/GOP 问题不应再归因于这个 SC mainwin mux；应转向 OSDC/GOP 的
  overlay 使能、GOP_MUX、VOP path 与 SC overlay window 的初始化动作。
- §107 的 0x22/0x24/0x26 硬编码分支仍可能服务于 ADC/offline 或其它 API 调用，
  但它不是 §91 运行时链路上的 0x64 来源；两者不要再混在一起。

板子仍不可用；本节全是静态结果（包括 tvconfig 备份文件内的 board.ini）。


## 109. Android 内核 fbdev（mstar_fb_probe）固定初始化 GOP0（2026-12-23 13:2x）

为给“多 GOP 实例初始化”补一份真实的厂方顺序，重新从 Android `vendor-boot.img`
解出了 ARM64 Image（Image 基址按 `_stext` 对到 `0xffffff8008080000`），并核对了
built-in 的 `mstar_fb_probe`、`MDrv_GRAPHIC_*` 和 `MHal_*` 实现。结论是：Android
内核的 fbdev probe 固定以 **GOP0（fb0）** 执行初始化；正常启动所需的第二个实例来自
bootloader，而不是 Android 内核对其它 GOP 的初始化。

### 109.1 `mstar_fb_probe` 实际调用序列

`mstar_fb_init`（0x90deda0）注册 platform driver + platform device；其 probe
`mstar_fb_probe`（0x90dea00）的调用顺序为：

```text
_MDrv_GRAPHIC_GetXCTiming(&w, &h, dst)
    -> 0x1F262xxx 时序（dst != 9）或 0x1F266xxx（dst == 9）
_MDrv_GRAPHIC_Init(0)                    -> _HAL_GOP_Init(0)（无条件）
_MDrv_GRAPHIC_SetHMirror(0, cfg)
_MDrv_GRAPHIC_SetVMirror(0, cfg)
_MDrv_GRAPHIC_OutputColor_EX(0, 0)       -> CTRL0 bit10 = 0
_MDrv_GRAPHIC_SetGOPDst(0, dst, 0)       -> _HAL_GOP_GWIN_SetDstPlane
_MDrv_GRAPHIC_EnableTransClr_EX(0,0,0)   -> 清透明色使能
_MDrv_GRAPHIC_SetBlending(0,0,0,0xff)    -> window0 blending off, alpha=0xff
if (!MDrv_GRAPHIC_IsInit(0))
        MDrv_GRAPHIC_InitGopPart(0)
register_framebuffer(fb0)
```

对应 built-in Image 内只有一处对 `MDrv_GRAPHIC_InitGopPart` 的直接调用
（0x90dec14 → 0x88f2dd0 → 0x88f4614）；没有看到内核对 GOP1/GOP2 的 fbdev init。

### 109.2 `IsInit(0)` 的门槛：HS_PIPE 非零就跳过 InitGopPart

`MHal_GRAPHIC_IsInit(gop)`（0x88f4440）读该实例的 `GOP_4G_HS_PIPE`（0x0F），
值非零即返回 TRUE。`mstar_fb_probe` 在 `IsInit(0)` 为真时直接跳到
`register_framebuffer`，**不会调用 `MDrv_GRAPHIC_InitGopPart(0)`**。

Android 正常态只读快照中 GOP0 `HS_PIPE=0x011C`（非零）。这只是运行态快照，
不能区分它是 bootloader 留下的还是内核写的；**如果 fb probe 运行时它已经非零，
`IsInit(0)` 就会跳过 InitGopPart**。因此不能把 Android 的
`0x1F260018=0xF800` 简单归因于“fb probe 调用了 InitGopPart(0) 给多个 GOP 置
OSD 位”，这条归因需要板子恢复后动态核实（§88 的该处推断先降级）。

另一条独立证据：`MHal_GRAPHIC_InitGopPart` 会写目标实例 `CTRL0 bit15`；Android
正常态快照中 GOP0 全局 `CTRL0=0x4018`（bit15=0），GOP2 全局 `CTRL0=0xC018`
（bit15=1）。已知 fb probe 序列后面的 OutputColor/DstPlane/TransClr/Blending
都不会清 bit15；因此 GOP0 的 0x4018 与“GOP0 没执行 InitGopPart”一致。Linux
实验里补的 CTRL0 bit15 / MULTI_ALPHA bit10 / BANK_FWR bit7 / clock 四项因此不是
Android 正常 GOP0 的等价初始化。

`MHal_GRAPHIC_InitGopPart(gop)` 的实际二进制行为：

```text
写目标实例 CTRL0 bit15
写目标实例 MULTI_ALPHA bit10
写目标实例 BANK_FWR bit7
按实例清时钟门控：GOP0->GOP0CLK bit0；GOP1->GOP0CLK bit8；GOP2->GOP2CLK bit0
for mux=0..2（MAX_GOP_MUX=3）：
    if (GOP_MUX[mux] == gop)
        MHal_GOP_SetOSDBEnable(mux)
```

GPL 源码版本的 `MHal_GRAPHIC_InitGopPart` 还会在时钟门控后调用
`MHal_GOP_SetPipeDelay(gop)`，但 Android 二进制里该函数没有这个调用：
`MHal_GOP_SetPipeDelay`（0x88f3214）在 built-in Image 里只有另外两个调用点
（0x88f490c/0x88f49d4，位于模板化/无符号 helper 中），不在 InitGopPart。
这再次说明本机 Android 二进制与随附 GPL 源码有版本差异，移植以二进制为准。

`MHal_GOP_SetOSDBEnable(mux)` 的 bit 映射在二进制中确认是
`0x1F260018 |= 1 << (15 - mux)`（mux=0..4 分别是 bit15..bit11）。
但 `InitGopPart` 自身的循环只到 mux2，因此它最多能动 bit15..bit13；Android
实测的 bit12/bit11 不是这条 built-in 路径能单独产生的。此问题在 §114 闭合：
Android vendor 的 `MApi_GOP_InitByGOP → Ioctl_GOP_Init → HAL_GOP_SetGOPEnable2SC`
会检查 GOP_MUX 的全部 5 个 3-bit 字段，并写 `0x1F260018` 的 bit15..bit11。

### 109.3 Android 正常态的“两实例”事实

- bootloader 正常路径（`bootlogo_gopidx=2`）初始化 **GOP2** 作为 bootlogo；
- Android 内核的 fbdev driver `mstar_fb_probe` 固定用 **GOP0** 做初始化，并把它作为
  `fb0`；这是 built-in Image 中唯一的 fbdev GOP init；
- Android 运行态旧快照：GOP0 window0 `W_CTRL0=0x4051`、32bpp、VEND=1080
  （真实 UI），GOP2 window0 `W_CTRL0=0x0060`（禁用），GOP_MUX=0x81
  （mux1→GOP0，mux2→GOP2），OSD=0xF800；
- 因此正常 Android 系统至少有 bootloader 的 GOP2 和内核 fbdev 的 GOP0 两个实例；
  §114 进一步显示 vendor `MI_OSD_Init` 会把非 bootlogo GOP 全部通过
  `MApi_GOP_InitByGOP` 初始化，所以最终 Android 实际还会初始化 GOP1，并在
  bootlogo 退出后处理 GOP2；最终 UI 在 GOP0，GOP2 是 boot logo 的遗留路径。

### 109.4 对移植的直接影响

Linux 当前 `mstar-gflip` 只有**一个** `gop_instance`（默认 2），只对所选实例写
window/全局寄存器，没有 Android `mstar_fb_probe` 那样为 GOP0 做完整的
`_HAL_GOP_Init(0) -> OutputColor -> DstPlane -> TransClr -> Blending` 序列。
这在机制上解释了为什么仅把 GOP2 window0 写好不能得到 Android 的最终画面：

1. 正常路径的 GOP2 是 bootloader 的 logo 实例，Android 最终会禁用它；
2. Android 最终显示的 GOP0 需要被初始化成 fb0 路径（32bpp/0x30240000 等），
   而不只是写 window 寄存器；
3. InitGopPart 这四项是否执行要由 `IsInit` 的 HS_PIPE 门槛决定；在本机
   HS_PIPE 非零的实测下，Android 很可能根本不执行这四项。移植时不应把这四项
   当作唯一缺口，也不应无条件覆盖 HS_PIPE。

移植模板（静态）：对 GOP0 先照 `mstar_fb_probe` 的完整顺序做一遍，再按
`mstar-gflip` 现有方式打开 window0；若还要保留 bootlogo GOP2，则 GOP2 只保留
bootloader 的初始化结果并在 Android 接管后禁用它，而不是把它当作 UI 实例。
`mstar-gflip` 需要能表达“GOP0 fb0 实例 + bootloader GOP2 遗留实例”两个状态，
而不是一个可切换的 `gop_instance`。

注意：vendor 的 `utpa2k`/xcker 另有一套 GOP/OSD HAL，可能还初始化/配置其它
OSD 层；本节的“唯一 GOP init”限定在 built-in fbdev 路径。板子仍不可达，以上
全部是静态结果。


## 110. `MI_OSD_Init` 的配置项与初始化结构（2026-12-23 13:1x）

继续把 OSD 管理器的初始化与最终 GOP/面板写区分开。`mik.ko` 的
`MI_OSD_Init`（0x1818b0）本身很薄：当全局初始化标志（`bss+0xc440b8+0x38`）
未置位时，进入 0x181330 的内部初始化；其流程可静态拆成：

```text
mi_sys_GetConfigData(0x900, bss+0xc440b8+0x50)   # 0x2C，OsdConfig（zorder/DST/VQ）
mi_sys_GetConfigData(0x902, stack 0x100 buffer)   # MMAP_PATH 字符串
mi_osd_InitHW
  -> 首次进入 0x180338（位于 MI_OSD_LayerCreate 符号区间内的独立 init helper）
     -> MI_SYS_GetMmapLayout（按层类型选择 OSD 显存大小）
     -> MApi_GFX_Init
     -> MApi_GOP_RegisterFBFmtCB / RegisterXCIsInterlaceCB /
        RegisterXCGetCapHStartCB / RegisterXCReduceBWForOSDCB
_MI_OSD_InitLayerCtrl
_MI_OSD_InitWinCtrl
_MI_OSD_InitSurfCtrl
_MI_OSD_InitColorMatrix
```

`mi_osd_InitHW` 的入口在 0x1812a8，检查 `bss+0xc440b8+0x1f2` 后调用上面的
0x180338。0x180338 **不只**建软件上下文：它还读取
`MI_DISP_IMPL_XC_GetBootLogoFlag()` 和 `MApi_GOP_GWIN_GetMaxGOPNum()`，随后遍历
所有 GOP，并对每个不是 bootlogo GOP 的实例调用 `MApi_GOP_InitByGOP()`（§114）。
因此 `MI_OSD_Init` 是 Android 侧多 GOP 初始化的实际入口之一，并非仅做软件簿记。
`MApi_GFX_Init`（utpa2k 0x393680）本身只是 `UtopiaOpen(6)` + ioctl cmd 0，
但 0x180338 同一次执行还包含 GOP init / OSD enable 路径。

### 110.1 配置 ID 的语义（重要澄清）

- **0x900**：44 字节 `[LAYER_ZORDER0..4, LAYER0..4_DESTINATION, VQ]`，来源
  `/vendor/tvconfig/config/OSD/OsdConfig.ini`（§95/§97/§98 已闭合）。
- **0x901**：`mi_sys_GetConfigData` 的 0x901 分支（0x217338）把
  `sys_cfg+0x16ec0` 的 5 个字节复制给调用方。写入点是 §97 解析的
  `OsdDefine.ini [MI]`：`UI_HD, UI_SD, SUBTITLE, STILLIMAGE_HD, STILLIMAGE_SD`。
  但 `MI_OSD_Init` 的初始化链**不读 0x901**；mik.ko 中唯一直接调用
  `mi_sys_GetConfigData(0x901, ...)` 的位置在 `MI_CAP_Open`（0x925e4，capture
  路径）。因此 `UI_HD=3 / UI_SD=2 ...` 不应被当作 MI_OSD 主初始化里的
  layer→GOP 映射；至少在当前模块中它用于 capture 相关选择。
- **0x902**：不是 OSD 寄存器表，而是 256 字节字符串；其背景是
  `ModelConfig_%d:MMAP_PATH` 的 16×256 字节槽（解析器写入
  `sys_cfg+0x17fc5`），`MI_OSD_Init` 取第一槽用于 MMAP 布局/路径。
  之前把它当“OSD 初始化配置 blob”的读法需要排除。

`mstar_fbdev_mi.ko` 的 `mstar_FB_InitContext`（0x3780）只是转调
`MI_OSD_Init`；`mstar_FB_LayerCreate`（0x37e0）转调
`MI_OSD_LayerCreate`；`mstar_FB_DisalbeBootlogo` 转调
`MI_OSD_DisableBootLogo`。真正落到 GOP/OSD 寄存器的动作仍在
`MI_OSD_LayerCreate`/`WindowCreate`/`DisableBootLogo` 之后的 HAL/XC 调用，
与 §95 的 GOP_MUX 写者链一致。

### 110.2 对调试与移植的意义

1. `MI_OSD_Init` 的硬件初始化 helper（0x180338）会遍历 GOP 并调用
   `MApi_GOP_InitByGOP()`：它不是只建软件上下文。真正的多 GOP 初始化至少有
   三个来源：bootloader 的 logo GOP、`mstar_fb_probe` 的 GOP0，以及
   `MI_OSD_Init` 对非 bootlogo GOP 的批量 init（§114）。不要把其中任一条
   当成全部。
2. `OsdDefine.ini` 的 `UI_HD/UI_SD/...` 在本机（mik.ko）里对 capture 路径有意
   义，不能仅凭这些值推导 UI 层在 GOP0 还是其它实例；需要看 `MI_OSD_LayerCreate`
   的入参和后续 HAL 调用。
3. 若下一步要在 Linux 侧重建 OSD overlay，最小集应包含：`_HAL_GOP_Init`/
   window 配置（§109）、GOP_MUX 表（§95）、OSD enable 位、以及 OSDC window /
   layer 的软件控制路径；`MI_OSD_Init` 的 0x900/0x902 配置不是完整替代品。


## 111. `MI_OSD_LayerCreate` / `MI_OSD_WindowCreate` 的 HAL 调用序列（2026-12-23 13:2x）

§110 说明 `MI_OSD_Init` 不初始化 GOP 实例。继续追到真正创建 UI layer/window 的
两个入口（mik.ko），得到 Android OSD 层实际下发的 API 序列。以下按函数内地址
顺序列出主路径（同名的第二次调用多为错误重试分支，省略）：

```text
MI_OSD_LayerCreate (0x17f320)
  mi_hwcaps_GetOsdCaps
  MApi_GOP_GetChipCaps
  MDrv_VE_Get_Output_Video_Std
  MApi_GOP_MIXER_SetOutputTiming        # 本芯片上是空实现，见下
  MApi_GOP_GWIN_GetGwinNum
  mi_sys_GetConfigData(0x244)           # 1 字节配置
  MApi_GOP_GWIN_SetBnkForceWrite
  _MI_OSD_GetMmapMiu
  MApi_GOP_MIUSel
  MApi_GOP_GWIN_SwitchGOP
  MApi_GOP_GWIN_EnableTransClr
  MApi_GOP_GWIN_SetGOPDst
  MApi_GOP_GWIN_EnableProgressive
  MApi_GOP_GWIN_Set_HSCALE
  MApi_GOP_GWIN_Set_VSCALE
  MApi_GOP_SetConfigEx(type 2)          # property 0xE, w4=1；不是 VOP path
  MApi_GOP_GWIN_Set_STRETCHWIN
  MApi_PNL_GetStatusEx
  MApi_GOP_GWIN_OutputColor
  MApi_GOP_GWIN_SetBnkForceWrite

MI_OSD_WindowCreate (0x169460)
  MApi_GOP_GWIN_GetGwinNum
  MApi_GOP_GWIN_CreateWin_Assign_32FB    # = SwitchGOP + GetFreeWinID + Map32FB2Win
  MApi_GOP_GWIN_Switch2Gwin
  MApi_GFX_EndDraw
  MApi_GOP_SetUVSwap
  MApi_GOP_GWIN_SetBlending
  MI_OS_CreateQueue
  MApi_GOP_SetYCSwap
```

### 111.1 几个容易误判的地方

1. **`MApi_GOP_MIXER_SetOutputTiming` 在本芯片不写寄存器**：
   `MDrv_GOP_MIXER_SetOutputTiming`（0x37b7d0）调用
   `HAL_GOP_MIXER_SetOutputTiming`（0x387eac），后者是 28 字节 stub，只返回 9；
   MDrv 丢弃返回值并返回 1。因此它看似在 LayerCreate 主路径，实际没有
   register 副作用，不应作为下半屏候选。
2. **`SetConfigEx(type 2)` 不是 VOP path**：type 2 生成 property 0xE / w4=1，
   而 VOP path 需要 property 0x25 / w4=4（§89）。所以 `MI_OSD_LayerCreate`
   本身不写 `0x1F26216C`；该寄存器的写者仍是 destroy/resize 的 type 9。
3. **LayerCreate 不调用 `_HAL_GOP_Init` / `InitGopPart`**：它假定 GOP 实例已
   由 bootloader 或 `mstar_fb_probe` 初始化（§109），只做该实例的 layer/window
   属性、scaler、dst、output color、blending 等配置。
4. **`CreateWin_Assign_32FB` 不是简单写 window 寄存器**：它先 `SwitchGOP`，
   再 `GetFreeWinID`，再 `Map32FB2Win`；即它同时维护“当前 GOP / 空闲 window
   / 32-bit framebuffer 映射”的软件状态，然后才在 WindowCreate 中写 blend/
   format。Linux 的 `mstar-gflip` 直接按固定 window0 写寄存器，绕过了这一层；
   这解释了为什么只替换最终 window 值可能不等价于 Android 的创建动作。

### 111.2 对移植的落点

Android 的 UI 输出不是“一个 GOP 窗口寄存器组”，而是：

```text
bootloader 初始化 GOP（正常路径 GOP2）
+ mstar_fb_probe 初始化 GOP0/fb0
+ MI_OSD_Init（软件上下文 + 遍历所有非 bootlogo GOP 调 MApi_GOP_InitByGOP）
+ MI_OSD_LayerCreate（GOP/MIXER/GWIN/scaler/stretch/output color 属性）
+ MI_OSD_WindowCreate（32FB 映射 + blending + queue）
+ GOP_MUX（§95）与 OSD enable（§109）等路由位
+ SC/TCON/STGEN
```

Linux 侧如果要把 UI 跑起来，需要决定是：

- 继续直接寄存器编程，则至少要把 LayerCreate/WindowCreate 等价语义补齐：
  GOP 选择、free window 分配、32FB 映射、dst/scaler/stretch、output color、
  blending；不能只写 window 地址/尺寸；或
- 在最小范围内重建 `MI_OSD` 的 layer/window 控制数据结构，让上述 API 序列
  落到同一组 GOP/SC 寄存器。

`MI_OSD_LayerCreate`/`WindowCreate` 的完整调用清单仍可继续向具体 HAL 展开成
寄存器 bit，但当前静态分析已确认：它们不会替调用方初始化 GOP 实例，也不会
写 VOP path，且 MIXER output timing 在该芯片是 stub。板子仍不可达。


## 112. GOP window 是状态化分配的，不是固定 window0（2026-12-23 13:3x）

§111 里 `CreateWin_Assign_32FB` 的 “GetFreeWinID” 进一步追到 utpa2k 的窗口分配器：

```text
MApi_GOP_GWIN_GetFreeWinID (0x3680b0)
  -> GOP_GWIN_GetFreeWinID (0x357ea0)
     -> 取当前 GOP（MDrv_GOP_Get）
     -> 取该 GOP 的 window 数（MDrv_GOP_GetGwinNum）
     -> 从 bss+0x436fd0 的 per-GOP window-id 基址表取该 GOP 的起始 id
     -> _GOP_SelGwinId2 / MDrv_GOP_GetGwinNum 扫描一段 window id
     -> 返回第一个空闲 id；无可用返回 0xff
MApi_GOP_GWIN_CreateWin_Assign_32FB (0x36d040)
  -> SwitchGOP(gop)
  -> GetFreeWinID()
  -> Map32FB2Win(fb, winid)             # UtopiaIoctl cmd 0x202
```

要点：

1. `GOP_GWIN_GetFreeWinID` 按 `MDrv_GOP_Get` 返回的 GOP 分支，GOP0..GOP5 使用不同的
   起始窗口编号；窗口编号在 `bss+0x436fd0` 的表里，是运行时初始化的，不是固定
   的 0/1/2 常量。
2. 因此 Android 的 `MI_OSD_WindowCreate` 调 `CreateWin_Assign_32FB` 时，**不要求
   window0**；它拿当前 GOP 的第一个空闲 window。多个启动层 (bootlogo/其他) 先占
   用 window 时，UI 层的 window id 会随之变化。
3. Linux 的 `mstar-gflip` 把 `GOP_WINDOW` 固定为 0，直接按该 bank 写 window 寄存器；
   这绕过了“当前 GOP / free window id”的软件状态。对单实例、单一 UI 层来说，若
   分配表确实从 0 开始则可能等价；但它不是 Android 的完整动作，不能据此认为
   Android 的 UI layer 一定就在 window0。
4. 若要严格对齐 Android 的 layer 初始化，需要在 Linux 侧固定住分配结果或模拟
   per-GOP 起始 id + 占用扫描，而不是仅复制 window0 寄存器。

板子仍不可达；以上是 utpa2k 0x357ea0 / 0x36d040 的静态结果。


## 113. mboot 源码与 UTPA2k `Ioctl_GOP_Init`：GOP 初始化其实有两层（2026-12-23 13:4x）

> **判据边界（按用户 2026-12-23 明确要求）：最终结论以“在板二进制”行为为准，
> 包括在板 Android（built-in vmlinux、mik.ko、utpa2k.ko、xcker.ko）和在板
> `mboot.bin`。通用源码树里的 rastack mboot 源码只作行为模式参考；其版本/匹配硬件
> 可能不同，不能据此定最终行为。Android 二进制证据见 §109、§114 等；mboot 的行为
> 以在板 `mboot.bin` 的反汇编/字符串和实测为准。**

本轮找到 mboot 侧 GOP 驱动源码：

```text
~/coding/rastack/web/mboot/MstarCore/src/drivers/gop/MsDrvGop.c
```

`mboot.bin` 中仍有 `MsDrvGOP_Init`、`MsDrvGOP_Show`、`GOP_SET_MUX`、
`bootlogo_gopidx`、`destroy_logo` 这些字符串，可用源码核对流程（具体 BSP/
编译宏可能与 M7642 二进制略有出入，寄存器细节以二进制为准）。

### 113.1 mboot 的 Init 与 Show 是两个阶段

`MsDrvGOP_Init()`（源码）：

```text
注册 XC/OSD 回调（_sc_is_interlace / _sc_get_h_cap_start / _Sys_PQ_ReduceBW_ForOSD）
填充 GOP_InitInfo（panel W/H/HStart；RB/Regdma 为 0；bEnableVsyncIntFlip=FALSE）
if (bDelayLogo) g_logoGopIdx = getenv("bootlogo_gopidx") ?: 0
MApi_GOP_GWIN_SetForceWrite(TRUE)
MApi_GOP_InitByGOP(&pGopInit, g_logoGopIdx)      # 只初始化一个 GOP
MApi_GOP_GWIN_SwitchGOP(g_logoGopIdx)
if (bDelayLogo) MApi_GOP_MIUSel(g_logoGopIdx, g_logoMiuIdx)
if (getenv("GOP_SET_MUX")) MApi_GOP_GWIN_SetMux(&stMuxCfg, sizeof(GOP_MuxConfig))
MApi_GOP_GWIN_OutputColor(GOPOUT_RGB)
MApi_GOP_GWIN_SetForceWrite(FALSE)
```

`MsDrvGOP_Show()`（源码）：

```text
SetForceWrite(TRUE)
SwitchGOP(g_logoGopIdx)
MsDrvGOP_SetStretch() -> GWIN_Set_HSCALE / Set_VSCALE / Set_STRETCHWIN
GWIN_SetGOPDst(g_logoGopIdx, E_GOP_DST_OP0)
fbId  = GWIN_GetFreeFBID()
winId = GWIN_GetFreeWinID()
GWIN_CreateFBbyStaticAddr(fbId, ..., E_MS_FMT_YUV422, dst_info->u32Addr)
GWIN_MapFB2Win(fbId, winId)
GWIN_SetBlending(winId, FALSE, 0xFF)
SetForceWrite(FALSE)
GWIN_Enable(winId, TRUE)
```

`do_destroy_logo` 则按 `winId/fbId` 执行 disable、DestroyWin、DestroyFB。

这解释了此前实测的几件事：

- `delaylogo=true` 时才会读取 `bootlogo_gopidx`；否则 `g_logoGopIdx` 保持默认
  0。这正是正常 p8 用 GOP2、recovery 用 GOP0 的分叉点。
- bootloader 的 logo 是 **dynamic free window id / free fb id** 创建后再 Enable
  的，不是固定写 window0；这与 §112 的 `MI_OSD` 分配器一致。
- mboot 不调用 `MHal_GRAPHIC_InitGopPart`，而是走 `MApi_GOP_InitByGOP`。

### 113.2 Android 会话里的 `MApi_GOP_InitByGOP` 实际展开到 `Ioctl_GOP_Init`

M7642 的 utpa2k 中 `Ioctl_GOP_Init`（0x35a238，size 0xb98）是 API 级 init，
调用顺序（按地址，错误分支省略）为：

```text
MDrv_GOP_SetIOMapBase
MDrv_GOP_GWIN_ForceWrite_Update
MDrv_GOP_GetGwinNum / MDrv_GOP_Get_MIU_Sel
_GOP_SelGwinId2
MDrv_GOP_PerClientInit
MDrv_GOP_GWIN_SetForceWrite / SetBnkForceWrite
MDrv_GOP_SetIOMapBase
MDrv_GOP_SetVOPNBL(0)
MDrv_GOP_GWIN_SetPaletteOpt / 2GSetPaletteOpt
MDrv_GOP_Init          # 内部: HAL_GOP_Init + HAL_GOP_SetDram_Addr×2
                       #       + 17×HAL_GOP_Write16Reg + GWIN_UpdateReg
MDrv_GOP_GWIN_SetStretchWin
MDrv_GOP_SetIPSel2SC(3)
MDrv_GOP_GWIN_EnableTransClr
MDrv_GOP_SetGOPEnable2SC(...,1)
MDrv_GOP_GWIN_EnableProgressive
MDrv_GOP_GWIN_SetAlphaInverse
MDrv_GOP_GWIN_SetDstPlane
MDrv_GOP_SetGOPClk
for each window:
    MDrv_GOP_GWIN_IsGWINEnabled / SetBlending / ForceWrite_Update
    MDrv_GOP_GWIN_EnableGwin
    MDrv_GOP_GWIN_ForceWrite_Update
MDrv_GOP_InitMux
```

结论：

1. Linux `mstar-gflip` 的 `mstar_gflip_init()` 只实现了 `_HAL_GOP_Init` 级别的
   一部分；它没有覆盖 `Ioctl_GOP_Init` 里的 `PerClientInit`、`SetVOPNBL`、
   `SetIPSel2SC`、`SetGOPEnable2SC`、`SetGOPClk`、按窗 EnableGwin、`InitMux`
   等 API 级动作。
2. 特别地，Android/bootloader 的 GOP 初始化并不是“写 window + 几个 CTRL0 位”
   就完成的；至少还有 SC 输入选择/使能、GOP clock、mux 初始化、每窗扩展配置。
   这和 §61/§63 中尝试的 GOP→SC 寄存器不同层级：§61 的 `HAL_GOP_SetGOPEnable2SC`
   只能解释其中一个动作，而且实测那组 `0x1F2680xx` 读回 0，说明它的寄存器
   映射/执行条件仍需重新核对。
3. 下一步在 Linux 侧做“可移植的最小 GOP init”时，应以 `Ioctl_GOP_Init` 的调用
   清单为模板，而不是仅照 `_HAL_GOP_Init` 或 `MHal_GRAPHIC_InitGopPart` 抄几项。

板子仍不可达；本节同时使用 mboot 参考源码与 utpa2k 二进制，已分别标明来源。


## 114. Android 真实的多 GOP 初始化：`MI_OSD_Init` 遍历所有非 bootlogo GOP（2026-12-23 13:5x）

**判据来源：在板 Android 的 `mik.ko` / `utpa2k.ko` 二进制 + 运行时快照。**
mboot 源码只作为行为模式参考，不作为本节的最终判据。

### 114.1 `MI_OSD_Init` 的硬件 init helper 会遍历 GOP

`mik.ko` 的 `MI_OSD_Init` → 0x181330 → `mi_osd_InitHW`（0x1812a8）→
首次进入 0x180338 的无名 init helper。该 helper 先：

```text
MI_DISP_IMPL_XC_GetBootLogoFlag() -> [x21+72]   # bootlogo 标志
MApi_GOP_GWIN_GetMaxGOPNum()       -> [x22+8]   # GOP 总数
mi_hwcaps_GetOsdCaps()             -> OSD caps 结构（byte7 后面参与判断）
```

然后在 0x1807a4 进入循环（伪代码）：

```text
max_gop = *(u8 *)(x22+8)
w25     = osd_caps.byte7
for (i = 0; i < max_gop; i++) {
    if (i == w25 && bootlogo_flag == 1)
        continue;
    if (i == 0xff)
        continue;
    ret = MApi_GOP_InitByGOP(&gop_init_info, i);
    if (ret != 1) { ... error path ... }
    MApi_GOP_GWIN_EnableMultiAlpha(i, 1);
    MApi_GOP_MIUSel(i, miu);
    if (some_flag == 1)
        MApi_GOP_GWIN_SetGOPDst(i, 9);
}
```

`MDrv_GOP_GetMaxGOPNum`（utpa2k 0x3751b0）直接返回 3，因此这个循环的
索引实际是 0、1、2。`w25` 来自 `mi_hwcaps_GetOsdCaps()` 输出结构的 byte7
（capability 表每项 13 B，表项 0..25 中该 byte 多为 3，少数为 0 或 2）；
当 bootlogo 标志为 1 且 `i == w25` 时跳过该实例。也就是说，它可能跳过某些
配置下的 bootlogo GOP，也可能因为 `w25==3`（超出 0..2）而把 0/1/2 全部
初始化。具体跳过哪一个取决于运行时选中的 OSD capability 项，但“循环初始化
其余 all GOP”这一点在代码上确定。

即 Android 启动时不是初始化一个 GOP，而是**遍历 GOP 0..2，跳过
bootlogo 正在使用的那一个（若命中），其余全部初始化**。这与 Linux
`mstar-gflip` 只能选一个 `gop_instance` 形成直接差别。

`mi_hwcaps_GetOsdCaps` 选中的 13 字节 capability 项在实际启动时由运行期
hwcaps 索引决定（`mik` 的 `.data+0x157b8` 初始值不能直接当最终值，
`MI_HWCAPS_Init` 会设置）；静态表 0..25 项的 byte7 多数为 3，少数为 0 或 2。
因此**不能仅靠静态表断言本板一定跳过哪一个 GOP**：若运行期选中 byte7=2 的
entries（20..25 等），则跳过 GOP2；若选中 byte7=3 的项，则 0..2 全部初始化。
但循环范围 0..2 和“除命中项外全部初始化”的代码行为确定。

### 114.2 `MApi_GOP_InitByGOP` 的 UTPA2k 展开会写 OSD enable 的 5 位

`mik.ko` 在 0x1807f8 直接调用 `MApi_GOP_InitByGOP`（另外
`_MI_OSD_DisableBootLogo` 中 0x180d7c / 0x180f38 / 0x180f60 / 0x180fbc 也有调用）。
UTPA2k 中：

```text
MApi_GOP_InitByGOP (0x36b380)
  -> UtopiaIoctl
  -> Ioctl_GOP_Init (0x35a238)
  -> MDrv_GOP_SetGOPEnable2SC
  -> HAL_GOP_SetGOPEnable2SC (0x387918)
```

`HAL_GOP_SetGOPEnable2SC` 的实际行为（0x387918..0x387c14）：

- 读 `HAL_GOP_Read16Reg(..., 0x1ffc, ...)`；该值按 5 个 3-bit field 检查
  一个 mux 属于哪个 GOP（字段 0..4，每个 `& 7`）。
- 对匹配的 mux，写 `HAL_GOP_Write16Reg(..., 0x2f0c, ...)`：
  - mux 0 -> bit15
  - mux 1 -> bit14
  - mux 2 -> bit13
  - mux 3 -> bit12
  - mux 4 -> bit11
  - enable=1 置位，enable=0 清位。
- 该 `0x2f0c` 经 `HAL_GOP_Write16Reg` 的 `0x2f00` 分支（正常配置标志走
  `base + 0x26018`）落到物理寄存器 **`0x1F260018`**（也就是前面运行时看到
  Android 0xF800 的 OSD enable 寄存器）。
- 另外它还会根据 `HAL_GOP_GetGOPDst` / `0x1ffa` 写一组 `0x402f4x` 关联寄存器
  （§61 那组）；这部分与 `0x1F260018` 的 5 位 OSD enable 是两件事。

因此 **`0x1F260018` 的 5 个 OSD mux 位不是 `MHal_GRAPHIC_InitGopPart` 单独
产生的，而是 Android UTPA2k 的 GOP init 路径按 GOP_MUX 每初始化一个 GOP 就
置上它对应的 mux 位**。`MHal_GRAPHIC_InitGopPart`（built-in image）只对 mux
0..2 做了一部分，不能解释全部 5 位。

### 114.3 与 Android 运行时快照的闭合

Android normal 运行时实测：

```text
0x1F2405F8 (GOP_MUX)   = 0x81
0x1F260018 (OSD enable) = 0xF800
```

`GOP_MUX=0x81` 的五字段为：

```text
mux0 -> GOP1
mux1 -> GOP0
mux2 -> GOP2
mux3 -> GOP0
mux4 -> GOP0
```

按 `HAL_GOP_SetGOPEnable2SC` 的映射：

- 初始化 GOP0 -> mux1/3/4 -> bit14/12/11 = 0x5800
- 初始化 GOP1 -> mux0 -> bit15 = 0x8000
- 初始化 GOP2 -> mux2 -> bit13 = 0x2000
- 三者合起来正好 = **0xF800**

`MI_OSD_Init` 的循环（跳过 bootlogo GOP，其余全部初始化）加上 bootloader 已经
初始化的 bootlogo GOP，正好得到这个三实例状态。Linux 只初始化一个 GOP，因此
拿不到 Android 的 0xF800 状态，也拿不到 GOP0/GOP1 的真实窗口/连接初始化。

### 114.4 移植结论（基于 Android 二进制）

1. 要贴近 Android 正常态，Linux 必须实现**所有非 bootlogo GOP 的初始化循环**，
   而不只是补所选 GOP 的 window 寄存器；
2. 每个 GOP 的初始化必须走到 `MApi_GOP_InitByGOP` 的实际语义链
   （UTPA2k `Ioctl_GOP_Init` → `MDrv_GOP_Init` + `SetGOPEnable2SC` + `SetIPSel2SC`
   + `SetGOPClk` + `InitMux` 等），因为 `0x1F260018` 的 mux 位就是其中
   `HAL_GOP_SetGOPEnable2SC` 根据 GOP_MUX 生成的；
3. `mstar-gflip` 只有一个 `gop_instance` 与固定 window0 的模型，与 Android 的
   “多 GOP + per-GOP window 分配 + OSD enable 位”模型不一致；这是比单窗口
   几何/格式更上游的缺口；
4. `MI_OSD_Init` 的 0x900/0x902 配置（§110）和 `OsdDefine` 0x901 的 capture 路径
   都不是这条多 GOP 初始化链本身；应以在板 `mik.ko`/`utpa2k.ko` 的上述调用
   为准。

板子仍不可达；本节引用的指令/地址全部来自在板 Android 二进制。


## 115. 在板 mboot.bin 核对：`MsDrvGOP_Init/Show` 的二进制形态（2026-12-23 14:0x）

按 2026-12-23 的判据要求（在板 mboot.bin 也是最终依据），用
`tools/host/mboot-an.py` 重新核对了在板 `tools/tv/fw/mboot/mboot.bin` 中
`MsDrvGOP_Init` / `MsDrvGOP_Show` 的代码形态。结论是：**通用源码的流程可以
作模式参考，但本板二进制的函数签名/参数来源与源码不同，不能照抄。**

### 115.1 在板 `MsDrvGOP_Init`（0x2744f350）

在板函数起始 0x2744f350：

- 入口即 `mov r6, r0`，**GOP index 由参数 r0 传入**；
- 通过 `g_IPanel` 的方法取 width/height/HStart，写入栈上
  `GOP_InitInfo`（sp+0x38 附近）；
- 调用 0x274fb974：`r0 = GOP_InitInfo 指针`、`r1 = r6`（此前已定位为
  `MApi_GOP_InitByGOP`）；
- 调用 0x274fa4d8：`r0 = r6`（此前已定位为 `MApi_GOP_GWIN_SwitchGOP`）；
- 引用 `"GOP_SET_MUX"`（0x2744f4d0），随后解析 0..9/冒号字符串并调用
  `SetMux` 路径；
- 函数在 0x2744f678 返回。

关键差异：

- 通用源码在 `MsDrvGOP_Init` 内部 `if (bDelayLogo) getenv("bootlogo_gopidx")`；
- 在板 `mboot.bin` 的这个函数**没有** `bootlogo_gopidx` 字符串引用；该字符串
  在板二进制中只在 0x274028c4、0x27426220 两处被引用（在 `MsDrvGOP_Init`
  之外的其它代码）。所以本板的 GOP index 是在更上层选定后作为参数传入的。
- 这说明“正常 env=2、recovery=0”的选择逻辑必须从在板二进制的上游调用链/
  env 解析处确认，不能用通用源码在 `MsDrvGOP_Init` 内的 if 直接断言。

### 115.2 在板 `MsDrvGOP_Show`（约 0x2744f6d0 起）

在板函数在 0x2744f6e0 附近的代码：

- `r6 = r0`（GOP index），`r4 = r1`（buffer/info 指针），即本板是
  `Show(gopIdx, dst_info, ...)` 形态，与通用源码的
  `Show(dst_info, bHorStretch, bVerStretch, x, y)` 签名不同；
- 入口调用 0x274f9c48(1)（对应 SetForceWrite(TRUE)）、再以 r6 调
  0x274fa4d8（SwitchGOP）；
- 后续按源码模式调用 SetStretch、SetGOPDst、GetFreeFBID/GetFreeWinID、
  CreateFBbyStaticAddr、MapFB2Win、SetBlending(...,FALSE,0xFF)、
  SetForceWrite(FALSE)、EnableWindow；
- 内部使用 32-bit packed 的 GFX_BufferInfo 字段（r4+0x00..0x13）取值，说明
  该板 **buffer info 结构布局也与通用源码/头文件版本需单独核对**。

### 115.3 结论边界

- 在板 mboot.bin 已经能确认：`MsDrvGOP_Init` 调的是 `MApi_GOP_InitByGOP`
  （而非 `MHal_GRAPHIC_InitGopPart`），并且 GOP index 由上层传入；
- `MsDrvGOP_Show` 的实际参数顺序/结构布局与通用源码不同，不能按源码直接
  拼寄存器或 C 结构；
- 本板 mboot 选择 `bootlogo_gopidx`/recovery 的逻辑仍需在 0x274028c4、
  0x27426220 两处字符串引用附近继续静态追（或待板子恢复后动态读 env）；
- 所有最终结论以在板 mboot.bin 的上述地址和实际调用行为为准；通用源码仅作
  流程参照。


## 116. 在板 UTPA2k 的 `MDrv_GOP_Init` / `HAL_GOP_Init` 远多于 GPL 版 `_HAL_GOP_Init`（2026-12-23 14:1x）

按“在板二进制为准”，对在板 UTPA2k 的 GOP 初始化底层再次做了调用点盘点：

```text
MDrv_GOP_Init (0x37e758, size 0x348)
  -> _GetBnkOfstByGop
  -> HAL_GOP_Init (0x385c08, size 0x304)
  -> HAL_GOP_SetDram_Addr × 2
  -> HAL_GOP_Write16Reg × 17
  -> GOP_GWIN_UpdateReg
  -> _GOP_Get/Release_XCSemaphore

HAL_GOP_Init 自身
  -> HAL_GOP_Write16Reg × 21 个调用点
```

即一次 `MDrv_GOP_Init` 在静态上包含最多 38 个 `HAL_GOP_Write16Reg`
调用点（部分可能受分支控制）。这比 GPL `mhal_graphic.c` 的 `_HAL_GOP_Init`
（约 8 次写）多出一个数量级；先前 Linux `mstar-gflip_init()` 正是按 GPL
版本重写的，不能认为它等价于在板 M7642 的 `MDrv_GOP_Init`。

从 `HAL_GOP_Init` 的调用参数还能看到若干固定寄存器 ID（非单实例 bank 计算）：

```text
0xb86, 0xb8a, 0xb82, 0xbac, 0x1f52, 0xb88, 0xbfe, 0x3d2f1a ...
```

以及一组带 `_GetBnkOfstByGop` 银行偏移的 per-GOP 寄存器（`+0xf00`、`+0xf32`、
`+0xf38`、`+0xf78`、`+0xf80` 等）和 2 次 `HAL_GOP_SetDram_Addr`。这些固定
ID 在 Linux 驱动里目前没有对应写入；至少需要完成 ID→RIU 地址、mask/value
的逐条映射，才能判断哪些是真正的硬件必需项，哪些只是重复/保留写。

### 116.1 对移植的影响

1. 仅按 GPL `_HAL_GOP_Init` 写的 `mstar_gflip_init()` 不足以匹配在板
   UTPA2k 的实际 GOP init；缺少的不仅是 `MHal_GRAPHIC_InitGopPart` 的四个
   bit，还包括在板 `HAL_GOP_Init` 的 per-GOP/固定寄存器写和
   `MDrv_GOP_Init` 的 DRAM 地址/额外 17 次写。
2. 因为 `HAL_GOP_Init` 中固定 ID 的地址变换可能还受全局配置标志影响（同一
   `HAL_GOP_Write16Reg` 在 `0x1f00/0x2f00/...` 分支会落到不同 bank），
   静态映射必须用 `HAL_GOP_Write16Reg` 的实际分支表，不可按源码行号猜。
3. 下一步优先级：把 `HAL_GOP_Init` 的 21 个调用点 + `MDrv_GOP_Init` 的
   17 个额外调用点的 `(reg, mask, value)` 展开成 RIU 地址表；这会给出 Linux
   侧“等价于在板 M7642 的 GOP init”的最小寄存器序列，而不是当前基于旧 GPL
   源码的近似实现。

板子仍不可达；以上均为在板 utpa2k.ko 的反汇编统计。


## 117. 在板 `HAL_GOP_Init` 的 21 个写：寄存器 ID → 物理地址（2026-12-23 14:2x）

对上节在板 UTPA2k `HAL_GOP_Init` 的 21 个 `HAL_GOP_Write16Reg` 调用点做
了逐条展开。前提：

- `_GetBnkOfstByGop` 返回值：GOP0 = 0, GOP1 = 0x30000, GOP2 = 0x60000
  （0x384e9c）；
- `HAL_GOP_Write16Reg` 的 base 为 0x1F200000（RIU base）；对 `0x1fxx` 参数，地址为
  `0x1F240400 + 0x600*gop + 2*(reg&0xff)`（GOP0/1/2 的 global bank）；
  对 `0xbxx` 参数，走直接半字索引分支 `0x1F200000 + 2*reg`；
- 两个高 16 位参数（0x22fbe、0x3d2f1a）按 `0x2f00` 分支和该全局配置字节
  为 1 计算（在 `.data+0xdb000+15` 读到 1）。

| # | 调用点 | 传入寄存器参数 | 物理地址 | value | mask |
|---:|---|---|---|---|---|
| 1 | 385c68 | bank+0x1f00 | 0x1F240400 / 0x1F240A00 / 0x1F241000 | 0 | 0x0200 |
| 2 | 385c84 | bank+0x1f32 | 同上 +0x64 | 0xffffc000 | 0xffffc000 |
| 3 | 385ca0 | bank+0x1f38 | 同上 +0x70 | 0x4000 | 0x4000 |
| 4 | 385cbc | bank+0x1f38 | 同上 +0x70 | 0x1000 | 0x3000 |
| 5 | 385cd8 | bank+0x1f80 | 同上 +0x100 | 0 | 0x0001 |
| 6 | 385cf4 | 0x0b86 | 0x1F20170C | 0 | 0x0101 |
| 7 | 385d08 | 0x0b8a | 0x1F201714 | 0 | 0x00ff |
| 8 | 385d1c | 0x0b82 | 0x1F201704 | 0 | 0x0001 |
| 9 | 385d4c | bank+0x1f78 | 同上 +0xF0 | 0x0400 | 0x0400 |
| 10 | 385d64 | 0x22fbe | 0x1F26057C | 0x0009 | 0x001f |
| 11 | 385dfc | 0x0bac | 0x1F201758 | 0 | 0x1000 |
| 12 | 385e10 | 0x0bac | 0x1F201758 | 0 | 0xc000 |
| 13 | 385e28 | 0x1f52 | 0x1F2404A4 | 0x8000 | 0x8000 |
| 14 | 385e48 | bank+0x1f78 | 同上 +0xF0 | 0x1000 | 0x1000 |
| 15 | 385e5c | 0x0b88 | 0x1F201710 | 0x000c | 0xffff |
| 16 | 385e70 | 0x0bfe | 0x1F2017FC | 0 | 0x0004 |
| 17 | 385e88 | 0x3d2f1a | 0x1F267A34 | 0x1500 | 0x3f00 |
| 18 | 385e9c | 0x0b86 | 0x1F20170C | 0 | 0x0101 |
| 19 | 385eb0 | 0x0b8a | 0x1F201714 | 0 | 0x00ff |
| 20 | 385ecc | 0x0b80 | 0x1F201700 | 0 | 0x0001 |
| 21 | 385ee4 | 0x0b80 | 0x1F201700 | 0 | 0x0100 |

说明：

- 表中 1/2/3/4/5/9/14 是 per-GOP global bank 的写，GOP0/1/2 各有自己的
  实例；其余为固定全局寄存器。
- 固定寄存器 `0xBxx` 组可用 M7642 HAL 参考头文件的 ChipTop 时钟名解释
  （`ref/m7642-hal/gflip/mhal_gflip_reg.h`；本机实际地址与该头文件一致）：
  - `0xB80` = `GOP_GOPCLK`（GOP0/GOP1；bit0/bit8 为 clock disable，
    bits[4:2]/[12:10] 为 clock source）；
  - `0xB82` = `GOP_GOP2CLK`（GOP2/GOPD；bit0 disable）；
  - `0xB86` = `GOP_SRAMCLK`；
  - `0xB88` = `GOP_SCLCLK`；
  - `0xB8A` = `GOP_LB_SRAMCLK`；
  - `0xBAC`/`0xBFE` 在该头文件中没有同名常量，暂按寄存器 ID 保留。
- 因此 `HAL_GOP_Init` 自身也包含时钟控制：#8（0xB82/mask1/value0）清 GOP2
  disable bit；#20/#21（0xB80/mask1 + mask0x100/value0）清 GOP0/GOP1 的
  disable bit；#6/#7/#18/#19 写 SRAM/SCL/LB_SRAM 时钟相关位。Linux
  `mstar-gflip_init()` 没有这些写。
- `HAL_GOP_Init` 自身已包含 per-GOP 的 `0x1F2404xx/4Axx/50xx` 组写，和
  §95/§116 中 `MDrv_GOP_Init` 另外的 17 个写是两层；Linux 现有的
  `mstar_gflip_init()`（按旧 GPL 源码）只覆盖其中少数。
- 对 `0x22fbe`/`0x3d2f1a` 的物理映射依赖 `HAL_GOP_Write16Reg` 的全局配置
  字节；这里按在板 .data 的 byte15=1 分支计算。若运行时该配置被改写，
  地址公式需要重算。
- 这些固定地址对应的功能名称（clock、MIU、top、OSD 等）尚未从寄存器表/
  函数语义确认，下一步应把 `HAL_GOP_Init` + `MDrv_GOP_Init` 的 17 个额外写
  合并成最终寄存器序列并与 Linux `mstar-gflip_init()` 逐项对比。

板子仍不可达；以上来自在板 utpa2k.ko 的反汇编及 HAL_GOP_Write16Reg 的分支。


## 118. 在板 `MDrv_GOP_Init` 的 17 个额外写（2026-12-23 14:3x）

§116 统计的“17 个 `HAL_GOP_Write16Reg`”是在 `MDrv_GOP_Init`（0x37e758）
自身、除 `HAL_GOP_Init` 之外的额外写。逐条展开如下（`bank` 为
`_GetBnkOfstByGop` 返回值：GOP0=0、GOP1=0x30000、GOP2=0x60000）：

| # | 调用点 | 寄存器参数 | value | mask | 说明 |
|---:|---|---|---|---|---|
| 1 | 37e804 | bank+0x1f00 | 1 | 1 | 置 CTRL0 bit0（reset） |
| 2 | 37e820 | bank+0x1f00 | 0 | 7 | 清 CTRL0 bits[2:0] |
| 3 | 37e83c | bank+0x1f02 | 0x4100 | 0xff00 | CTRL1 / mask 0xff00 |
| 4 | 37e858 | bank+0x1f6a | 0x1000 | 0xffff | 全字写 |
| 5 | 37e874 | bank+0x1f6c | 0x1000 | 0xffff | 全字写 |
| 6 | 37e890 | bank+0x1f66 | 0 | 0xffff | 全字清 |
| 7 | 37e8ac | bank+0x1f00 | 0x4000 | 0x4000 | CTRL0 bit14 |
| 8 | 37e8c8 | bank+0x1f04 | 0x18 | 0xffff | RATE 等 |
| 9 | 37e8e4 | bank+0x1f00 | 0 | 0x400 | CTRL0 bit10 |
| 10 | 37e900 | bank+0x1f32 | 0x1f00 | 0x1f00 | BW 高位 |
| 11 | 37e91c | bank+0x1f32 | 0xd0 | 0x00ff | BW 低位 |
| 12 | 37e938 | bank+0x1f38 | 0x8000 | 0x8000 | bit15 |
| 13 | 37e964 | bank+0x1f76 | 0 | 3 | 条件分支 |
| 14 | 37e980 | bank+0x21f60 | 0 | 1 | 条件分支；高 16 位参数 |
| 15 | 37e9ec | 0x11f1c（随后 +0x40） | 0 | 0xffff | 动态循环，仅 GOP0 执行两次 |
| 16 | 37ea74 | bank+0x1fa0 | 0x80 | 0x80 | 条件分支 |
| 17 | 37ea94 | bank+0x1f00 | 4 | 4 | 条件分支 |

另有两处 `HAL_GOP_SetDram_Addr` 调用点（37e9d4、37ea04），位于
37e9c0..37ea10 的循环中；`w23` 先 0 后 1，因此当 `w21==0`（GOP0）时循环
执行两轮，每轮调用两次（region 参数 w4=1/3），实际最多 4 次 DRAM 地址设置。
静态“2 次”是调用点数，不是运行时次数。

### 118.1 与旧 GPL 实现的对照

- 第 1–12 项与 GPL `_HAL_GOP_Init` 的 CTRL0/CTRL1/RATE/BW/SRAM 操作大体对应，
  但多出：
  - `bank+0x1f66/1f6a/1f6c` 三个 full-word 写（0x1000/0x1000/0）；
  - `bank+0x1f38` bit15；
  - `bank+0x1f76`/`0x21f60`/`0x1fa0` 等条件写；
  - GOP0 专用的 `0x11f1c`/`0x11f5c` 清零循环；
  - 两处 `HAL_GOP_SetDram_Addr` 的 2×2 次调用。
- 上述 per-GOP 寄存器在 RIU 的物理地址为：
  `0x1F240400 + 0x600*gop`（GOP0/1/2 分别为 `0x1F240400/0x1F240A00/0x1F241000`），
  再加 `2*low(寄存器参数)`；`0x11f1c` 等固定参数另按高 16 位展开（GOP0 侧
  约为 `0x1F240638`/`0x1F2406B8` 一带，仍需按 `HAL_GOP_Write16Reg` 分支确认）。
- 结论：`MDrv_GOP_Init` 不是旧 GPL `_HAL_GOP_Init` 的等价改写，而是包含
  GOP0 特化窗口/Dram 初始化。Linux `mstar-gflip_init()` 现状只覆盖了其中
  一部分，不能把 GPL 版本当作在板 M7642 的最终实现。

板子仍不可达；以上为在板 utpa2k.ko 的静态结果。


## 119. `Ioctl_GOP_Init` 的其余连接/时钟子步骤（2026-12-23 14:4x）

### 119.1 `HAL_GOP_InitMux` 会把 GOP_MUX 置为 identity 0x4688

`Ioctl_GOP_Init` 的条件分支（0x35a3f8..0x35a404）可跳到 0x35ac80 调
`MDrv_GOP_InitMux` → `HAL_GOP_InitMux`（0x3864c8）。后者只有一条写：

```text
HAL_GOP_Write16Reg(reg=0x1ffc, value=0x4688, mask=0xffff)
```

`0x1ffc` 经 HAL_GOP_Write16Reg 的 0x1f00 分支落到 **0x1F2405F8**（GOP_MUX）。
0x4688 的 5 个 3-bit 字段是：

```text
mux0->GOP0, mux1->GOP1, mux2->GOP2, mux3->GOP3, mux4->GOP4
```

即 identity 映射。因此任何一次走到该分支的 `MApi_GOP_InitByGOP` 都可能把
全局 GOP_MUX 重置成 0x4688；Android 运行态最终的 **0x81** 必然是之后由
`MI_OSD` 的 SetGopMux 路径重新写回的（§95 的 helper 0x174e80 使用 0x900
配置）。移植时顺序必须是：**GOP init（可能先留下 0x4688）→ 设置 GOP_MUX 0x81
→ 再完成相应 OSD enable/窗口状态**，不能只依赖 bootloader 留下的 0x42/0x81。

### 119.2 `HAL_GOP_SetIPSel2SC` 写 0x1F260014

`Ioctl_GOP_Init` 还调用 `MDrv_GOP_SetIPSel2SC`，参数 `w1=3`（0x35aabc）。
底层 `HAL_GOP_SetIPSel2SC`（0x387c30）：

- 先读寄存器参数 `0x1fee`；按 HAL 公式
  `0x1F200000 + 2*((0xee+0x120200)&0xfffff)` = **0x1F2405DC**；
- 按 GOP index（0..6 分支）与读回值的 &0x7，写寄存器参数 `0x2f0a`；
  `0x2f0a` 落到 **0x1F260014**；
- 有 4 个 `HAL_GOP_Write16Reg` 调用点（按分支/掩码）。

`0x1F260014` 是紧邻 OSD enable `0x1F260018` 的连接/选择寄存器；Android 运行态
读数为 `0x0808`（前面已记录 Android/Linux 都是 0x0808）。它属于 GOP→SC 的
输入选择层，与 0x1F260018 的 5 个 mux 使能位不是同一寄存器。

### 119.3 GOP 时钟控制

`MDrv_GOP_SetGOPClk`（0x3767ec）→ `HAL_GOP_SetGOPClk`（0x3870e8），HAL 使用
寄存器参数 `0xb80`（物理 `0x1F201700`）和 `0xb82`（`0x1F201704`），并按
`gop=0/1/2` 分支读写（12 个 `HAL_GOP_Write16Reg` 调用点、2 个
`HAL_GOP_Read16Reg`）。这是实际 GOP clock gate 路径，Linux `mstar-gflip`
目前没有调用/复刻它。

### 119.4 对移植的结构化顺序

综合 §113-§119，Android `MApi_GOP_InitByGOP(gop)` 的完整语义至少为：

```text
MDrv_GOP_SetIOMapBase / PerClientInit
MDrv_GOP_Init (HAL_GOP_Init + DRAM addr + 17 个额外写 + UpdateReg)
MDrv_GOP_SetStretchWin / SetGOPDst / EnableTransClr
MDrv_GOP_SetIPSel2SC(3)
MDrv_GOP_SetGOPClk(gop)
MDrv_GOP_SetGOPEnable2SC(gop,1)       # 写 0x1F260018 的 OSD mux 位
逐窗口 EnableGwin/Blending
MDrv_GOP_InitMux（条件路径）           # 可能把 GOP_MUX 重置为 0x4688
```

因此 Linux 侧的正确顺序不是“只补一个缺失寄存器”，而是：

1. 对 GOP 执行实际在板 `Ioctl_GOP_Init` 语义的序列；
2. 之后按 OsdConfig 写回最终 GOP_MUX（本机 Android=0x81）；
3. 再配置/使能实际 OSD window，并保留 boot logo GOP 交互；
4. `0x1F260014`（IPSel2SC）和 `0x1F260018`（OSD enable）是两个独立的 SC
   连接寄存器，不能互相替代。

板子仍不可达；本节依据在板 utpa2k.ko 的地址和运行时已有快照。


## 120. `Ioctl_GOP_Init` 其余子步骤的实际寄存器落点（2026-12-23 14:5x）

补齐 §113/§119 的剩余三块：

### 120.1 `MDrv_GOP_PerClientInit`

`MDrv_GOP_PerClientInit`（0x37eab8）顺序调用：

```text
MDrv_GOP_GFLIP_Init(gop, ...)
  -> _MDrv_GFLIPIO_Init
  -> MHal_GOP_GFLIP_IntEnable    # 打开 GOP 中断
MDrv_GOP_SetRegDMA(gop, ...)
  -> HAL_GOP_Write16Reg × 4
GOP_GWIN_UpdateReg
```

`MDrv_GOP_SetRegDMA`（0x3759e0）自身写 4 个 `HAL_GOP_Write16Reg`，寄存器参数
分别为 `bank+0x1f0c`（两处，mask 0x1ff / 0xfffffe00）、`bank+0x1f0e`
（full word）和条件分支的 `bank+0x1f3e`（mask 0x30）；这是 GOP 的 RegDMA
起始地址/长度/使能配置。若 `GOP_InitInfo` 的 Regdma 地址为 0，走的是清
`bank+0x1f3e` bits[5:4] 的零分支；具体以调用方传入的字段为准。

### 120.2 `MDrv_GOP_SetVOPNBL(0)`

`Ioctl_GOP_Init` 在 0x35a940 调用 `MDrv_GOP_SetVOPNBL`，传入 `w1=0`。
`MDrv_GOP_SetVOPNBL`（0x37aca8）的两条写：

```text
HAL_GOP_Write16Reg(reg=0x10_2f46, value=0x0, mask=0x20)
HAL_GOP_Write16Reg(reg=0x0f_2f56, value=0x40, mask=0x40)
```

按 `HAL_GOP_Write16Reg` 的 0x2f00 分支、全局配置字节为 1：

```text
0x10_2f46 -> 0x1F200000 + 2*((0x46 + 0x130000 + 0x1000) & 0xfffff) = 0x1F26208C
0x0f_2f56 -> 0x1F200000 + 2*((0x56 + 0x130000 + 0x0f00) & 0xfffff) = 0x1F261EAC
```

即它清 `0x1F26208C` bit5、置 `0x1F261EAC` bit6。后续若需要复现 GOP init，
这两条也应计入。

### 120.3 目前的 `Ioctl_GOP_Init` 结构（在板二进制）

```text
SetIOMapBase
GWIN_ForceWrite_Update / GetGwinNum / Get_MIU_Sel / SelGwinId2
PerClientInit：
  GFLIP_Init（GOP 中断使能）
  SetRegDMA（bank+0x1f0c/1f0e/1f3e）
  GWIN_UpdateReg
SetForceWrite / SetBnkForceWrite
SetIOMapBase
SetVOPNBL(0)              -> 0x1F26208C bit5=0, 0x1F261EAC bit6=1
Palette opts
MDrv_GOP_Init             -> HAL_GOP_Init(21 writes)
                             + 2× SetDram_Addr
                             + 17 extra writes (bank+0x1fxx 等)
                             + GWIN_UpdateReg
SetStretchWin             -> 0x1F2404C0/C4/C8/CC/D0/D4/D8 等
SetIPSel2SC(3)            -> 0x1F260014
EnableTransClr
SetGOPEnable2SC(gop,1)    -> 0x1F260018 的 mux 位
EnableProgressive / SetAlphaInverse / SetDstPlane / SetGOPClk
逐窗口 IsEnabled / SetBlending / EnableGwin
InitMux(条件)             -> GOP_MUX 可能被写 0x4688
```

因此，在板 `MApi_GOP_InitByGOP` 的寄存器级语义已经可以拆成：
**GOP 实例硬件初始化（HAL_GOP_Init + MDrv 额外写）→ 中断/DMA 资源初始化 →
SC 输入/OSD mux 连接 → 窗口属性/使能 → 必要时恢复 GOP_MUX**。下一步移植
不能只看 window 寄存器，而要按此顺序实现最小子集。

板子仍不可达；以上来自在板 utpa2k.ko 的静态反汇编。


## 121. 在板 Android 的显示模块加载/启动顺序（`init.fusion.rc.orig`）

平台上的原始 init 脚本备份可读：

```text
m7642-build/tmp/init.fusion.rc.orig
md5 = 8e6eaea0a31e2509227591dbcaa60880   # 与事故记录中的原文件 md5 一致
```

其中与显示相关的部分：

```text
on early-init:
    insmod kdrv_platform.ko
    insmod kdrv_xc.ko
    insmod kdrv_alg.ko
    ...
    insmod utpa2k.ko
    insmod mdrv_ldm.ko
    insmod iniparser.ko
    ...
    insmod xcker.ko
    ...
    insmod mik.ko
    insmod mali_kbase.ko

on pre-bspko:
    start vendor.hwcomposer-2-3
    start surfaceflinger
    start bootvideo
    ...

on early-boot:
    insmod mstar_fbdev_mi.ko
    insmod dtv_driver.ko
    insmod devnode.ko
    ...
```

可确定的事实：

- `utpa2k.ko`、`xcker.ko`、`mik.ko` 在 **early-init** 阶段加载；
- `mstar_fbdev_mi.ko`、`dtv_driver.ko` 在 **early-boot** 阶段加载；
- `mstar_fbdev_mi` 的 probe 路径通过 `mstar_FB_InitContext` 调用 `MI_OSD_Init`
  （mik），而不是在 `mik.ko` 加载时就做 OSd 初始化；
- 因此 Android 正常态的完整显示初始化顺序至少包括：

```text
bootloader 初始化一个 logo GOP（正常 GOP2）
  -> Android built-in fbdev mstar_fb_probe 初始化 GOP0/fb0
  -> early-init: utpa2k/xcker/mik 等模块加载
  -> early-boot: mstar_fbdev_mi probe -> MI_OSD_Init
       -> mi_osd_InitHW -> MApi_GOP_InitByGOP 遍历非 bootlogo GOP
  -> 后续 MI_OSD_LayerCreate/WindowCreate + HWC/SF 层配置
```

注意：`pre-bspko` 事件在 rc 文件中位于 `early-boot` 之前/之后的具体触发时序依赖
其它 init 脚本；本文件只证明“HWC/SF start 写在 pre-bspko，fbdev/dtv 模块
insmod 写在 early-boot”。不要把 `start surfaceflinger` 误读成“此时 OSD 已
初始化完成”；HWC 在模块加载前启动时必须在用户态等待/重试。

这个在板 init 文件是 Android 用户态初始化顺序的直接依据，且独立于通用 mboot
源码；后续静态定位 Android 显示首次可见状态的时机时，应以这几段
`insmod`/`start` 的触发点为准，而不是只按模块加载到内核的先后猜测。

板子仍不可达。


## 122. RIU base 校正与 0x1F26216C 的两层写入者（2026-12-23 15:0x）

本轮复核 `HAL_GOP_Write16Reg` 的地址计算时发现，前几节把 RIU base 误记成了
`0x1F000000`，且部分算式漏了 `& 0xfffff`。在板 HAL 的实际规则是：

```text
RIU base = 0x1F200000
0x2f00 分支：off = (low + 0x130000 + ((w1&0xff0000)>>8)) & 0xfffff
0x1f00 分支：off = (low + 0x120000 + 0x200 + ((w1&0xff0000)>>8)) & 0xfffff
地址 = base + off*2
```

因此：

- §117 中 `0xbxx` 固定寄存器组应落在 `0x1F2017xx`，不是 `0x1F0017xx`；
- `0x22fbe` → `0x1F26057C`（不是 `0x1F06457C`）；
- `0x3d2f1a` → `0x1F267A34`（不是 `0x1F067A34`）；
- per-GOP global bank（`0x1F240400/0x1F240A00/0x1F241000`）、`0x2f0a`
  （`0x1F260014`）、`0x2f0c`（`0x1F260018`）、`0x1fee`（`0x1F2405DC`）
  等结论不变。上述已同步到 §117/§119/§120。

### 122.1 VOP path 只占 bits[1:0]

按校正后的公式：

```text
MHal_GOP_VOP_Path_Sel(reg 0x102fb6, mask=3, value 0..3)
  -> 0x1F26216C bits[1:0]
```

所以在板运行时：

```text
Android: 0x1F26216C = 0x00C2   (bits[1:0]=2)
Linux:   0x1F26216C = 0x0002   (bits[1:0]=2)
```

两者的 VOP path 低两位其实相同，都是 2。`MHal_GOP_VOP_Path_Sel` 不能解释
0xC2−0x02 的 bits[6:7]。

### 122.2 bits[6:7] 的候选写者：Mode1 enable 与 PowerState restore

同一寄存器 `0x102fb6` → 0x1F26216C 还被 `HAL_GOP_SetGOPEnable2Mode1`
（0x386c70）写入，掩码包括：

```text
mask 0x0030  (bits[4:5])
mask 0x00c0  (bits[6:7])   <-- 0xC2 与 0x02 的差异
mask 0x0300  (bits[8:9])
mask 0x3000  (bits[12:13])
mask 0xc000  (bits[14:15])
```

它的调用链是：

```text
Ioctl_GOP_SetProperty (属性跳表 index 0x0A -> 0x35ba18)
  -> MDrv_GOP_SetGOPEnable2Mode1 (0x3769d0)
  -> HAL_GOP_SetGOPEnable2Mode1 (0x386c70)
  -> 0x1F26216C bits[...]
```

该 HAL 函数按 GOP_MUX 的 5 个 3-bit field 逐个比较传入的 GOP index
（字段顺序 0..4），命中第一个字段后写对应的 2-bit Mode1 enable 组：

| GOP_MUX field | 对应掩码 | enable 置位 | disable 清零 |
|---|---|---|---|
| field0 (bits0..2) | 0x0030 (bits4..5) | bit4 | bit4 |
| field1 (bits3..5) | 0x00C0 (bits6..7) | bit6 | bit6 |
| field2 (bits6..8) | 0x0300 (bits8..9) | bit8 | bit8 |
| field3 (bits9..11) | 0x3000 (bits12..13) | bit12 | bit12 |
| field4 (bits12..14) | 0xC000 (bits14..15) | bit14 | bit14 |

它只改“第一个值等于当前 GOP index 的 field”，不会把该 GOP 的所有 mux field
都置位。对实测 GOP_MUX=0x81（field 值依次为 1,0,2,0,0）：

- GOP0 的第一个命中是 field1 -> 写 mask 0xC0（bit6）；
- GOP1 的第一个命中是 field0 -> 写 mask 0x30（bit4）；
- GOP2 的第一个命中是 field2 -> 写 mask 0x300（bit8）；
- GOP3/GOP4 无命中。

因此 Android 的 `0xC2` 中 0xC0 这一组，按 GOP_MUX=0x81 解释，是
**GOP0 的 mux1 对应 Mode1 enable 位**，不是“GOP1 的 enable”。这是
`HAL_GOP_SetGOPEnable2Mode1` 的字段匹配语义，而不是 3-bit GOP_MUX 的直接值。

但这不是唯一候选：`HAL_GOP_PowerState`（0x3889c0）在 power/Str 模式切换时会把
保存表中的完整 16-bit 值写回 `0x102fb6`（mask=0xffff，值来自调用上下文
[x20+2408]，见 0x388b04..0x388b18）。它的上游是：

```text
mi_osd_EnterStrMode (mik 0x181bf0)
  -> MApi_GOP_SetPowerState(1/2)
  -> MDrv_GOP_GWIN_PowerState (0x37dbc8)
  -> HAL_GOP_PowerState (0x3889c0)
  -> 0x1F26216C full-word restore
```

`mik.ko` 的 `mi_osd_EnterStrMode` 确实 import/调用 `MApi_GOP_SetPowerState`，
因此 Android 的 0xC2 也可能是电源状态 save/restore 留下的整字值，而不是
property 0x0A 的 Mode1 写。仅凭静态链不能断言本板走的是哪一个候选。

但 `HAL_GOP_PowerState` 的方向已可从代码确认：

- `w1==1`（0x388b78 分支）把寄存器读入 `[x20+0x940..]`，是 **save/dump**；
- `w1==2`（0x3889ec 分支）把 `[x20+0x940..]` 写回寄存器，是 **restore**。

因此在 `0x1F26216C` 的 bits[6:7] 上，PowerState restore **只能搬运一个已经存在
的值，不能凭空产生 0xC0**。如果 Android 的 0xC2 在任何 STR save 之前就已存在，
其最初来源只能是 `HAL_GOP_SetGOPEnable2Mode1`（property 0x0A）或 bootloader；
如果先发生过一次 save，则 restore 可以把该旧值保留下来。这个区分决定了
“0xC0 差异”是初始化时写的还是 STR 生命周期中保留的，仍需运行时确认。

因此对 0x1F26216C 需要区分两层：

| 位 | 静写者 | 语义 |
|---|---|---|
| bits[1:0] | `MHal_GOP_VOP_Path_Sel`（prop 0x25/w4=4，type 9 链） | VOP path 选择 |
| bits[4:5] / [6:7] / [8:9] / [12:13] / [14:15] | `HAL_GOP_SetGOPEnable2Mode1`（prop 0x0A 分支） | Mode1 enable 类状态 |

`MApi_GOP_SetConfigEx` 的 type 映射中未见 property 0x0A（已知 type 2→0xE、
3→0xF、8→0x24、9→0x25、0x200→0x21、0x201→0x22），因此 property 0x0A 的
调用者仍未定位；但 bits[6:7] 的差异**不可能**由 VOP path 分支单独产生。
在运行时，它也可能来自 bootloader 正常/恢复路径遗留，而不能仅凭静态链断定
是 Android 用户态写入。

### 122.3 结论修正

- 之前“`0x1F26216C` 由 VOP path 写入”只对 bits[1:0] 成立；
- Android 0x00C2 与 Linux 0x0002 的差异主体是 bits[6:7]，候选写者是
  `HAL_GOP_SetGOPEnable2Mode1`/property 0x0A 或 bootloader 留下的值；
  `HAL_GOP_PowerState` 的 mode2 只能 restore 这个旧值（mode1 才 save），
  不能单独制造该差异；肯定不是 `MHal_GOP_VOP_Path_Sel` 的 bits[1:0]；
- “把 0xC2 整体写到 Linux 仍画面不变”只排除了这整组位的组合效果，
  不能单独否定 VOP path 或 Mode1 enable 在移植中的必要性；
- 后续若要把完整 GOP enable 状态补齐，应同时考虑这两层，而不是只写
  `MHal_GOP_VOP_Path_Sel`。

运行数据来自 `analysis/p262lo.txt`（Android 0x00C2）和
`analysis/page262-old.txt`（Linux/recovery 0x0002）。板子仍不可达。


## 123. 0x1F26216C bits[6:7]：已查二进制中的 Mode1 调用者（2026-12-23 15:1x）

为缩小 `0x1F26216C` 0xC0 的来源，检查了现有在板二进制/库中
`HAL_GOP_SetGOPEnable2Mode1`（property 0x0A）的上游：

### 123.1 Android built-in 内核

`MHal_GRAPHIC_InitGopPart`（built-in `0xffffff80088f4614`）的调用点只有：

```text
0xffffff80088f4654 -> 0xffffff80088f2f6c
0xffffff80088f4778 -> MHal_GOP_SetOSDBEnable (sets 0x1F260018 bits)
0xffffff80088f476c -> printk
0xffffff80088f47b4 -> __stack_chk_fail
```

没有 `HAL_GOP_SetGOPEnable2Mode1`，没有被调用者。built-in 内核符号表中也没有
`MHal_GOP_SetGOPEnable2Mode1`/`MHal_GOP_VOP_Path_Sel`（只有
`MHal_GOP_SetOSDBEnable`/`SetPipeDelay`/`SetOcEnable`/`GetMux`）。所以
0xC0 不是 built-in `InitGopPart` 直接写的。

### 123.2 Android 用户态库

`libutopia.so` 导出了：

```text
MApi_GOP_InitByGOP
MApi_GOP_SetConfig / MApi_GOP_SetConfigEx
MDrv_GOP_SetGOPEnable2Mode1
HAL_GOP_SetGOPEnable2Mode1
MDrv_GOP_SetGOPEnable2SC / HAL_GOP_SetGOPEnable2SC
MDrv_GOP_VOP_Path_Sel / MHal_GOP_VOP_Path_Sel
Drv_GOP_Init_Context
```

但：

- 没有导出 `MApi_GOP_SetGOPEnable2Mode1`；
- 在 `libutopia.so` 的全量反汇编中搜索对 `MDrv_GOP_SetGOPEnable2Mode1`
  的直接 `bl`，没有命中；
- 现有 `libmmdisp.so`、`mstar.hardware.hwcomposer.composer@2.3.so`、
  `mstar.hardware.imgdisp@1.0-impl.so`、`mstar.hardware.mmdisp@1.0-impl.so`
  的导入表中也没有 `GOPEnable2Mode1`；
- `MApi_GOP_SetConfigEx` 的类型映射不含 property 0x0A（已确认的映射为
  type2→0xE、3→0xF、8→0x24、9→0x25、0x200→0x21、0x201→0x22）。

因此目前检查过的 Android 内核/用户态库中，没有一条静态调用链会在启动时走
`Ioctl_GOP_SetProperty` property 0x0A。不能排除：

- 未取得的厂商库/守护进程直接发 raw GOPIoctl cmd4；
- property 0x0A 通过函数指针/动态分发调用；
- 该 0xC0 位不是 Android 写的，而是 bootloader 正常路径留下的。

### 123.3 在板 mboot

在板 `mboot.bin` 的字符串/符号表中存在：

```text
MDrv_GOP_SetGOPEnable2Mode1
HAL_GOP_SetGOPEnable2Mode1
```

（字符串地址见 mboot 分析：0x27650814 / 0x27650328；静态未找到直接字符串
引用，因而不能仅凭字符串证明调用）。bootloader 的 GOP API library 中很可能
包含该 Mode1 实现；这与“0xC0 可能是 bootloader 正常路径留下”的候选一致。

结论：目前 **built-in 内核与已取得用户态库中未发现启动期写 property 0x0A
的直接路径**，0xC0 的来源更可能是 bootloader 或未取得的组件/raw ioctl。
需要板子恢复后 ftrace `Ioctl_GOP_SetProperty`/`HAL_GOP_SetGOPEnable2Mode1`
来定论。


## 124. GOP 实例能力与 Android 运行态 window 占用（2026-12-23 15:2x）

从在板 `utpa2k.ko` 的 `MDrv_GOP_GetGwinNum` → `HAL_GOP_GetMaxGwinNumByGOP`
（0x384f80）确认每个 GOP 的 window 数：

```text
gop index 0/1 -> 2 个 GWin
gop index 2   -> 1 个 GWin
gop index >2  -> printk + panic
```

同时 `MDrv_GOP_GetMaxGOPNum` 返回 3，故在板有效实例是 GOP0/1/2。
参考 M7642 HAL 头文件的命名：

```text
GOP0 = GFLIP_GOP_IDX_2G   (2 GWin)
GOP1 = GFLIP_GOP_IDX_2GX  (2 GWin)
GOP2 = GFLIP_GOP_IDX_1G   (1 GWin)
```

与 `MAX_GOP_SUPPORT=3`、`MAX_GOP0_GWIN=2`、`MAX_GOP1_GWIN=2`、
`MAX_GOP2_GWIN=1` 一致。

### 124.1 Android 正常运行态的 window 状态

解析在板 `analysis/android-gop-dump.txt`（GOP0/1/2 三个实例）的 window bank：

窗口步长为 0x80 字节（0x20 个 16-bit 寄存器），正确基址与寄存器解读如下：

| 实例/window | 物理基址 | `W_CTRL0` | EN(bit0) | RBLK_L/H |
|---|---:|---:|---:|---:|
| GOP0 win0 | `0x1F240600` | `0x4051` | 1 | 0x4000 / 0x3024 |
| GOP0 win1 | `0x1F240680` | `0x0060` | 0 | 0 / 0 |
| GOP1 win0 | `0x1F240C00` | `0x0060` | 0 | 0 / 0 |
| GOP1 win1 | `0x1F240C80` | `0x0060` | 0 | 0 / 0 |
| GOP2 win0 | `0x1F241200` | `0x0060` | 0 | 0 / 0 |

（GOP2 只有 1 个 GWin；更后面的 window 地址不参与。）

GOP0 win0 完整寄存器快照（原始值）：

```text
W_CTRL0      0x4051   # enable=1, fmt=5, blending=1
W_RBLK_L/H   0x4000 / 0x3024  -> 地址 0x30244000
W_HEND       0x0780   # 1920
W_VEND       0x0438   # 1080
W_PITCH      0x0780   # 1920
W_ALPHA      0x80FF
W_SIZE_L/H   0x9000 / 0x007E  -> 0x7E9000 = 1920*1080*4
```

Linux `mstar_gflip_show` 对 32bpp 写 format5，`mstar_gflip_show` 的
`pitch*height*bpp` 也得到 0x7E9000，和这个快照一致；不同的是当前驱动在
`mstar_gflip_blending_off()` 把 window `W_CTRL0` bit14 清 0，而 Android
最终态为 1，且 `W_ALPHA=0x80FF`。驱动只写 W_ALPHA 低字节 0xFF，高字节 0x80
依赖 bootloader 遗留。若以后要严格贴 Android 最终态，这可能是一处显式差异；
但早先测试“打开 blending + alpha=0x80”并没有修复下半屏，因此它不是已证实的
下半屏根因。

即在该 Android 快照中，**唯一有效的显示 window 是 GOP0 win0**；GOP0 的第
2 个 window 和 GOP1/GOP2 的 window 处于 disabled。可是前面已经确认
`0x1F260018` 的 OSD enable 五位都是 1（0xF800）、GOP1/GOP2 也做过
`MApi_GOP_InitByGOP`。这说明：

- multi-GOP init 不等于多窗口/多画面；只是把三个 GOP 实例都初始化并置上
  各自的 OSD enable 位；
- Android 可见 UI 的像素内容仍来自 **GOP0 win0**；
- GOP0/1 各有两个 window，GOP2 只有 1 个；Linux 目前固定 window0 只在
  “每实例只用第一窗口”时够用，但 GOP0/1 的第二个 window 是 Android 可能的
  overlay/PIP 资源；
- Linux `mstar-gflip` 默认 `gop_instance=2` 使用的是 **GOP2（1 GWin）**，
  而 Android 主 UI 使用 **GOP0（2 GWin）**。`2G/2GX/1G` 的编号与
  `MAX_GOP0_GWIN=2`、`MAX_GOP1_GWIN=2`、`MAX_GOP2_GWIN=1` 对齐，目前应
  把它理解为 **GWin/功能级别**，没有静态证据表明它代表带宽上限；因此不能
  直接断言 GOP2 会导致 4K60 下半屏欠载。
- 但“默认实例选错”仍是一个比“没有初始化 GOP1”更具体的候选：Android 主 UI
  的可见窗口在 GOP0 win0，而 Linux 当前把帧写到 GOP2 win0。需要用板子验证
  GOP0（2 GWin）路径是否比 GOP2（1 GWin）路径更接近 Android 状态。

另：`0x1F240640=0x9000` 和 `0x1F240644=0x007E` 其实是 GOP0 win0 的
`W_SIZE_L/W_SIZE_H`（0x7E9000 = 1920×1080×4 字节），不是 GOP0 window1
的 `CTRL0`。GOP0 window1 的正确基址是 `0x1F240680`，`W_CTRL0=0x0060`
（disabled）。之前按 0x40 字节窗口步长读取 `0x1F240640` 的表项已校正为
0x80 字节步长。


## 125. OsdDefine.ini 的非 `[MI]` 段与 fbdev 配置链（2026-12-23 15:3x）

之前只关注了 OsdDefine.ini 的 `[MI]` 段（0x901，供 capture 使用）。在板
tvconfig 备份中，该文件还有 `[MBOOTLOGO]` 和 `[FBDEV0]` 段：

```ini
[MBOOTLOGO]
BOOTLOGO_GOPINDEX = 2

[FBDEV0]
FB_LAYER_ID = 1
FB_WINDOW_WIDTH = 1280
FB_WINDOW_HEIGHT = 720
FB_WINDOW_FORMAT = 8
FB_MMAP_ID = 364
FB_DFB_RESERVED = 1
```

`mstar_fbdev_mi.ko` 中存在对应字符串和解析路径：

- 字符串 `MBOOTLOGO`、`BOOTLOGO_GOPINDEX`、`FB_LAYER_ID`、`FB_DFB_RESERVED`、
  `FB_MMAP_ID`、`FB_WINDOW_FORMAT/WIDTH/HEIGHT`；
- 代码在 0x920 附近按 section 名比较：
  - 如果 section == `MBOOTLOGO`，则 `get_key_value("BOOTLOGO_GOPINDEX")`
    -> `kstrtoint` -> 写入 `.data+0` 全局；
  - 如果 section 以 `FBDEV` 开头（0x978 的 `strncmp(..., "FBDEV", 5)`），则读取
    `FB_LAYER_ID`、`FB_DFB_RESERVED` 等并写入模块内 fbdev controller 表；
- 后续代码（0x2688 等）把某个 per-display/GOP 值与该全局 `.data+0` 比较，
  用于 bootlogo GOP 识别/处理，说明 `BOOTLOGO_GOPINDEX` 确实被 fbdev 模块
  消费，而不只是 bootloader 用；
- `FB_MMAP_ID=364=0x16C` 与 `MI_OSD_Init` 中
  `MI_SYS_GetMmapLayout(0x16C)` 的编号一致，表明 GOP_InitInfo 的
  RBAdr/RBLen 与这个 FBDEV mmap 配置相关；
- `FB_LAYER_ID=1` 表示 fb0 使用 OSD layer 1；`FB_WINDOW_WIDTH/HEIGHT=1280x720`、
  `FB_WINDOW_FORMAT=8` 是 fbdev 初始窗口配置（后续 HWC 可能改变窗口大小）。

### 125.1 对之前结论的修正

- `[MI]` 段（0x901 的 UI_HD/UI_SD/...）确实只被 `MI_CAP_Open` capture 路径读，
  这点不变；
- 但 **整个 OsdDefine.ini 并非只用于 capture**：`[MBOOTLOGO]`/`[FBDEV0]` 段
  被 `mstar_fbdev_mi.ko` 直接读取，是主显示初始化配置的一部分；
- 因此移植时需要对上 `BOOTLOGO_GOPINDEX`（本机 2）、`FB_LAYER_ID`（1）、
  `FB_MMAP_ID`（0x16C）以及 FB 的初始尺寸/格式，而不是只处理 MI_OSD 的
  0x900/0x902。

板子仍不可达；本节依据在板 tvconfig 备份和 mstar_fbdev_mi.ko 反汇编。


## 126. `MI_OSD_Init` 构造的 GOP_InitInfo 与 0x16C mmap layout（2026-12-23 15:4x）

`mi_osd_InitHW` 的 init helper 在调用 `MApi_GOP_InitByGOP` 前，先在栈上构造
GOP_InitInfo（mik 0x180680..0x1807f8）：

```text
u16PanelWidth      <- IPanel.Width()
u16PanelHeight     <- IPanel.Height()
u16PanelHStr       <- IPanel.HStart()
bEnableVsyncIntFlip = 1
RBAdr              <- layout[0x16c].field8 + layout[0x16c].field16
RBLen              <- layout[0x16c].field24
```

对应栈偏移为：

```text
GOP_InitInfo @ x29+0x90:
  +0x00 u16 width
  +0x02 u16 height
  +0x04 u16 HStr
  +0x06 u8  bEnableVsyncIntFlip (=1)
  +0x07 u64 RB address        <- store x at +7（packed）
  +0x0f u32 RB length         <- store at +15（packed）
```

这说明在板二进制消费的 `GOP_InitInfo` 是 **packed 布局**（RBAdr 在 +7、
RBLen 在 +15），不能直接套用自然对齐的旧头文件结构。

### 126.1 layout 0x16C 的来源

`MI_OSD_Init` 调用 `MI_SYS_GetMmapLayout(0x16C, &buf)`。`MI_SYS_GetMmapLayout`
（mik 0x1ff7b0）输出一个约 72 字节的结构：

```text
buf+0x00 u32
buf+0x04 u32
buf+0x08 u64
buf+0x10 u64
buf+0x18 u32
buf+0x1c u32
buf+0x20 u32
buf+0x24 u32
buf+0x28 char[32]
```

`MI_OSD_Init` 只用其中：

- `buf+0x08` 与 `buf+0x10` 相加得到 GOP_InitInfo.RBAdr；
- `buf+0x18` 得到 GOP_InitInfo.RBLen。

`0x16C = 364` 恰好等于 tvconfig `OsdDefine.ini [FBDEV0] FB_MMAP_ID = 364`。
已知 `mstar_fbdev_mi` 会解析并保存 FB_MMAP_ID，MI_OSD_Init 也在调用
`MI_SYS_GetMmapLayout` 时硬编码同一 0x16C；两者指向同一 mmap region id
的可能性很高。但 FB_MMAP_ID 在 fbdev 侧具体如何进入 mmap/布局调用，仍需
继续在 `mstar_fbdev_mi` 和用户态 mmap 路径确认。

### 126.2 对移植的意义

- 直接按 GOP 寄存器写最小初始化时，GOP_InitInfo 至少需要：
  panel width/height/HStr、bEnableVsyncIntFlip、RBAdr/RBLen；
- 如果 Linux 侧使用自己的 framebuffer 地址，RBAdr/RBLen 应替换为对应
  物理地址与长度，而不是照搬 Android 的 0x16C 分区地址；
- 如果仅做静态图层/手动窗口，mboot 源码的 RBAdr=0/RBLen=0 是可行参考，但
  其能否被在板 GOP API 接受需动态验证；
- packed struct 的偏移是二进制事实，不能按旧头文件自然对齐布局去构造 ioctl
  数据结构。


## 127. `MI_OSD_LayerCreate` 的 GOP 选择由调用方 config[0] 给出（2026-12-23 15:5x）

继续追“FB_LAYER_ID 如何变成 GOP/window”时，确认了 `MI_OSD_LayerCreate`
（mik 0x17f320）选择 GOP 的入口：

```text
x21 = layer config 指针（第一参数）
0x17f3f8: w22 = *(u32 *)x21        # config[0]
0x17f3fc: if (w22 > 4) error
0x17f424..: table = [0x...]; check table[w22*0x68].byte0 == w22
0x17f498: w26 = (u8)w22
0x17fab4: MApi_GOP_GWIN_SwitchGOP(w26)
其后 SetGOPDst / SetHSCALE / SetVSCALE / Set_STRETCHWIN / OutputColor 等
都用 w26 作为 GOP index。
```

`MApi_GOP_GWIN_SwitchGOP` 的语义也确认了：wrapper 发 GOPIoctl cmd `0xC03`，
handler 到 `Ioctl_GOP_Select`（0x360b68）；其中 w1=0 的路径把 w2 与 GOP 数比较，
再调用 `MDrv_GOP_Sel(..., w2)`（0x360c8c..0x360ca0）。所以传入的 w26 就是
GOP index，而不是普通 layer 序号。

所以：

- `MI_OSD_LayerCreate` 不会从 OsdConfig 的 zorder/GOP_MUX 表反推该 layer 的
  GOP；**GOP index 是调用方在 layer config 的第一个 u32 里直接传入的**；
- OsdConfig 的 `[1,0,2]` 表用于全局 GOP_MUX（mux→GOP），是另一件事；
- 这也解释了为什么 MI_OSD 层里同时存在“GOP index 参数”和“全局
  GOP_MUX 表”：前者决定创建窗口在哪个 GOP，后者决定各 GOP 输出到哪个 mux。

### 127.1 mstar_fbdev_mi 侧的 FB_LAYER_ID

`mstar_fbdev_mi.ko` 的 `[FBDEV0]` 解析路径：

- `_fb_ParseOsdcINI` 的解析逻辑把 `FB_LAYER_ID=1` 写到 fbdev controller
  表项的 `+4`；
- 同一表项还写 `FB_WINDOW_WIDTH/HEIGHT` 到 `+20/+24` 与 `+28/+32`；
- 在真正创建 layer 的 helper（mstar_fbdev_mi 0x2348）里：
  - 用当前 timing 覆盖对象 `+28/+32`（窗口宽高）；
  - 把对象 `+4` 作为 layer config 指针传给
    `mstar_FB_LayerCreate` -> `MI_OSD_LayerCreate`；
- 同一对象的 `+4` 字段还在 0x2688/0x2764 附近与 `BOOTLOGO_GOPINDEX` 比较，
  说明该字段确实被当作 GOP index 使用。

因此，若解析表项与 `mstar_FB_LayerCreate` 的对象是同一个（字段偏移完全一致，
且 BOOTLOGO_GOPINDEX 也作用于该字段），则：

```text
[FBDEV0] FB_LAYER_ID = 1
  -> MI_OSD_LayerCreate config[0] = 1
  -> MApi_GOP_GWIN_SwitchGOP(1)
  -> fbdev layer 使用 GOP1（2 GWin 实例）
```

这并不能直接证明 Android 运行态只有 GOP0 win0 的成因，但说明：

- **`FB_LAYER_ID=1` 很可能是 vendor `mstar_fbdev_mi` 的 FBDEV0 层的 GOP index，
  即这条 MI layer 走 GOP1，而不是 GOP0**；
- Android 运行态唯一 active 的 GOP0 win0 更可能属于 built-in `mstar_fb` 或
  HWC/SF 的另一条 layer 路径（runtime 中 GOP1 window0 是 disabled）。
- 该结论仍有一个未闭合点：fbdev parser 的表项与 `[parent+0x880]` 指向的
  layer 对象之间的指针赋值链尚未直接抓到；需要用运行时 ftrace 确认
  `MApi_GOP_GWIN_SwitchGOP` 的实参。

### 127.2 对移植路线的修正

需要先把“哪个 fbdev”分清（§129）：

- **built-in `mstar_fb` / 系统 fb0 / Android 可见 GOP0**：当前 Linux
  `mstar-gflip` DT 使用 `mstar,gop-instance=<0>`，应保持对齐 GOP0；
- **vendor `mstar_fbdev_mi` 的 FBDEV0 MI layer**：很可能使用
  GOP1 + `FB_LAYER_ID=1` + `FB_MMAP_ID=0x16C`，是另一条 fbdev/MI OSD layer
  路径，不应直接当成系统 fb0；
- GOP2 是 1G/1 GWin 的 bootlogo 实例，不适合作为 Linux 主显示默认实例。


## 128. fbdev 层配置与 MI_OSD_LayerCreate 输入结构的偏移对齐（2026-12-23 16:0x）

为确认 `FB_LAYER_ID=1` 确实进入 `MI_OSD_LayerCreate` 的 GOP index 字段，对齐了
`mstar_fbdev_mi` 中同一个对象的字段偏移。

`_fb_ParseOsdcINI` 把 `[FBDEV0]` 解析到一个 0x178 字节的 fbdev controller 表项
（`.bss+8` 的数组）：

| entry 偏移 | 写入内容 |
|---:|---|
| `+0x04` | `FB_LAYER_ID` |
| `+0x14` (20) | `FB_WINDOW_WIDTH` |
| `+0x18` (24) | `FB_WINDOW_HEIGHT` |
| `+0x1c` (28) | `FB_WINDOW_WIDTH` 副本 |
| `+0x20` (32) | `FB_WINDOW_HEIGHT` 副本 |

另外 `_fb_miosd_init`（mstar_fbdev_mi 0x2348）从
`[parent+0x880]` 取得该对象指针 `x22`，调用 `mstar_FB_getCurTiming()` 后把
当前 timing 的 width/height 写到：

```text
[x22 + 28] = current timing width
[x22 + 32] = current timing height
```

然后把 `x22 + 4` 作为 layer config 传给 `mstar_FB_LayerCreate` →
`MI_OSD_LayerCreate`。

因此 `MI_OSD_LayerCreate` 看到的 config 字段对应为：

```text
config+0x00 = [x22+4]  = FB_LAYER_ID
config+0x08 = [x22+12]
config+0x0c = [x22+16]
config+0x10 = [x22+20] = OsdDefine FB_WINDOW_WIDTH
config+0x14 = [x22+24] = OsdDefine FB_WINDOW_HEIGHT
config+0x18 = [x22+28] = current timing width  (被覆盖前为 FB_WINDOW_WIDTH)
config+0x1c = [x22+32] = current timing height (被覆盖前为 FB_WINDOW_HEIGHT)
```

这解释了为什么：

- `MI_OSD_LayerCreate` 的 `config[0]`（即 `FB_LAYER_ID`）被直接用于
  `MApi_GOP_GWIN_SwitchGOP`；本板 `FB_LAYER_ID=1` 因此指向 GOP1；
- 通过 `[FBDEV0]` 设置的 1280x720 仍保留在 `config+0x10/0x14` 这一对字段中；
- 另一对 `config+0x18/0x1c` 在 layer create 前被当前 timing（`mstar_FB_getCurTiming`）
  覆盖，作为输出/目标尺寸候选；
- `_fb_miosd_init` 的日志字符串也明确是
  `_fb_miosd_init curTimingWidth=%d,curTimingHeight=%d`，与上述覆盖相符。

仍未直接找到的是：解析表项（`.bss+8` 的 0x178 数组）到
`[parent+0x880]` 指针的赋值点。这是一个重要但尚未闭合的指针链；不过
字段偏移、`FB_LAYER_ID` 写入点、`BOOTLOGO_GOPINDEX` 比较和
`MI_OSD_LayerCreate` 的 config[0] 语义四者一致，当前证据强烈支持
**vendor `mstar_fbdev_mi` 的 FBDEV0 layer create 走 GOP1**。这不等于 built-in
`mstar_fb` 的系统 fb0 走 GOP1；系统 fb0 是另一条路径（§129）。

### 128.1 对移植的补充

- 如果 Linux 要实现 vendor `mstar_fbdev_mi` 的 FBDEV0 MI layer，需要对上
  GOP1 + `FB_LAYER_ID=1` + `FB_MMAP_ID=0x16C` + FB_WINDOW/current timing 尺寸；
- 当前 Linux `mstar-gflip` 的主可见 fbdev 路径走 GOP0（DT
  `mstar,gop-instance=<0>`），对应 built-in `mstar_fb` / Android 可见 GOP0；
- 这两条路径使用不同的 GOP index，不能简单用“Android 最终画面在 GOP0”推导
  vendor FBDEV0 应使用 GOP0，也不能仅凭 FBDEV0 的 `FB_LAYER_ID=1` 把主可见
  fbdev 改到 GOP1。


## 129. 系统 fb0（built-in mstar_fb）与 vendor mstar_fbdev_mi 的 FBDEV0 需要分开（2026-12-23 16:1x）

在继续追问“fb0 走 GOP1 还是 GOP0”时发现，**Android 内有两个不同的 fbdev
路径**，之前把它们混在一起了：

1. **built-in `mstar_fb`**：Android Image 内含的 `mstar_fb_probe`，固定初始化
   GOP0 并在内核中注册 framebuffer（§109）；
2. **vendor `mstar_fbdev_mi.ko`**：解析 tvconfig 的 `[FBDEV0]`，通过
   `MI_OSD_Init` / `MI_OSD_LayerCreate` 建 MI OSD layer，并同样调用
   `register_framebuffer`。

### 129.1 两个路径的配置差异

`mstar_fbdev_mi` 的 FBDEV0 配置是：

```text
FB_LAYER_ID=1, FB_WINDOW_FORMAT=8, FB_WINDOW_WIDTH/HEIGHT=1280x720,
FB_MMAP_ID=0x16C
```

而 Android 运行态 GOP0 window0 为：

```text
W_CTRL0 = 0x4051
  bit0=1（enabled）
  bits[7:4] = 5 -> ARGB8888
  bit14=1（blending）
```

按 SDK 的 window 格式枚举，format 5 是 ARGB8888，而 FBDEV0 配的是 format 8
（RGB555）。两者不是同一个 layer 配置。GOP1 win0 和 GOP2 win0 均为
`W_CTRL0=0x0060`（disabled，format=6）。

因此更合理的解释是：

- GOP0 win0（ARGB8888，enabled）是 built-in `mstar_fb` 或 Android HWC/SF 的
  可见层；
- vendor `mstar_fbdev_mi` 的 FBDEV0/MI layer（FB_LAYER_ID=1、format 8）
  走 GOP1，但运行态 GOP1 window0 是 disabled——它是另一条 fbdev/MI layer 路径，
  很可能是次级 fb 设备（例如注册顺序在 built-in fb0 之后的 fb1），不是可见的
  Android UI。

### 129.2 对 §127/§128 的限缩

`FB_LAYER_ID=1` 作为 GOP index 的结论仍成立，但它针对的是
`mstar_fbdev_mi` 的 **FBDEV0 controller**，不能推广成“Android 系统 fb0 走
GOP1”。built-in `mstar_fb`（GOP0/fb0）与 vendor mstar_fbdev_mi（GOP1）
必须分开看。

在 Linux 侧当前 DT 也明确把 gflip 显示的实例指向 GOP0：

```dts
gflip: display@1f200000 {
        compatible = "mstar,m7642-gflip";
        mstar,gop-instance = <0>;
        mstar,gop-window = <0>;
};
```

driver source 的 `static unsigned int gop_instance = 2;` 虽与旁边“Default 0”
注释不一致，但 DT 的 `mstar,gop-instance=<0>` 在 probe 中覆盖模块参数，因此
**当前 Linux 可见显示路径实际是 GOP0**。这条路径与 built-in mstar_fb/可见
GOP0 一致，不应因 FBDEV0/FB_LAYER_ID=1 而改成 GOP1。

### 129.3 移植原则

- 若要复用 Linux 的 `mstar-gflip` 作为**主可见 fbdev**：继续对齐 GOP0
  （built-in mstar_fb/Android visible layer），DT 的 gop-instance=0 是正确方向；
- 若要实现 **vendor mstar_fbdev_mi 的 FBDEV0 MI layer**：它走 GOP1 与
  FB_MMAP_ID=0x16C，是另一条 fbdev/MI OSD layer 路径，不能与主可见 GOP0
  混为一谈；
- GOP2 是 bootloader logo/1G 实例，不能作为主显示默认实例；
- 需动态确认 built-in `mstar_fb` 的 fbN 编号与 mstar_fbdev_mi 注册的 fbN
  编号，以及二者的注册顺序。


## 130. 两个 fbdev 的注册先后与可能的 fbN（2026-12-23 16:2x）

进一步核对“系统 fb0”与“vendor FBDEV0”的注册顺序。

### 130.1 built-in 先注册

Android Image 中：

```text
mstar_fb_init (0xffffff80090deda0)
  -> __platform_driver_register
  -> platform_device_register
  -> ... mstar_fb_probe (0xffffff80090dea00)
       -> register_framebuffer
```

`mstar_fb_init` 是 built-in 代码，在内核初始化阶段执行；DTB 中也有
`gflip { compatible = "mstar-gflip"; }` 节点，Android Image 内存在同名
`mstar-gflip` 字符串。该 built-in path 在用户态 init 之前就已经完成
platform driver/device 注册；按 §109，它注册的 framebuffer 是 fb0。

### 130.2 vendor mstar_fbdev_mi 后注册

`mstar_fbdev_mi.ko` 的 `init_module`（0x840）同样调用
`__platform_driver_register` + `platform_device_register`；它在
`init.fusion.rc.orig` 的 **early-boot** 阶段才被 `insmod`。模块中另有
`register_framebuffer` 调用（由 probe/初始化路径执行）和
`framebuffer_alloc`/`unregister_framebuffer` 导入。

因此注册次序上：

1. 内核 built-in mstar_fb -> 先注册（fb 设备 minor 0，通常 /dev/fb0）；
2. early-boot 的 vendor mstar_fbdev_mi -> 后注册（下一个空闲 minor，通常
   /dev/fb1；实际编号要由运行时 /sys/class/graphics 确认）。

`[FBDEV0]` 这个 section 名是 vendor 模块自己的 controller 0 编号，不等同于
Linux `/dev/fb0` 编号。其 `FB_LAYER_ID=1` 也很可能对应 GOP1，而不是系统
fb0 的 GOP0。

### 130.3 结论

这解释了之前“FBDEV0/FB_LAYER_ID=1 但运行态可见 GOP0”的矛盾：

```text
系统可见 fb0（built-in mstar_fb）  -> GOP0，ARGB8888，enabled
vendor mstar_fbdev_mi FBDEV0       -> GOP1，format8 配置，runtime disabled
```

当前 Linux `mstar-gflip` 的 DT `mstar,gop-instance=<0>`、以及 driver 注释
“Android's visible layer is 0”对齐的是前者（built-in fb0/GOP0）；vendor
FBDEV0/GOP1 是另一条独立路径。移植主显示应保持 GOP0，除非目标明确是模拟
vendor mstar_fbdev_mi 的 MI layer。

仍需板子恢复后确认：

- `/sys/class/graphics/fb*` 的注册顺序与名称；
- vendor mstar_fbdev_mi 实际获得的 fbN；
- 两条路径在当前 Android normal 下各是否被用户态打开/使用。


## 131. built-in `mstar_fb` 源码级对照：系统 fb0 硬编码 GOP0/win0、32bpp（2026-12-23 16:3x）

在 `kernel_mstar-main` 参考树中找到 built-in fbdev 的源码：

```text
m7642/tools/tv/kernel-lab/kernel_mstar-main/drivers/mstar2/drv/graphic/
    mdrv_graphic_io.c
```

与在板 Android Image/runtime 对照的关键点：

```c
#define BPX   32
#define XRES  1920
#define YRES  1080
static struct fb_fix_screeninfo mstar_fb_fix = {
    .id = "MStar FB",
    ...
};
```

`_fb_gwin_update()` 写的是固定实例/窗口：

```c
_MDrv_GRAPHIC_MIUSel(GOP0, u8MiuSel);
WinInfo.clrType = E_DRV_GOP_COLOR_ABGR8888;
_MDrv_GOP_SetGwinInfo(GOP0, 0, WinInfo);
_MDrv_GRAPHIC_UpdateReg(GOP0);
```

`mstar_fb_probe()`：

- `framebuffer_alloc()` -> 设置 `mstar_fb_ops`；
- `_fb_buf_init()` / `_fb_gwin_init()`；
- 通过 `MDrv_GRAPHIC_IsInit(GOP0)` 判断是否跳过 initGopPart；
- 最后 `register_framebuffer()`。

`mstar_fb_init()` 的 platform device 名为 `Mstar-fb`，id=0；Android Image 中也能
找到 `"MStar FB"`、`"Mstar-fb"` 字符串，说明这条 built-in path 确实随内核
存在。同时 Android 运行态 GOP0 win0 的 `W_CTRL0=0x4051` 解码为 enabled、
format5（32bpp RGBA 类，对应源码头文件里的 ABGR8888 颜色类型）和 blending。

结合 §129/§130，可确定：

```text
系统 fb0（MStar FB，built-in mstar_fb）
  -> GOP0 window0，32bpp RGBA，硬编码 GOP0
vendor mstar_fbdev_mi [FBDEV0]
  -> MI_OSD_LayerCreate config[0]=FB_LAYER_ID=1，很可能是 GOP1
```

这进一步支持当前 Linux `gflip` DT 的 `mstar,gop-instance=<0>` 是正确的主可见
显示目标；vendor FB_LAYER_ID=1 不能作为把主 fb0 改到 GOP1 的依据。

仍需板子恢复后确认 built-in `mstar_fb` 与 vendor mstar_fbdev_mi 在
`/sys/class/graphics/fb*` 中的注册编号；源码名 `Mstar-fb` 的 platform device
只说明 built-in 控制器名，不等于一定先拿到 fb0（但按内核 init 顺序通常如此）。


## 132. built-in `mstar_fb` 主路径与当前 `mstar-gflip` 的覆盖对照（2026-12-23 16:4x）

既然系统主可见 fb0 是 built-in `mstar_fb`（GOP0），把其 vendor 源码的实际
初始化步骤与当前 Linux `mstar-gflip.c` 逐项对照。

### 132.1 `_fb_gwin_init` 的步骤

vendor `mdrv_graphic_io.c`：

```text
_MDrv_GRAPHIC_Init(GOP0)
    -> _HAL_GOP_Init(GOP0)         # 不是 Ioctl_GOP_Init 的 21+17 次写
SetHMirror(GOP0,FALSE) / SetVMirror(GOP0,FALSE)
OutputColor_EX(GOP0, DRV_GOPOUT_RGB)
SetGOPDst(GOP0, E_DRV_GOP_DST_OP0, FALSE)
EnableTransClr_EX(GOP0, GOPTRANSCLR_FMT0, FALSE)
SetBlending(GOP0, 0, FALSE, 0xFF)
```

`_MDrv_GRAPHIC_Init()` 的实现只是调用 `_HAL_GOP_Init()`（见
`mdrv_graphic.c`）。

### 132.2 当前 Linux 驱动覆盖情况

| vendor built-in 步骤 | 当前 `mstar-gflip` | 结论 |
|---|---|---|
| `_HAL_GOP_Init(GOP0)` | `mstar_gflip_init` 的 CTRL0/CTRL1/RATE/BW/OLDADDR 写 | 覆盖 |
| HMirror/VMirror false | 无显式写 CTRL0 bit12/13 | 缺失（若 bootloader 已清则为当前值；本机 GOP0 CTRL0=0x4018 的 bit12/13=0） |
| OutputColor RGB（清 CTRL0 bit10） | `mstar_gflip_init` 清 `G_CTRL0_RGB_OUT` | 覆盖 |
| SetGOPDst OP0 | `mstar_gflip_set_dst_op0` 写 SRAM_BORROW/CTRL1/CTRL0 | 覆盖 |
| EnableTransClr false | `mstar_gflip_enable` 时清 `G_CTRL0_TRANSPARENT` | 功能覆盖，时序晚于 vendor init |
| SetBlending off + alpha 0xff | `mstar_gflip_blending_off` | 覆盖 |
| 条件 `MDrv_GRAPHIC_InitGopPart(GOP0)` | 无 | 缺失；Android 在 `IsInit(0)` 为真（HS_PIPE 非零）时也会跳过 |
| `_fb_gwin_update`（GOP0 win0，ABGR8888） | `mstar_gflip_show` 以 bpp=32 写 format5 | 格式/实例一致 |
| `_fb_strewin_update`（SetStretchWin + H/VScale） | `mstar_gflip_scaler` 写 STRCH_HSZ/VSZ/HSTR/VSTR/HSTRCH/VSTRCH | 寄存器等价 |

`_fb_gwin_update` 中 GOP0 的 `WinInfo.clrType = E_DRV_GOP_COLOR_ABGR8888`；
运行态 GOP0 win0 的 `W_CTRL0=0x4051` 的 format5 与 32bpp `mstar_gflip_show`
一致。

### 132.3 结论

- 对 **built-in 主可见 GOP0/fb0** 路径，当前 Linux 驱动的主要寄存器写已经
  与 `_fb_gwin_init` 对应；不需要把 vendor `Ioctl_GOP_Init` 的 21+17 次额外
  写全部加到 GOP0 路径上才能解释 fb0 初始化；
- 仍值得补的显式项：
  1. `SetHMirror/SetVMirror` 清零 CTRL0 bit12/13；
  2. `InitGopPart(GOP0)` 的 `IsInit(0)` 条件分支（在 Linux 上读取 HS_PIPE
     或明确决定跳过）；
  3. EnableTransClr(false) 可移到 probe 初始化阶段；
- vendor `mstar_fbdev_mi`/`MI_OSD_Init` 的 **multi-GOP 初始化**、FB_LAYER_ID=1
  的 GOP1 路径仍是另一条独立路径；把它当作 GOP0 主显示的前置条件是不正确的；
- 下半屏条纹若要继续从驱动侧找，重点应回到 GOP0 window/scaler/SC 输出状态和
  面板时序，而不是“缺少 GOP1 初始化”本身。

另外：vendor `mstar_fb_pan_display` 中更新窗口的代码有
`strncmp(current->comm,"recovery",...)` 的条件，意味着 built-in fb0 的
pan_display 只在 recovery 进程名下更新；正常 Android 的持续帧更新更可能由
HWC/SF 的 GOP/OSD 路径完成。Linux 驱动不能依赖该条件，需有自己的 flip/update。


## 133. built-in `MHal_GRAPHIC_InitGopPart` 在板二进制核对与 HS_PIPE 跳过（2026-12-23 16:5x）

对上节“条件 InitGopPart”进一步核对 Android Image 中的实际
`MHal_GRAPHIC_InitGopPart`（0xffffff80088f4614..0x88f47b4）：

它做：

```text
CTRL0        |= BIT15
MULTI_ALPHA  |= BIT10 (GOP_OP_VDE_SEL)
BANK_FWR     |= BIT7  (GOP_PIXEL_BASE_EN)
按 GOP0/1/2 清对应 clock disable bit（0xB80 bit0/bit8、0xB82 bit0）
循环 mux 0..2：
    if GOP_MUX[mux] == gop: MHal_GOP_SetOSDBEnable(mux)
```

注意：

- 实际二进制只检查 `mux 0..2`（`cmp w19,#3`），不是 vendor
  `HAL_GOP_SetGOPEnable2SC` 的 5 个字段；因此 built-in `InitGopPart` 最多置
  `0x1F260018` 的 bit15..13，不能产生 Android 运行时额外看到的 bit12/11。
- 与参考 `mhal_graphic.c` 的源码不同，**在板二进制没有调用
  `MHal_GOP_SetPipeDelay`**；源码中的那一步在本机二进制不存在。
- 当前 Linux 驱动也没有调用 SetPipeDelay，与在板二进制一致。

### 133.1 在板运行态确认 InitGopPart 被跳过

Android 运行态：

```text
GOP0 HS_PIPE (0x1F24043C) = 0x011C  (非 0)
GOP0 CTRL0   (0x1F240400) = 0x4018  (bit15 = 0)
```

`MHal_GRAPHIC_IsInit(GOP0)` 读 HS_PIPE，非零则返回 TRUE；因此 built-in
`mstar_fb` 不会调用 `MHal_GRAPHIC_InitGopPart(GOP0)`，也就不会置 CTRL0
bit15。运行态 CTRL0 bit15=0 与此一致。`MULTI_ALPHA` 的 bit10 可能由
bootloader 或其它路径设置（运行态 0x1F2404F0=0x1790 的 bit10=1），不能单独
作为 InitGopPart 是否执行的判据；HS_PIPE/CTRL0 bit15 更直接。

### 133.2 对当前 Linux 驱动的含义

- 当前驱动不调用 InitGopPart，在正常 Android/Linux 启动路径上与 Android
  行为一致（HS_PIPE 非零，Android 自身也跳过）；
- 如果将来运行到 HS_PIPE=0 的干净状态，才需要实现 InitGopPart 的
  CTRL0 bit15、MULTI_ALPHA bit10、BANK_FWR bit7、GOP clock enable 和 mux 0..2
  OSD enable；
- Linux `mstar_gflip_osd_mux_enable` 只循环 `mux 0..2`，与 built-in
  InitGopPart 的行为一致；vendor 的 `HAL_GOP_SetGOPEnable2SC` 才检查 5 字段。
  因此 Android 的 `0xF800` bit12/11 来自 vendor MI_OSD path，而不是 built-in
  fb0 的 InitGopPart。
- 继续把“缺少 InitGopPart/OSD 五字段”当作 GOP0 主路径根因并不成立；GOP0
  主路径的 Android 状态是 HS_PIPE 非零、InitGopPart 跳过、OSD bit15..11 中
  高位部分由 vendor MI_OSD 补。

### 133.3 当前主路径剩余显式缺口（更新）

§132 的缺口更新为：

1. H/V mirror off 未显式清零（当前 bootloader 状态为 0）；
2. `IsInit(0)`/HS_PIPE 条件分支未实现；当前若 HS_PIPE 非零可跳过，但应显式
   复制 Android 的条件判断，避免干净状态下缺 InitGopPart；
3. EnableTransClr(false) 置前到 probe init 更贴近 vendor；
4. `mstar_gflip_osd_mux_enable` 的 `mux0..2` 与 built-in `InitGopPart` 一致，
   不是缺口；若要匹配 vendor MI_OSD 的 `0xF800`，需另行实现 5 字段版本。


## 134. per-GOP CSC 与可见 window 归属（2026-12-23 16:6x）

Android 运行态 GOP0/1/2 的 CSC 控制寄存器（bank_csc offset 0x20）值：

```text
GOP0 CSC (0x1F240880) = 0x0030
GOP1 CSC (0x1F240E80) = 0x0030
GOP2 CSC (0x1F241480) = 0x000D
```

而当前 Linux 驱动 `mstar_gflip_show` 对所有实例硬编码：

```text
C_CSC = 0x000D  (mask 0xffff)
```

即：

- 当前 Linux 驱动若用 DT `gop-instance=<0>`，会把 Android 运行态 GOP0 的
  CSC `0x0030` 改成 `0x000D`；
- `0x000D` 是之前针对 GOP2 运行时值调出的值（源码 `_fb_gwin_update` 对 RGB
  格式只要求清 bit4，旧代码以 0x0D 整体覆盖）；
- Android 运行态的 per-instance 差异（GOP0/1 0x30, GOP2 0x0D）不能由
  `mstar_gflip_show` 当前统一写入 0x000D 匹配。

同时，built-in `mstar_fb` 的 `_fb_gwin_update()` 使用的源格式是
`E_DRV_GOP_COLOR_ABGR8888`（枚举7），而 Android 运行态 GOP0 window0 的
`W_CTRL0` format 字段是5（ARGB8888）。§137 已在在板 Android Image 中确认：
`_fb_gwin_update` 在 0x88f281c 置 `w3=7`，且 `mstar_fb_pan_display` 只在
current->comm=="recovery" 时调用它。因此：

- Android 可见的 GOP0 window0 不是由 built-in `mstar_fb` 的
  `_fb_gwin_update()` 在 normal 下最近写入的；built-in fb0 只初始化 GOP0 全局寄存器，
  可见 window 的格式/参数可能由 vendor MI_OSD/HWC 设置；
- 因此：`W_CTRL0` format5 + CSC0x30 是 Android 最终可见状态，而
  built-in fb 自身路径的 `_fb_gwin_update` 会是 format7 + 清 bit4；
- Linux 主路径当前驱动写 format5 + CSC0x0D，既不是 built-in `_fb_gwin_update`
  的完整等价，也不是 Android 最终 CSC0x30。CSC bit4 是 YUV 输入标志这一点来自
  旧源码；在 2G GOP0/1 上实际 0x30 的语义（是否仍表示 YUV/颜色转换）需要动态/
  寄存器级确认，不能仅按旧源码推断。

这至少带来两个移植注意点：

1. 若主路径目标是对齐 Android **可见 GOP0 最终状态**，`C_CSC=0x000D`
   需要复核，可能需要按实例写 `0x0030` 或先清 bit4 保留其它位（如 0x20）；
2. 若要模拟 built-in `mstar_fb` 自身窗口（format7/ABGR8888），Linux 驱动
   当前 format5 也不等价。需要明确移植目标到底是“Android HWC 可见层”还是
   “built-in fb0 自身的 fbdev 层”。

该 CSC 差异尚未证明与下半屏条纹相关；它可能只影响颜色/格式，但属于静态上
确定存在、必须在移植时对齐的寄存器差异。


## 135. GOP0 目标下 Linux 驱动的 GOP2 遗留项审计（2026-12-23 16:7x）

对当前 `mstar-gflip.c` 做一次“实例相关硬编码”审计：

```text
#define GOP_INSTANCE 2              # 未被使用
static unsigned int gop_instance = 2
mstar_gflip_show:
    gop_set16(..., C_CSC, 0x000d, 0xffff)
```

源码注释也明确写的是 `Android's gop2 CSC control word is 0x0D`。
在当前 DT `mstar,gop-instance=<0>` 下，**唯一真正实例相关的硬编码寄存器值**
就是 `C_CSC=0x000D`；其余寄存器写都通过 `g->bank_*` 按实例计算。

### 135.1 GOP0 的 CSC 候选值

vendor 旧源码 `_HAL_GOP_SetGwinInfo()` 对 RGB 颜色格式只清 `CSC` bit4，其它位
保留；实际 utpa2k `MHal_GOP_GWIN_SetColorMatrix` 中也能看到以 `mask=0x10`
写颜色矩阵控制位的序列（是否就是 CSC bit4 仍需动态确认）。按这个语义，GOP0 的候选值是：

```text
Android runtime GOP0 CSC = 0x0030     # 最终/HWC 状态
只清 bit4 保留其它位      = 0x0020
当前驱动 GOP2-tuned 值    = 0x000D
```

即如果需要的是“RGB 源、清 YUV bit4”，按 vendor 语义更可能是 **0x0020**
而不是 0x000D；0x000D 是 GOP2 的基值。另一方面 Android 运行态本身是 0x0030
（bit4=1），这又指向“可见 GOP0 window 由 HWC/MI_OSD 设置、source 可能是
YUV/其它”或实际硬件 bit 语义与旧源码不同。必须动态确认，不能只凭旧源码选择。

### 135.2 其它 GOP2 遗留项

- `gop_instance = 2` 与注释“Default 0”不一致；当前靠 DT 覆盖为 GOP0。若以后
  省略 DT 属性或改回模块加载，默认会落到 GOP2（1 GWin）。
- `GOP_INSTANCE` 宏仍为 2 且未使用，容易误导。
- `mstar_gflip_show` 的 CSC 写入没有 instance 分支。
- 对 GOP0 目标还需复核 blending bit14/alpha 高字节（§124）以及来自 vendor
  MI_OSD 的 OSD bit12/11（§133）。

### 135.3 建议

在板子恢复后，GOP0 目标应至少做三种 CSC 值对比：

```text
0x000D（当前 GOP2-tuned）
0x0020（清 bit4、保留 GOP0 基值）
0x0030（Android runtime GOP0 原值）
```

同时记录窗口的几何/颜色/亮度变化，以确定 2G GOP0 的实际 CSC 语义。


### 135.4 GOP OutputColor 与窗口 CSC 是两条不同的颜色路径

在核对 CSC 时同时确认了两个容易混淆的 API：

- `MDrv_GOP_GWIN_OutputColor`（utpa2k 0x375d5c）：按 GOP 实例取 bank offset，
  通过 `HAL_GOP_Write16Reg` 写 GOP 全局控制字的 bit10（mask 0x400），按传入的
  color type 置/清。它对应 vendor 源码的 `_HAL_GOP_OutputColor_EX` /
  `_MDrv_GRAPHIC_OutputColor_EX`，是 **GOP 输出颜色空间（RGB/YUV）选择**。
- `MDrv_GOP_GWIN_SetGwinInfo` / `MHal_GOP_GWIN_SetColorMatrix`：处理 window
  的输入格式/CSC 系数；其中可以看到以 mask 0x10 写颜色控制位的序列，对应
  window CSC bit4（YUV/RGB 输入选择）。

所以：

```text
GOP CTRL0 bit10      -> GOP 输出颜色空间；Linux 驱动 mstar_gflip_init 清 bit10
window C_CSC bit4    -> window 输入颜色空间；Linux mstar_gflip_show 当前写 0x000D
```

当前 Linux 驱动对 `OutputColor RGB` 的 bit10 清除是覆盖的（对应
`_fb_gwin_init` 的 OutputColor_EX(RGB)）；未对齐的是 window 级 C_CSC 的
per-instance 值（GOP0=0x30/GOP2=0x0D），不要把两者混为一谈。这也解释了为什么
仅修改 window CSC 不会改变 GOP 输出颜色空间，反之亦然。


## 136. Android channel-order 寄存器来自 xcker 的 USER 路径（2026-12-23 17:0x）

Android 运行态：

```text
0x1F206420 = 0x89AB
0x1F206424 = 0x4567
0x1F206428 = 0x0123
0x1F20642C = 0x00DC
```

### 136.1 MHal_Output_Channel_Order 的分支

utpa2k `MHal_Output_Channel_Order`（0x327d70）：

- 若首参数 `w20==1`，走 USER 分支，直接把传入的 w2..w5 写到
  `0x1F206420/424/428/42C`（0x327fa8..0x328008）；
- 其它 MFT mode/path 写的是常量组合，例如
  `0x3210/0x7654/0xBA98/0x0000`、`0x6420/0x7531/0xBA98/0x0000`、
  `0x6240/0x7351/0xBA98/0x0000` 等；
- Android 运行态这组 `0x89AB/0x4567/0x0123/0x00DC` **不属于任何常量路径**，
  只能是 USER 分支的实参。

### 136.2 xcker 调用处

xcker `MI_DISP_IMPL_XC_EnableOverDrive`（0xE90C）在
`[panel_ctx+153] == 1` 时执行：

```text
w4 = [x19+154]
w3 = [x19+156]
w2 = [x19+158]
w1 = [x19+160]
w0 = 1
call MApi_PNL_MOD_OutputChannelOrder
```

即它为 USER 分支提供四个值。

xcker 在 0xF8D4..0xF938 从源结构 `x24` 拷贝到 `x28`（`.bss+0x5650`）：

```text
[x24+572] -> [x28+153]   (user flag)
[x24+574] -> [x28+160]   -> w1 -> 0x1F206420
[x24+576] -> [x28+158]   -> w2 -> 0x1F206424
[x24+578] -> [x28+156]   -> w3 -> 0x1F206428
[x24+580] -> [x28+154]   -> w4 -> 0x1F20642C
```

因此运行态四值对应源结构：

```text
[src+574] = 0x89AB
[src+576] = 0x4567
[src+578] = 0x0123
[src+580] = 0x00DC
[src+572] = 1
```

`MApi_PNL_MOD_OutputChannelOrder` 通过 ioctl 0x1A 发送；`_U2` 路径把四个 u16
保存到 PNL private 的 `+0x2F09..+0x2F0F`（flag 在 +0x2F08）。

### 136.3 与 Linux 的差异

- 当前 Linux `mstar-pnl.c`/`mstar-pnl-tables.h` 没有写
  `0x1F206420..0x1F20642C`，`mstar-gflip.c` 也没有；
- Linux 侧目前没有复现 xcker 的 `MI_DISP_IMPL_XC_EnableOverDrive` -> USER
  channel-order 路径；
- 实际目标 panel ini 是 `ID183_UD_VB1_8LANE_CSOT_URSA.ini`（TCON183；由
  `Customer_183.ini` 选择；`ID108/TCON66` 是同 timing 的旧路径），有
  `m_bPanelDualPort=1`、`m_ucSwap=0x72` 等参数；用户态 channel-order 四值由
  `src+574..580` 提供，但 src 结构的具体字段名/上游配置来源尚未定位；
- **重要限制**：已记录的 Linux recovery/无显示模块基线也读到完全相同的
  `0x1F206420..42C = 0x89AB/0x4567/0x0123/0x00DC`
  （`notes/static/display-linux-pnl-2026-12-23.txt`）。因此这些值在 Linux
  基线中已由 bootloader 留下，当前并不是“Linux 缺失 channel-order 写入”的
  差异，不能直接列为下半屏已确认原因；
- 只有未来某条 Linux boot/配置路径把该四值改掉，或者启动流程没有保留
  bootloader 状态时，xcker 的 USER channel-order 路径才需要由 Linux 显式
  复现。当前结论是：**机制链已闭合，但不是下半屏差异候选**。


## 137. 在板二进制确认：built-in fb 的 window 更新只在 recovery 生效（2026-12-23 17:1x）

前面的“可见 GOP0 window 由 HWC/MI_OSD 而不是 built-in fb 更新”现在有在板
Android Image 的直接证据：

### 137.1 `_fb_gwin_update` 实际使用 format7

符号：

```text
_fb_gwin_update (0xffffff80088f27a8)
_MDrv_GOP_SetGwinInfo (0xffffff80088f2b68)
```

`_fb_gwin_update` 在 0xffffff80088f281c 执行：

```text
mov w3, #0x7
...
bl _MDrv_GOP_SetGwinInfo
```

即 WinInfo.clrType = 7（E_DRV_GOP_COLOR_ABGR8888），不是运行态可见
GOP0 window0 的 format5。如果这条路径最近写过 window0，`W_CTRL0` 的 format
字段应为7，而不是 Android 运行态的5。

### 137.2 `mstar_fb_pan_display` 的 "recovery" 条件

`mstar_fb_pan_display`（0xffffff80088f2868）在更新前做了进程名比较，字符串
位于 0xffffff8008efbfb0：

```text
"recovery"
```

只有当前进程 comm 匹配 "recovery" 时才调用 `_fb_gwin_update`/启用 window。
Android 正常启动的进程是 `surfaceflinger`/`hwcomposer` 等，不匹配
"recovery"，因此 built-in mstar_fb 的 pan_display 不会在正常 Android 更新
窗口。

### 137.3 结论

```text
built-in mstar_fb probe:
    _fb_gwin_init -> 初始化 GOP0 全局寄存器
    _fb_gwin_update -> 仅在 recovery 进程名时更新 window0（format7/ABGR8888）
Android normal visible GOP0 window0:
    format5, CSC=0x30
    -> 由 vendor MI_OSD/HWC 路径设置/更新
```

所以 Android normal 的可见 window 不是 built-in fb0 的 `_fb_gwin_update`
留下的；它必然经过另一条用户态/vendor 路径覆盖。这也解释了：

- 为什么 built-in 源码/二进制使用 ABGR8888(7)，运行态却是 format5；
- 为什么 `mstar_fb_pan_display` 在 normal Android 不工作；
- 为什么 Linux 若只复刻 built-in fb0 的 `_HAL_GOP_Init`/`_fb_gwin_init` 并不能
  自动得到 Android normal 的 window 属性（CSC/format/blending 等）。

移植上必须二选一：

1. 对齐 built-in fb0 自身路径：window 用 format7/ABGR8888，并实现 recovery
   式更新；或
2. 对齐 Android normal 可见 UI：逆向/复刻 MI_OSD/HWC 的 window 设置
   （format5、CSC0x30 等）。

当前 Linux `mstar-gflip` 写 format5（接近选项2）但 CSC 写 0x000D（GOP2 值），
实际上混合了两条路径，是后续需要明确的地方。


### 137.4 在板 `mstar_fb_probe` 调用图：probe 不调用 `_fb_gwin_update`

对在板 `mstar_fb_probe`（0xffffff80090dea00..0x90deda0）的调用目标逐一映射：

```text
0x88f29a8 _MDrv_GRAPHIC_Init
0x88f29d4 _MDrv_GRAPHIC_SetHMirror
0x88f2a08 _MDrv_GRAPHIC_SetVMirror
0x88f2a3c _MDrv_GRAPHIC_OutputColor_EX
0x88f2aa4 _MDrv_GRAPHIC_SetGOPDst
0x88f2ae0 _MDrv_GRAPHIC_EnableTransClr_EX
0x88f2b1c _MDrv_GRAPHIC_SetBlending
0x88f2c18 _MDrv_GRAPHIC_GetXCTiming
0x88f2d88 MDrv_GRAPHIC_GetPixelModeSupport
0x88f2da4 MDrv_GRAPHIC_IsInit
0x88f2dd0 MDrv_GRAPHIC_InitGopPart
```

其中没有任何一次调用 `_fb_gwin_update`（0x88f27a8）。也就是说：

- `mstar_fb_probe` 只初始化 GOP0 全局引擎、镜像/输出色/目标/透明色/blending
  以及条件 InitGopPart，并注册 fb0；
- window0 的地址、format、尺寸、使能是由 `_fb_gwin_update`/`_fb_gwin_enable`
  在 `mstar_fb_pan_display` 路径写的；
- 而 `mstar_fb_pan_display` 只在 `current->comm == "recovery"` 时走该更新。

所以 normal Android 的可见 GOP0 window0 **完全不是** built-in `mstar_fb`
probe 或 pan_display 建立的；它只能来自 vendor MI_OSD/HWC。这把 §137 的
推论进一步固化为在板调用图事实。


## 138. utpa2k 全量反汇编：Mode1 只有 property 0x0A 一个调用点（2026-12-23 17:2x）

对 utpa2k 做完整 `objdump -d` 后搜索 `MDrv_GOP_SetGOPEnable2Mode1` /
`HAL_GOP_SetGOPEnable2Mode1` 调用点，结果只有：

```text
0x35ba3c: bl 0x3769d0 <MDrv_GOP_SetGOPEnable2Mode1>   # Ioctl_GOP_SetProperty 的 property0x0A 分支
0x376a78: bl 0x386c70 <HAL_GOP_SetGOPEnable2Mode1>    # MDrv 内部转发
```

在 utpa2k 的其它函数（`MI_OSD_Init`、各 Layer/Window API、GOP init 等）中
没有第二个调用点。

因此：

- 在已取得的在板 kernel/vendor 模块中，没有 MI_OSD 或其它内核路径会写
  `0x1F26216C` 的 Mode1 位；
- 运行态 `0x1F26216C=0xC2` 的 0xC0 只能来自：
  1. 某个未取得的用户态组件通过 GOPIoctl property0x0A 写入；
  2. bootloader 遗留值；
  3. 直接 raw register 写入（但现有用户态库中未发现）。
- 进一步缩小了 §123 的范围，但仍未定论。

### 138.1 正常 boot env 中的相关线索

正常 p8 env（`env-20261204-233433-primary.bin`）中有：

```text
bootlogo_gopidx=2
GOP_SET_MUX=2:0:1:3
GOPDst=3
MIRROR=0
```

在板 `MsDrvGOP_Init` 会解析 `GOP_SET_MUX` 并调用 SetMux 路径。若该字符串
四个值按 GOP_MUX field0..3 解释，则 field1=0（GOP0）与运行态 Mode1 的
field1→mask0xC0 对应；这是一个 bootloader 正常路径可能留下 0xC0 的线索，
但尚未在 mboot 中追到“GOP_SET_MUX -> SetMux -> 0x1F26216C Mode1”的写入链。

mboot 中确实存在 `MDrv_GOP_SetGOPEnable2Mode1` / `HAL_GOP_SetGOPEnable2Mode1`
的名称字符串（0x27650814 / 0x27650328），但没有发现对这些名字字符串的直接
指针引用；函数实体/调用关系尚未闭合。该问题仍需在板 ftrace 或 mboot 更深
调用链确认。


## 139. utpa2k `MHal_GOP_GWIN_SetColorMatrix` 的 CSC 路径与表值（2026-12-23 17:3x）

为解释运行态 GOP0/GOP1 CSC=0x30，进一步拆了 utpa2k 的
`MHal_GOP_GWIN_SetColorMatrix`（0x38a928）：

### 139.1 三条路径

- 某组条件下写 **完整 CSC 表 A**：控制字取自 `.data+0xdb000 + 0x170`，
  静态值为 **0x001D**（后跟系数）；
- 另一组条件下写 **完整 CSC 表 B**：控制字取自同一表基址 `+0x188`，
  静态值为 **0xE010**；
- 其余路径只以 `mask=0x10` 写 0，即只清 CSC bit4，保留其它位。

该函数由 `MDrv_GOP_GWIN_SetGwinInfo` 在输入字段有效时调用（代码中可见
`w2 == -1` 时跳过 SetColorMatrix 的分支）。因此 HWC/MI_OSD 的某些窗口创建/
更新路径可能根本不触碰 CSC，保留 bootloader 留下的值。

### 139.2 与运行态的关系

已知的完整表控制字是：

```text
表 A control = 0x001D
表 B control = 0xE010
```

没有一条已知路径直接写出运行态的 **0x30**。如果调用的是 bit4-only 路径，
从 0x30 出发只会得到 0x20（清 bit4），也得不到 0x30。

所以运行态 GOP0/GOP1 的 CSC=0x30 更可能是：

- bootloader 留下的初值；或者
- 某个未取得/未识别路径（例如跳过 SetColorMatrix 的 32FB 路径，或其它
  user-space raw ioctl）写入；
- 而不是当前已识别 `MHal_GOP_GWIN_SetColorMatrix` 两条完整表路径的结果。

这不改变“GOP2=0x0D、GOP0/1=0x30 是运行态事实”，但意味着当前 Linux 驱动
固定写 `C_CSC=0x000D` 的依据更弱：若要复现 Android 运行态，优先应考虑
**保留 bootloader 的 0x30**，或显式写 0x30/清 bit4 后的 0x20，并做动态验证。

### 139.3 待动态确认

需要在 Android normal 下 ftrace：

```text
MHal_GOP_GWIN_SetColorMatrix / MDrv_GOP_GWIN_SetGwinInfo
```

并记录传入的 color type / 是否跳过调用，才能确定 0x30 是 bootloader
遗留还是某个上层调用所写。
