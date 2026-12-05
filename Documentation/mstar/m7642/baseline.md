# 基线：`base003`（唯一在用的那一份）

> 旧的基线记录已移到 [`baseline-history.md`](baseline-history.md)。本文只讲**现在这一份**。
> 规范见 [`BASELINE-STANDARD.md`](BASELINE-STANDARD.md)。

---

## 一、它是什么

**一份能从 git 完整重建、并已验证能启动到 Debian 的内核 + initramfs。**

| 项 | 值 |
|---|---|
| 名字 | **`base003`** |
| 建立日期 | 2026-12-05 |
| 状态 | `boots` ✓ —— 构建 + 上机都验过（见其 `fingerprints.txt`）|
| 内核起点 | **`988117cc1`** = `Linux 7.3.5`（kernel.org / gregkh stable 可获取）|
| 内核改动 | **198 个补丁**（`baseline/base003/kernel/patches/0001..0198`）|
| 配置 | `kernel/config.raw` → `olddefconfig` → `kernel/config.used`；**含 `CONFIG_TMPFS=y` + `CONFIG_QUOTA/QUOTA_TREE/QFMT_V2`** |
| initramfs | `initramfs/` 整棵树（**24** 个 cpio 条目，**无 `.ko`** —— `CONFIG_MODULES` 关着）|
| **`init`** | **由 `initramfs/init.c` 现场编译** —— 归档里**没有** `init` 二进制 ✓ |
| 设备树 | `dts/`（`.dtb` 由 `make dtbs` 派生）|
| 工具链 | `aarch64-buildroot-linux-gnu-gcc.br_real (Buildroot 2021.11-12449-g1bef613319) 13.3.0` |
| 闸门 | `tramp_at 0x69bc00`、`image_size 0xf00000`、`init_md5` 见 `fingerprints.txt` |
| **上机判据** | Debian 13.8、`/` = `ext4 (rw,…)`、PID 1 = `init [2]`、eth0 `LOWER_UP`、**在线 > 4 min 不自复位** |

### base003 与 base001 的差别（只有三条，但都关键）

1. **`/init` 把挂根分区提到一切探测之前** ⟹ `sw_reset()` 走不到 ⟹ 不再约 2 分钟自复位
2. **`/data` 的 rw 挂载前提补齐**：`CONFIG_QUOTA` + `QUOTA_TREE` + `QFMT_V2`（缺则 ext4 直接 `EINVAL`）
3. **删掉 19 个加载不了的 `.ko`**（2.3 MB，`CONFIG_MODULES` 关着）⟹ `image_size` 从 `0xfb0000` 降到 `0xf00000`

Debian 侧的标准件（`sysvinit-core`/`sysv-rc`/`initscripts`）**用 apt 装，不入库**；
我们自己的只有 `boot-sysvinit/{m7642-net,init.m7642}` ✓

## 二、放在哪里

### git 里（配方，必须可复现）

```
baseline/base003/
  META                    状态与来源摘要
  source.md               起点 commit、补丁数、initramfs 来源
  toolchain.md            工具链精确版本与获取方式
  scripts.md5             参与构建的脚本校验和
  fingerprints.txt        闸门取值
  reproduce.sh            ★ 复现脚本
  verify.md               上机验收步骤
  kernel/
    patches/0001..0198.patch
    config.raw            人写的配置
    config.used           olddefconfig 之后的配置
  initramfs/              整棵 initramfs 源树（含 init.c、busybox、固件、.ko、空目录的 .gitkeep）
  dts/                    .dts / .dtsi
```

### git 外（产物，证据，不是基线）

```
baseline/base003/artifacts/
  Image                   构建出的裸内核
  System.map              mk-multi.sh 用它算 panic 偏移
  vmlinux
  m7642-base003.img        最终 32 MiB 刷机镜像
```

**判据**：删掉 `artifacts/` 仍能复现 ⟹ 才算合格。`artifacts/` 不进 git（`.gitignore` 里）。

### 仓库

- 仓库：`git@github.com:emfox/m7642.git`（分支 `master`）
- **基线登记所在 commit：** `git log --oneline -1 -- baseline/base003` ✓
- 取用：`git clone git@github.com:emfox/m7642.git && git checkout 07686e9`

## 三、怎么复现

### 一键

```sh
cd baseline/exact1
OUT=/tmp/m7642-repro ./reproduce.sh          # 脚本自带全部步骤，见下
```

### 手工（与脚本等价，便于核对）

