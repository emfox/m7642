# 102 · base007-ns：GPU_COHERENCY_ENABLE=NONE 组合测试（#84/#86）

## 1. 全窗口 diff 的关键遗漏项

完整 0x1f340000..+0x3000 diff 中：

```text
0x1f340304 GPU_COHERENCY_ENABLE:
  Android  = 0x0000001f  (COHERENCY_NONE)
  mainline = 0x00000000  (ACE_LITE default)
```

Panfrost 的 `panfrost_gpu.c` 只定义了 COHERENCY 寄存器，没有写
`GPU_COHERENCY_ENABLE`；vendor `kbase_cache_set_coherency_mode` 会写
0x304。Android 明确选择 `COHERENCY_NONE=31`，而 mainline 保持 0。

## 2. 测试 #84：只加 coherency NONE

在稳定 #72 底（MIU1=0xFFFF、低 GEM/页表、无 dma-ranges/coherent、
BO sync、每次 enable 重跑 init、保留 override1）加：

```c
gpu_write(pfdev, GPU_COHERENCY_ENABLE, COHERENCY_NONE);
```

- 内核提交 `002b5429cd48`；
- 镜像 md5 `199506486836c5dfe3e4c82671e71ea2`；
- 上机 #84，先能 SSH，随后 TV 失联；cold powercycle 回 Android。

## 3. 测试 #86：coherency NONE + override1=0 组合

按 Android 活动态把两处一起改成：

```text
GPU_COHERENCY_ENABLE = COHERENCY_NONE
GPU_PWR_OVERRIDE1    = 0 (不写 key/override)
```

- 内核提交 `8ea177e22e5a`；
- 镜像 md5 `d4c7cad80a88c97a5d052eb7c7b2b0b3`；
- 上机 #86，同样先能 SSH，随后 TV 失联；powercycle 回 Android。

## 4. 结论

`GPU_COHERENCY_ENABLE=NONE` 是 Android 与 mainline 的一个真实差异，但
单独写它、或与 override1=0 同时写，都会在当前 Panfrost/mainline 流程下
导致 TV 启动后失联。说明它不是“缺一个寄存器”就能独立修复的条件，
必须和 vendor 的 cache/MMU/PM 初始化时序（至少包括 GPU 进入 NONE 模式
前后的同步/清 cache 顺序）一起恢复。

当前稳定路径仍是保留 override1、coherency 默认的 #72/#74；其 GPU job
始终 ACTIVE。TV 已 powercycle 恢复到 Android，p8 stock；p26 当前 #86。
下一步应反汇编 vendor `kbase_cache_set_coherency_mode` 以及
`kbase_pm_update_state` 中启用 NONE 前后的调用顺序，而不是只写寄存器。
