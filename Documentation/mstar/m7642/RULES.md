# RULES.md — 动手前必读（10 行硬约束）

> 这份文件存在的唯一原因：长会话被压缩后，我会忘记下面这些**用失败换来的硬约束**，
> 然后重复踩坑、浪费设备时间。**每次要碰设备（adb / 烧写 / 断电）之前，先读这一页。**
> 不要把它合并进别的文档，不要摘要它，保持短。

## 一、跑我们的镜像：路线（2026-11-26 11:2x **实测更正**）

**用 `adb reboot recovery`。** 实测（11:23，镜像 `m7642-klog.img` `1a26bcfe…`）：
刷写全 md5 校验通过 → `adb reboot recovery` → **约 40 秒后 Android 正常回来** →
报告页 `0x23081000` = `magic "M764"`、`ver=3`、`len=0x1ae0`，日志页 `0x23082000` 是
**我们内核的 dmesg**（`#16 SMP PREEMPT Wed Nov 25 05:23:10`，含 `Run /init as init process`）
⟹ 我们的内核确实跑到用户态并把 dmesg 交接给厂内核，厂内核继续正常启动。**这就是基线。**

**BCB 路线（`tools/host/run-bcb.sh`）现在不要用。** 同日同机：`pctl` / `cbase`（干净配置）
/ `green` 三次走 BCB 全部"不回来"（6 分钟无 adb、功率恒定 76 W）。原因未查清，
**在它自己被复验通过之前，它不能当判据**。

旧规则"`adb reboot recovery` 是坏的"来自 §36.26，已被 §36.27 和今天这次实测推翻：
Android 还原 recovery 槽发生在**我们内核跑完之后**，不影响本次启动。

## 二、电源与恢复时序（最短）

断电 **10 秒** → 上电 → **等 3 秒** → 红外 `POWER`。
Android 恢复约 **49–97 秒**；adb 要 **~100 秒**后才应答。

## 三、adb 是"会撒谎"的通道

- 每个 adb 步骤前：`kill-server` → `start-server` → `connect`，**不是只 connect**。
- 读回空 ≠ 失败，**必须重试**（3 次）。
- 推送要先用 **文件大小** 判定，再用 md5；失败要重推，不是只看 md5。
- **同一时刻只允许一个 adb 操作者** —— 包括"我自己顺手直查一下"。并发会互相 kill-server。

## 四、判据

- **不要用 `reboot()` 当"真"分支**：它走 `device_shutdown()` → `mmc_shutdown()` →
  `FLUSH_CACHE`，在这颗控制器上会挂死（取决于 eMMC 卡状态，所以时好时坏）。
  用 **panic**：`echo 10 > /proc/sys/kernel/panic` + `echo c > /proc/sysrq-trigger`，
  走 `emergency_restart()`，不经过 `device_shutdown`。
- **不要用 `/dev/mem` 读寄存器窗口**（如 `0x1f202600`）——会挂总线。
  `/dev/mem` 只能用于已知是内存的地址。
- **结论等脚本判定**，不要中途看功率/看一次 adb 就下"挂了"的结论。
- **读回报告页/日志页**（`0x23081000` / `0x23082000`，经 `probeRW.ko`）：模块的工作全在
  `module_exit`，而 **`busybox rmmod` 在这台机器上是坏的**（`chdir(/lib/modules)`），
  失败就静默不写文件 ⟹ **必须用 `/system/bin/rmmod`（toybox）**。配方见 [baseline.md](baseline.md)。

## 五、构建

- DTB 是 **`.incbin` 编进内核**的（`CONFIG_MSTAR_M7642_BUILTIN_DTB=y`，走
  `arch/arm64/kernel/m7642-dtb.o`）。改 DTS 后**必须删 `m7642-dtb.o`**，
  并且**先 `make dtbs`，再 `make vmlinux Image`**（同一条 make 里会抢跑）。
- `mk-multi.sh` 必须显式给 `PANIC_DUMP_VA`（否则报错）。

## 六、机器与工具

- 功率读数会失效（读到 `0 W` 但设备在跑）→ 不能当唯一判据。
- `pgrep -f`/`pkill -f` **会匹配到执行它的那条命令行**，把自己杀掉。
  用括号正则（`runon[e][.]sh`）并排除 `$$`。
- 宿主机休眠/关机打断一切后台作业，恢复后**残留脚本会继续抢设备**，先按 pid 清干净。
- adb 走 **WiFi**：Android 的 WiFi 没关联时 adb 和 ping **同时全灭**，不代表设备死了。

## 七、当前已知未解问题（别反复重推）

1. **我们的内核写 eMMC 不落盘**（`O_DIRECT` 同启动内读回一致，跨重启丢失）；
   Android 写同一 LBA 能保留。唯一坏的环节是 `FLUSH_CACHE` 的完成判定，未修好。
2. **`ramoops` 内核侧三层已验证通过**（probe 成功、console 收数据、写入落地），
   但 Android 不导出（`/sys/fs/pstore` 始终为空）。
3. **WiFi 缺 MStar EHCI 的 PHY 上电序列**；DT 与 `split-registers` 已就绪，
   `drivers/phy/mstar/` 的移植在调试中（PHY 序列一跑就挂，原因未定）。
