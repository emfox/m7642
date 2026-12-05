# Debian 用 sysvinit 启动（不装 systemd）

> **2026-12-05 14:2x 更正**：一开始我以为 `sysv-rc` 没装，于是用两个自制脚本替代 `rcS`/`rc`。
> 后来从 dpkg 清单查明：**`sysv-rc` / `sysvinit-core` / `initscripts` 全都装着**（`/lib -> usr/lib`
> 的 usrmerge 让我在 Android 下把绝对符号链接解析错了）。**`/etc/inittab` 里那两行标准行也一直都在**
> —— 之前是我 `tail` 截断看漏了。所以现在已切回**标准接线**：
> `si::sysinit:/etc/init.d/rcS` + `l2:2:wait:/etc/init.d/rc 2`，
> `sysinit.sh`/`runlevel2.sh` 降级为"没有 sysv-rc 时的 fallback"，不再接线。

板子上的 Debian 树（`/data/local/root`）原本 `init.m7642` 是手写脚本：自己 mount、自己起
`socat`、自己起 `sshd`、`exec sh -c 'while sleep 3600'` 当 PID 1 ⟹ 不收割孤儿、sshd 挂了没人重启、
`/dev` 靠 mknod 猜、`/run` 自己 tmpfs、**且"eth0 什么时候起"全靠时序碰运气**。

现在改成 **sysvinit 当 PID 1 + inittab 直接驱动已经存在的 `/etc/rcS.d`、`/etc/rc2.d`**，
一行 `sysv-rc` 都不用装。

## 装了什么

| 文件（板上路径）| 作用 |
|---|---|
| `/etc/inittab` +两行 | `si::sysinit:/etc/m7642/sysinit.sh`、`l2:2:wait:/etc/m7642/runlevel2.sh` |
| `/etc/m7642/sysinit.sh` | 等价 sysv-rc 的 rcS：按 S 号跑 `/etc/rcS.d`（hostname / mountkernfs / udev / mountdevsubfs），**跳过 hwclock**（无 RTC，会卡）|
| `/etc/m7642/runlevel2.sh` | 等价 rc2：**先等 eth0 出现**（最多 30 s，代替"猜 20 秒"）→ 配地址+默认路由 → 按 S 号跑 `/etc/rc2.d` |
| `/sbin/init.m7642` | 薄壳：mount dev/proc/sys 给 sysvinit 用 → `exec /sbin/init` |
| `S01ssh` → `S05ssh` | 让网络先于 ssh（不再需要"交接后重启 ssh"）|

板上安装：`install.sh`（推 `/data/local/tmp/` 后 `sh install.sh`，会先备份 `inittab` 与 `init.m7642`）。

## 实测（2026-12-05 14:0x，黑匣子 boot 653）

```
32.07 S: step8: switch_root into /data/local/root (watchdog disarmed)
32.55 S: sysv: handing PID 1 to /sbin/init
60 xx    HANG? init pid=1 state=1 on_cpu=0        ← PID 1 正常空闲
         net: eth0 flags=0x1003 tx_pkts=85 rx_pkts=766
```

ssh 上去核对：

```
/etc/debian_version            13.8
/proc/1/cmdline                init [2]        ← sysvinit，runlevel 2
mount | grep " / "             /dev/mmcblk0p26 on / type ext4 (rw,relatime,resgid=1065)
/proc/mounts                   dev /dev devtmpfs / proc /proc proc / tmpfs /run tmpfs 0755 / devpts /dev/pts devpts
写实测                          echo hello > /root/rwtest && sync && cat → hello
```

## 现在的接线（标准）

```
/etc/inittab        si::sysinit:/etc/init.d/rcS
                    l2:2:wait:/etc/init.d/rc 2          ← 标准两行（本来就有）
/etc/init.d/m7642-net                                 ← 正规 init 脚本（start/stop/status + LSB 头）
/etc/rc2.d/S05m7642-net -> ../init.d/m7642-net         ← 排在 S05ssh 之前
/etc/m7642/disabled/{S99macb-handover,S99wifi-24g}     ← 实验脚本，正常启动时不跑
/sbin/init.m7642     mount dev/proc/sys → exec /sbin/init
```

`m7642-net` 手工跑**已验证可用**（marker `/run/m7642-net.started`、默认路由、`dmesg` 三条
`net: …` 记录）✓

## ★ `rc` 为什么一开始不跑 `S05m7642-net`（已解）

