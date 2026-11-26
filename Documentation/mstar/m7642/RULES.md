# RULES.md — 动手前的硬约束

> 极短、只写"怎么做/不许做什么"。历史与原因见 `baseline.md`、`USB-WIFI-HANDOFF.md`。

## 一、跑我们的镜像

- **只用 `adb reboot recovery`**（2026-11-26 实测 4/4 成功）。BCB 路线（`run-bcb.sh`）当天三次全挂，
  未复验前**不得当判据**。
- 一条命令：`tools/host/run-image.sh <tag>`（刷写→全槽校验→启动→读回→VERDICT）。
- 迭代时用 `FAST=1 WAIT_S=150 tools/host/run-image.sh <tag>`：只校验槽前 4 MiB（省 ~25 s），
  且挂死只等 150 s 而不是 430 s。**结论性的一跑要关掉 FAST**（整槽校验）。
- 健康一轮 ≈ 55 s（FAST）/ 90 s（全校验）；挂死一轮 = WAIT_S + 下一次开头的断电恢复（~40 s）。
- 当前基线：`bl1`（裸内核）/ `bl2`（MT7663 枚举），见 `BASELINES.md`。

## 二、电源与恢复

断电 **10 s** → 上电 → **3 s** → 红外 `POWER`。Android 约 35–40 s 到 `boot_completed`，
adb 约 100 s 内可用。`adb reboot` 会进待机，需 `socket.sh wake`。

## 三、adb

- 每个 adb 步骤前：`kill-server` → `start-server` → `connect`。
- 读回空 ≠ 失败，**重试 3 次**。
- 推送先验**文件大小**，再验 md5。
- **同一时刻只允许一个 adb 操作者**（`run-image.sh` 用 pidfile 串行化）。

## 四、判据

- 判定读 **报告页 `0x23081000`**（`magic "M764"`）+ **日志页 `0x23082000`**（长度在报告页 `+0x20`），
  工具：`probes/probeRW`（`op=r32`；用 **toybox `rmmod`**，busybox 的 rmmod 在这台机器上坏）。
- 镜像写盘用 **`/vendor/bin/busybox dd`** 并检查 `bytes`；toybox `dd` 会静默不写。
- **不要用 `reboot()` 当"真"分支**（`device_shutdown`→`FLUSH_CACHE` 会挂死）；用 `panic`
  （`panic=10` + `/proc/sysrq-trigger`），交接由 tramp 完成。
- **不要用 `/dev/mem` 读寄存器窗口**；用 `probeRW`。
- **每个结论至少两跑**：同一镜像会时通时挂，单次"挂住"不算证据。

## 五、构建

- 只用 `tools/host/build-image.sh linux-735-base <tag>`：它删 `.dtb`+`m7642-dtb.o`、`pipefail`、
  `dtbs` 失败即中止（否则 `make` 会用旧 DTB 编出新内核）。
- 配置必须含 `CONFIG_DEVMEM=y`、`CONFIG_MAGIC_SYSRQ=y`、`CONFIG_DEVTMPFS=y`、内建 initramfs，
  否则现象等同"内核挂住"。
- 厂内核模块：`export PATH=$HOME/coding/m7642-build/toolchain/gcc13/bin:$PATH`，然后
  `make -C kernel/mstar-4.9 M=<dir> ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- modules`。

## 六、机器

- 路径全在 `~/coding`；adb 在 `~/coding/m7642/tools/tv/adb/platform-tools/adb`（旧 `~/Debian` 已删）。
- 功率读数会失效（读到 0 W 但设备在跑）：不是唯一判据。
- 后台任务输出**不要接 `tail`**（缓冲到结束才出），用 `tee` 到文件。

## 六·补、本轮新增的两条硬约束

- **initramfs 不许放固件**：把 mt7663 的两个 .bin（720 KiB）放进
  `initramfs/lib/firmware/` 会让内核在 `/init` 之前挂死（同代码同 config，
  移出去立刻恢复）。固件用 `CONFIG_EXTRA_FIRMWARE` 编进内核。
- **不要在 timer/软中断里 `panic()`**：tramp 交接要整块切世界（TTBR/TCR），只能在进程上下文；
  从 timer 里 panic 会把盒子挂死（那次提交已 revert，见 BASELINES.md）。

## 七、已知未解

1. 我们内核写 eMMC 不落盘（`FLUSH_CACHE` 完成判定未修）。
2. `ramoops` 内核侧三段已验证，Android 不导出。
3. **USB WiFi（MT7663）**：**已枚举成功**（基线 bl2，`idVendor=0e8d idProduct=7663`）；
   仍未解的两项：① 这颗 UHC 不拉中断线（靠 2 ms 轮询代偿）；② WiFi 驱动（mt7615）未跑通。
   见 `USB-WIFI-HANDOFF.md` 第五节。
