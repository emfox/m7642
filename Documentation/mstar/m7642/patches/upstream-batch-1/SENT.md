# 已发送（2026-12-08 15:31 +0800）

```
[PATCH 0/4] arm64: mstar: add the M7642 SoC and the FFALCON 65S535D Pro
Series Message-ID: <20261208073144.2257688-1-emfox@debian.org>
```

| 收件 | 地址 |
|---|---|
| To | linux-arm-kernel@lists.infradead.org |
| To | devicetree@vger.kernel.org |
| To | linux-kernel@vger.kernel.org |
| Cc | robh@kernel.org、krzk+dt@kernel.org、conor+dt@kernel.org（DT bindings）|
| Cc | arnd@arndb.de（arm-soc）|
| Cc | daniel@thingy.jp、romain.perier@gmail.com（MStar 硬件）|

- 基线：mainline `36727e33d`（v7.4-rc6），cover letter 末尾 `base-commit:` ✓
- 发送方式：`git send-email`，经 `ssh emfox@localhost`（外层沙箱不能访问 GPG 里的 SMTP 密码）
- 结果：5 封全部 `Result: OK` ✓

## 后续

1. 等邮件列表归档（lore.kernel.org）出现后贴链接到这里；
2. 有意见时用 `git send-email --in-reply-to=<上面那个 Message-ID>` 发 v2；
3. 通过后按 `maintainer-soc.rst` 发到 `soc@kernel.org`。
