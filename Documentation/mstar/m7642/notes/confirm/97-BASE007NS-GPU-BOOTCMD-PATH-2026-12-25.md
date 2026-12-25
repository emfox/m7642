# 97 · base007-ns：bootcmd（boot 槽正常启动路）仍不能启动 GPU job

## 1. 试验方法

为了验证 “MStar mboot 的 bootcmd 正常启动路径会经过显示/GPU 初始化，而
recoverycmd 不会” 的假设，按 RULES 的 boot 槽路线：

- `python3 tools/host/mk-bootslot.py base007ns` 生成
  `out/bootslot-base007ns.img`（含 #72 内核 + stock ANDROID! 头 + +0xFA0000
  entry stub），md5 `f5d9badb7c401659c94b8f3fc49befce`；
- 先备份 TV 当前 p8：32 MiB，md5 `6272b10dcaf5e9efa40491d87f2c1289`，
  与 `backups/partitions/boot-stock-backup.bin` 相同；
- preflight PASS 后写入 `/dev/mmcblk0p8`（by-name 分区，非整盘），
  回读 16,388,096 字节 md5 = `f5d9badb7c401659c94b8f3fc49befce`；
- 断电/上电/IR 正常启动，并同时抓 ESP32 串口。

## 2. 正常启动路现场

串口抓到 U-Boot 正常 `bootcmd` 路径：

```text
U-Boot 2011.06 ...
[Booting] mstar_send_magic_ATF 479
Linux version 7.4.0+ ... #72 SMP PREEMPT Fri Dec 25 08:41:58 CST 2026
```

SSH 确认运行 `#72`。因此内核确实通过 boot 槽正常启动。

## 3. GPU 结果

在 boot 槽正常启动的 #72 上运行同样的 GPU 测试，仍然：

```text
gpu sched timeout, config=0x3b00 / 0x3301, status=0x8 ACTIVE
GPU_INT raw=0x600 stat=0x0
JOB_INT raw=0x0 stat=0x0 jsstate=0x0 JS_CMD=0x0
pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
job map PA 低 4GB
```

因此 bootcmd 正常启动路径（mboot display/init 阶段）不能修复 GPU job
ACTIVE；不是 recoverycmd 启动路径导致的 GPU 差异。

## 4. 已恢复现场

- 立即把 stock p8 写回 `/dev/mmcblk0p8`，回读 md5 =
  `6272b10dcaf5e9efa40491d87f2c1289`，与 stock backup 相同；
- 随后正常 powercycle，TV 回到 Android；
- 当前 TV 为 Android `sys.boot_completed=1`，p8 已恢复；p26 仍保留 #72
  候选镜像（尚未切回 recovery 启动路，但 boot 槽不再被占用）。
