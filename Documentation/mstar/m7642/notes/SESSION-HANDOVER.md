# 新会话交接说明 —— M7642 显示线（2026-12-06 归档）

> **新会话请先读这一份**，再按需跳转到细节文档。
> 上一轮工作是 18 个"goal round"的自主推进，结论是**归档**（用户的明确决定）。

---

## 0. 一句话现状

**Android 的显示通路已经完全查清（模块级、含实测），但"让 mainline 内核把 GOP 窗口内容送上这块面板"
在黑盒条件下已被系统性实验否证。** 18 轮没有一次让面板显示过我们的内容。

板子现在是 **Android**（`boot_completed=1`），`p8` 是厂方镜像（首字节 `ANDROID!`），
BCB 干净（`misc` 前 13 字节为空）。

---

## 1. 先读什么

| 顺序 | 文件 | 内容 |
|---|---|---|
| 1 | `Documentation/mstar/m7642/notes/display-android-report.md` | **结题报告**：拓扑、已达成、排除清单、剩余缺口、要继续需要什么 |
| 2 | `Documentation/mstar/m7642/HANDOVER.md` §五 / §十 | 更新后的排除表（16–22 条）与归档后的下一步 |
| 3 | `Documentation/mstar/m7642/notes/display-android-flow.md` §1–§69 | 逐条实测记录，**含我自己三次误判的更正** |
| 4 | `Documentation/mstar/m7642/notes/display-write-path.md` | 更早的 90 节主笔记（GOP 层面的实验史）|

---

## 2. 这 18 轮实际确立了什么（可直接复用，不必重做）

1. **驱动在模块里，不在 vmlinux**：`mik.ko`（导出 `MI_DISP_*`）+ `utpa2k.ko`（25 MB，30458 符号，
   导出 `MApi_GOP_*`/`MApi_PNL_*`/`MApi_XC_*`）。两者的 API 实现都是 **`UtopiaIoctl` 的 RPC 分发**。
2. **时序能起**：回放 `Hal_SC_ip_Init_for_internal_timing` + `Hal_SC_sw_db` 后
   `REG_GOP_INT`（`0x1F240420`）稳定 60 Hz（实测 120 次/2 秒）。
3. **SC 有写解锁**：`Hal_SC_set_write_limit` 的 24 条位操作，使"抄不过去"的项 **511 → 99**（1873 项中）。
4. **Android 运行态真值**：gop0/window0 = `CTRL0 0x4051` / `addr 0x2F9Axxxx` / 1920×1080 / pitch 1920；
   OSD `0xF800`；TG `3840×2160`；`GOP_MUX = 0x81`。
5. **GPIO 表**（从内核 Image 直接 dump，24 字节/项 = 三组 `(index, bit)`）：
   `pad 143 → 0x322B86`（TCON 的 SCL）、`pad 144 → 0x322C10`（SDA），都在 **EXT bank**。
6. **MMIO 资源表**：资源号 300 → PM bank（PA `0x1F000000`, 4 MB）；
   301 → non-PM（PA `0x1F200000`, 2 MB）；`0x2000/0x2001` → 另两个 2 MB 区。

---

## 3. 不要再试的（每条都有实测依据）

见 `HANDOVER.md` §五 的 22 条。最容易被"手痒"重试的几条：

* 抄 Android 的寄存器值（**已做到 94.7% 逐字一致**，画面仍非窗口内容）；
* `GOP_MUX` 的各种取值（两态对照 `0x81` vs `0x42` 完全一样）；
* 窗口的地址/位宽/几何/格式（纯红、四象限、100×100 小红块都无反应）；
* 找 SC 的"DE 模式"寄存器（目标地址 `0x1F2606xx`/`0x1F205xxx` **在 Android 真值表里也是 0** ⟹ 地址不存在）；
* 认为是 TCON 停在自测模式（面板内容会随 SoC 的 SC 写入而变 ⟹ TCON 在正常接收）；
* 想"录 MDB 波形"（运行期三个接口寄存器 **30 万次采样零变化**）。

---

## 4. 真正的缺口（要继续只能从这里入手）

