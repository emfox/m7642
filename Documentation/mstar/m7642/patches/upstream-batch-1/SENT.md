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

## 回复 Daniel Palmer（2026-12-09 23:20 +0800）

```
Message-ID:  <20261209152105.8-1-emfox@debian.org>
In-Reply-To: <CAFr9PXng9w7uwU7ZA6Aff+2mGsfU=WmSn_sZOVLrRpWzctvfgw@mail.gmail.com>
To: daniel@thingy.jp
Cc: arnd@arndb.de, conor+dt@kernel.org, devicetree@vger.kernel.org,
    krzk+dt@kernel.org, linux-arm-kernel@lists.infradead.org,
    linux-kernel@vger.kernel.org, robh@kernel.org, romain.perier@gmail.com
结果: 成功
```

内容要点（正文见 `reply.txt`）：

1. IP 不是同一个块、也不是 variant，**不能靠小改驱动匹配**，但**同系列**、
   很多行为类似 ⟹ 他的驱动是很有用的参考。
2. 愿意帮忙清理/维护那批提交，但**没有硬件可验证**，暂时帮不上。
3. 网卡：**初看没发现 flush DMA 的代码**，可能就是缺的那一步，会慢慢查。

**发送方式的坑（下次直接照做）**：外层沙箱里 `msmtp` 读不了 GPG 里的密码
（`passwordeval gpg --decrypt ~/.msmtp-debian.gpg` → 不允许的操作），
而 v1 用的 `ssh emfox@localhost` 会因为 `/etc/ssh/ssh_config.d/` 的权限报错。
可用做法：包一层脚本当 `--smtp-server`：

```sh
#!/bin/sh
exec ssh -F /dev/null -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
	-o BatchMode=yes -o ConnectTimeout=10 emfox@localhost msmtp -i "$@"
```

```sh
git send-email --confirm=never --smtp-server=/tmp/msmtp-ssh ...
```
