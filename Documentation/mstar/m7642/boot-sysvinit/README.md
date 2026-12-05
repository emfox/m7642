# Debian 用 sysvinit 启动 —— **只放我们自己的东西**

## 分工（原则）

| 类别 | 归属 | 说明 |
|---|---|---|
| `sysvinit-core`、`sysv-rc`、`initscripts`（含 `/etc/init.d/rc{,S}`、`/etc/inittab` 的标准行、`.depend.*` 依赖图）| **apt 装，不入库** ✗ | 这些是 Debian 标准件；用手工脚本复制它们进仓等于把发行版的一部分搬进我们的树，还会随版本漂移 |
| `ifupdown`（`/sbin/ifup`、`/etc/init.d/networking`）| 若要就 **apt 装** | 静态地址一个接口，用下面的 `m7642-net` 更轻 |
| `/init`（initramfs 里那个）| **我们的** ✓ | 内核侧，随 base 走 |
| `m7642-net`（本目录）| **我们的** ✓ | 等设备/等 carrier 的逻辑是本板特有的，ifupdown 给不了 |
| `init.m7642`（本目录）| **我们的** ✓ | `switch_root` 与 sysvinit 之间的薄壳（mount dev/proc/sys → `exec /sbin/init`）|

## 板上要做的事（一次性，都在 Debian 里执行）

```sh
apt-get install -y --no-install-recommends sysvinit-core sysv-rc initscripts
# 我们自己的两个文件
cp m7642-net        /etc/init.d/m7642-net
cp init.m7642       /sbin/init.m7642
chmod 755 /etc/init.d/m7642-net /sbin/init.m7642
update-rc.d m7642-net defaults 05      # ★ 必须用 update-rc.d，别手工 ln -s（见下）
```

## 为什么必须 `update-rc.d` 而不是 `ln -s`

`/usr/lib/init/rc` 第 63 行 `CONCURRENCY=makefile` ⟹ Debian 的 `rc` 用 **startpar 并发模式**，
只启动 `/etc/init.d/.depend.start` 里 `TARGETS` 列出的脚本。手工 `ln -sf ../init.d/xxx /etc/rc2.d/S05xxx`
**不进依赖图**，`rc 2` 连名字都不会提它 —— 实测：同目录 `S05ssh` 正常跑（sshd PPID=1），
而手工建的 `S05m7642-net` 静默不执行。

`update-rc.d`（内部调 `insserv`）会重写那三个 `.depend.*` 文件 ✓。想强制顺序：
`m7642-net` 的 LSB 头里 `Required-Start: $local_fs` 已经够；需要 ssh 在其后，`S05` 编号 + 字母序
（`m` < `s`）也满足。

## 两个实测时序（`m7642-net` 里的 `sleep 10` 与 carrier 轮询就是为它们写的）

* netdev 出现后**立刻** up ⟹ `<NO-CARRIER,…UP>`，30 s 也恢复不了（boot 659/660）；厂方 emac 的链路建立和我们是竞态，**先等 ~10 s**
* `ip link set up` 后要**轮询 `/sys/class/net/eth0/carrier`**；且该命令有时不置位（老 `/init` 用 `SIOCSIFFLAGS`+`IFF_RUNNING` 才起得来），需重试到 `,UP`

## 标准顺序的前提（已在内核侧 `/init` 里改好）

挂根分区 + `switch_root` 必须发生在**任何探测工作之前**（标准 initramfs 顺序）。实测：
`11.9 s` 挂根 → `12.5 s` 交给 sysvinit；`sw_reset()` 从此**一次都不发生**（计数 0），
"约 2 分钟自复位"消失，连续在线 > 4 分钟、`/` 一直 rw ✓
