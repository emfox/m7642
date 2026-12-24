# m7642 基线标准：怎么建立、怎么复现

本文是**规范**，不是记录。它规定"一份基线"由什么构成、放在哪里、怎么从零复现、怎么验收。
每一条规则后面都跟着它为什么存在（大多数是踩过的坑，附日期）。

---

> **2026-12-24: 当前基线是 `base006-ns`（no-storage）和 `base006`（Debian）；**
> 下面以 `base003` 和 12-04 事故为例的条款是规范说明，规则本身仍适用；
> 当前基线库存与状态见 `baseline.md`。

## 0. 定义

**基线 = 一条可复现的构建配方，而不是一堆产物。**

判定标准只有一条：

> **在一台干净的机器上，只用手上 git 仓库里的东西 + 公开可获取的第三方源码，
> 按 `baseline/<tag>/reproduce.sh` 跑一遍，能得到与登记指纹一致的镜像。**

做到就算基线 ✓；做不到就只是一个 `.img`，随时会变成今天这个局面。

**产物不是基线**。产物是**证据**：证明这条配方确实产出过那个东西。

---

## 1. 必须进 git 的清单

下面每一项都**影响产物**。缺一项，就复现不出同一个镜像。

### 1.1 内核源码

| 项 | 要求 |
|---|---|
| 基线起点 | **公开 tag 或 public commit**，例如 `988117cc1`（`Linux 7.3.5`，kernel.org / gregkh stable 可获取） |
| 全部改动 | **`git format-patch <起点>..<分支>` 导出到 `patches/`，一条不漏** |
| 补丁顺序 | 文件名前缀即顺序，`git am` 直接可用 |
| 工作区状态 | **构建时必须 `git status --porcelain` 为空** |

> **为什么**：12-04 的 `wifi250` 基线就是"某个未提交的工作区状态"编出来的。
> reflog 只能证明当时 HEAD 是 `9fd98fc2f`，但重编它得不到同一个内核
> （`image_size` 差 832 KB、前 256 KB 代码差 82%）。**那份未提交改动永远丢了。**
>
> **反例**：12-04 11:34 的 `abf37d5ed`（"take the mainline driver wholesale"）把
> `drivers/mmc/` 整块替换，**删掉 839 行**，其中包括 12-01 的三个 eMMC 修复
> （`d3219e9a1` / `e097b2b54` / `150906025`）。后果是内核布局整体错位
> （`tramp_at 0x687c00` vs 基线 `0x68cc00`），两天里所有实验都建在错误的基础上。
> **规则：永远不要整块替换一棵子树；要改就一个提交改一件事。**

### 1.2 内核配置

| 项 | 要求 |
|---|---|
| `config.raw` | **`olddefconfig` 之前**的 `.config`（人写的那份） |
| `config.used` | **`olddefconfig` 之后**实际用于构建的 `.config` |
| 生成命令 | 产生 `config.raw` 的那条命令（`scripts/config` 序列 / `mk-config.sh` 参数） |
| `CONFIG_INITRAMFS_SOURCE` | 记录**实际取值**；同时该目录的**内容**必须在 git 里（见 1.3） |
| `CONFIG_INITRAMFS_COMPRESSION_*` | 必须记录，它决定 cpio 是否 gzip |

> **为什么**：`.config` 里的 `CONFIG_INITRAMFS_SOURCE` 是一个**路径**，不是内容。
> 路径相同而目录内容不同，编出来的内核就不同。12-04 我用自己写的 788 KB `/init`
> 替换了基线那份 943032 字节的 `/init`，结果 eMMC 挂载行为完全不同——
> 而 `.config` 的 md5 一直是"一致"的。

### 1.3 initramfs 树 —— 必须按"三类"分别对待

initramfs 里**大部分是二进制**（`busybox`、`wpa_supplicant`、固件、`init` 自己）。
把二进制塞进 git **不等于它可复现**。所以每一项都必须先归类，再决定怎么处理：

