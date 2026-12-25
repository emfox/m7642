# 96 · base007-ns：GPU 时钟/PLL 静态排查（未找到直接控制源）

本轮在 #72（MIU1=0xFFFF、无 dma-ranges/coherent、显式 BO sync）上
继续静态排查 vendor GPU 时钟控制：

- `MDrv_SYS_Init`（utpa2k 0x18710）调用 `SYS_Init`（0x22b18）；
  `SYS_Init` 只读 0x1e00/0x1e02 等字段并向结构体写
  `0xffffffffffffffff` / `0xA0000000`，没有 GPU PLL 或 GPU 电源控制序列；
- `MIU_adp_Init`（0x57508）主要是 UADP bypass/PM 表，不直接设置 GPU 时钟；
- `HAL_MFD_GPU_Init` 确实访问 `base+0x45A00`、`base+0x211A8` 等寄存器，
  但以 `mstar_pm_base=0x1f000000` 猜测时，Android 读 `0x1f045A00`
  为全 0，不能确认它对应 Mali GPU 时钟；
- 在 `prebuilt_kernel` 的非压缩字符串中也未找到
  `clk_mali` / `gpu_pll` / `mstar_gpu_clock` 等可用的时钟驱动名。

因此目前无法用已知静态证据定位 GPU PLL 初始化；#68/#72 的失败
说明不是无 flush 位、不是 MIU1 0xFFFF、不是 dma coherency/BO sync。
仍需继续反向 vendor `mik`/`utpa2k` 中未确认的 MStar PM/clock 表，
或从 Android 运行态确认 0x1f2c2444 等只读状态对应的控制寄存器。

当前 TV 运行 #72，ESP32 串口 2323 已恢复为 open，preflight 在
base007 mainline 下为 OK。
