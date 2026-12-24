# M7642 watchdog binding v3 技术说明

## 1. 硬件事实

- M7642 watchdog 与 MStar MSC313e 是同一个寄存器块，位于 `0x1f006000`。
- 关键寄存器：
  - `+0x00`：kick（写 1 喂狗）
  - `+0x08`：上次 watchdog reset 标志
  - `+0x10/+0x14`：超时计数器低/高 16 位
- tick 频率 12 MHz（`ms * 12000`）；厂方 Android 10 秒狗对应
  `0x07270e00` tick。
- 现有 `drivers/watchdog/msc313e_wdt.c` 能驱动该块，所以本系列只补
  compatible，不新增驱动代码。

## 2. 为什么是“fallback” binding

- 目标是让板级 DTS 可写：
  ```dts
  compatible = "mstar,m7642-wdt", "mstar,msc313e-wdt";
  ```
  使用已有驱动绑定。
- binding 用 `oneOf`：
  - 单独 `mstar,msc313e-wdt`；或
  - `mstar,m7642-wdt` 后面跟 `mstar,msc313e-wdt`。
- v3 不再带 driver patch；`ARCH_MSTAR` 当时还不在树中，因此也没有
  Kconfig 依赖；`nowayout` 和 identity string 清理是独立工作，不混入。
- 本版状态是 **prepared / deferred，未发送**：DTS v3 已直接用现有
  `mstar,msc313e-wdt` compatible，当前不再把该 binding 作为前置依赖。

## 3. 坑

- 不要在没有 binding 的情况下把 `mstar,m7642-wdt` 放进 DT 并期待现有驱动
  绑定；兼容列表顺序/fallback 必须按 binding 语义写。
- 现有驱动与 M7642 同块这个结论是技术前提；如果未来发现 M7642 需要
  不同寄存器布局或 API，必须另开绑定/驱动，不要继续堆 fallback。
- WDT reset 在本机会丢 DRAM，和 AEON soft reset 不同；不能把 watchdog 当作
  保存现场的手段。它适合自动恢复，不适合跨复位取证。
- 本补丁只有 binding 验证（`dt_binding_check`），没有驱动行为改动；不要把
  它当成已经验证 watchdog 运行/超时的 patch。

## 4. 文件

- `0001-dt-bindings-watchdog-mstar-msc313e-wdt-add-the-M7642.patch`
- `0000-cover-letter.patch`
- `README.md` 记录 v3 的 deferred 状态
