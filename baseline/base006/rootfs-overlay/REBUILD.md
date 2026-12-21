# 重建 base006 的 Debian 根

base005/base006 的 `/data/local/root` 是 p26 上的 Debian 根，不由 kernel
镜像携带。整机包或误操作清空它之后，按下面的顺序重建。

## 输入

- rootfs tarball：`/home/emfox/coding/m7642-build/debian-arm64/rootfs-trixie.tar`
  - Debian 13.8 (trixie), arm64
  - 206,589,440 bytes, md5 `90c2b1f335658b4adfb57f6d12c5a974`
- overlay：本目录（含 `etc/`、`sbin/`、`root/.ssh/authorized_keys`、
  `.m7642-switch-root`）

## Android 上重建

先在 Android 上准备两个 tar 包并推到 `/data/local/tmp`：

```sh
tar -C baseline/base006/rootfs-overlay -cf /tmp/base006-overlay.tar \
    etc sbin root .m7642-switch-root
adb push /home/emfox/coding/m7642-build/debian-arm64/rootfs-trixie.tar \
    /data/local/tmp/rootfs-trixie.tar
adb push /tmp/base006-overlay.tar /data/local/tmp/base006-overlay.tar
```

注意：`/factory/su -p` 虽然有 euid 0，但没有 CAP_CHOWN，SELinux 也处于
Enforcing；它解出的文件会归 shell(2000)。因此解包后用 `tvroot` init
服务的完整 capabilities 统一 chown。不要先 `rm -rf /data/local/root`
就把 Android 自己的 `/dev` 删掉——先确认没有 `/data/local/root/{dev,proc,sys}`
挂载点。

```sh
# 解包（可以容忍 chown 警告；文件内容已经解出）
adb shell '/factory/su -p -c "sh /data/local/tmp/restore.sh"'
# restore.sh 至少做：
#   find /data/local/root -mindepth 1 -maxdepth 1 -exec rm -rf {} +
#   /system/bin/tar -xf /data/local/tmp/rootfs-trixie.tar -C /data/local/root
#   /system/bin/tar -xf /data/local/tmp/base006-overlay.tar -C /data/local/root

# 修正 owner（tvroot 服务有 CAP_CHOWN；命令超时只是回读超时，服务仍会执行）
tools/tv/tvroot.sh 'chown -R 0:0 /data/local/root; \
    chmod 700 /data/local/root/root/.ssh; \
    chmod 600 /data/local/root/root/.ssh/authorized_keys; \
    chmod 600 /data/local/root/etc/inittab; \
    chmod 644 /data/local/root/.m7642-switch-root; sync'
```

如果 `tvroot.sh` 15 秒回读超时，稍后看
`/data/local/tmp/tvroot.out` 的 `DONE`，不要重复并发 chown。

## 核对

```sh
adb shell '/factory/su -p -c "
  cat /data/local/root/etc/debian_version
  ls -l /data/local/root/sbin/init.m7642
  ls -l /data/local/root/etc/rc2.d/S03ssh
  ls -l /data/local/root/.m7642-switch-root
  ls -l /data/local/root/root/.ssh/authorized_keys
  grep -E \"^(si|T0|l2):\" /data/local/root/etc/inittab
"'
```

期望：`13.8`；`init.m7642` / 符号链接 / marker / key 都在且为 root:root；
inittab 有 `si::sysinit:/etc/m7642/sysinit.sh`、
`l2:2:wait:/etc/m7642/runlevel2.sh` 和 ttyS0 getty。

## 启动 base006

```sh
# 把镜像放进 p26 的根路径，再由 mboot 的 recoverycmd 启动
adb push /home/emfox/coding/m7642-build/out/m7642-b006.img /data/local/tmp/our.img
# /factory/su 没有块设备写权限；BCB 要由 tvroot 写
tools/tv/tvroot.sh 'cp /data/local/tmp/our.img /data/local/root/boot/our.img; \
    sync; printf boot-recovery | /vendor/bin/busybox dd \
    of=/dev/block/by-name/misc bs=1 conv=notrunc; sync'
tools/host/powercycle
```

串口：`/dev/ttyUSB1` 115200 8N1（通道 B）。base006 的 `console=ttyS0...`
使内核日志也走 UART0；`tty0` 仍为 `/dev/console`，ttyS0 getty 允许串口登录。
