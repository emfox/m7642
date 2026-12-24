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
