# M7642 DTS v4 技术说明

## 1. 基线

- Linux v7.4 final `87b69755cfd3`
- 在 `01-dts` v3 基础上吸收后续 series 的 DTS/binding 部分。

## 2. 吸收范围

| 来源 | 吸收内容 |
|---|---|
| `02-fcie` | M7642 eMMC PLL/CLKGEN0 binding、clock ID 头文件、FCIE binding、FCIE DTS 节点 |
| `03-display` | display memory、reserved-memory、simple-framebuffer |
| `04-input-ir` | `mst_intc_fiq`、RCA IR 节点；新增 IR binding |
| `05-rtc` | PM RTC 节点；新增 RTC binding |
| `07-gpu` | GPU clock/regulator/GPU 节点；新增 GPU clock binding，更新 Mali binding |

`06-watchdog` 没有 DTS/binding 变化；`08-display-aosp` 是驱动对齐层，不吸收。

## 3. 明确排除

- `emac`、`usb_dma_window`、`ehci3`、`usb_phy3`、`m7642-channel` 等 bring-up 节点；
- `bootargs = "console=tty0 ... earlycon cma=32M"`；
- 所有驱动代码。

## 4. 验证

- `mstar/m7642-ffalcon-65s535d-pro.dtb` 在 `ARCH_MSTAR=y` 下编译通过；
- `dt-validate` 通过，仅保留 UART `reg-shift = <3>` 的已知 warning；
- 新增 IR/RTC/GPU clock/Mali binding 通过 `dt-doc-validate`；
- `git diff --check` 通过。

## 5. 未解决

- UART 的 `reg-shift = <3>` 与通用 `reg.yaml` 的 `[0, 1, 2]` 枚举仍有 warning；
  这与已有 `arch/arm/boot/dts/sigmastar/mstar-v7.dtsi` 一致，需要 dtschema 侧决定。
- 本系列未发送；发送前需人类 submitter 审核并补 Signed-off-by。
