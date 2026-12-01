# 存档：用「recovery 槽 + BCB」跑镜像（2026-11-26 → 2026-12-01，已被"从文件启动"取代）

> **这是唯一保留旧做法的地方。** 其它文档里凡写"跑镜像"的流程，一律以
> [RULES.md](../RULES.md) §1 的 `tools/host/boot-file.sh` 为准。
>
> 为什么还要留：① 历史镜像台账（`BASELINES.md`、`UPSTREAM.md`）里的每一发都是这样跑的，查记录时要能看懂；
> ② **U 盘救砖会重写 mboot env**，把 `recoverycmd` 恢复成原厂写法 ⟹ 这条路是唯一"不依赖我们改过的 env"的入场方式；
> ③ 它记录了"为什么会走到换方案"的实测代价。

## 1 旧流程（原文，RULES §1 的 2026-11-26 版）

- `tools/host/run-image.sh <tag>`：push → **busybox dd**（toybox dd 会静默不写）→ 槽校验 →
  `adb reboot recovery` → 交接收回 → `probeRW` 读回。
- 迭代用 `FAST=1 WAIT_S=150`；**结论性的一跑关掉 FAST**（整槽校验）。
- 判据只有两条：报告页 `M764` 魔数 + 日志页长度；**`Run /init as init process`** 才算到用户态。
- 每发收尾会自动 `clear-bcb.sh`；若中途失败（没读回），手动补一次。

镜像被写进 **recovery 槽（p7）**；BCB（`misc` 分区的 `boot-recovery`）决定这一次从哪个槽启动。

## 2 旧流程的三条硬约束（换掉它的原因）

| 约束 | 实测代价 |
|---|---|
| recovery 槽被我们的镜像占着，**Android 还会把它恢复成原厂 recovery** | 每次实验都要重新刷 32 MiB |
| BCB **非消费式**：`boot-recovery` 写进 `misc` 后每次开机都进 recovery ⟹ 镜像挂了 = 锁死 | 2026-12-01 一次写错偏移/没清，卡在原厂 recovery，只能 U 盘救砖 |
| `boot` / `recovery` 都是**单向车道**，刷坏了按电源键只是重播同一段 | 一次坏镜像 = 6–8 min + 一次可能的救砖 |

那一阵的典型一发：`run-image.sh wifi227` ≈ 6–8 min（其中 32 MiB 原始槽写占大头），
而"我们的内核"只能待在那一个槽里。

## 3 现在的做法（RULES §1）

```sh
tools/host/build-image.sh linux-735-net wifiNNN     # 10 s
tools/host/boot-file.sh wifiNNN                     # 2–3 min：放 /boot/our.img → 打 BCB → 切插座
tools/host/test-file-boot.sh all                    # 动过 env / 启动链之后跑，必须全绿
```

`mboot` 是 U-Boot 同族（`ext4load`/`setenv`/`saveenv`/`itest`/`bootm`/`bootdelay`），所以
`recoverycmd` 直接从 userdata 的 ext4 文件加载镜像，`bootcmd` 一个字不动：

```
mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000
```

| | 旧（recovery 槽） | 新（文件启动） |
|---|---|---|
| recovery 槽 | 被我们占着 | **永远是原厂** |
| 换内核 | 32 MiB 原始槽写 | `cp` 一个文件 |
| 坏镜像代价 | 卡住 / 锁死 / 救砖 | **同一次上电就回 Android**（实测，0 次额外上电） |
| 观测通道 | probeRW 读 DRAM 报告页（`M764`） | ssh 进 Debian 直接 dmesg + debugfs |

## 4 旧流程里**仍然有效**的部分（别丢）

- **电源纪律**：断电 **10 s** → 上电 → **3 s** → 红外 `POWER`，**一次**。IR 是 toggle，
  连按会把自己刚起来的机器关掉（2026-12-01 19:1x 就这样把箱子弄丢过一次）。
- **等待窗口**：起来约 55–60 s；**120 s 没起来判 ❌**，不要长等。
- **禁止 sysrq 软复位**：不 umount、不等写缓存，三次把设备送进「logo → 3 秒 → 待机」。
- **不要反复"按一下看看"**：回待机 = PM51 切电 = 硬断电，会伤 `/data`；
  判"卡在哪一步"用插座功率（logo ≈ 11.5 W）和 ping，不要用 IR 试错。
- **救砖**：U 盘根目录只放一个 `V8-T652T03-LF1V147.bin`，**关机状态按住机身电源键**插电 10–15 s；
  救完 `MstarUpgrade_complete` 补 1，并且**必须重做 env**（`set-env-rec.sh` 或
  `tools/host/boot-file.sh --env`）。
- **`clear-bcb.sh`（Android 侧）仍然有用**：它只是"确认 `misc` 前 32 字节是零"。
- 任何走了 BCB 的启动之后，`misc` 都应当已经被 `mmc erase.p misc` 清掉；若不是零，说明
  那次启动没跑 `recoverycmd`，要查 env。
