# 工作区与工作流规范（2026-12-04 定，因事故而写）

> 一句话：**基线存档只读，工作区一次一建，产物只由脚本生成，永不手写。**

---

## 0. 为什么有这份文件

2026-12-04 一天里发生了三类事故，全部是"手写/混用目录"造成的：

1. **`INITRAMFS_SOURCE` 指向构建目录 `m7642-build/initramfs-mt76/`**，而那目录我在测试中反复
   加删 `.ko`、换取 `init`、改 `init.c`。结果同一份 config、同一个 `tramp_at`，有时启动有时不启动，
   **那一整轮的结论全部作废**。
2. **手工 `cp` 两个 `.ko` 进 initramfs**，然后重建——属于"改了输入却没登记"，事后无法复现。
3. **整块替换 `drivers/mmc/`**（`abf37d5ed`），连带删掉 839 行，把 12-01 的 eMMC 修复一起回退，
   两天实验建在错误基础上。

所以下面这些是**硬规则**，由脚本保证，不靠自觉。

---

## 1. 四个区域，各管各的

```
~/coding/m7642/                 ── ① 仓库：唯一真相源（进 git）
    baseline/<tag>/                 └─ ② 基线存档：日常只读，绝不改
    tools/host/                     └─ 脚本（全部产物的唯一生成者）
    Documentation/                  └─ 文档
    probes/                         └─ 探针与交接代码

~/coding/m7642-work/<ws>/       ── ③ 工作区：一次实验一份，可随时删除重建
    ws.conf                         └─ 这份工作区的声明（基线 tag + 变更清单）
    initramfs/                      └─ ★ 由脚本从基线**复制**出来的，只在这里改
    config.used                     └─ 由脚本生成：基线 config + ws.conf 的变更
    build/                          └─ 内核 O= 目录
    out/                            └─ 镜像与 .meta
    logs/                           └─ 构建/串口/adb 日志
    runs/                           └─ 每次上机的记录

~/coding/m7642-build/           ── ④ 历史遗留：**不再用于新工作**
    （内有旧的 initramfs-mt76、linux-735-net 等，状态不可考，只作考古）
```

**铁律**

| 规则 | 谁保证 |
|---|---|
| R1 基线存档日常**只读** | `build.sh` 每次先 `git status baseline/<tag>`，非空即中止 |
| R2 `CONFIG_INITRAMFS_SOURCE` **只能**指向 `m7642-work/<ws>/initramfs` | `build.sh` 强制写入并回读校验 |
| R3 模块由 `make modules` 产出、**由脚本**拷进工作区的 initramfs | `build.sh` 的 `[3]` 步 |
| R4 工作区的 `initramfs/` 由 `ws.sh init` 从基线**复制**，不手工拼 | `ws.sh init` |
| R5 产物只出现在 `m7642-work/<ws>/out/` | `build.sh` / `image.sh` |
| R6 每次构建都把用到的 config、initramfs 清单、`.ko` 清单写进 `.meta` | `build.sh` |
| R7 一次只改一个变量；变更必须写进 `ws.conf`，不许"顺手改" | 人 + `build.sh` 记录 |
| **R8 每一步都必须证明自己的结果** | `build.sh` 的 `need_file` / `need_newer` / `need_grep` 断言 |
| **R9 工作区里的 `init` 必须由本工作区的 `init.c` 编译** | `build.sh` 先 `rm init` 再编，`check` 复查 `init -nt init.c` |

---

## 2. 命令（全部在 `tools/host/`）

### 2.0 复用，不要重开（2026-12-04 用户指出）

**工作区是可复用的。** `ws.sh init` 会**重新拷贝 initramfs 并建一个新的 `build/`** ⟹
下一次 `build` 就是**全量编译（约 4 分钟）** ✗；而复用同一个工作区、只改 `ws.conf` 再 `build`，
是**增量编译（约 10 秒）** ✓。

- **默认做法**：`ws.sh set <已有ws> CONFIG_X=y` → `ws.sh build <同一ws>`
- **只有用户明确要求时才 `init` 新工作区** ✓

**关于编译时间**（2026-12-04 实测）：

| 改的东西 | 实测代价 |
|---|---|
| 什么都不改（no-op `build`）| **14.7 秒** ✓ |
| 改 `init.c` / 驱动源码 / 子系统开关（`QUOTA`、`TMPFS`、`MACB`…）| **约 15 秒** ✓ |
| **改全局开关**（`CONFIG_MODULES`、`SMP`、`PREEMPT`、`DEBUG_INFO`…）| **约 4 分钟（全量）** ✗ |

