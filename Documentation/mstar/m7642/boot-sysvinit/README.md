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

## 三个已知未决

1. **`rc 2` 不执行 `S05m7642-net`** ✗ —— 同一目录下 `S05ssh` 正常执行（sshd 的 PPID=1），
   顺序重跑（`CONCURRENCY=none /etc/init.d/rc 2`）也只看到 sshd/`m7642-regdom`/`m7642-wifi`，
   **完全没提到我们的脚本** ⟹ 需要读 `/usr/lib/init/rc` 的列举逻辑，看它按什么条件跳过。
   （`rcS.d`/`rc2.d` 本身确实在工作：`/run/runlevel`、`/run/sendsigs.omit.d` 都在 ✓）
2. ~~`/etc/m7642/sysinit.sh` / `runlevel2.sh` 的日志查不到~~（已降级为 fallback，不再接线）
3. （`0` 条），
   `/run` 里也没有 `udev` 起来 ⟹ 这两个脚本**可能没被 sysvinit 执行**；而 eth0 的地址来自
   initramfs 的 `SIOCSIFADDR`、sshd 又是谁起的还没定。要么 sysvinit 没跑 `si`/`l2`，要么
   脚本执行了但 `echo > /dev/kmsg` 被限流。**下一步：在脚本里改用可验证的落点**（写 `/run/` 下的标记文件）。
4. **约 2 分钟后失联**：`/init` 的 handover 分支在 18.5 s 调过 `sw_reset()`（"didn't take"），
   可能异步生效。**下一步：switch-root 分支存在时，整段跳过 handover/sw_reset。**