1. **SC/mixer 的每窗口基址表** —— `Hal_SC2_mux_set_mainwin_ip_mux` / `Hal_SC_enable_window` 用它选择
   "哪个源的窗口送到面板"，基址来自 `MDrv_XC_Resource_Mapping`，整条路径是 RPC，**静态抽不出写序列**。
2. **init 阶段才写入的那 99 个寄存器** —— 运行期不动，只能在 init 时刻插探针；
   探针已写好（`~/coding/m7642-build/tmp/andprobe/probe32.so`），但**需要修改 Android 系统分区**，
   用户已明确拒绝。
3. `utpa2k.ko` 是 **4.9 内核模块**，装不进本 7.3 内核。

**要继续需要用户提供**：厂方 `kernel/fusion/mstar2/hal/m7642/` 下的 `mhal_sc.c` / `mhal_xc.c` /
`mhal_gpio.c`（任何片段），或同意改 Android 系统分区插 init 探针，或把 `utpa2k.ko` 移植过来。

**用户约束（务必遵守）**：本机**没有串口**，用户**不接受拆机接 JTAG** —— 不要再以硬件调试通道作建议。

---

## 5. 常用操作（照抄即可）

### 5.1 进 Debian（recovery 路）

```bash
A=/usr/bin/adb; S=192.168.10.61:5555
$A kill-server >/dev/null 2>&1; $A start-server >/dev/null 2>&1
$A connect $S >/dev/null 2>&1; sleep 5
$A -s $S shell 'su -c "printf boot-recovery | /vendor/bin/busybox dd of=/dev/block/by-name/misc bs=1 conv=notrunc; /vendor/bin/busybox sync"'
tools/host/powercycle            # 断电 12 s → 上电 → IR POWER
# 之后 ssh root@192.168.10.61 可达（约 40–70 s）
```

回 Android：从 Debian 里 `dd if=/dev/zero of=/dev/mmcblk0p6 bs=1 count=64 conv=notrunc`，再 `powercycle`。

### 5.2 板侧工具（Debian `/root/tools/`）

`mmio-dump`、`riu16`（`--andb/--orb`）、`memfill4`、`fb-pattern`、`gop-poll`、`riu-pagesum`、`riu-wrscan`

### 5.3 重新构建并部署内核模块

```bash
tools/host/ws.sh build disp1          # 产物在 ~/coding/m7642-build/work/disp1/build/drivers/video/fbdev/
scp …/mstar-pnl.ko root@192.168.10.61:/root/
ssh … 'insmod /root/mstar-pnl.ko'
```

---

## 6. 踩过的坑（务必先看，能省几小时）

1. **模块 ABI 必须与运行内核一致**：改过 `CONFIG_MODULE_UNLOAD`/`CONFIG_MODULES` 之后，
   必须**重建并重刷镜像**，否则 `.ko` 报 `this_module section size must match`。
2. **BCB 未清会走 recovery 路的旧镜像**：看起来"刷了没生效"，其实跑的是 `/boot/our.img` 里的旧内核。
3. **不要宽范围读 RIU**：一次扫 `0x1F200000..0x1F280000` 或 `0x1F000000` 整段会把**总线读挂**、
   Android 看门狗重启整机（我踩过两次）。按 4 KB 分块、且只用已验证安全的区间：
   `0x1F240400..0x1F241C00`、`0x1F260000..0x1F268000`、`0x1F201000..0x1F201040`。
4. **`gop-poll` 曾读错寄存器**（按 2 字节算偏移，实际每寄存器 4 字节）——
   因此早期"时序 idle"的结论全部无效，**已修正**（`0x008→0x020` 等）。用之前先确认这一点。
5. **adb 有三份**（`/usr/bin/adb`、`/bin/adb`、项目内一份），服务器会互踢；
   只用一个、且**同一次调用内**完成 `connect + push + shell`。
6. **Android 侧的链路命名空间**：`/system/bin/sh` 的 linker 不含 `/data/local/tmp`，
   必须 `su -c "LD_PRELOAD=/data/local/tmp/xxx.so /system/bin/sh -c :"`；而 `su` 与 shell 的
   mount namespace 又不互通，文件要靠 `su` 自己 `cp`。
