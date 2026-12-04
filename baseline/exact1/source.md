# exact1 的源码来源

| 项 | 值 |
|---|---|
| 内核起点 | `988117cc1` —— `Linux 7.3.5`（gregkh stable，kernel.org 可获取） |
| 分支 | `5g-attempts` |
| 提交数 | 189（`kernel/patches/0001..0189`，`git am` 顺序即文件名顺序） |
| 配置 | `kernel/config.raw`（人写）→ `olddefconfig` → `kernel/config.used`（实际构建） |
| initramfs | `initramfs/` 整棵树（48 条目，含 `init`/`busybox`/`wpa_supplicant`/固件） |
| DTS | `dts/`（`.dtb` 由 `make dtbs` 派生，不入库） |
| 交接脚本 | 仓库 `probes/handoff/`（`mk-multi.sh` 现场从 `System.map` 算偏移） |

## 例外：无 ✓

`initramfs/init` 现在**由 `initramfs/init.c` 编译而来**（`reproduce.sh` 里那条 `gcc -static -O2`），
不再是 pin 住的二进制。verification：源码重建的 `init` 上机进 Debian 13.8 ✓（2026-12-04，`repro2`）。

追查过程（留档）：真源码原本就在 initramfs 里（`init.c` 113622 字节，12-01 10:26），
而我手上 `m7642/initramfs/init.c` 是一份**没有 12-01 那个修复的旧版** ✗。差异只有两处，
都指向同一件事：**挂载顺序与挂载标志**——

1. 第一段挂载：旧版先 `rw`（无 `noload`），新版先 `ro+noload`
2. ladder step 8 那段：旧版是 30 次 `rw` 重试，新版是 `ro+noload`

根因：Android 重启前把 p26 挂成 rw，内核起来要**重放日志** ⟹ 一串写经过 `max_segs=1` 的
mci 路径 ⟹ 控制器卡死。**只读 + 不重放**就绕过去了（`/` 最终就是 `ext4 (ro,...,norecovery)`）。
12-01 的归档源码注释里原话写着这件事，我今天从头又踩了一遍才读到它。
