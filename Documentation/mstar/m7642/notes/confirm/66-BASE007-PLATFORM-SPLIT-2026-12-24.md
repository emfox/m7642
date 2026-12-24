# 66 · 2026-12-24 base007-ns 平台 commit 拆成 4 个

原 base007-ns 的 patch 0001（platform/bring-up）混合了多类内容，现按
“dts v3 + 新增 dts + 本地私有节点 + 其它 bring-up/杂项”拆成 4 个 commit：

```text
1. arm64: dts: mstar: add M7642 SoC and FFALCON 65S535D Pro
   - 4 个 upstream DTS v3 基座内容：vendor-prefix、arm binding、
     Kconfig.platforms、base SoC dtsi/board dts
2. arm64: dts: mstar: add M7642 eMMC clocks and FCIE
   - patches/fcie 0007 的 DTS 内容：eMMC PLL/CLKGEN0/MST_INTC/FCIE
3. arm64: dts: mstar: add FFALCON EMAC, USB WiFi and logdump nodes
   - base006-ns 为本地 bring-up 增加的私有节点：EMAC DMA window、
     USB WiFi/EHCI/PHY、USB DMA pool、logdump reserved memory、
     emac_late bootargs
4. arm64: mstar: add M7642 platform bring-up support
   - arch/arm64 早期 bring-up、spin-table、builtin DTB、handover/restart/
     watchdog 辅助、最终平台 Kconfig/MAINTAINERS
```

拆分后历史提交数：16（原 13 + 3），最终 tree 保持：

```text
base007-ns tree: 7af05e68b9e8020fdb1d0aa885f5f5647715d188
```

与拆分前 tree 完全一致。

说明：

- 第 2 个 commit 的 FCIE DTS 引用 `include/dt-bindings/clock/` 头文件，
  该头文件在后续 clk commit 中加入；完整序列（到当前 base007-ns）构建和
  树内容不变。
- `base007-ns` 分支已更新为该 16-commit 历史；旧历史保存为
  `base007-ns-before-split` 分支以便对照。
- 未做 TV 操作；`tv-quiz` 仍暂停，TV 为 Android 在线。

## 追加：本地私有 DTS 节点尽量后置

在不改变任何属性/引用和格式的前提下，调整了 DTS 内部节点顺序：

- `m7642.dtsi`：`usb_dma_window` / `ehci3` / `usb_phy3` 私有节点移到
  `watchdog`、`uart0` 之后（根节点末尾）；
- `m7642-ffalcon-65s535d-pro.dts` 的 `reserved-memory`：display 的
  `bootlogo/gop_rb/gop_fb` 排在前面，本地私有 `m7642-channel` 和
  `usb_dma_pool` 移到末尾；
- 私有 `&usb_phy3` / `&ehci3` overlay 保持在文件最后。

未改变 phandle 引用关系/功能；本地 DTB 编译通过。

新 tip：`5eb516ec80f9`（16 commits）。
