# 229 · GPU IRQ route 阻塞，暂停

本轮结束按用户要求暂停并把目标标为 blocked。

## 已确认

- TV 当前正常 `base007ns` mainline，Panfrost/DRM 正常；
- GIC hwirq85：enabled、level、target CPU0 都正确；
- GPU 已处于可完成 reset 的状态：
  - `GPU_IRQ_RAWSTAT.RESET_COMPLETED` 已置位（kbase 错误分支前提）；
  - 但整个 reset 等待期间轮询 `GICD_ISPENDR2` 始终为 0；
- 因此 GPU IRQ 到 GIC 的 line/route 缺失，不是 GPU 内部 IRQ 未产生；
- 已对齐的 source 项：
  - vendor 两阶段 PM RMW；
  - vendor power_on/init_registers 的重复 clear；
  - `mstar_platform_init` 存 platform_context；
  - `kbase_install_interrupts` 使用 request_threaded_irq；
  - 临时 Android PM 状态/clk consumer/pre-power 已撤销；
- debug/MALI_DEBUG/debugfs 差异按用户决定不再追；
- 上游 reset 竞态修复（先 unmask 再 reset）已测试，无改善。

## 阻塞点

`GPU_IRQ_RAWSTAT` 已置位但 `GICD_ISPENDR2` 无 pending；缺少 MStar GPU IRQ
route/mux 的寄存器位置或厂方 PM/board 源码、寄存器文档。没有这个信息无法
把 GPU IRQ 接到 GIC SPI53。

## 当前镜像

```text
out/m7642-base007ns.img       md5 6893d2f653957b73269e86db5fdd1c57
out/m7642-base007ns-kbase.img md5 6d850bf62c18d4d5a6212cdb9ec8e9ea
```

（后续 source 中 reset 顺序有实验改动；以最终构建/记录为准。）

目标 blocked，待补充 MStar GPU IRQ route 资料后恢复。
