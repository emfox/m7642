# 基线：最后一个"确定能跑"的内核与环境（2026-11-26 11:23 实测确认）

> 这份文件的作用：给所有后续工作一个**已经被实测证明能跑**的起点。
> 在此之前（11-26 全天）所有"挂住"的判定都是**假阴性**，因为它们没有对照、也没有验证过通道。
> 读这份文件 + [RULES.md](RULES.md) 就够开工了。

## 一、基线是什么（三个冻结的物证）

| 项 | 值 |
|---|---|
| 镜像 | `~/Debian/m7642-build/out/m7642-klog.img`，大小 33 554 432 B，**md5 `1a26bcfeb43321a4812b0d7f192db2a9`** |
| 同一镜像的副本 | `m7642-fbdbg.img`（md5 相同，2026-11-25 05:25） |
| 内核 | `Linux 7.3.5+` **`#16 SMP PREEMPT Wed Nov 25 05:23:10 CST 2026`**，`linux-735-ir` 构建树 |
| 容器 | `ANDROID!`，kernel_addr `0x20280000`，ramdisk_size 0（initramfs 内建在内核里） |
| `/init` | 读 `syslog(READ_ALL)` → 写到 PA `0x23082000`（长度写进报告页 `0x23081000` 偏移 32）→ SysRq 崩溃 → panic 探针把控制权交给**厂内核**，厂内核继续正常启动 Android |

这就是用户说的"把 dmesg 从新内核交接给厂内核继续正常启动的那个版本"。

## 二、怎么跑（唯一的可靠路线）

**一条命令：`tools/host/run-image.sh <tag>`** —— 刷写（推送 md5 → busybox dd → 全槽 md5）
→ `adb reboot recovery` → 等返回 → 读回报告页与日志页 → 打印判定。
2026-11-26 11:29 用它跑 `klog`：**RETURNED +20 s，magic=M764，dmesg 6880 字节，判定 RAN**
（同一天 11:24 手工跑过一次，结果一致 ⟹ 可重复 2/2）。

```
flash: 推送 → md5 → busybox dd conv=notrunc → sync → 读回**全镜像** md5
boot : adb reboot recovery
等   : ~20–40 秒（实测 11:23:45 → 11:24:24；11:29:10 → 11:29:43）
```

- **不要用 toybox 的 `dd`**：`dd if=… of=/dev/block/by-name/recovery bs=4096 conv=notrunc`
  返回成功但**一个字节都没写**（槽 md5 仍是厂值 `7c2f467b…`），2026-11-26 11:28 实测。
  必须 `/vendor/bin/busybox dd` 并检查它打印的 `bytes`。
- **不要用 BCB 路线**（`run-bcb.sh`）：同一天同机器，`pctl` / `cbase` / `green` 三次走 BCB
  全部不回来（6 分钟无 adb、功率恒定 76 W）。原因未查清。
- Android 在**它自己启动之后**会把 recovery 槽还原成厂内镜像 `7c2f467b…`（本次再次确认）。
  这发生在我们的内核跑完之后，**不影响本次启动**（§36.27 + 今天实测）。

## 三、怎么把数据读回来（这条链有三个坑）

```bash
# 报告页
insmod /data/local/tmp/probeRW.ko addr=0x23081000 len=0x40 op=r
rmmod probeRW                      # ← 必须是 toybox 的 rmmod
cat /data/local/tmp/probeRW.out
# 日志页（长度取报告页偏移 0x20）
insmod /data/local/tmp/probeRW.ko addr=0x23082000 len=0x1ae0 op=r
rmmod probeRW ; cat /data/local/tmp/probeRW.out
```

1. **`busybox rmmod` 是坏的**：报 `rmmod: chdir(/lib/modules): No such file or directory`，
   而 `probeRW` 的工作全在 `module_exit` 里 ⟹ rmmod 失败 = 什么都不写、`probeRW.out` 不存在。
   **必须用 `/system/bin/rmmod`（toybox）**。今天这条让第一轮读回整个落空。
2. `probeRW.ko` 用 `insmod` 加载后若没成功卸载，下次 `insmod` 会报 `File exists`；
   先 `rmmod` 一次再插。
3. 地址在线的线性映射区（`pfn_valid` 为真），模块会打印 `linear alias`，属正常。

工具：`~/.work/rw.sh <addr> <len> <out>`（本会话里写的封装，随时可搬进 `tools/host/`）。

## 四、实测证据（2026-11-26 11:24）

报告页 `0x23081000`：

```
0000000023081000: 34 36 37 4d 03 00 00 00 ...   magic="M764" ver=3
0000000023081020: e0 1a 00 00 ...               len=0x1ae0=6878 字节
```

日志页 `0x23082000`（6878 字节，98 行）开头与结尾：

```
<5> Linux version 7.3.5+ ... #16 SMP PREEMPT Wed Nov 25 05:23:10 CST 2026
<6> Machine model: TCL 65S535D Pro
<5> Kernel command line: console=tty0 console=ttyS0,115200n8 earlycon ignore_loglevel
    fbcon=nodefer maxcpus=1 ramoops.mem_address=0x42300000 ...
<3> eMMC: no SD 1006
<6> Freeing unused kernel memory: 1280K
<6> Run /init as init process
```

**这三行只可能来自我们的内核**，厂内核不会打印 `#16 ... 05:23:10`（那是我们的构建号），
也不会打印 `eMMC: no SD 1006`（厂 4.9 的 mstar_mci 没有这句）。⟹ 用户态到达、交接成立。

## 五、设备与环境事实（今天量的）

| 事实 | 值 |
|---|---|
| Android | 9，`sys.boot_completed=1`，adb over WiFi `192.168.10.60:5555` |
| recovery 分区 | `mmcblk0p7`，65536 扇区 = **33 554 432 B**（正好等于镜像大小） |
| boot / misc | p8 65536 扇区 / p6 16384 扇区（misc = 8 MiB） |
| 冷启恢复 | `socket.sh recover` = 断电 10 s → 上电 → 3 s → 红外 POWER ✓（今天 3 次都成功，约 30–40 s 到 adb） |
| 插座 | did `2188570626`「电视插座」；功率读数会间歇读到空/0，不能当唯一判据 |
| Android 启动耗时 | ~35–40 s 到 `boot_completed`（不是 100 s） |
| `/data/local/tmp` | 已堆积 ~3.7 GB 旧镜像，推送失败时先怀疑空间 |

## 六、还没解决的（不要当成已经知道）

1. **BCB 路线为什么挂** —— 三次全部不回来，且 `cbase` 是干净配置。未查。
2. **11-26 全天的"挂住"结论全部作废**：都用的 `adb reboot recovery`，但每次都是
   判据窗口/并发 adb/读回失败叠加出来的假阴性。要重测。
3. `ramoops` 通道（`0x42300000` vs Android 的 `0x41900000`）未打通；但**现在有 dmesg 通道了**，
   优先级下降。
