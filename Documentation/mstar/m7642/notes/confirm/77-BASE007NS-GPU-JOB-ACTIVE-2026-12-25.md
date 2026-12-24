# 77 · base007-ns GPU：AS_ACTIVE 已越过，真实 job 仍 ACTIVE 超时

## 1. 这次终于验证的是新镜像

从 Android 用标准 `ws.sh verify base007ns` 安装并启动后，电视上确认：

```text
/proc/version: #34 SMP PREEMPT Fri Dec 25 02:06:30 CST 2026
/proc/kallsyms: 2 个 panfrost_pgtable* 符号
```

这次运行时是 `base007-ns-gpu` 分支 `46cc9d63f8f9` 的镜像
`31ebf006e321ba1328eb9c29e4f5589e`，包含：

- AArch64 4K MMU、`AS_TRANSCFG=0x42000006`（no INA bits）
- 跳过 `AS_COMMAND_FLUSH_MEM` 的空 AS 初始 flush
- GPU 页表通过自定义 allocator 放在 ZONE_DMA（分配日志在
  `0x2148...` 等低 4GB 地址）
- `AS_MEMATTR` 改成厂方 Android 值 `0x00004c8d888d8f88`
- `GPU_SHADER_CONFIG=0x20000`（厂方值）

## 2. 结果：AS_ACTIVE 不再出现，但 job 不完成

`gpu-test-memattr-zonedma.log`：

```text
panfrost: pgtable size=256  phys=0x0000000021483000
panfrost: pgtable size=4096 phys=0x0000000021538000
...
GL renderer: Mali-G52 r1 (Panfrost)
Using GL renderer
```

dmesg 不再有 `AS_ACTIVE bit stuck` / `soft reset timed out`，改为：

```text
panfrost 1f340000.gpu: gpu sched timeout, js=1, config=0x7b00,
    status=0x8, head=0xa104380, tail=0xa104380, ...
panfrost 1f340000.gpu: gpu sched timeout, js=0, config=0x7300,
    status=0x8, head=0xa104600, tail=0xa104600, ...
```

`status=0x8` 是 `DRM_PANFROST_EXCEPTION_ACTIVE`，不是 fault；`head==tail`
且 `/proc/interrupts` 的 `panfrost-gpu/mmu/job` 仍为 0。说明：

- **页表访问/AS 配置已不再卡在 AS_ACTIVE**；
- 现在卡在 GPU job 提交后始终 ACTIVE、没有完成中断/状态更新。

## 3. 当前判断与下一步

厂方 `ARM_MIU0_BUS_BASE=0x20000000`，GPU 侧可能使用 **MIU 总线地址**
（CPU physical + 0x20000000），而 Panfrost 目前：

- 页表根地址和页表内 child table 地址是 CPU physical；
- GEM buffer 的 DMA 地址也未做 MIU0 偏移；
- 虽然 `AS_TRANSTAB` 现在在低 4GB，但如果 GPU 从 MIU0 bus 看，
  地址仍缺 0x20000000，AS 命令能完成但 job 取指令/取数据挂起。

后续要验证：

1. 从 Android 读出 AS_TRANSTAB 指向的物理内存内容，确认 Android 的
   `0x55f93000` 是 CPU physical 还是 CPU+0x20000000 的 MIU0 bus 地址；
2. 用 `dma-ranges`/自定义 allocator 把页表+GPU buffer 统一到 MIU0 bus
   地址，再测 `weston-simple-egl`；
3. 同时对照 Panfrost `AS_MEMATTR`（现在已用厂方值）与 PTE attribute，
   确认不是 attribute 造成 job 挂起。

注意：此前若干“no-flush / DMA32 / ZONE_DMA”结果曾因主线
`reboot` 未真正重启而来自旧镜像；本记录的结果是在确认
`/proc/version` 和 `panfrost_pgtable` 符号后取得的。

测试记录：

```text
m7642-build/logs/gpu-test-memattr-zonedma.log
m7642-build/logs/ws-verify-base007ns-memattr.log
```
