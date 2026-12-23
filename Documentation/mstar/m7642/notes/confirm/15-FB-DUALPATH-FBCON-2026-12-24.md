# 15 · 2026-12-23/24 双启动路径 GOP 与标准 Linux fbcon

> 状态：**normal（bootcmd/GOP2）与 recovery（BCB/GOP0）两条路径都能由同一内核镜像自动显示
> 1920×1080 simplefb，并已在这两条路径上显示标准 Linux framebuffer console（fbcon）文字。**
> 本阶段仍未做 DRM/KMS、Android HWC/MI_OSD 多层或 AOSP 用户态。

## 0. 判读更正

用户现场确认：相机里看起来“紫色/灰白”的整屏画面，实际是**黑屏 + 背光打开**，
不是可见内容；相机的自动曝光把黑屏放大成均匀的亮色。后续只以“是否有可辨识文字/图形”
判断是否有内容。`normalpath-*` 那些“整屏紫/灰”截图因此都按黑屏处理，不表示底层颜色。

## 1. normal 启动路径的可重复构造

不能在 U-Boot 控制台手工 `run recoverycmd` 来模拟正常路径：U-Boot 控制台自身会把
GOP 全局状态打回 `0x4009` / `GOP_MUX=0x88` / `OSD=0` / `MODE1=0`，与正常自动 bootcmd 不同。

采用**一次性 bootcmd + saveenv**：

```text
setenv bootcmd 'mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 boot 0x02000000; bootm 0x25000000'; saveenv; mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000
```

- 这段 bootcmd 会在 U-Boot 中把原厂 bootcmd 写回并 `saveenv`；**但不能把它当成可靠的双份
  Env 恢复**：实测出现过 `saveenv` 后下一次冷启恢复 Android，再经过一次 BCB recovery
  启动后，下一次冷启又回到测试镜像（备用 Env 拷贝仍是测试命令）。
- **可靠的恢复方法**（2026-12-24 实测成功）：
  1. 串口 CR spam 进入 U-Boot，手动运行原厂 boot 命令进 Android：
     `mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 boot 0x02000000; bootm 0x25000000`
  2. Android 起来后用 `tvroot` 把原厂 Env 写入 **两份** MPOOL 拷贝：
     `dd ... of=/dev/block/by-name/MPOOL bs=4096 seek=736 count=16 conv=notrunc`
     和 `seek=752`；原厂文件 md5 `6ea165f94c46f1849206f24dcad2e63e`。
  3. 冷启验证 Android 正常。之后再做 normal 测试，每次结束都要重复此恢复。
- 使用的 Env 块备份/制作文件：
  `m7642-build/logs/normalpath-env/candidate.bin`；
  原厂 Env 备份：`primary.bin`、`backup.bin`（同一目录，md5 都应为
  `6ea165f94c46f1849206f24dcad2e63e`）。
- 不能把“手工进 U-Boot 后运行某命令”的真实显示状态与它混用。

正常路径（bootcmd/GOP2）加载驱动前实测：

```text
GOP0 G_CTRL0=0x4009, W_CTRL0=0x0000
GOP2 G_CTRL0=0xC018, W_CTRL0=0x0091
GOP_MUX=0x0042, OSD_EN=0xA000, MODE1=0x0002
GOP0 HS_PIPE=0x1FF2, GOP0 scaler source=0x0168x0x0240
```

recovery 路径（BCB/recoverycmd）加载驱动前：

```text
GOP0 G_CTRL0=0xC018, W_CTRL0=0x0091
GOP2 G_CTRL0=0x4009, W_CTRL0=0x0000
```

两条路径的 bootargs/测试镜像相同；**区别只在 mboot 先初始化的 GOP 实例**。

## 2. normal 路径为什么改为驱动 GOP2

在 normal 路径上曾尝试强制 GOP0 成为可见层：

- 写 `StartTG`、目标 `Mode1=0xC2`、`GOP_MUX=0x81`、`OSD_EN=0xF800`、`SC1` 目标值、
  `HS_PIPE=0x011C`、GOP0 全局目标值，以及应用完整的 Android GOP/SC 静态快照；
- 期间还实测过 `GOP_MUX=0`（所有 mux→GOP0）、`G_CTRL0` 的 bit15/bit4、
  `mstar-pnl start_tg` 和 fbcon 解绑；
- 结果仍为黑屏（相机里的紫/黑即黑底背光）。

