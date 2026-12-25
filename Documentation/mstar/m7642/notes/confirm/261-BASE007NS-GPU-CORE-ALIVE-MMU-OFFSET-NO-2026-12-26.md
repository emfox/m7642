# 261 · GPU 核心时钟/命令路径正常；MMU MIU offset 假设排除

## 关键正证据：GPU 核心确实在工作

在 mainline 固定 GPU active：

```text
echo on > /sys/bus/platform/devices/1f340000.gpu/power/control
runtime_status = active
```

然后：

```text
GPU_STATUS = 0x20
GPU_INT_RAWSTAT = 0x600

写 GPU_CMD_CLEAN_INV_CACHES=0x08 后：
GPU_INT_RAWSTAT = 0x00020600    (bit17 clean-cache completed 置位)

写 CYCLE_COUNT_START/STOP：
GPU_CYCLE_COUNT = 0x21003AEC ≈ 553.6M    (约 552MHz)
```

结论：

- GPU 核心时钟约 552MHz 正常；
- clean-cache 命令/L2 命令路径正常；
- 因此不是整体 GPU 时钟/PLL、PM51 核心供电或 GPU 命令路径死掉；
- 卡点缩小到 **shader-core 分派/电源策略** 或 **MMU/job fetch 的页表路径**。

## MMU +0x20000000 假设测试

基于同系列参考和 vendor 的 MIU1_BASE 线索，测试了 MStar PTE 输出 PA 加
`0x20000000`：

1. leaf PTE 的 paddr 加 `0x20000000`：
   ```text
   job map pa=0x415f7000 (CPU PA 0x215f7000)
   tt=0x215f6000
   JS0 STATUS=0x8 ACTIVE, JOB raw=0
   ```
2. root TRANSTAB 和 leaf 同时加 `0x20000000`：
   ```text
   job map pa=0x4157a000
   tt=0x21579000
   JS0 STATUS=0x8 ACTIVE, JOB raw=0
   ```

两者均失败，已撤销 offset 补丁并重建干净 mainline。

## 当前剩余方向

- shader-core 的独立时钟/电源门控（corestack/PDC）或 shader 分派条件；
- MMU leaf PTE 属性/物理地址路径（不再用简单全局 +offset）；
- vendor 的 corestack 策略无法从 sysfs 读取；需从本机 vendor 二进制行为或
  shader 域状态继续确认。

TV 当前干净 mainline，Android full-cap su 保留。