| 类 | 判据 | 处理 | 例子 |
|---|---|---|---|
| **A 自己产的** | 我们有源码 | **源码入库**，二进制由 `reproduce.sh` 现场生成；二进制**只在 `artifacts/` 作证据** | `init`（← `init.c`）、`.dtb`（← `.dts`）、`initramfs_data.cpio.gz`（← 树 + `gen_init_cpio`）、`Image`、`vmlinux` |
| **B 第三方、能重建** | 能拿到同版本源码/包 | 二进制**可以入库当 pin**，但**必须记录**：版本、来源 URL/包名、校验和、以及"怎么重新构建它" | `bin/busybox`、`bin/wpa_supplicant`、`bin/wpa_cli`、`bin/sh` |
| **C 第三方、不能重建** | 只有二进制（固件/闭源） | **必须入库**，并记录来源与校验和；它是**前提**，不是产物 | `lib/firmware/mediatek/mt7663*.bin` |

**关键区分**：

- **A 类入库二进制 = 不合格**（除非走 §1.3 的例外条款并标记）
- **B/C 类入库 = 正确**，因为**不入库这份基线就根本复现不出来**；但它们必须在
  `initramfs/PROVENANCE.md` 里逐条登记，且**不得**被算作"可复现"
- **验收闸门 G5 只对 A 类生效**（md5 必须一致）；B/C 类只用校验和确认"是同一个输入"

> **为什么**：用户 12-04 直接指出的——"initramfs 里除了 init.c，其它不都是二进制吗？也要都进 git？"
> 对，它们是二进制；正因如此，标准必须明确"入库"与"可复现"不是一回事。
> 混为一谈的结果就是今天这个局面：`init`（A 类）入库了、看着"在"，但它不可重建，
> 于是"基线"实际是不可复现的，而我一开始没意识到。

### 1.3.1 initramfs 源码树（A 类的源码部分）

**必须整棵树进 git**（`initramfs/<tag>/`），包括：

- `init`（以及**能重建它的源码**，见下）
- `bin/busybox`、`bin/sh`、`bin/wpa_supplicant`、`bin/wpa_cli`
- `etc/`（`wpa_supplicant.conf`、`load-wifi.sh`、`m7642-shell`、`wifi-test.sh` …）
- `lib/firmware/mediatek/*.bin`
- `dev/`、`proc/`、`sys/` 等空目录与设备节点

**`init` 的规则（重要）**：

- 若 `init` 能由 `init.c` 重建 → **`init.c` 必须进 git**，且 `reproduce.sh` 里用同一条编译命令生成
- 若 `init` 无法重建（源码丢失）→ **该基线不合格**，必须在登记表里标 `init:non-reproducible`，
  并把它当作"只能作为证据、不能作为基线"处理

> **为什么**：今天（12-04）就是这样翻车的。基线里那个 `init` 是 943032 字节、
> md5 `eae713ad638b`；而 `m7642/initramfs/init.c` 编出来是 md5 `01df1a35580c`。
> **源码被改过，二进制才是真的**。这个二进制最后是从 `wifi250.kernel.Image`
> 偏移 `0x88e514` 处用 `dd bs=1 skip=$((0x88e514)) | gzip -dc | cpio -idm` 抠出来的
> （注意：gzip 签名是 **4 字节 `1f 8b 08 00`**，只搜 3 字节会撞上误报；
> Python 的 `gzip` 模块对这个流太严，要用 gzip CLI）。

### 1.4 设备树

| 项 | 要求 |
|---|---|
| `.dts` / `.dtsi` | **进 git**（`dts/` 或随内核补丁） |
| `.dtb` | **不进 git** —— 由 `make dtbs` 从 `.dts` 生成，属于派生物 |

> **为什么**：用户明确要求"dtb 可以按原始配置算"。DTB 是纯派生物，
> 只要 `.dts` 在 git 里就能重算。12-04 已实测：从基线和自己的内核里各抠出一个 DTB，
> **逐字节相同（4557 字节，同在偏移 `0x698010`）**，说明 DTS 一致、`make dtbs` 可复现。

### 1.5 交接（hand-over）相关

| 项 | 要求 |
|---|---|
| `probes/handoff/*.S`、`mk-multi.sh`、`build-postmmu.sh`、`resolve-params.py` | 进 git |
| `System.map` 派生的偏移（`panic` 偏移等） | **由 `reproduce.sh` 现场从 `System.map` 算出**，不写死 |
| `tramp_at` / `align` / `slot` 的取值 | 记入指纹（`fingerprints.txt`），用于验收 |

