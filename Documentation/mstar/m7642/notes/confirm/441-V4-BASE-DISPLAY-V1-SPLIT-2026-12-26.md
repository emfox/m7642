# 441 · v4 base / display v1 拆分

上游只发送过 DTS v3（4 patches，2026-12-22）。本地的 v4/v5 都是内部准备版本，
没有发送记录，不能作为下一封邮件的版本号。

现在按方案 B 拆分：

- `09-dts-v4/`：v4 base，11 patches；
  - 从旧 v4 去掉 display memory；
  - 包含 eMMC PLL/CLKGEN0、FCIE、IR、RTC、GPU、Mali 的 bindings 和
    SoC/board DTS，以及 base MAINTAINERS；
  - 不含 display/GOP/simple-framebuffer。
- `11-display-dts-v1/`：display v1，4 patches；
  - GOP clock IDs、GOP display binding、GOP DTS node、display MAINTAINERS；
  - 基于 v4 base；
  - source mux 不建模，DTS 只引用 gate。
- `10-display-drm-kms/`：driver-only，2 patches；
  - CLKGEN0 GOP gate driver（root/unparented）+ drm/mstar GOP KMS；
  - 不重复 DTS/binding。

旧 `09-dts-v4` 和 `09-dts-v5` 已归档为 `09-dts-v4-superseded/`、
`09-dts-v5-superseded/`。

验证：

- v4 base dtbs_check：仅既存 serial reg-shift=3 警告；
- display v1 dtbs_check：仅既存 serial reg-shift=3 警告；
- 两个 series 均无 GOP/CLKGEN0/timing schema 错误。
