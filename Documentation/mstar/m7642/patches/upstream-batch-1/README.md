# 上游第一批：arm64 MStar M7642 + FFALCON 65S535D Pro

**状态：已定稿，未发送。**

基线：**mainline `36727e33d`（v7.4-rc6）** —— 见 cover letter 末尾的 `base-commit:`。
分支：`m7642-upstream-mainline`（4 个提交）。

## 文件

| 文件 | 内容 |
|---|---|
| `0000-cover-letter.patch` | 说明信 + `base-commit` |
| `0001-*` | `dt-bindings: vendor-prefixes` —— 注册 `ffalcon,` |
| `0002-*` | `dt-bindings: arm: mstar` —— `mstar,m7642` + `ffalcon,65s535d-pro` |
| `0003-*` | SoC dtsi + `ARCH_MSTAR` + MAINTAINERS 条目 + 两处 Makefile |
| `0004-*` | 板级 dts |

合计 **8 个文件，+156 行**，补丁主题行 36–66 字符。

## 已做的校验

| 检查 | 结果 |
|---|---|
| `checkpatch --strict` | 0 errors（0004 仅 MAINTAINERS 提示）|
| `dt_binding_check`（两个改过的 binding）| 通过 |
| `yamllint`（内核自带 `.yamllint` 配置）| 通过 |
| `make CHECK_DTBS=y dtbs` | 仅 `reg-shift = <3>` 一条（dtschema 限制；主线 `sigmastar/mstar-v7.dtsi` 同值）|
| `dtc` 编译 | 通过（1665 字节）|
| `git am` 到 v7.4-rc6 | 4 个补丁干净应用 |
| 真机 | 以本 DTB 为内置 DTB 启动：到 userspace、4 核、无 eth0（预期）|

## 发送

```bash
cd ~/coding/m7642-build/kernel/linux-git
git checkout m7642-upstream-mainline
git send-email \
  --to=linux-arm-kernel@lists.infradead.org \
  --to=devicetree@vger.kernel.org \
  --to=linux-kernel@vger.kernel.org \
  --cc=robh@kernel.org --cc=krzk+dt@kernel.org --cc=conor+dt@kernel.org \
  --cc=arnd@arndb.de --cc=emfox@debian.org \
  --cc=daniel@thingy.jp --cc=romain.perier@gmail.com \
  ~/coding/m7642-build/out/upstream-series/*.patch
```

先发公共列表评审；社区认可后再发 `soc@kernel.org`。

## 未完成 / 注意

- **开发树 `m7642-dev` 仍在 v7.3.5**：升级到 7.4-rc6 需要完整历史（约 5–6 GB），当前代理只有 208 KB/s，`git fetch --unshallow` 已失败一次。换好网络后再做，或在独立分支上按 squash 方式迁移。
- **USB / eMMC / 时钟 / pinctrl** 后续批次：见 `notes/upstream-basics-plan.md`。USB 需要改主线 EHCI 核心（689 行），eMMC 现在是自注册 platform_device，须先改成 DT 驱动。
