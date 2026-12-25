# 91 · base007-ns：移除 dma-ranges/coherent 并显式同步 job GEM BO 后仍 ACTIVE

## 1. 候选

针对 MStar GPU 可能非一致、且此前 `dma-coherent` 让 io-pgtable/BO
访问看不到 CPU 写入的假设，新候选 `6fb50a7c07f4`：

- 从 GPU DTS 移除 `dma-ranges` 与 `dma-coherent`（保留低 4GB GEM/页表）；
- 在 `panfrost_job_hw_submit()` 提交前遍历 `job->bos[]`：
  - 取 `drm_gem_shmem_get_pages_sgt()`；
  - 对每个 sgt 调 `dma_sync_sgtable_for_device(..., DMA_TO_DEVICE)`。

镜像 md5 `fe009bb0aa0fee49aca13209c9bc2276`，通过 `ws.sh verify`
上机为 `#62`。

preflight 在 base007 mainline SSH 状态已 PASS，随后完成安装。

## 2. 结果

GPU 测试仍：

```text
gpu sched timeout, js=1, config=0x7b01, status=0x8
gpu dbg: JOB_INT raw=0x0 stat=0x0 jsstate=0x0 JS_CMD=0x0
         pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
job map js=0 as=0 va=0xa1965c0 pa=0x2c2c65c0 tt=0x21483000
job map js=1 as=1 va=0xa1a8340 pa=0x21b3b340 tt=0x21990000
```

因此显式 DMA sync + 移除 dma-ranges/coherent 也不足以让 job 执行；
SHADER_PWRACTIVE 仍为 0。

## 3. 其它状态

- 在 mainline #60 上尝试 `power/control=auto` 触发 GPU runtime suspend，并在
  重新上电前写 `GPU_INT_CLEAR`；试验期间电视失联，later 经一次冷
  powercycle 恢复到 Android，未得到可解释的结果。
- ESP32 串口入口 `192.168.10.66:2323` 在本轮后段变为超时（ESP32 仍能
  ping 通），暂时无法作为观测通道；网络 SSH/ADB 可用。
- 当前 TV 为 `#62` mainline，SSH 可达。

## 4. 当前判断

目前已经实测排除：
- 低页表/低 GEM 地址之外的高地址；
- dma-ranges/coherent 与 BO cache 同步；
- MIU0 offset；
- GPU_INT raw/mask；
- runtime resume 重跑 init_registers；
- Android PM 值、GPU_PWR_KEY/OVERRIDE、GPU_INT_MASK。

剩余高风险方向仍是 MStar GPU 专用时钟/电源控制，或 vendor job
提交中尚未对齐的硬件条件。
