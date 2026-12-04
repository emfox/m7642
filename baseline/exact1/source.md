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

## 已知例外

`initramfs/init`（943032 字节，md5 `eae713ad638b`）**暂时无法由 `init.c` 重建**：
`m7642/initramfs/init.c` 编出来是 md5 `01df1a35580c`。按 `BASELINE-STANDARD.md` §1.3，
本基线标记为 `init:non-reproducible`，属于"证据级基线"。

2026-12-04 追查进展：已从字符串差异定位**根因**——基线 /init 先挂 `ro+noload`，
我们的源码先挂 `rw`（触发 ext4 日志重放，控制器卡死）。源码已按此修改 ✓，
但改后重建的 `init`（md5 `14b7f933fb51`）上机仍未进 Debian ✗，尚有一处次要差异未找到。
详见 `initramfs/PROVENANCE.md` 末尾。

## initramfs 的组成与来源

见 `initramfs/PROVENANCE.md`（逐文件：字节数、md5、A/B/C 类别、来源）。
A 类（我们自己产的）必须能由源码重建；B/C 类是被 pin 住的第三方输入，不是可复现对象。