> **为什么**：`tramp_at` 是布局是否正确的**最灵敏指标**。
> 12-04 恢复 `drivers/mmc/` 之后 `tramp_at` 从 `0x687c00` 变回 `0x68cc00`，
> 立刻就能判定"代码树回到基线了"，不用上机。

### 1.6 构建与刷机脚本

`tools/host/` 下全部参与产物的脚本，及它们的 md5 清单：

```
build-image.sh  mk-config.sh  run-image.sh  boot-file.sh  powercycle
wait-boot.sh    bb-read.sh    read-dmesg.sh archive-baseline.sh
```

> **为什么**：`build-image.sh` 里有一条隐含依赖——它无条件删除 `m7642-dtb.o` 和
> `arch/arm64/boot/dts/mstar/*.dtb`，因为 `.incbin` 的 DTB 不会因 `.dts` 变化自动重建。
> 脚本一变，产物就变。

### 1.7 工具链

| 项 | 要求 |
|---|---|
| 精确版本 | `aarch64-buildroot-linux-gnu-gcc.br_real (Buildroot 2021.11-12449-g1bef613319) 13.3.0` |
| 获取方式 | 记录 buildroot 版本与产出该工具链的 defconfig |
| 路径 | `toolchain/gcc13/bin`（仅作参考，不是唯一合法位置） |

> **为什么**：工具链是外部二进制，无法进 git。标准允许它外部存在，
> 但**必须记录到能重新得到同一版本的程度**，并把它列进"验收依赖"里。

### 1.8 板子前提

刷机通路、分区、BCB 机制、`/data/local/root/boot/our.img` 路径、
mboot 版本、`boot-recovery` 是单次性的——这些写进 `board.md`，因为它们决定
"镜像能不能被装上去"，虽然不影响镜像本身。

---

## 2. 归档目录结构

```
baseline/<tag>/
  META                    # tag / 日期 / 目的 / boot 状态（boots|broken|unverified）/ 负责人
  source.md               # 内核仓库 URL、基线起点 commit、分支名、补丁列表
  kernel/
    patches/              # git format-patch 全量（一条不漏）
    config.raw            # olddefconfig 之前的
    config.used           # olddefconfig 之后的
  initramfs/              # 整棵 CONFIG_INITRAMFS_SOURCE 树（含 init 及其源码）
  dts/                    # .dts / .dtsi（派生的 .dtb 不放这里）
  toolchain.md            # 精确版本 + 获取方式
  scripts.md5             # 所有参与构建的脚本的 md5
  reproduce.sh            # 从零到镜像（见 §3）
  fingerprints.txt        # tramp_at / kimage md5 / image_size / cpio md5 / init md5
  artifacts/              # 产物，作证据：Image、.img、System.map、vmlinux、Module.symvers
  verify.md               # 上机验收步骤与预期输出
```

**`artifacts/` 与其余部分的关系**：其余部分是**配方**（进 git），`artifacts/` 是**证据**
（可以进 git，也可以用 LFS / 单独存放）。判据是 §0 那条：删掉 `artifacts/` 仍能复现，才算合格。

---

## 3. 复现流程（`reproduce.sh` 必须做的事）

