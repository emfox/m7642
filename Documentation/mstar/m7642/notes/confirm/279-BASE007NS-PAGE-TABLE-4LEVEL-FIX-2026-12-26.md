# 279 · 4 级页表修复 MMU：null job 成功；真实 GL 仍卡 JS1 tiler

## 1. 根因：Panfrost 3 级页表 vs vendor 4 级

- GPU `GPU_MMU_FEATURES_VA_BITS` = 0x23（35）；
- `panfrost_mmu_ctx_create()` 原先把 `ias=35` 交给 io_pgtable，生成 3 级页表
  （root 作为 L1）；
- vendor AS1 页表是 4 级 walk：L0 -> L1 -> L2 -> L3（root 是 L0）；
- 在 `AS_TRANSCFG=0x42000006`（INA_BITS=0）下，硬件按 4 级 walk，因此
  Panfrost 的 3 级 root 被当成 L0，走到 L1 的空 entry 后卡住。

修复：对 MStar 强制 `va_bits=48`，让 io_pgtable 生成 4 级页表
（root 为 L0）。

## 2. 4 级页表-only 镜像结果（#256）

`va_bits=48` + 无 PTE 属性 quirk + no IOMMU_CACHE，构建并手动安装：

```text
Linux version 7.4.0+ #256 ... 07:16:31
null job JS0: job complete after 10 ms exception_status=1
null job JS1: job complete after 15 ms exception_status=1
```

所以 MMU 根因是页表级数，而不是 nG/SH/bit54 属性。4 级页表-only 已能完成
null job。

## 3. 真实 GL 仍然失败

Weston headless GL 初始化成功：

```text
Using rendering device: /dev/dri/renderD129
GL renderer: Mali-G52 r1 (Panfrost)
Using GL renderer
```

但 dmesg（#256/#258/#262）中真实 GL 的 JS1 tiler/vertex job 超时：

```text
gpu sched timeout, js=1, config=0x7b00, status=0x8,
head=0xa8af380, tail=0xa8af380
```

统计最近 timeout 全部为 `js=1`，没有 `js=0` timeout；JS0 fragment 任务看起来
能完成，卡点在 JS1 tiler/vertex payload（null JS1 job 能完成，因此不是槽本身）。

## 4. 已排除的额外因素

- 恢复上游 JS_CONFIG（START_FLUSH + JOB_CHAIN_FLAG，cfg=0x7b00/#258）：
  JS1 tiler 仍超时；
- 4K-only 页（禁 2MB block，#260）：仍超时，且产生 unmap warnings；
- 每 job 重新执行 MStar `panfrost_gpu_power_on()` replay（#262）：
  JS1 tiler 仍超时；
- PTE 属性 quirk（bit54/SH/nG）不是根因；4-level-only 已让 null job 成功。

## 5. 手动安装注意

`ws.sh verify` 的 `adb shell reboot recovery` 若没有 root 权限，可能停在
Android（`wait-boot: android`），旧 `our.img` 不会更新。可靠流程是：

1. Android 上 `adb push` 镜像；
2. `su -p -c "cp ... /data/local/root/boot/our.img; sync"`；
3. `su -p -c "sync; reboot recovery"`。

另外凌晨 0-6 点 Mi Home IR 可能随机失败，不要将其与 PTE/启动失败混淆。

## 6. 当前状态

- 当前 kernel 为 #262（4 级页表 + no-cache + 上游 JS_CONFIG + power replay），
  TV 可 ping/SSH，Weston 已停止。真实 GL 尚未通过，硬件加速目标仍未完成。
- 下一步：聚焦 JS1 tiler/vertex job，抓取/对照 vendor 活跃 tiler 配置，
  检查 tiler 电源/PM 或 job descriptor/chain；必要时用 fragment-only GL/渲染测试
  区分 JS0 与 JS1。
