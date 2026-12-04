# 2026-12-04 02:16 那次基线的可恢复残留

## 结论（有据）

| 项 | 值 | 依据 |
|---|---|---|
| 编译时间 | `Thu Dec  4 02:16:05 CST 2026` | `strings wifi250.kernel.Image` |
| 构建号 | `#478` | 同上 |
| 工具链 | `Buildroot 2021.11-12449 / GCC 13.3.0` | 同上（与本机 `toolchain/gcc13` 完全一致 ✓）|
| 配置 | `d6cf0c0b`（归一化后 `8ff3bbe6`）| `wifi250.meta` |
| 当时 HEAD | **`9fd98fc2f`** | `git-reflog.txt`：01:59:31 提交它，02:16 编译，02:20:08 才提交下一个 |
| 4 分钟后提交的 | `e88056de9` "restore the ehci debug hooks" | 同上 |

**但编译不出来**：`9fd98fc2f` / `e88056de9` / `70b92dbf9` 三个都编过，
`image_size` 全是 `0xee0000`，而基线是 `0xfb0000`（**小 832 KB** ✗），
且前 2 MiB 纯代码区有 **82.58 % 的 4K 块不同** ✗。

⟹ **02:16 的构建带着未提交的改动**，而那份改动**没有进 git** ✗
（`git fsck` 的 24 个悬空提交里，12-04 的最晚是 01:49 的 stash `e65cbb6fb`，
 之后到 02:16 之间的工作区状态没有被保存 ✗）。

## 还能用的东西

- **`wifi250.kernel.Image`** ✓ —— 基线内核本体（16,449,536 B，`image_size=0xfb0000`）。
  它**能启动、能挂 p26** ✓，可以直接塞进容器当内核用 ✓。
- **`wifi250.config`** ✓ —— 构建时用的配置。
- **init 源码** ✓ —— 不在本目录，在 `m7642/initramfs/init.c`（12-01 10:26），
  编译产物 **943,032 B**，与丢失的那份**同尺寸** ✓；`m7642/initramfs/etc/load-wifi.sh` 也是原始的 ✓。
- **`git-reflog.txt` / `git-branches.txt` / `git-fsck-dangling.txt`** —— 时间线与悬空对象，以后再查不用重新挖。

## 教训

`.meta` 只记镜像 md5/config md5，**不记 git 提交、不记工作区状态、不存 initramfs** ✗ ——
所以"能跑的镜像"和"能重建它的源码"之间可以完全没有联系 ✓。
`tools/host/archive-baseline.sh` 就是为此写的 ✓，但它只能在**基线还在的时候**起作用 ✓。