```sh
#!/bin/sh
# 从零复现 <tag>。任何一步失败都必须中止，不许跳过。
set -eu

OUT=${OUT:-/tmp/m7642-repro}
SRC=$OUT/linux

# 1. 取基线上的公开起点（tag 或 commit）
git clone --filter=blob:none --no-checkout https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git $SRC
git -C $SRC checkout <BASE_COMMIT>          # 例如 988117cc1 "Linux 7.3.5"

# 2. 应用全部补丁（顺序即文件名顺序）
git -C $SRC am --3way kernel/patches/*.patch

# 3. 工作区必须是干净的——否则这份基线不合格
test -z "$(git -C $SRC status --porcelain)" || { echo "ABORT: dirty tree"; exit 1; }

# 4. 配置：raw -> used，并用 used 构建
cp kernel/config.raw $SRC/.config
make -C $SRC ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- olddefconfig
make -C $SRC ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- dtbs
make -C $SRC ARCH=arm64 CROSS_COMPILE=aarch64-buildroot-linux-gnu- -j"$(nproc)" Image

# 5. 确定性：固定版本字符串，否则 kimage md5 每次都不同
#    （放在 make 之前）
#    export KBUILD_BUILD_TIMESTAMP="Fri Dec  4 02:16:05 CST 2026"
#    export KBUILD_BUILD_USER=m7642  KBUILD_BUILD_HOST=m7642

# 6. initramfs：由 §1.3 的树生成 cpio，再与指纹对比
#    （内核在 Image 链接时自动 .incbin，无需手工打包）

# 7. 打包成刷机镜像
tools/host/build-image.sh <tag>            # 内部调用 probes/handoff/mk-multi.sh

# 8. 指纹验收
tools/host/baseline-check.sh <tag> $OUT/m7642-<tag>.img
```

> **确定性提示**：`KBUILD_BUILD_TIMESTAMP` / `KBUILD_BUILD_USER` / `KBUILD_BUILD_HOST`
> 不对齐时，版本字符串会变，`kimage` md5 必然不同。要么固定它们，要么在
> `fingerprints.txt` 里把 `kimage` 标成"仅作参考、不作为闸门"，改用 `tramp_at` +
> `image_size` + `init` md5 作为闸门。

---

## 4. 验收闸门

按顺序，任一不过即判 `broken`：

| # | 闸门 | 判据 |
|---|---|---|
| **G0** | **独立复现测试** | 在**全新目录**里只从 git 取基线（`git clone` 仓库 + `git checkout` 起点 + `git am` 补丁），跑完 `reproduce.sh`，产物与登记指纹一致。**这条不过，其余全部无效** |
| **G1** | 工作区干净 | `git -C <kernel> status --porcelain` 为空 |
| **G2** | 补丁全应用 | `git am` 无冲突，`git rev-list --count BASE..HEAD` == 登记值 |
| **G3** | 布局正确 | `tramp_at` 与 `fingerprints.txt` **相同** |
| **G4** | 内核一致 | `image_size` 相同；`kimage` md5 相同（或不把它当闸门，见 §3 提示） |
| **G5** | initramfs 一致 | `dd bs=1 skip=<off> \| gzip -dc \| cpio -t` 的条目列表与 `init` 的 md5 相同 |
| **G6** | 上机可用 | 启动到 Debian（`ssh ... head -1 /etc/debian_version`），且 `ip -br addr` 有 `eth0` |

**G6 的判据必须用 ssh 或 adb 实证**：早期出现过 `ping` 通其实是 Android 占用了同一 IP 的假阳性。

---

## 5. 禁止事项

1. **不要把 `.img` 当基线。** 11-26 那批产物目录被删过一次，`.config` 和镜像全没了。
2. **不要依赖"只在本机存在"的二进制。** 12-04 的 `wifi250` 就是这样：镜像能跑，但源码复现不出。
3. **不要整块替换子树。** `abf37d5ed` 删 839 行，两天白干。
4. **不要在一个实验里改多个变量。** 12-04 曾同时改 config + DT + init + 7 个提交。
5. **不要在构建之间 `make clean`。** 一次 25 分钟；增量是 2~6 秒。`build-image.sh` 本来就不 clean。
   唯一需要小心的是 `make clean` 会删 `arch/arm64/boot/dts/mstar/*.dtb`，而 `m7642-dtb.S` 会 `.incbin` 它。
6. **不要把"没有记录"当成"没运行"。** 基线 `/init` 的启动标记写在 `REPORT_PA`（`0x23081000`，`ver=9`），
   不在介质黑匣子里；我用黑匣子判断它"没跑起来"，错了整整两轮。
7. **不要把绝对地址写死的调试探针留在驱动里。** `M7642_WDIAG_OR` 每次 eMMC 写都踩 `0x23081000`（交接/报告页）。
8. **不要在断电后才读 DRAM。** panic log 在 `0x230a0000`，panic 会自动交接给厂内核，
   **不能断电**再读；断电就清空。
