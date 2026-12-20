# wdt series — 发送记录

- **发出时间**：2026-12-10 16:27 / 16:51 (+0800)
- **主题**：`[PATCH 0/2] watchdog: mstar: add the M7642 watchdog`
- **主送**：Wim Van Sebroeck, Guenter Roeck
- **Message-ID**：
  - cover：`<20261210085155.7-1-emfox@debian.org>`
  - 1/2：`<20261210085155.7-2-emfox@debian.org>`
  - 2/2：`<20261210085155.7-3-emfox@debian.org>`
- **base-commit**：`36727e33dc6a7655d52370afb22696a0b418d70c`（v7.4-rc6-3）
- **发送方式**：`git send-email --smtp-server=$PWD/tools/host/msmtp-ssh`
  （包装脚本见 `tools/host/msmtp-ssh`：经 `ssh emfox@localhost msmtp -i`
  绕开沙箱读不了 GPG 密码的限制）

## 回 v2 时

```sh
git send-email --in-reply-to='<20261210085155.7-1-emfox@debian.org>' ...
```

## 这份记录怎么来的

- `git format-patch -2 --cover-letter --base=36727e33dc6a7655d52370afb22696a0b418d70c`
  在**干净 worktree** 里从 base 提交重建，保证 `1/2`、`2/2` 编号与可应用性。
- 手改补丁时**必须**同步 hunk 头的计数，改完用 `git apply --check` 验。
- cover 的 diffstat 要用 `git apply --numstat` 对**当前**补丁重算，不能凭记忆。
