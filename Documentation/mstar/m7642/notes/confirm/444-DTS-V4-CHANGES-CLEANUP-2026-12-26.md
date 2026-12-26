# 444 · DTS v4 changes 清理与 UART0 注释

确认 v3→v4 实际差异：

- 原始 v4 相对 v3 只有 `drivers/watchdog/Kconfig` 一处变化；
- 第 1/2/4/5 内容原本都没有变化。

按评审意见调整：

- cover 的 `Changes in v4` 只保留真实内容变更：
  - add the watchdog Kconfig patch for ARCH_MSTAR
  - drop the misplaced UART0 register-stride comment from the SoC DTS
- 删除 `m7642.dtsi` 文件头那段 UART0 注释（`reg-shift` 属性已表达，
  注释位置也不合适）；
- 因此第 4 个 SoC DTS patch 现在有内容变化，第 5 个 board DTS 仍不变，
  第 1/2 binding patch 仍不变；
- 前两个 patch 的 Conor Acked-by、所有 patch 的 Emfox Signed-off-by 保留。
