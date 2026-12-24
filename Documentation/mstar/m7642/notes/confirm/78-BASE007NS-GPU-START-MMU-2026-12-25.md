# 78 · base007-ns GPU：从厂方 mali_kbase.ko 发现 JS_CONFIG_START_MMU 缺失

## 1. 厂方二进制证据

反汇编厂方 `mali_kbase.ko` 的 `kbase_job_hw_submit`
（`analysis/mali_kbase.ko`，地址 0x381fc）：

```text
[0x381fc] kbase_job_hw_submit:
  ...
  写 JS_HEAD_NEXT_LO/HI (0x1840/0x1844 -> reg offset 0x840/0x844)
  ...
  w27 = JS_CONFIG base
  w27 |= JS_CONFIG_THREAD_PRI(8) == 0x80000
  若 [kbase,#6904] bit23 / [kbase,#6888] bit47 等条件成立：
      w4 |= bit10 (JS_CONFIG_START_MMU, 0x400)
      ...
      写 JS_CONFIG_NEXT（reg offset 0x858）
  ...
  JS_COMMAND_NEXT (reg offset 0x860) = START
```

关键点是 **JS_CONFIG_START_MMU（bit10）**：厂方路径会在其 MStar G52
条件成立时设置；Panfrost 只在 `HW_ISSUE_10649` 时设置，而 Panfrost
`hw_issues_g52 = 0`，因此 Panfrost 实际提交的 `config=0x7b00` **没有
bit10**（0x7b00 的位 10 是 0）。

这正好对应上一轮已经越过 AS_ACTIVE 后出现的现象：

```text
gpu sched timeout, js=1, config=0x7b00, status=0x8 (ACTIVE)
head==tail, panfrost IRQ = 0
```

## 2. 已构建的合并候选

当前 `base007-ns-gpu` 分支 `0a78c388f297` 在之前有效的候选上叠加：

- `3e2bffca817a`：MStar GPU DMA 限制 32-bit mask（让 buffer 走低地址/bounce，
  对应 job 数据可能落在 4GB 以上的假设）；
- `0a78c388f297`：MStar 强制 `JS_CONFIG_START_MMU`；
- 之前的 AArch64 4K + no-INA + 跳过空 AS flush + ZONE_DMA 页表 +
  厂方 `AS_MEMATTR` + 厂方 `GPU_SHADER_CONFIG`。

镜像：

```text
out/m7642-base007ns.img
md5 2a20f978502ffc352e2387e7177a37a5
```

本候选**尚未上机验证**：电视再次离线（ping/ADB/SSH 均不可达）。

## 3. 下一步

电视恢复后：

1. 用标准 Android `ws.sh verify base007ns` 安装，确认 `/proc/version`
   为 `0a78c388f297` 构建时间且 `panfrost_pgtable` 符号存在；
2. 先测试合并候选：若 job 完成、`status` 变成 DONE/OK 且
   `/proc/interrupts` 计数增长，再逐一 isolate 32-bit DMA mask 与
   START_MMU 哪一个必要；
3. 若仍 ACTIVE，读 Android 活跃 job 的 `JS_CONFIG`/`JS_CONFIG_NEXT`
   寄存器验证厂方实际 bit10 值，并继续检查 MIU0 bus 地址
   （`0x20000000`）与 page-table/buffer 地址转换。

记录文件：

```text
m7642-build/logs/gpu-test-memattr-zonedma.log
m7642-build/logs/dmesg-gpu-stack-current.txt
analysis/mali_kbase.ko
```
