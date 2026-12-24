# 基线：当前为 `base007-ns` / `base006-ns` / `base006`

> 规范见 [`BASELINE-STANDARD.md`](BASELINE-STANDARD.md)。
> 旧基线（base001..base005、exact1）保留在 `baseline/` 下作历史复现点；
> 它们不再是当前显示/系统工作的起点。

## 当前基线

| tag | 日期 | 用途 | 内核起点 / 补丁 | 镜像验证 |
|---|---|---|---|---|
| **`base007-ns`** | 2026-12-24 | 当前 no-storage display 基线：initramfs SSH + display-base/Flex Launcher 配置 | v7.4 + 22 patches（RTC/IR/watchdog）；commit 4 删除 beacon/mark/kernel-wdt；tip `364a51b36f0e` | **标准 ws.sh verify 2026-12-24**：RTC+watchdog 通过；IR 驱动/evdev/IRQ 注册，云遥控未观测到 IRQ/事件 |
| **`base007`** | 2026-12-24 | 以 base006 Debian/rootfs 为基础、内核层换用 base007-ns 19 patches | v7.4 + 19 patches；`MCI=n`、`FCIE=y`；tip `3e6f3557340c` | **上机实测**：`ws.sh verify` 240s 超时，但手动 SSH 确认 Debian 13.8、FCIE 26 分区、fb0=simple 正常；rootfs 启动约 281s |
| **`base006-ns`** | 2026-12-22 | no-storage 基线：initramfs SSH，无根文件系统 | Linux 7.4 final `87b69755`，332 patches，FCIE 最终 7-patch 内容 | 串口/SSH/FCIE HS52 枚举、模块重载已实测 |
| **`base006`** | 2026-12-21 | Debian rw 根系统基线 | Linux 7.4 final `87b69755`，308 patches，UART0 console | Debian 13.8，eth0 up，串口 115200 |

当前显示工作区 `display-phase1` 基于 `base006-ns`（显示补丁前起点
`0b6104d661ee`）；显示 patch 见 `patches/03-display/`（累计栈 01→08，AOSP 可选层 `08-display-aosp/`）。

## base007-ns（当前）

- 基于 `base006-ns-reorg`（9 个功能 squash 提交；其中 platform commit 已拆为 4 个）叠加 display-base 4 补丁，共 16 patches；
- 最终树与 `display-base` tag `b93211bd` 完全一致；
- config 采用 display-base/Flex Launcher 实测状态的无输入显示配置（DRM_MSTAR=y、
  FB_MSTAR_GFLIP=m、CMA/DMABUF/UDMABUF、输入关闭）；
- initramfs 采用 display-base 测试 init.c/init（自动 mstar-gflip fallback 和
  fbcon banner），其余保持 base006-ns SSH；
- 本步只做本机编译和镜像打包，**未上机**（TV 正在使用）；
- 详见 [`baseline/base007-ns/META`](../../../baseline/base007-ns/META)。

## base006-ns（上一代）

- 起点：`87b69755cfd30f028f8f8822a7f1ea88036f7d88`（v7.4 final）。
- 内核 tip：`0b6104d661ee32f9aff19af38c39771709e568d2`（332 patches）。
- 内容：
  - DTS 以 upstream v3 为底，保留 FFALCON 板级和 M7642 binding；
  - FCIE 使用最终 7-patch 系列（PLL/CLKGEN0、generic PHY、FCIE host）；
  - 保留基线所需的 EMAC / USB3 WiFi / logdump 私有节点；
  - `MCI=n`、FCIE 为模块，默认 initramfs 无块设备，手动 `insmod mstar-fcie.ko`
    后才出现 mmc0/mmcblk0 和 26 个分区；
  - 12.00 MHz arch timer（firmware 设置 `CNTFRQ_EL0`，DTS 不写 clock-frequency）；
  - `eth0` 静态 dropbear SSH。
- 已验收：串口日志、SSH、FCIE 加载前无块设备、加载后 BJTD4R 29.1 GiB +
  26 分区、rmmod/insmod 重新枚举；详见
  [`baseline/base006-ns/META`](../../../baseline/base006-ns/META)。

## base006（Debian 根基线）

- 起点同上，308 patches，内核 tip `3b679a728e3c1247539b1f1d671b4555b2b8275a`。
- Debian 13.8，`/` 为 rw ext4 + sysvinit，UART0 console 与 ttyS0 getty 可用；
- 当前板在测试后通常切回 stock Android；需要 Debian 根系统时使用该基线。
- 详见 [`baseline/base006/META`](../../../baseline/base006/META)。

## 复现与使用

基线配方在根 `baseline/<tag>/`，不是 `Documentation/` 下：

```sh
cd baseline/base006-ns       # 或 base006
# 查看 META / reproduce.sh / verify.md；按该基线脚本复现
```

显示线实际使用的是由 `base006-ns` 派生的内核工作树
`~/coding/m7642-build/kernel/display-phase1`，并按顺序应用：

```sh
cd m7642-build/kernel/display-phase1
# 累计补丁栈从 v7.4 开始：01-dts → 02-fcie → 03-display → ...
...
git apply ../../patches/03-display/0004-drm-mstar-add-GOP-KMS-base-driver.patch
# AOSP/TV 可选层见 patches/08-display-aosp/
```

## 历史

`base003` 及更早基线是 2026-12-05 前后的历史复现点，`base003` 的 Debian rw 测试
已过时于当前显示工作；不要再把 `base003` 当作当前显示基线。旧记录见
[`baseline-history.md`](notes/baseline-history.md) 和根 `baseline/` 下各 tag 的 `META`。
