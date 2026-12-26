# 442 · DTS v4 final（5 patch）

按 v3 + watchdog Kconfig 生成最终 v4，不重做旧 v4 base 11-patch。

5 patches:

1. vendor-prefixes binding（Conor Acked-by，保留）
2. arm/mstar board binding（Conor Acked-by，保留）
3. watchdog: msc313e: allow building on ARCH_MSTAR
4. M7642 SoC DTS
5. FFALCON 65S535D Pro board DTS

- cover 和所有 patch 均含 `Signed-off-by: Emfox Zhou <emfox@debian.org>`；
- 前两个 patch 保留 `Acked-by: Conor Dooley`；
- watchdog patch 单独一个 driver patch，DTS 放最后；
- `SEND.md` 记录最终 To/Cc 和 git send-email 命令；
- Cc 补上 arm-soc maintainers（Arnd/Krzysztof/Alexandre/Linus/Drew/soc list）和 watchdog maintainers；
- 旧 v4 base 11-patch 归档为 `09-dts-v4-base-superseded`；
- dtbs_check 仅既存 serial reg-shift=3 警告；
- 未发送，等待确认。
