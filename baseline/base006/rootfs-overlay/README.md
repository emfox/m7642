# base005 —— Debian 根的 overlay

`reproduce.sh` 只复现 **kernel + initramfs**。Debian 根（`/data/local/root`，在
`/dev/mmcblk0p26` 上）的配置原先没有任何版本控制，这份 overlay 就是把它补上。

2026-12-09 从板上（7.4.0-rc6 + Debian 13.8）收回，逐个 md5 与板上一致 ✓。

## 一、标准部分：用 apt 装，**不要**从这份 overlay 拷

```sh
apt install sysv-rc sysvinit-core initscripts sysvinit-utils
```

装完的版本（2026-12-09 实测）：

```
initscripts      3.14-4
sysv-rc          3.14-4
sysvinit-core    3.14-4
sysvinit-utils   3.14-4
```

`sysv-rc` 提供的就是标准结构，**一个字都不用改**：

```
/etc/init.d/rc           ← 读 /etc/rcN.d/S* 与 K*
/etc/init.d/rcS          ← 读 /etc/rcS.d/S*
/etc/rc{0,1,2,3,4,5,6,S}.d
/usr/lib/init/rc, /usr/lib/init/rcS
```

验证标准文件没有被改过（`dpkg --verify` 是**内容级**比对，不是只看存在）：

```sh
dpkg --verify sysv-rc initscripts sysvinit-core sysvinit-utils
```

2026-12-09 的结果：**只有 `/etc/rc.local` 被改**（conffile，正常），其余全部与包内 md5 一致 ✓。
`rcS.d` 的 19 项（hostname / hwclock / mountkernfs / udev / mountdevsubfs / checkroot /
checkfs / checkroot-bootclean / kmod / mount-configfs / mountall / mountall-bootclean /
brightness / procps / urandom / mountnfs / mountnfs-bootclean / bootmisc）也全是原版 ✓。

## 二、我们手写的部分：这份 overlay 里的 8 个文件

| 文件 | 是什么 | 为什么需要 |
|---|---|---|
| `etc/inittab` | 手写 | `si::sysinit:/etc/init.d/rcS` + `l2:2:wait:/etc/init.d/rc 2`；`sysvinit-core` 的默认 inittab 不是这个形状 |
| `etc/init.d/m7642-net` | 我们的 | 静态 IPv4 `192.168.10.61/24`（这棵树没有 ifupdown），等 `eth0`、等 carrier |
| `etc/m7642/sysinit.sh` | 我们的 | 按 `S` 号跑 `/etc/rcS.d/*`，每步写 `m7642: bb[` 到 `/dev/kmsg`（黑匣子会抄走） |
| `etc/m7642/runlevel2.sh` | 我们的 | runlevel 2 的等价物：起网络 + sshd |
| `sbin/init.m7642` | 我们的 | `/init` 的 `switch_root` 目标；挂 `/dev /proc /sys`，然后 `exec /sbin/init` |
| `etc/rc2.d/S03ssh` | 链接 → `../init.d/ssh` | 让 `rc 2` 拉起 sshd。**脚本本身是 `ssh` 包的**，我们只加了链接与优先级 |
| `etc/rc2.d/S06m7642-net` | 链接 → `../init.d/m7642-net` | 同上 |
| `etc/rc.local` | 被改过的 conffile | 见下 |

**注意**：`S03ssh` / `S06m7642-net` 是**符号链接**，`tar` 收的时候要保链接（`tar -cf -` 默认保 ✓）。
`etc/rc.local` 是 `initscripts` 的 conffile，被改过；内容见文件本身。

## 三、装完之后

```sh
# 把 overlay 铺进 Debian 根（保留链接与权限）
tar -C rootfs-overlay -cf - . | tar -C /data/local/root -xpf -
```

然后确认这 4 条：

```sh
cat  /data/local/root/etc/inittab | grep -E 'sysinit|initdefault'
ls -l /data/local/root/etc/rc2.d/            # 应有 S03ssh、S06m7642-net
ls -l /data/local/root/sbin/init.m7642       # 应为 750 B、可执行
dpkg --verify sysv-rc initscripts sysvinit-core sysvinit-utils   # 应只剩 /etc/rc.local
```

## 四、这一版实测到的状态（2026-12-09）

```
uname -r        7.4.0-rc6+ #4 SMP PREEMPT aarch64
/etc/debian_version   13.8
PID 1           init（sysvinit）
runlevel        N 2
eth0            UNKNOWN 192.168.10.61/24 + IPv6，carrier=1
/               /dev/mmcblk0p26 25G，rw
ssh             可登录 ✓
```

`base005/META` 的 `verified` 段在 2026-12-08 记的是同样的状态（`eth0 … LOWER_UP
192.168.10.61/24`、`PID1 init`）—— 2026-12-09 用 `ws.sh init base005` 重新构建并上机，
再次复现 ✓。

## 五、板子在 **Android** 里怎么铺（没有 apt 可用）

板上是 Android 时没有 apt、也没有 Debian 的包数据库，所以**包的文内容**只能靠
在主机上取 `.deb` 再解开推过去。脚本：

```sh
baseline/base005/rootfs-overlay/apply.sh deb     # 只在主机上取包并解开
baseline/base005/rootfs-overlay/apply.sh push    # 解开 + adb push + 铺进 /data/local/root
baseline/base005/rootfs-overlay/apply.sh check   # 铺完核对（inittab / rc2.d / init.m7642）
```

要点：

* `apt-get download` **不需要 root**，但主机是 amd64 时要取 **arm64** 的包：
  `apt-get download sysv-rc:arm64` 只有在 `dpkg --add-architecture arm64`（需 root）之后才可用；
  没有 root 时脚本退回直接读 mirror 的 `Packages.gz` 索引取 `Filename:`，再 `curl -O`。
* 解包用 `dpkg-deb -x`（**不是** `dpkg -i` —— 那是往主机装 ✗）。
* overlay 那 8 个文件用 `tar` 盖上去，**保符号链接**（`S03ssh` / `S06m7642-net`）。
* 推过去之后 `cp -a` 进 `/data/local/root`，权限与链接一起保。

## base006 补充

- `etc/inittab` 已去掉 stock `sysv-rc` 的重复 `si::`/`l2::` 行，只保留
  `m7642` 的 `sysinit.sh` 与 `runlevel2.sh`，并增加 ttyS0 的
  `getty -L -a root 115200 ttyS0 vt100`。
- 本目录现在直接包含 `root/.ssh/authorized_keys` 和 `.m7642-switch-root`，
  配合 `rootfs-trixie.tar` 可以重建可启动的 Debian 根。
- 完整步骤见 [REBUILD.md](REBUILD.md)。
