# 交接：下一步从这里开始（2026-11-30 19:0x）

> 这是**唯一**需要先读的交接文件。规则看 `RULES.md`，事实看 `confirmed-facts.md`，
> 本轮的完整记录在 `UPSTREAM.md` §130–§143。

## 一、当前状态（都是实测）

| 项 | 状态 |
|---|---|
| 板子 | ✅ 活着，跑 `m7642-wifi118.img`，shell 在 **2323**（2324 也可能在） |
| 板子 IP | `192.168.10.61`；主机 `192.168.10.100` |
| `preflight.sh` | ✅ **全 PASS**（`OK -- safe to flash`） |
| env（`recoverycmd`/`stagecmd`） | ✅ 已恢复；`tvstate` 0 MISMATCH ✓ |
| BCB | ✅ 干净；**`wifi118` 起 `/init` 每次开机自动清**（等地 30×1 s 等分区节点）∴ 不会再锁死 |
| `/data/local/root` | ❌ **空的** ⟹ 阶梯第 5 步未完成 |
| Debian rootfs（主机） | ✅ `~/coding/m7642-build/debian-arm64/rootfs2.tar` = 194,150,400 B，minbase（`12.15`/`arm64`，已用 `chroot` 验过） |

## 二、马上要做的（两个电源循环，约 6 分钟）

```bash
# 1) 回 Android（插座断电是真断电；单发红外在 recovery 下无效）
tools/host/powercycle
# 2) 推 rootfs —— **用 adb push**，不要用板子的 wget（它卡在 13 MB）
adb -s 192.168.10.61:5555 push \
    ~/coding/m7642-build/debian-arm64/rootfs2.tar /data/local/rootfs2.tar
# 3) 回我们的内核
tools/host/powercycle
# 4) 内核 shell 里解包（**必须 sync**，否则断电后数据消失）
printf 'mount -t ext4 /dev/mmcblk0p26 /data; cd /data/local; rm -rf root; mkdir root; tar -xf rootfs2.tar -C root; sync; sleep 3; du -sm root; ls root/bin/sh root/etc/debian_version\n' | nc -q 60 192.168.10.61 2323
# 5) 看探针结果（`wifi118` 的门槛 = `/data/local/root/bin/sh` 存在）
printf 'cat /trace-debian\n' | nc -q 20 192.168.10.61 2323
```

**期望**：`CHROOT_OK` / `12.15` / `arm64` / `iw`、`wpa_supplicant`、`nc` 的 `ls` 结果

⟹ 那是阶梯第 5 步的判据：**不牺牲仪器也能进 Debian 用户空间** ✓

## 三、之后的路（阶梯，每步都有判据）

| 步 | 做法 | 判据 |
|---|---|---|
| 6 | 板上 `chroot /data/local/root` 装 `sysvinit-core openssh-server iw wpasupplicant netcat-openbsd`（**先修时钟**，否则 apt 报"来自未来"） | `gcc`/`iw` 可用 |
| 7 | 写 `/data/local/root/sbin/init`（挂 proc/sys/dev + 起 2323/2324 shell） | 手动 `chroot` 跑它不崩 |
| 8 | 才考虑让 `/init` 真的 `switch_root` | 单独一次改动 + 单独验证 |
| 9 | WiFi：`iw dev wlan0 scan`（现在有真 `iw` 了） | 扫到 AP |

## 四、WiFi 的当前结论（调了一整夜的东西）

* ✅ USB 栈：端点不再 halt（异步有序发送，来自厂方 `glUsbSubmitURb`）、不需要 `usb_clear_halt`
* ✅ 固件下载：`FW_SCATTER` 必须走 **ep4**（走 AC_BE 会吞两块后卡死）
* ✅ `up` 不再挂死：`flush_work` → 有界轮询
* ✅ worker 不再卡死：`usb_kill_urb` → `usb_unlink_urb`
* ✅ 扫描命令被固件接受：厂方 **1188 字节、legacy CID 3**（信道表 @0xA0 每项 2 B、数量 @0xE0）
* ❌ **剩下一个**：`MT_VEND_READ_EXT/0x63` 读 `0x9830` 永远超时 ⟹ `up rc=1`
  * 已排除：请求参数（与厂方**逐字节相同**）、超时（1000 ms 更慢）、PHY、寄存器映射、ack 请求、PSE/ASE
  * 下一步：`usbmon` 对比（`CONFIG_USB_MON`/`DEBUG_FS` **已编进 `wifi118`** ✓）
    —— 但自测脚本的 usbmon 抓包没验证过

## 五、电源/刷机的硬规矩（今天花了一整天换来的）

1. **`tvpower.sh` 只发红外** ✗ 它 `off` 与 `on --force` 完全同动作 ✗ **不会断电** ✗
   ⟹ 用 `tools/host/powercycle`（插座 off → 12 s → on → 5 s → IR POWER）✓
2. **recovery 状态下单发红外不响应** ✗ 必须切**插座** ✓
3. `prop-get siid=2 piid=1` 读的是**插座带电** ✗ 不是电视电源状态 ✗
4. **写到 `/data` 后必须 `sync` + 回读尺寸** ✗ 否则断电后文件变 **0 字节** ✗
   （这就是两次 194 MB 白传的根因 ✗ 不是 Android 清理 ✗）
5. `/init` 在 **0.72 s** 跑，分区节点 **1.83 s** 才出现 ⟹ 碰分区前自己等 ✓
6. **判"起不来"必须有介质读数**（`bb-read.sh` 的 boot 号 / `M764` 魔数）✗ 不拿 `NO RETURN` 当结论 ✗
7. **不要再提串口** ✗（`RULES §7` 明令禁止）
8. **不要改 `RULES.md`** ✗（未经用户同意 ✗ 事实写 `confirmed-facts.md` ✓）

## 六、路径

| 东西 | 位置 |
|---|---|
| 最新镜像 | `~/coding/m7642-build/out/m7642-wifi118.img`（含 ext4+quota、安全 `/init`、自动清 BCB、usbmon） |
| 已验证基线 | `m7642-net75.img`（md5 `ab329e75…`，preflight 只认它） |
| initramfs 源 | 仓库 `initramfs/init.c` + `initramfs/etc/*.sh`（**改了必须手工 `aarch64-buildroot-linux-gnu-gcc -static -O2 -o init init.c`** ✗ build-image.sh 不会编它） |
| 电源脚本 | `tools/host/{poweroff,poweron,ir-switch,powercycle,_mihome.sh}` |
| 上游补丁 | `Documentation/mstar/m7642/upstream/`（eMMC 分区表解析器已就绪；USB/PHY/mt76 按用户决定**暂缓**，等 WiFi 通了再复核） |
| 救援包 | `~/coding/m7642-build/backups/fix/rescue-fast.bin`（47,263,776 B，md5 `7e8ef7a7…` ✓ 与 `RULES §6` 一致） |
| 被锁死时 | U 盘救援：改名 `V8-T652T03-LF1V147.bin` 放 U 盘根，**关机状态按住机身电源键**插电 10–15 s |

## 七、一句话

**板子健康、env 干净、镜像就绪、自动化清 BCB 已就位；只差把 194 MB 的 Debian rootfs 用 `adb push` 送上 `/data/local/` 并解包（记得 `sync`）。**