`CONFIG_MODULES=y` 之所以贵，是因为这个符号在源码里被上千处引用 ✗ ⟹ 一改几乎全重编 ✓。
**所以全局开关要一次性改到位** ✓，之后只用局部开关和源码改动 ✓。
- `ws.sh set` 现在是**替换**同名键（不是追加）✓，`ws.conf` 始终是"这份工作区声明了什么"的准确记录 ✓

### 2.1 开一个工作区（仅当需要一份独立快照时）

```sh
tools/host/ws.sh init exact1 wifi-macb
```

做的事：
- 从 `baseline/exact1/` **复制** `initramfs/` 与 `config.used` 到 `m7642-work/wifi-macb/`
- 写 `ws.conf`：`BASE=exact1`、`CHANGES=`（空）
- 校验基线 `git status` 干净

### 2.2 声明变更（唯一的改法）

```sh
tools/host/ws.sh set wifi-macb CONFIG_MODULES=y CONFIG_MACB=y
```

只追加到 `ws.conf` 的 `CHANGES`，**不碰任何文件**。可用的键：

| 前缀 | 含义 |
|---|---|
| `CONFIG_xxx=y\|m` | 写进 config |
| `MODLOAD=/lib/modules/x.ko` | 把该模块加入 `/init` 的加载表 |

### 2.3 构建

```sh
tools/host/ws.sh build wifi-macb
```

顺序（不可调换）：
1. `config.used` = 基线 `config.used` + `ws.conf` 的 `CONFIG_*`
2. 强制 `CONFIG_INITRAMFS_SOURCE=<ws>/initramfs` 并回读校验
3. `make dtbs` → `make modules` → **把 `*.ko` 拷进 `<ws>/initramfs/lib/modules/`** → 删 `usr/initramfs_data.o`
4. `make vmlinux Image`（模块已经进 initramfs，所以这一步之后内核里就是新模块）
5. 写 `out/<ws>.meta`：config md5、initramfs 文件清单 md5、`.ko` 清单、`tramp_at`、`kimage`

### 2.4 打包 / 上机 / 验收

```sh
tools/host/ws.sh image  wifi-macb      # → out/m7642-wifi-macb.img
tools/host/ws.sh verify wifi-macb      # 装机 + 断电上电 + 等 Debian + 跑 verify.d/*
tools/host/ws.sh status wifi-macb      # 相对基线改了什么
```

### 2.5 清理

```sh
tools/host/ws.sh rm wifi-macb          # 删工作区（基线不动）
```

---

## 3. 基线 → 最新代码：正确做法

用户的判断是对的：**基线和最新代码之间只差 WiFi/USB 相关的部分**，所以正确做法是

```
基线内核（不动）
  + 需要的新驱动以模块形式编出来
  + 由 ws.sh build 把它放进工作区的 initramfs
  ⟹ 不改 initramfs 的既有内容
```

**绝对不要**：把整个 `initramfs` 换成某个构建目录；手工 `cp` 任何东西进基线；
把基线目录当工作区用。

**要改 initramfs 的既有文件**（比如 `init.c`）时：在工作区里改 `initramfs/init.c` ✓，
`ws.sh build` 会重新编译它 ✓，然后**登记成新基线**（`ws.sh promote`），而不是回头改 `exact1`。

---

## 4. 每次上机的记录

`ws.sh verify` 会把以下内容写进 `runs/<时间>-<ws>/`：

- 镜像 md5、`.meta`
- `wait-boot.sh` 的原始输出
- 上机后 `ip -br link` / `ip -br addr` / `dmesg | grep -i macb` 的原文
- 结论（人工填 `verdict.txt`）

**没有 `runs/` 记录的结论，不算结论。**

---

## 5. 为什么要有 R8/R9（2026-12-04 事故）

`ws.sh build` 一开始**根本不编译 `init.c`** ✗ —— 它直接用归档里的预编译 `init` ✓。
于是我改了好几次 `init.c`（挂载标志、tmpfs）✓，**镜像里跑的一直是旧二进制** ✗，
而且**没有任何一步报错** ✗。整个下午的几轮"改了没效果"，根因就是这一条 ✓。

同时归档里的 `init.c` 自己也有两处错 ✗（多余的 `}` 让 `main()` 提前结束 ✓、
第二处挂载写成 `rw` 而其上方注释写着 ro ✓），**从来没被编译过，所以从来没人发现** ✓。

现在 `ws.sh` 的做法：

- 每个产物都用 `need_file`（存在且非空 ✓）、`need_newer`（比源码新 ✓）、`need_grep` 断言 ✓
- `init` 编译前先 `rm` ✓，编完必须比 `init.c` 新 ✓，编不过直接 `die` 并打印前 20 行错误 ✓
- `.meta` 里记一行 `init: init.c (md5 -> md5)` 或 `PREBUILT (...)` ✓
- `ws.sh check <ws>` 可以随时复查 ✓，发现 `init` 是预编译的会打 **WARN** ✓