这与旧记录一致：normal 下的 GOP0 可见路径还依赖 Android 用户态 HWC/MI_OSD 的启动序列
（以及未闭合的 SC/TCN 路由），不能只靠静态寄存器表启动。**因此本阶段的 Linux
framebuffer 走 bootloader 已使其可见的 GOP2**；GOP0 留给后续 Android UI/HWC 路径。
recovery 下 GOP0 本来就是 mboot 可见实例，所以继续用 GOP0。

## 3. 驱动自动选择 boot-visible GOP

内核提交 `c79876d892e7`：

- `gop_instance` 默认从 `2` 改为 `**-1**`；显式 `gop_instance=0/2` 仍然优先。
- 探测时读取 GOP0..2 的 `G_CTRL0` 与 window0 `W_CTRL0`：优先选择
  `G_CTRL0.DISP_EN` 与 `W_CTRL0.EN` 同时置位的唯一实例；否则选择唯一有
  window0 使能的实例；都不明确时退回 GOP2。
- 实测正常路径自动选 GOP2，recovery 路径自动选 GOP0；两条路径都显示并实时更新
  simplefb 测试图（灰度四象限与红/绿/蓝/白四象限均已验证）。

证据：
- `logs/camera/normalpath-auto-gop-20261224-0041.jpg`（normal/GOP2 灰度图）
- `logs/camera/normalpath-gop2-color-20261224-0038.jpg`（normal/GOP2 彩图）
- `logs/camera/recoverypath-auto-gop-20261224-0043.jpg`（recovery/GOP0 灰度图）
- 之前带显式实例的对照见 note14。

## 4. 标准 Linux framebuffer console（fbcon）

内核提交 `ec04f91f6761`：板 DTS 的 `chosen/bootargs` 增加 `console=tty0`：

```text
console=tty0 console=ttyS0,115200n8 earlycon m7642_emac_late
```

`dmesg` 确认两个控制台都注册：`legacy console [tty0] enabled` 与 `console [ttyS0] enabled`。

测试 initramfs（`work/disp-gop0win/initramfs/init.c`）新增：

1. 网络/sshd 就绪后，glob `/lib/modules/*/mstar-gflip.ko`，fork/exec
   `busybox insmod ... enable=1 flips_per_sec=0`；记录返回状态到 `/dev/kmsg`。
2. 向 `/dev/tty1` 写一条 `M7642 fbcon display ready` 横幅，作为 fbcon 文字是否上屏的
   确定性标记。

注意：init.c 是 workspace 的 initramfs 源码（非内核 Git 树的一部分），修改在
`work/disp-gop0win/initramfs/init.c`；内核源码提交只有 c79876d 和 ec04f91。

最终已验证镜像：

```text
out/m7642-disp-gop0win.img
md5 f33110041ebcf0c101c2f9ee6c4f435e
kernel git ec04f91f6761 (clean)
modules in initramfs: mstar-fcie.ko mstar-gflip.ko
```

两条启动路径都用该镜像复测：
- normal（一次性 bootcmd/GOP2）：`dmesg` 出现 `GOP instance 2 (auto-detected)`，
  屏上显示 fbcon 内核日志/console 文字；
  `logs/camera/clean-fbcon-normal-20261224-0104.jpg`
- recovery（BCB/GOP0）：`dmesg` 出现 `GOP instance 0 (auto-detected)`，同样显示 fbcon；
  `logs/camera/clean-fbcon-recovery-20261224-0107.jpg`

另保留一份从 dirty 树（仅 DTS 未提交内容相同）构建并同样双路径测过的镜像：
`out/m7642-disp-fbcon-tested.img` md5 `737a4bfbb23f899481a92f540ca7aad8`。

## 5. 对测试/后续工作的影响

- 有 fbcon 时它会按 console 输出重绘 fb0。做“静态四象限/彩条”测试时应先
  `echo 0 > /sys/class/vtconsole/vtcon1/bind`，否则测试图会被 fbcon 覆盖成黑底；
  这解释了早期“pattern 被清回黑屏”的现象。
- fbcon 路径下不要再手动 unbind；串口 UART 的 printk 仍由 `ttyS0` 输出。
- `mstar-gflip` 仍依赖 simplefb 提供 `/dev/fb0`，目前还不是自己的 fbdev/DRM 设备；
  `W_SIZE` 在 GOP2 读取为 0 但显示正常，映射语义仍待整理。
- 按用户确认的“按可行性依次推进”：下一步是**标准 Linux DRM/KMS**（fbcon/图形栈
  真正走 KMS），再是 **Android HWC/MI_OSD 多层与 normal/GOP0**，最后 AOSP/Android UI。
  recovery 下当前只验证了 BCB 进入我们的 Linux；原厂 Android recovery UI 未确认。
