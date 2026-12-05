# base003 上机验收

> base003 相对 base002 只多了两件事：**`/init` 把挂根分区提到一切探测之前**（标准 initramfs 顺序），
> 以及 bblog 的三条黑匣子通道修复。Debian 侧的标准件（`sysvinit-core`/`sysv-rc`/`initscripts`）
> **用 apt 装**，不入库；我们自己的只有 `Documentation/mstar/m7642/boot-sysvinit/` 里的
> `m7642-net` 与 `init.m7642`。

1. `tools/host/ws.sh image <ws>`（或 `reproduce.sh` 产物自行打包）
2. 装到板子：adb push → `cp` 到 `/data/local/root/boot/our.img` → 写 `boot-recovery` → 断电上电
3. `tools/host/wait-boot.sh 240` 期望输出 `debian 192.168.10.61`
4. `ssh root@192.168.10.61 'head -1 /etc/debian_version; mount|grep " / "; ip -br addr|grep eth0'`
   期望：`13.8`、**`/dev/mmcblk0p26 on / type ext4 (rw,...)`**（base002 的判据从 ro 改成 rw ✓）、`eth0` 有 IPv4

判据（与 `BASELINE-STANDARD.md` §4 对应）：G3 `tramp_at`、G5 `init` md5、G6 上机进 Debian，**外加 G7 rw**：

5. **rw 判据（base002 新增）**
   ```
   ssh root@192.168.10.61 'mount | grep " / "; echo x > /tmp/rwtest && sync && cat /tmp/rwtest'
   ```
   期望 `/dev/mmcblk0p26 on / type ext4 (rw,...)` 且写文件成功 ✓
6. **挂载判据**：`cat /proc/mounts | grep -E " /dev | /run | /proc "` 里
   `/dev` 只有**一处** devtmpfs、`/run` 是 `tmpfs ... mode=0755`、`/dev/pts` 是 devpts
