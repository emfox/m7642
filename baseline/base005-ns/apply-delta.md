# base005-ns 相对 base005 的差异（apply-delta.md）

本基线**没有新的内核补丁**。与 base005 的差别只有三处，且全部在配置和 initramfs 里：

| 项 | base005 | base005-ns | 为什么 |
|---|---|---|---|
| `CONFIG_MMC_MSTAR_MCI` | `y` | **`n`** | 这是"no storage"的定义：要让存储驱动的探测不可能发生 |
| `CONFIG_MODULES` | 未设置 | **`y`** | 调试目标（存储相关模块）要从 ssh 里 `insmod` |
| `CONFIG_MODULE_UNLOAD` | 未设置 | **`y`** | 允许换模块迭代（注意：FCIE 目前 rmmod 会卡住，见文档） |
| `initramfs/` | base005 的（WiFi 负载 + 完整 Debian 切换逻辑） | **整个替换** | 见下 |

initramfs 相对 base005 的变化（自包含，无需外部文件）：

- `init.c` / `init`：不再挂 root、不 switch_root，只做
  devtmpfs → kmsg → proc/sys/tmp/devpts → eth0 → carrier → dropbear → idle；
- 删掉 WiFi 负载（`wpa_supplicant`/`wpa_cli`/`lib/firmware/mediatek/*`/`regulatory.db*`），
  7.9 MB → 4.4 MB；
- 新增 `sbin/dropbear`（**静态**，1.5 MB）、`etc/dropbear/*` 三把 host key、
  `etc/{passwd,shadow,group,shells}`、`root/.ssh/authorized_keys`、`etc/m7642/sshd.sh`。

没改的东西：内核补丁序列、板级 DTB（`dts/` 里存了一份当时的拷贝，仅供对照；DTS 里
`fcie` 节点当前是 `okay`，但本配置不编 FCIE 驱动，所以它不会被 probe）。

## 归档里有什么、没有什么

| 有 | 没有 |
|---|---|
| `kernel/config.used`（权威配置，已去掉 `CONFIG_INITRAMFS_SOURCE`，那行由 ws.sh 生成） | `.img` 镜像（33 MB，不进 git；md5 记在 META / fingerprints） |
| `initramfs/`（含 init.c、编译好的 init、静态 dropbear、host key、authorized_keys、sshd.sh） | 内核补丁副本（与 base005 完全相同，不重复存） |
| `dts/` 当时的板级 DTS 拷贝（仅供对照） | 任何 eMMC/存储驱动 |
| `META` / `fingerprints.txt` / 本文件 | |