`/usr/lib/init/rc` 第 63 行：`CONCURRENCY=makefile` —— Debian 的 rc 走 **startpar 并发模式**，
它只启动 `/etc/init.d/.depend.start` 里 **`TARGETS`** 列出的脚本。用 `ln -sf` 手工建的
`S05m7642-net` 链接**不进依赖图** ⟹ startpar 完全不知道它存在，`rc 2` 连提都不会提它。

证据（2026-12-05 14:23）：`.depend.start` 原文是
`TARGETS = bootlogs killprocs rmnologin ssh rc.local single` —— 没有 m7642-net。

两条修法（都在 `boot-sysvinit/` 里）：
* **正规**：在 Debian 里 `update-rc.d m7642-net defaults 05`（内部调 insserv 重写 `.depend.*`）
* **手工**：直接把 `depend-start` 这个文件覆盖到 `/etc/init.d/.depend.start`
  （见 `fixdepend.sh`），其中 `ssh: m7642-net` 保证 ssh 排在网络之后

改完实测（15:0x）：`/run/m7642-net.started` 出现 ✓、`default via 192.168.10.1` ✓、
`dmesg` 有 `net: configured` ✓ —— **`m7642-net` 终于在标准 rc 里跑起来了**。

## ★★ 标准顺序 + 三个时序发现（2026-12-05 15:1x，全部实测）

`/init` 里把**挂根分区提到一切之前**（标准 initramfs 顺序），`switch_root` 立刻发生：

```
11.9 S: root: mounted, switch_root into /data/local/root     ← 原来 31.8 s
12.5 S: sysv: handing PID 1 to /sbin/init
21.6 R: net: eth0 present                                     ← rc 里等到设备出现
31.9 R: net: link up / carrier=1                             ← 见下
```

**⟹ `sw_reset()` 一次都没有发生**（`dmesg | grep -c "handover: sw_reset"` = **0**）✓
**⟹ 那"约 2 分钟失联"随之消失** ✓：连续在线 245 s、再等 3 分钟后仍在线，`/` 仍是 rw ✓

一路上靠实测定位的三个时序点（都写进脚本注释了）：

| 发现 | 后果 | 修法 |
|---|---|---|
| netdev 出现后**立刻** up | `<NO-CARRIER,…UP>`，30 s 也等不到 carrier（boot 659/660）| **先 `sleep 10`** 让厂方驱动的链路建立跑完 |
| up 之后不等 carrier | 有地址但发不出去 | 轮询 `/sys/class/net/eth0/carrier` 直到 1 |
| `ip link set up` 后仍显示 DOWN | 之前 /init 用 `SIOCSIFFLAGS`+`IFF_RUNNING` | 重试直到 `,UP` 出现在 `ip -br link` 里 |

## 两个已知未决

1. **`rc 2` 不执行 `S05m7642-net`** ✗ —— 同一目录下 `S05ssh` 正常执行（sshd 的 PPID=1），
   顺序重跑（`CONCURRENCY=none /etc/init.d/rc 2`）也只看到 sshd/`m7642-regdom`/`m7642-wifi`，
   **完全没提到我们的脚本** ⟹ 需要读 `/usr/lib/init/rc` 的列举逻辑，看它按什么条件跳过。
   （`rcS.d`/`rc2.d` 本身确实在工作：`/run/runlevel`、`/run/sendsigs.omit.d` 都在 ✓）
2. ~~自制脚本没被执行的疑问~~ —— 已作废：那两处"看不到"分别是 usrmerge 的绝对符号链接
   （从 Android 里解析到 Android 自己的 `/lib`）和 `tail` 截断造成的误判，不是脚本问题。

3. ~~**约 2 分钟后失联**~~ —— **已解决** ✓：把挂根提到最前面、`switch_root` 立刻发生之后，
   `sw_reset()` 这条路径根本走不到（计数 0）。下面两次失败尝试留作记录：
   * ① 在 handover 处用 `/data/local/root/.m7642-switch-root` 做守卫 ⟹ **无效** ✗：
     那个时刻（18.3 s）`/data` **还没挂载**，`access()` 必然失败（黑匣子 boot 655 仍打印
     `handover: sw_reset now`）。
   * ② 把 eth0 检查改成"等设备出现（最多 30 s）" ⟹ **更糟** ✗：那次启动根本没进 Debian，
     已回退（回退后立刻恢复进 Debian，15:1x 复验 ✓）。
   ⟹ 下一次要么把 `/data` 的挂载提到 eth0 检查**之前**（标记就能读到），
   要么用 cmdline 开关而不是文件标记来判定"这次是要进 Debian"。
