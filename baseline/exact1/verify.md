# exact1 上机验收

1. `tools/host/build-image.sh linux-735-net exact1`（或 `reproduce.sh` 产物自行打包）
2. 装到板子：adb push → `cp` 到 `/data/local/root/boot/our.img` → 写 `boot-recovery` → 断电上电
3. `tools/host/wait-boot.sh 240` 期望输出 `debian 192.168.10.61`
4. `ssh root@192.168.10.61 'head -1 /etc/debian_version; mount|grep " / "; ip -br addr|grep eth0'`
   期望：`13.8`、`/dev/mmcblk0p26 on / type ext4 (ro,...,norecovery)`、`eth0` 有 IPv4

判据（与 `BASELINE-STANDARD.md` §4 对应）：G3 `tramp_at 0x68cc00`、G5 `init` md5 `eae713ad638b`、G6 上机进 Debian。
