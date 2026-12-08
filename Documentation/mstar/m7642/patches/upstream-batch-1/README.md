# 上游第一批（arm64 MStar M7642 + TCL 65S535D Pro）

**状态：已定稿，未发送。**

## 文件

| 文件 | 内容 |
|---|---|
| `0000-cover-letter.patch` | 说明信：SoC/板子、覆盖范围、未覆盖项及原因、`reg-shift` 说明、实测结论 |
| `0001-*` | `dt-bindings: arm: mstar` —— `mstar,m7642` + `tcl,65s535d-pro`（+6 行）|
| `0002-*` | SoC dtsi（84 行）+ `ARCH_MSTAR` Kconfig（14）+ MAINTAINERS 独立条目（6）+ 两个 Makefile |
| `0003-*` | 板级 dts（45 行：model/compatible/memory×3/aliases/chosen/uart0）|

合计 **7 个文件、+158 行**。

## 已做的校验

| 检查 | 结果 |
|---|---|
| `checkpatch --strict` | 0 errors（0003 的 "MAINTAINERS?" 提示已满足）|
| `dt-validate`（等价 `dtbs_check`）| 仅 `reg-shift = <3>` 一处 —— dtschema 的 enum 限制，主线 `arch/arm/boot/dts/sigmastar/mstar-v7.dtsi` 同值 |
| `git am` 到 `988117cc1` | 干净应用 |
| 真机 | 以本 DTB 为内置 DTB 启动：到 userspace、存活 300 秒以上、无 eth0（预期）|

## 重新生成

```bash
cd ~/coding/m7642-build/kernel/linux-git
git checkout m7642-upstream-base
git format-patch --cover-letter 988117cc1..HEAD -o ~/coding/m7642-build/out/upstream-series
```

## 发送（未执行）

```bash
cd ~/coding/m7642-build/kernel/linux-git
git send-email \
  --to=linux-arm-kernel@lists.infradead.org \
  --to=devicetree@vger.kernel.org \
  --to=linux-kernel@vger.kernel.org \
  --cc=robh@kernel.org --cc=krzk+dt@kernel.org --cc=conor+dt@kernel.org \
  --cc=arnd@arndb.de --cc=emfox@debian.org \
  --cc=daniel@thingy.jp --cc=romain.perier@gmail.com \
  ~/coding/m7642-build/out/upstream-series/*.patch
```

先发公共列表求评审；社区认可后再发 `soc@kernel.org`（`Documentation/process/maintainer-soc.rst`）。

## 已知待办（下一批）

- USB：需要 binding + **改主线 EHCI 核心**（`ehci.h` +116、`ehci-hub.c` +34、`ehci-q.c` +25…）+ 新增 `ehci-mstar.c`（407 行），共 13 个文件 / 689 行 —— 走 `linux-usb@`，与 DTS 分开
- eMMC：现在是**自注册 platform_device**（无 DT 驱动）⟹ 上游化必须先改成 DT 驱动 + binding
- 时钟 / pinctrl / syscon(RIU)：见 `upstream-basics-plan.md`
