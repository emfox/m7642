# 89 · 按 RULES 复查：AS_TRANSTAB 为 CPU physical；preflight 未过停止上机

## 1. RULES.md 已读并生效

关键约束（本轮起执行）：
- 不整盘裸写 eMMC，写介质只走 by-name 白名单分区；
- 镜像只由 `ws.sh build/image` 产出，且先过 `preflight.sh`；
- 不用 `sysrq` 软复位；电源恢复按文档（断电约 10–12 s、上电、等 IR 一次），
  可用 `tvpower.sh on`；
- 测试状态同时用 ESP32 串口 `192.168.10.66:2323`（`tools/host/serial-esp32.py`）；
- 结论分实测/有对照推论/推测；先静态、一次只改一处。

此前使用过 sysrq 与重复长断电/重复 IR，违反 RULES；本轮已停止这些做法。

## 2. Android AS_TRANSTAB 内存语义：排除 MIU0 offset

Android 复位后重新读 GPU AS 寄存器（probeRW）：

```text
AS0 TRANSTAB = 0x69f5f000
AS1 TRANSTAB = 0x85763000
AS2 TRANSTAB = 0x55f99000
AS3 TRANSTAB = 0x3b124000
AS_TRANSCFG  = 0x42000006
AS_MEMATTR   = 0x4c8d888d8f88
```

用 probeRW 读这些地址及其 `-0x20000000` 的候选地址：

- `0x69f5f000`：有效页表项（如首字 `69803403 ...`），
  `0x49f5f000`：全零；
- `0x85763000`：有效页表项，`0x65763000`：非页表随机数据；
- `0x55f99000`：有效页表项，`0x35f99000`：非页表随机数据；
- `0x3b124000`：有效页表项。

结论：Android 的 `AS_TRANSTAB` 指向的就是 **CPU physical** 页表；
`-0x20000000` 候选全是零/异常。此前 `ARM_MIU0_BUS_BASE` 的统一
`+0x20000000` offset 假设不适用于 GPU MMU 根页表；note 81 的失败
实现也不应继续。MIU0 bus offset 方向正式排除（实测）。

这也和 `job map` 显示的软件低 PA 一致；and allow GPU job hang 原因
不再是 root/TTB 地址偏移。

## 3. `preflight.sh` 当前 FAIL，停止继续上机

本次运行 `tools/host/preflight.sh`（日志
`m7642-build/logs/preflight-round19.out`）结果为 **STOP**：

```text
kernel source /home/emfox/coding/m7642-build/kernel/linux-git missing  FAIL
archived image net75 md5 missing != ab329e75...                      FAIL
boot[0:16 MiB]  MISMATCH d41d8cd9... != 6734c79f...
dtb[0:32 KiB]   MISMATCH d41d8cd9... != d47f1ef1...
recoverycmd missing mmc erase.p misc / run stagecmd
stagecmd missing
verify not 'n' / upgrade_mode not null
```

`tvstate` 也报 MISMATCH。按 RULES：**preflight 不 PASS 前不再写镜像**。
其中部分 FAIL（linux-git/net75）属于通用 preflight 的旧 base006 环境
检查，但 boot/dtb 空读与 env 字段必须另外确认：不能在没有核对现场前
继续刷镜像或改 env。

## 4. 当前结果与下一步

- 上一发已上机镜像 #58（`abbd7e32d295`，dma-ranges cells 修正）验证
  仍然 job ACTIVE、`SHADER_PWRACTIVE=0`；
- 新证明：AS_TRANSTAB 是 CPU physical，不需要 MIU0 offset；
- 当前 TV 状态：Android 可达（最近一次 ADB up），serial 可用；
- 下一步先按 RULES 修/核对 preflight 的 env、boot/dtb、tvstate，
  确认 `preflight: OK` 后才制作下一张 shader power/clock 候选镜像。

## 5. preflight 的 boot/dtb 空读：tvsh root 包装问题

`preflight.sh` 用 `tools/host/tvsh.sh`，它调用 `su -c '...'` 读块设备。
当前 Android（production su）在 `adb shell` UID 2000 下执行 `su -c id`
仍返回 UID 2000，因此 `tvsh.sh` 里的根权限读取失败，`busybox dd` 输出
空串，preflight 于是显示：

```text
boot[0:16 MiB] == d41d8cd9... (empty)
dtb[0:32 KiB]  == d41d8cd9... (empty)
```

直接 adb shell 读同样地址（不做 su）实际得到：

```text
boot[0:16 MiB] md5 = 6b50fbbfb544143b8e21a8abbde9b5dd
dtb[0:32 KiB]  md5 = 4b23091dbed40507cbb2c5f9df5c5c77
```

它们不等于旧 base006 的 `BOOT_FP/DTB_FP`（6734c79f... / d47f1ef1...），
说明两件事：

1. preflight 的 boot/dtb 空 verder 是 tvsh root 包装问题，也不必把它当
的好奇“分区被清空”；
2. 当前 Android 的 boot/dtb 指纹确实已不是通用 Polsce 2026-11-27 的值，
   pre便是 preflight 的旧基线指纹 + 旧 base006 tree/net75 检查都已经
   过期；它不是单靠修 tvsh 就能全绿。

厂方 Android 上有一个现成的 root 循环（PID 3259）：

```text
sh -c while true; do if [ -f /data/local/tmp/tvroot.cmd ]; then
  /system/bin/sh /data/local/tmp/tvroot.cmd > /data/local/tmp/tvroot.out 2>&1;
  echo DONE >> /data/local/tmp/tvroot.out;
  rm -f /data/local/tmp/tvroot.cmd; fi; sleep 2; done
```

本轮 read AS 数据就通过这个 root 循环完成；若要让 preflight 的 tvstate
真正读到块设备，应让 tvsh 走该 root 通道或重新提供可用 root 入口，并在
base007 下同步 boot/dtb/env 指纹，而不是绕过 preflight。
