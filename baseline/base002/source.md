# base002 的源码来源（= base001 + 2026-12-05 的四条提交）

| 项 | 值 |
|---|---|
| 内核起点 | `988117cc1` —— `Linux 7.3.5`（gregkh stable，kernel.org 可获取） |
| 分支 | `5g-attempts`（2026-12-05 改名为 `m7642-dev`）|
| 提交数 | **195**（`kernel/patches/0001..0195`，`git am` 顺序即文件名顺序） |
| 配置 | `kernel/config.raw`（人写）→ `olddefconfig` → `kernel/config.used`（实际构建） |
| initramfs | `initramfs/` 整棵树；**`lib/modules/` 已整目录删除**（base001 那 19 个 `.ko` 在 `CONFIG_MODULES` 关闭下一颗都加载不了，白占 2.3 MB，正对 L4 的 initramfs 尺寸悬崖）|
| DTS | `dts/`（`.dtb` 由 `make dtbs` 派生，不入库） |
| 交接脚本 | 仓库 `probes/handoff/`（`mk-multi.sh` 现场从 `System.map` 算偏移） |

## 例外：无 ✓（2026-12-04 19:5x 起）

`initramfs/init` **由 `initramfs/init.c` 现场编译**（`reproduce.sh` 会先 `rm` 掉预编译的那份）。
验证：全新目录 → `git clone` → 195 补丁 → 配置 → 编译 `init.c` → 构建 → 打包 → **上机进 Debian 13.8，且 `/` 是 rw**（判据见 `verify.md`）

### 这一步为什么拖了这么久

归档的 `init.c` **一直编不过** ✗，有两个缺陷：

1. `dump_proc("/proc/net/fib_trie", ...)` 之后有一个**多余的 `}`**，提前关闭了 `main()` ⟹
   `handover:` 这个 label 跑到函数外面 ⟹ gcc 报 `label used but not defined` ⟹ 后面每一行都变成语法错
2. 第二处 userdata 挂载写成 `mount(..., 0, NULL)`（**rw，无 noload**）✗，
   而它正上方的注释写着 "Mount read-only and without journal replay first" ⟹ **代码和注释自相矛盾**

因为编不过，`reproduce.sh` 一直**静默使用归档里的预编译 `init`** ✗ ⟹ 所谓"可复现"只是
"把一个二进制 pin 住" ✓，不是从源码重建 ✓。而 `ws.sh build` 一开始**也**不编译 `init.c` ✗，
导致 2026-12-04 下午改 `/init` 的几轮实验**全部无效** ✓（见 WORKFLOW.md §5）。

修好这两处之后，源码编译出的 `init` 与固定二进制同尺寸（943032 字节）✓，且**上机验证能启动** ✓。
