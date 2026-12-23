# INCIDENT 2026-12-23 — boot-time ftrace hook in /vendor init

## 恢复完成（2026-12-23 18:40，已关闭）

通过 HDMI2 串口恢复，未写整盘、未清 `/data`：

1. 主机 `/dev/ttyUSB1`（115200 8N1）；冷 powercycle 后在上电阶段向串口持续发 CR，
   进入 U-Boot 控制台 `<< M7642 >>#`。
2. `printenv recoverycmd` 确认仍是文件启动值，执行 `run recoverycmd` 从
   `/local/root/boot/our.img` 启动 Debian（当时是 no-storage 镜像）。
3. Debian 内手动 `insmod /lib/modules/7.4.0+/mstar-fcie.ko`，出现
   `/dev/mmcblk0p1..p26`；确认 `mmcblk0p23` 是 vendor。
4. 将主机备份 `m7642-build/tmp/init.fusion.rc.orig`（md5
   `8e6eaea0a31e2509227591dbcaa60880`）写回 `/vendor/etc/init/init.fusion.rc`，
   `chown 0:0`、`chmod 644`、`sync`、卸载，并重新只读挂载校验 md5；
   `/vendor/etc/boottrace.sh` 不存在。
5. 先试过 Debian `reboot -f`，串口只看到 `AEON_SW_RESET` 后无后续输出；
   改用智能插座 + IR 冷 powercycle 后正常启动 stock Android。
6. 验证：adb `192.168.10.61:5555` 在线；`sys.boot_completed=1`；
   Android 9；`/vendor/etc/init/init.fusion.rc` md5 为
   `8e6eaea0a31e2509227591dbcaa60880`；`/vendor/etc/boottrace.sh` 不存在；ping 通。

恢复日志：
- `m7642-build/logs/serial-uboot-enter-20261223-182938.bin`（进入 U-Boot 控制台）
- `m7642-build/logs/serial-recovercmd-20261223-183121.out`（起 Debian）
- `m7642-build/logs/serial-restore2-20261223-183810/uart.bin`（冷启动 Android）

## 事故时状态（2026-12-23 11:1x；已于 18:40 恢复）

- **板子当时不是 stock Android，Android 无法启动（为上电期 ftrace 修改了 `/vendor/etc/init/init.fusion.rc`）。** 用红外 POWER 开机后，插座功率会升到
  ~79 W（SoC 在跑），约 60 s 后掉回 0 W / 待机；期间 `192.168.10.61` 无 ping、无 adb。
- **没有做过整盘 eMMC 写。** 只在 `/vendor` 上修改了 `/vendor/etc/init/init.fusion.rc`；
  早先放的临时 `/vendor/etc/boottrace.sh` 已在改直接 hook 时删除。
- 米家授权正常：`mihome-ctl` 能读插座开关/功率、发红外；本次事故与授权无关。

## 起因

目标：抓 `MHal_GRAPHIC_InitGopPart`、VOP path、窗口使能、GOP_MUX 等**开机期**调用栈。

1. 先在 `/vendor/etc/init/init.fusion.rc` 的 `on pre-bspko` 里 `exec_start boottrace`，
   服务运行 `/vendor/etc/boottrace.sh`。该 boot 能正常完成（`sys.boot_completed=1`），
   但 ftrace 未被配置，service 的 shell 命令没有产生任何 `/proc/boottime`/ftrace 痕迹；
   原因未定位。
2. 随后改为**直接用 init `write` 命令**在 `on pre-bspko` 里配置 ftrace（在启动
   `vendor.hwcomposer` / `surfaceflinger` 之前）。boot 后即无法启动：上电约 60 s 后回待机。
   直接 hook 文件 md5 `f91212b3975e41fd32056014b9ae2a24`。
3. 原因尚未证实；最可能是 init 阶段写 ftrace（尤其 filter/current_tracer）停顿或导致
   后续 init 无法继续。此前采用同组 write 的 shell 测试本身能跑，说明不能在 init
   `pre-bspko` 这个早期点直接验证。

## 文件与备份

- 被改：`/vendor/etc/init/init.fusion.rc`（仅改 `on pre-bspko`，并曾追加 service，当前盘上
  是直接 `write` 版本）。
- 原文件备份：
  - 板内：`/data/local/root/init.fusion.rc.orig`
  - 主机：`/home/emfox/coding/m7642-build/tmp/init.fusion.rc.orig`
  - 原文件 md5：`8e6eaea0a31e2509227591dbcaa60880`
- 临时脚本 `/vendor/etc/boottrace.sh` 已删除；板内 `/data/local/tmp/init.fusion.rc.orig`
  也有一份。
- `/data/local/root/init.fusion.rc.orig` 是当前用于恢复的备份（需通过外部系统写回 /vendor；
  Android 已无法进入）。

## 尝试过的远程恢复

- 红外 POWER + 连续 34 次 EXIT 键（`mihome-ctl`，云端 IR）：电视能点亮约 60 s，随后回待机；
  无 ping、无 SSH/adb。
- 静态确认当前 mboot **没有编译 IR boot-mode 代码**：
  - `mboot.bin` 中只有 keypad 的 `fore uup u8KeyPad_KeyVal [0x%x]`，没有
    `fore uup IRKey`、`get_boot_mode_from_ir`。
  - 「启动瞬间按遥控器选 boot mode」来自通用源码，当前 M7642 CUS19 二进制不适用。
  - 因此遥控器无法触发 recovery。
- 当前主机无 `/dev/ttyUSB*`；此前构建/串口主机 `192.168.10.100` 不可达（ping/22/8099
  均超时），尝试过 WoL 未唤醒。

## 恢复路径（按优先级）

1. **串口**（最佳，保 data）：HDMI2 2/14/17 的 FT2232 通道 B，主机侧 `/dev/ttyUSB1`，
   115200 8N1；从 U-Boot 控制台走 `recoverycmd`（当前 env 的文件启动值）起 Debian 镜像，
   挂载 vendor 分区写回 `init.fusion.rc.orig`，校验 md5 后冷启动 Android。
   - 需要在可访问的主机上出现 `/dev/ttyUSB1`，或让 `192.168.10.100` 上线。
2. **物理按键 + U 盘**：需有人在电视旁按住机身电源键上电，用包含 vendor 的升级包重写
   （如 `v5-system-full.bin` 这类按病灶选的包；是否清 data 取决于包）；
   全量官方包会清 data。仅在无法接串口时使用。
3. 不要继续盲按其它红外键/反复上电：当前 IR boot-mode 代码不可用；反复失败上电会硬断电伤
   `/data`。

## 恢复后要核对

- `/vendor/etc/init/init.fusion.rc` md5 必须回到 `8e6eaea0a31e2509227591dbcaa60880`。
- `/vendor/etc/boottrace.sh` 必须不存在（早期曾在，后已删）。
- 冷启动 Android 后确认 adb 可达、`sys.boot_completed=1`，再继续显示静态分析。