9. **不要用 `ping` 判断启动成功。**
10. **`CONFIG_INITRAMFS_SOURCE` 不许写绝对路径。** 它指向一个**本机目录**，换台机器就编出别的镜像。
    由 `reproduce.sh` 强制指向基线自带的 `initramfs/`。2026-12-04 的独立复现测试就是这样差出 2.6 MB 的。
11. **`.gitignore` 不许吃掉基线输入。** 仓库根 `.gitignore` 有一条 `*.bin`，把四个 MT7663 固件
    （共 1.4 MB，没有它们内核就编不出同一个镜像）**静默排除**了，`git ls-files` 里根本看不到。
    验收时必须用 `git ls-files <archive> | grep -c` 核对**条数**，不能只看目录"看起来有"。
12. **派生物要现场生成，不能指望它在归档里。** `lib/modules/<release>/*.ko` 是**编译产物**：
    `build-image.sh` 里那一步的顺序是"先编模块、拷进 initramfs、再链接 Image"——因为 initramfs 是在
    **链接时**嵌进去的。`reproduce.sh` 必须照抄这个顺序；而 `lib/modules/` 这个**空目录 git 不跟踪**，
    必须现场 `mkdir -p`。
13. **`CONFIG_INITRAMFS_SOURCE` 只能指向 `baseline/<tag>/initramfs`，绝不指向构建目录。**
    `m7642-build/initramfs-mt76/` 这类目录会被反复改动（加删 `.ko`、换取 `init`、改 `init.c`），
    指向它就等于每次都在用**一个没人能说明状态的输入**。2026-12-04 我这样做了一整轮，
    得到的结论全部不可信：同一份 config、同一个 `tramp_at`，有时启动有时不启动，
    因为 initramfs 的内容在两次构建之间被我改过。
    **要改就先复制归档到新目录，改完再登记成新基线。**
14. **空目录必须用 `.gitkeep` 占位。** git 不存空目录。`initramfs` 里的 `dev proc run sys tmp`
    在 `initramfs-mt76` 里存在，进 git 后就**静默消失**了；少了 `/dev`，`/init` 第一步
    `mount("devtmpfs","/dev")` 就失败，整台机器看起来就是"挂住"。2026-12-04 的独立复现
    （cpio 48 条目 vs 44 条目、`.init.data` 差 `0xba0`）就是靠这条才收敛的。
15. **`kimage` md5 不能当闸门。** 同源码、同配置、同 initramfs，两次干净构建的 md5 不同
    （`-j` 顺序、`KBUILD_BUILD_TIMESTAMP`、`O=` 路径都会影响）。闸门用：`tramp_at` +
    `image_size` + `init` md5 + **cpio 条目清单** + **上机启动**。
16. **复现测试必须真的在干净目录里跑一次。** 2026-12-04 第一次跑就抓出上面三条；
    之前所有"指纹一致"的结论都是**在同一个工作区里**得到的，不算数。

---

## 6. 本基线的登记（第一份，`exact1`）

| 项 | 值 |
|---|---|
| tag | `exact1`（2026-12-04，从源码重建并上机进 Debian 的第一份） |
| 内核起点 | `988117cc1`（`Linux 7.3.5`） |
| 内核分支 | `5g-attempts`（2026-12-05 改名 `m7642-dev`），含 `f99eb73ef`（恢复 12-01 的 eMMC 树） |
| `tramp_at` | `0x68cc00`（与 `wifi250` 一致 ✓） |
| initramfs | 从 `wifi250.kernel.Image` 偏移 `0x88e514` 提取，48 个条目 |
| `init` | 943032 字节，md5 `eae713ad638b` —— **源码不可重建，见 §1.3 的例外条款** |
| 上机 | ✅ Debian 13.8，`/dev/mmcblk0p26 on / ext4 (ro,norecovery)`，`eth0` 有 IPv4 |

**例外：无** ✓ —— `initramfs/init` 现在由 `initramfs/init.c` 编译生成（2026-12-04 验证：源码重建的
`init` 上机进 Debian）；`init` 不再是 pin 住的二进制。根因是挂载标志：`rw` 且无 `noload` 会触发
ext4 日志重放，一串写穿过 `max_segs=1` 的 mci 路径把控制器卡死；改成 `ro+noload` 即通。