```sh
# 1. 取公开起点
git clone --filter=blob:none --no-checkout \
    https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git linux
git -C linux checkout 988117cc1

# 2. 打全部补丁（顺序即文件名顺序）
git -C linux am --3way baseline/base003/kernel/patches/*.patch
test -z "$(git -C linux status --porcelain)"      # G1：必须干净

# 3. 配置（INITRAMFS_SOURCE 必须指向**归档自己的** initramfs，不许用本机目录）
cp baseline/base003/kernel/config.raw linux/.config
linux/scripts/config --file linux/.config \
    --set-str INITRAMFS_SOURCE "$PWD/baseline/base003/initramfs"
make -C linux ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- olddefconfig
make -C linux ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- dtbs

# 4. ★ 必须删掉旧的 initramfs 对象，否则 make 不察觉 initramfs 变化 ★
rm -f linux/usr/initramfs_data.o linux/usr/initramfs_data.cpio linux/usr/.initramfs_data.cpio.cmd
make -C linux ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- -j"$(nproc)" Image
```

### 打包成刷机镜像

```sh
cd m7642/probes/handoff
PANIC=$(awk '$3=="panic"{print $1}' <build>/System.map)
POFF=$(python3 -c "print(hex(int('$PANIC',16) - 0xffffffc080000000))")
KERNEL=<build> PANIC_DUMP_VA=0 ./mk-multi.sh exact1 d0=save "$POFF=restore"
# → m7642-build/out/m7642-base003.img
```

### 上机

按 [`verify.md`](../../../baseline/base003/verify.md)：adb push → `cp` 到 `/data/local/root/boot/our.img`
→ 写 `boot-recovery` → 断电上电 → `tools/host/wait-boot.sh 240` 期望 `debian 192.168.10.61`。

## 四、验收闸门（`tools/host/baseline-check.sh exact1`）

| # | 闸门 | 取值 |
|---|---|---|
| **G1** | 工作区干净 | `git status --porcelain` 为空 |
| **G2** | 补丁数 | **189** |
| **G3** | `tramp_at` | **`0x68cc00`** |
| **G4** | `image_size` | **`0xfb0000`** |
| **G5** | `init` | md5 **`dec5f6bde427153e9b24ae7c32f3d560`**，943032 字节，**由源码编译** |
| **G5b** | cpio | **54 条目**；`dev proc run sys tmp` 五个目录**必须在** |
| **G6** | 上机 | Debian 13.8，`/` = `ext4 (ro,relatime,norecovery)`，`eth0` 有 IPv4 |

**G5 的判据是"`init.c` 能编译"** ✓，不是"与某个 md5 相同" ✓（编译产物本身也不是逐字节确定的 ✓）。

**`kimage` md5 不是闸门** ✗ —— 同源码、同配置、同 initramfs，两次干净构建的 md5 就不同（`-j` 顺序、
`KBUILD_BUILD_TIMESTAMP`、`O=` 路径都会影响）。用它当判据只会得到假失败。

## 五、这份基线为什么来之不易（四条必须记住的）

1. **空目录会消失**：`git` 不存空目录。`dev proc run sys tmp` 在源树里有、进 git 后没了；
   少了 `/dev`，`/init` 第一步 `mount("devtmpfs","/dev")` 就失败，**整台机器看起来就是"挂住"**。
   现在每个目录都放 `.gitkeep`，`reproduce.sh` 里也 `mkdir -p`。**这是"不能启动"的真因。**
2. **`CONFIG_INITRAMFS_SOURCE` 是绝对路径**：它指向本机某个目录，换机器就编出别的镜像。
   归档里必须由复现流程强制指向归档自己的 `initramfs/`。
3. **`make` 不察觉 initramfs 变化**：往里加 19 个 `.ko`，Image 的 md5 **完全不变**；
   必须显式 `rm usr/initramfs_data.o`。这和 `.incbin` 的 DTB 是同一类坑。
4. **`.gitignore` 会静默吃掉基线输入**：仓库根有一条 `*.bin`，把四个 MT7663 固件
   （1.4 MB，没有它们内核就编不出同一个镜像）排除掉了，`git ls-files` 里根本看不到。
   归档目录已加 `!baseline/**/initramfs/**` 之类的反例规则。

## 六、和 eMMC 有关的结论（顺带记在这里）

`mount("/dev/mmcblk0p26", ext4, ...)` 必须 **`MS_RDONLY` + `"noload"`** 先试：
Android 重启前把 p26 挂成 rw，内核起来要**重放日志**，那一串写穿过 `max_segs=1` 的 mci 路径
会把控制器卡死。只读、不重放就正常，最终 `/` 就是 `ext4 (ro,relatime,norecovery)`。
这一点 2026-12-01 的 `init.c` 注释里写过，被 2026-12-04 的我一整轮又踩了一遍。