7. **测量纪律**：不要问"变了吗"，要问可核对的具体特征（"左上是不是红块"）；
   不要在同一批次里改两个变量；每次写入前保存旧值。

---

## 7. 资产清单

| 类型 | 位置 |
|---|---|
| 结题报告 | `Documentation/mstar/m7642/notes/display-android-report.md` |
| 逐条记录 | `Documentation/mstar/m7642/notes/display-android-flow.md` §1–§69 |
| 内核模块 | `drivers/video/fbdev/mstar-pnl.c` + `mstar-pnl-tables.h`（1076 条厂方写序列）|
| GOP 驱动 | `drivers/video/fbdev/mstar-gflip.c`（默认禁用）|
| 分析工具 | `tools/host/ko-writes.py`、`ko-calls.py`、`riu16.c`、`memfill4.c`、`riu-pagesum.c`、`riu-wrscan.c` |
| Android 探针源码 | `~/coding/m7642-build/tmp/andprobe/probe*.c`（注入通道：dlopen libutopia + 调厂方 API）|
| 厂方模块 | `~/coding/m7642-build/tmp/{mik,utpa2k,kdrv_xc}.ko` |
| 厂方内核 ELF | `~/coding/m7642-build/tmp/android-kernel.{bin,elf}` + `syms.txt` |
| tvconfig | `~/coding/m7642-build/backups/tvconfig.img`（ext4，`debugfs` 可读：`board.ini`、`config/ID108_65S535D_pq/`）|
| 厂方 boot 备份 | `~/coding/m7642-build/backups/partitions/boot-stock-backup.bin` |

---

## 8. 如果要继续，先问用户的三个问题

1. 厂方 `mhal_sc.c` / `mhal_xc.c` / `mhal_gpio.c` 能否拿到（哪怕片段）？
2. 是否允许修改 Android 系统分区（插 init 探针）？
3. 还是要接受"这条线到此为止"，把精力转回别的子系统（eMMC/网络等已完成的部分）？

---

## 9. 2026-12-06 22:1x 补记 —— 上面两条排除依据不成立

归档之后又做了一次**纯离线**复核（未上电），发现本文 §3 与报告 §6 里两条关键前提是错的：

1. **"整条路径是 RPC，静态抽不出写序列"** —— 对 `utpa2k.ko` 的 HAL 层**不成立**。
   `HAL_SC_ip_set_ipmux`（`0x2b2820`）就是 `ldrb/strb` 读-改-写字节寄存器 `RIU+0x205C04`；
   `Hal_SC_mux_set_mainwin_ip_mux`（`0x222b40`）是两条字节写（`0x1F205C04[7:4]`=窗口、
   `0x1F201754[5:2]`=mux）外加一个 8 字节步长的命令队列（`0x00102E02` 为命令字）。
2. **"`0x1F205xxx` 在 Android 真值表里也是 0 ⟹ 地址不存在"** —— 那个区间属于
   `display-android-flow.md` §53.2 的"读即挂总线"禁区，**从来没进过真值表**。
   把"不在表里"当成"表里是 0"、再当成"地址不存在"，是推理跳步。
3. 附带发现：`tools/host/ko-writes.py` 只匹配 `strh`，**`strb`/`str` 全被丢弃** ⟹
   `mstar-pnl-tables.h` 的 1076 条里一条字节写都没有，而源选择恰好只由字节写完成。

⟹ 详见 [`DISPLAY-OPTIONS.md`](DISPLAY-OPTIONS.md)：那里有指令级证据、四条硬矛盾、五条未试项
（A 两个字节 / B 补 `strb` 重抽 / C 60 Hz 重写 / D 双口半屏 / E 探针 diff / F 白嫖 mboot）
和一条最小实验序（每一步都写了"停在这里的条件"）。

**没有放弃归档决定** —— 只是把"已证明不可能"降级为"有一个具体、便宜、未验证的假设"。
