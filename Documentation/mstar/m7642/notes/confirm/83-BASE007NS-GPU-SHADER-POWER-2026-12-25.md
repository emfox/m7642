# 83 · base007-ns GPU：寄存器已对齐 Android，只剩 shader 电源/时钟状态

## 1. 有效上机结果

### Android 与 mainline 的 job slot/AS/GPU 配置

Android（probeRW，Android 正常启动）：

```text
JS_CONFIG = 0x00007b00
JS_CONFIG_NEXT = 0x00007b00
JS_FEATURES = 0x20e, 0x4fe, 0x7e
GPU_JM_CONFIG=0x000f0000
GPU_SHADER_CONFIG=0x00020000
GPU_TILER_CONFIG=0
GPU_L2_MMU_CONFIG=0
GPU_PWR_OVERRIDE0/1=0
```

mainline 候选（低页表 + 低 GEM + vendor memattr，已撤掉 START_MMU）：

```text
JS_CONFIG=0x7b00
JOB_INT_MASK=0x70007
AS0/1: STATUS=0, TRANSTAB 低 4GB, TRANSCFG=0x42000006,
       MEMATTR=0x4c8d888d8f88
GPU_JM_CONFIG=0x000f0000
GPU_SHADER_CONFIG=0x00020000
GPU_TILER_CONFIG=0
GPU_L2_MMU_CONFIG=0
```

因此配置本身已基本与 Android 逐项相同，但：

```text
Android  SHADER_PWRACTIVE=1
mainline SHADER_PWRACTIVE=0
```

mainline 仍然：

```text
gpu sched timeout, config=0x7b00, status=0x8 (ACTIVE)
JOB raw=0 stat=0 jsstate=0 JS_CMD=0
```

## 2. 已排除的试验

- `panfrost_gpu_init()` 会用 PA bits=40 覆盖早先设置的 32-bit DMA mask；
  32-bit DMA mask 试验无效；真正让 GEM 低地址的是 `GFP_DMA` patch；
- 运行时写 Android PM 值（`0x1f2211b0..1e0`、`0x1f2c2070/2444...` 等）
  没有改变 job 状态；
- 运行时写 `GPU_PWR_KEY=0x2968A819`、`GPU_PWR_OVERRIDE1=0x00200fff`
  没有改变；
- MIU offset 统一改 io-pgtable 会让 `__arm_lpae_map` 出页表 paging
  request，已 revert。

## 3. 当前构建候选

`base007-ns-gpu` HEAD：

```text
75edee5b8ce0 test: unlock MStar GPU power and set PWR_OVERRIDE1 before power-on
```

在 `panfrost_gpu_mstar_quirk()` 中，在 `panfrost_gpu_power_on()`
写 `SHADER_PWRON` 之前先写：

```text
GPU_PWR_KEY = 0x2968A819
GPU_PWR_OVERRIDE1 = 0x0020fff
```

这是针对“Android SHADER_PWRACTIVE=1、mainline=0”的测试：之前的
运行时写入发生在 `panfrost_gpu_power_on` 之后，顺序不对；本候选改正顺序。

镜像：

```text
out/m7642-base007ns.img
md5 30f9bc6a4a58a0f715eabafdb78cbf3f
```

尚未上机验证：电视在安装/重启后再次离线（ping/ADB/SSH 均不可达）。

## 4. 下一步

1. 电视恢复后先验证 `75edee5b8ce0`，看 `SHADER_PWRACTIVE` 是否变 1、
   job 是否完成；
2. 若仍为 0，读 Android `AS_TRANSTAB` 地址内容，判断
   `0x8b5d7000/0x86538000` 是 CPU physical 还是 MIU0 bus 地址；
3. 若确认是 MIU bus，再做正确区分 leaf PTE / child table 的偏移实现，
   而不是本轮失败的统一 paddr_to_iopte 加减；
4. 继续对比 Android GPU `GPU_INT_MASK=0x10581` 与 mainline
   `0x30081`（当前只把差异记下，不直接当作 job 挂起原因）。

## 5. 追加（2026-12-25 03:xx）

- 已上机确认：去掉 START_MMU 后 mainline `JS_CONFIG=0x7b00`，与 Android
  完全一致；AS0/1 的 `TRANSCFG=0x42000006`、`MEMATTR=0x4c8d888d8f88`
  和低 `TRANSTAB` 也一致；但 job 仍 `status=0x8`，`JOB_INT_RAWSTAT=0`，
  `SHADER_PWRACTIVE=0`。
- Android 的 `SHADER_PWRACTIVE=1`、`L2_PWRACTIVE=1`；mainline 仅
  `L2_PWRACTIVE=1`。
- 运行时写 Android PM 值、`GPU_PWR_KEY`/`GPU_PWR_OVERRIDE1` 均未改变
  job 状态；32-bit DMA mask 被 `panfrost_gpu_init()` 用 PA bits=40 覆盖。
- 当前 HEAD `75edee5b8ce0` 增加的是 **power-on 之前**的 power key/
  override 序列（不是运行时顺序），但电视再次离线，尚未上机确认。
