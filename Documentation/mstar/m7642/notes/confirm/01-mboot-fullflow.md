# 01 · mboot 显示启动全流程（在板二进制确认）

范围：mboot 早期/正常显示初始化 → bootlogo → Android handoff。板子不可达，全部为静态确认；
运行态值只引用既有快照，未做任何动态测试。

**判据等级**（下文逐条标注）：

- **[B]** 在板 `mboot.bin` 反汇编/数据确认（最终依据）。
- **[R]** 既有在板运行态/环境快照（转引，非本轮新采）。
- **[S]** 参考源码/通用机制（`rastack/web/mboot`、`m7642/ref/mstar-mboot`、HAL 头文件）。
- **[I]** 由 [B]/[R] 推出的机制判断。
- **[?]** 静态无法闭合。

---

## 0. 摘要（先给结论）

1. mboot 的显示启动不是单一 `MsDrvGOP_Init`，而是 **U-Boot 式启动命令队列**：
   `MstarProcess`（0x2763ed74）先注册一串启动命令（含 `bootcheck`、`panel_pre_init`、`xc_init`、
   `runtime_pm`、`bootlogo ...`、`panel_post_init` 等），再用 `run_command` 逐条执行。`bootlogo`
   就是命令表里的 U-Boot 命令（0x27402ab4）。[B]
2. **正常 p8 与 recovery 的分叉在 `bootcheck`**：`do_bootcheck`（0x2741c530，switch 在 0x2741c7f0）
   在 recovery 模式直接调 `boot_mode_recovery`（0x2741b564），后者自己按顺序
   `run_command("frcup") / "panel_pre_init" / "xc_init" / "runtime_pm" / "bootlogo 0 0 1 1 <BootlogoFile>"`
   然后执行 `recoverycmd`；正常模式则回到命令队列继续跑后面的 `bootlogo` 等。[B]
3. **`bootlogo_gopidx` 的上游是 `showLogo`（0x274028c4）与 `do_create_osdlayer`（0x27426220）**：
   先 `getenv("bootlogo_gopidx")`，再 `Read_MiscSetting_ToFlash` 取 `m_u8LogoGopIdx`
   （misc 结构偏移 +4），然后 `isBootToRecovery()` 为真时**强制 gopidx=0**。
   `MsDrvGOP_Init` 自身**不读** `bootlogo_gopidx`，gopidx 是入参（r0）。[B]
4. **`delaylogo=true` 只在一个地方被消费**：`MsApi_GetLogoAddrs`（0x27401dec）里对 `bootargs`
   做 `strstr("delaylogo=true")`，并和 `isBootToRecovery()` 组合，决定 logo 缓冲的校验/回退路径；
   它**不**决定 gopidx，也**没有**看到“跳过显示”的分支。参考源码里“`bDelayLogo` 才读
   `bootlogo_gopidx`”的行为在**在板二进制里不成立**（见 §7.2）。[B]
5. **GOP 实例/窗口初始化**：`MsDrvGOP_Init`（0x2744f350）注册 3 个（实为桩）回调、用 `g_IPanel`
   的 width/height/HStart 填 `GOP_InitInfo`、把 RB/Regdma 清 0、`SetForceWrite(TRUE)`、
   `MApi_GOP_InitByGOP(&info, gopIdx)`、`SwitchGOP(gopIdx)`、`MIUSel(gopIdx, g_miu)`、
   `OutputColor(0)`、按 env `GOP_SET_MUX` 调 `MApi_GOP_GWIN_SetMux(cfg, 0xd)`、`SetForceWrite(FALSE)`。
   只对**一个** gopIdx 做这一轮。[B]
6. **`GOP_SET_MUX=2:0:1:3` 的语义**（[B] 解析 + [I] 计算）：环境字符串被解析成
   `(GopIndex, MuxIndex)` 对：mux0→GOP2、mux1→GOP0、mux2→GOP1、mux3→GOP3（4 对，count=4）。
   若 HAL 只落 GOP_MUX 的 3 个 3-bit field，则写入值 `2 | 0<<3 | 1<<6 = 0x42`，
   与 Linux 运行态 `0x1F2405F8=0x42` 一致；Android 运行态为 `0x81`（Android 侧改写）。[B][R]
7. **Mode1 0xC0 不是 mboot 的 bootlogo 路径写的**：0x102fb6→0x1F26216C 的 `0xC0/0x40`
   只有 `HAL_GOP_SetGOPEnable2Mode1`（0x2750dec8）会写，其唯一上游是
   `MDrv_GOP_SetGOPEnable2Mode1`（0x27500c38）← property 分发（`Ioctl_GOP_SetProperty`，0x274eaa94，
   调用点 0x274eb734）← `MApi_GOP_SetProperty`（0x274f94a8，**无任何直接 `bl` 调用者**）。
   PowerState restore（0x2750f66c）只会搬运旧值。mboot 的 bootlogo 路径没有任何一处可达它们。
   ⟹ “0xC0 来自 bootloader”在静态上没有证据，倾向 Android 侧（property 0x0A/PowerState），
   但不能完全排除未解析的调度表路径。[B][?]
8. **mboot 交接给 Android 前已设定的（可确认）**：GOP 实例/窗口/GOP_MUX、GOP 地址/缩放/混合
   （由 `MsDrvGOP_Show` 一系列 `MApi_GOP_*`）、GOP MIU 选择、`MsDrv_PNL_Init` 面板/TCON 配置、
   以及 `MI_BOOTLOGO_BUF(0x24E00000)` 中的 logo 数据。具体到寄存器物理地址，目前只在
   **GOP_MUX(0x1F2405F8)** 和 **0x1F26216C** 两处有直接对应；其余 HAL 逻辑寄存器号未闭合。[B][?]

---

## 1. 证据清单

### 1.1 在板二进制与反汇编

| 文件 | 大小 | MD5 | 说明 |
|---|---|---|---|
| `/home/emfox/coding/m7642-attic/artifacts/probe-out/mboot-part-full-2026-11-17.bin` | 5,242,880 | `2db7eb81c0209e18a1b5d15a79bb2cf9` | **在板 mboot 分区全量**，本报告第一依据 |
| `/home/emfox/coding/m7642-attic/artifacts/mboot-2026-12-05.asm` | 29,512,621 | `9dfb50abb0ab3c3123a7eab6c7407c90` | objdump 文本；**地址含 0x2400 头偏移**，见下 |

**地址换算（关键）**：

- 分区头：file[0]=`0x00002400`（头长）、file[4]=`0x27400000`（加载基址）、
  file[8]=`0x276d0040`（镜像末）、file[0xc]=`0x002d2440`（总长）。
- 主体从 file 0x2400 开始，加载到 `0x27400000`，长度 `0x2d0040`。
- **VA = 0x27400000 + (file_offset − 0x2400)**（`tools/host/mboot-an.py` 采用此定义，旧笔记的地址
  如 0x2744f350 均按此口径，本文同）。
- ⚠ 提供的 `.asm` 是把**含头**的整个 bin 以 `0x27400000` 为基反汇编的，因此 **asm 内标注的地址 =
  真实 VA + 0x2400**（例：`MsDrvGOP_Init` 真实 VA `0x2744f350`，asm 里自 `0x27451750` 起）。
  引用 asm 行号/地址时必须先减 0x2400。
- `m7642/tools/tv/fw/mboot/mboot.bin`（MD5 `8973aad8891539458d1b6136067387ec`，2,958,848 B）
  与在板分区 dump **不是同一份**，不能作为在板依据。

### 1.2 环境 / 运行态快照（既有，转引）

| 文件 | MD5 / 值 | 用途 |
|---|---|---|
| `m7642-build/backups/env-20261204-233433-primary.bin` | `84933171c3a275002d5ae01b65662ef8` | env（与 backup 内容相同，md5 一致） |
| `m7642-build/backups/env-20261204-233433-backup.bin` | `84933171c3a275002d5ae01b65662ef8` | 同上 |
| `m7642-build/backups/dtb.img` | `b3e1886db49b2299e363bf1f611e7d97` | DTB（本轮未用于显示结论） |
| `m7642-build/analysis/android-gop-dump.txt` | `0a4b3f56424902cb11fdda4101f7c652` | Android 运行态 GOP dump（`0x1f2405f8=0x81`） |
| `m7642/Documentation/.../notes/static/display-linux-scmux-2026-12-23.txt` | `509a156338c0c1248b2abab9fa739a48` | Linux 运行态：`0x1f2405f8=0x42`、`0x1f26216c=0x0002` |

关键 env（在板，2026-12-04 dump）：

```
bootargs=... delaylogo=true ... GOPDst=3 ... MIRROR=0 ... recovery_fbaddr=0x2D100000 ...
         tcon_type_extend=ST6451D02-5 tcon_type_pmu=CS602 tcon_type_gamma=CS602 ...
bootcmd=mmc read.p 0x23000000 dtb 0x00100000; mmc read.p 0x25000000 boot 0x02000000; bootm 0x25000000
bootlogo_gopidx=2
GOP_SET_MUX=2:0:1:3
MI_BOOTLOGO_BUF_ADR=0x24E00000   MI_BOOTLOGO_BUF_LEN=0x1000000
MI_GOP_GWIN_RB_ADR=0x2D100000    MI_GOP_GWIN_RB_LEN=0x1000000
MI_AN_RECOVERY_BUF_ADR=0x2D100000 MI_AN_RECOVERY_BUF_LEN=0x2000000
MI_DISP_AUTO_DOWNLOAD_ADR=0x25E0C000 MI_DISP_AUTO_DOWNLOAD_LEN=0x32E000
MI_MBOOT_MEM_USAGE_ADR=0x07400000 MI_MBOOT_MEM_USAGE_LEN=0x2400000
recoverycmd=mmc erase.p misc; mmc rescan; ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm 0x45000000
stagecmd=mmc read.p 0x30000000 boot 0x2000000
BootlogoFile=/tclconfig/ffalcon/boot0.jpg
_BootlogoFile=/tvconfig/bootlogo.jpg
```

> 该 env 明显被改过（`M7642TEST=hello`、`db_table=1`、`osdcEnableFlag=0x0` 等），
> `bootcmd` 是否厂商原值无法从本 dump 判断。

### 1.3 参考代码（只做机制参考，不做最终判据）

- `rastack/web/mboot/MstarApp/src/MsBoot.c`、`MstarApp/src/bootlogo/MsBootLogo.c`、
  `MstarCore/src/drivers/gop/MsDrvGop.c`
- `m7642/ref/mstar-mboot/MstarApp/src/bootlogo/MsPoolDB.c`
- `m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-gflip.c`（GOP 寄存器寻址公式、
  `GOP_MUX=0x7e`/`0x1F2405F8` 的换算）

---

## 2. 端到端启动流程（正常 p8）

### 2.1 入口：`MstarProcess` 的命令队列

- `MstarProcess` 函数入口 0x2763ed74（日志标签 `MstarProcess`，字符串 0x27684a15）。
- 0x2763ee40 `bl 0x2748f0b0` → 0x2763ee44 `bl 0x2748f2a4`（注册**正常启动命令表**）
  → 0x2763ee48 `bl 0x27400860`（`getFirstCmd`）。
- 0x2763ee84 起循环：`cmd->type==1` 时 0x2763eebc `bl 0x274a9a18`（`run_command(cmd,0)`），
  前后打 `[AT][MB][%s][%lu]_start/_end`；0x2763eeec `bl 0x27400954`（取下一命令）。[B]
- 队列 API：`Add_Command_Table` 0x274006ac（字符串 0x276842de）、`getFirstCmd` 0x27400860、
  `getNextCmd` 0x27400954 附近。[B]

### 2.2 `0x2748f2a4` 注册的正常启动命令顺序（[B]）

| 顺序 | 命令 | 备注 |
|---|---|---|
| 1 | `bootcheck` | → `do_bootcheck`（recovery 分叉点） |
| 2 | `wdt_enable` | |
| 3 | `qhb_check` | |
| 4 | `loadcm4` | |
| 5 | `if_boot_to_pm` | |
| 6 | `frcup` | |
| 7 | `panel_pre_init` | **面板/TCON 初始化入口** |
| 8 | `unlockcmi` | |
| 9 | `xc_init` | |
| 10 | `runtime_pm` | |
| 11 | `bootlogo ...` | **条件注册**，见 §2.4 |
| 12 | `mmc slcrelwrchk` | |
| 13 | `readArmFw;readOptee` / `readKL`（条件） | |
| 14 | `panel_post_init` | |
| 15 | `bootKL`（条件） | |

之后才是 U-Boot 常规 `bootcmd`（`mmc read dtb` → `mmc read boot` → `bootm`）。[B][I]

### 2.3 `panel_pre_init` 实际做什么

- 命令函数 0x2743fc70（`do_panel_pre_init`，日志标签 0x276839f0，`[AT][MB][panel_pre_init]`）。
  可带 `-d` / `-s` 选项，分别调 0x2743f698 / 0x2743f8ac。
- 这两个 helper 都会调用 **PNL 初始化函数 0x27474b28**（内含日志标签 `MsDrv_PNL_Init`，
  该函数被 0x2743f7f0、0x2743fb44 调用），并在内部走 panel.ini / panel 参数，最终把 PNL/TCON
  配好。字符串 `Init_TCON_Panel`（0x2768417c）**没有被任何代码直接引用**（只有字符串表），
  说明 TCON 初始化通过 PNL/表驱动间接发生，具体表项本轮未展开。[B][?]
- 正常与 recovery 都会运行 `panel_pre_init`（recovery 是显式 `run_command`，正常是队列第 7 条）。[B]

### 2.4 `bootlogo` 命令的构造（正常列表 0x2748f2a4）

在 0x2748f38c～0x2748f3f4：

- `getenv("BootlogoFile")`（0x2768c17c）；
  - 不存在 → 队列里加入纯 `bootlogo`；
  - 存在且含 `"system"`（`strstr(...,"system")`）→ 取 `_BootlogoFile`，仍为空则纯 `bootlogo`；
  - 存在且不含 `"system"` → 拼 `sprintf("bootlogo 0 0 1 1 %s", BootlogoFile)`。
- 是否加入还受 env `logo` 控制：`getenv("logo")` 取值 `v`，`v-1 <= 1`（即 1 或 2）才加入；
  取 0 则跳过（0x2748f3f8～0x2748f43c）。当前 env 无 `logo` → 走默认加入。[B]

### 2.5 `do_bootlogo`（0x27402ab4，命令 `bootlogo`）

- 参数：`bootlogo [DispX DispY HorStretch VerStretch] [PhotoPath]`；
  0x27402b1c 判断 argc，`argv[1..4]` 用 `simple_strtoul`（0x274ba228）解析（默认 0/0/1/1），
  `argv[5]` 为 PhotoPath。0x27402bbc 起缺省 `DispX=0,DispY=0,HStretch=1,VStretch=1`。
- 0x27402c10 `bl 0x2743f654`：面板未就绪则打印 `Panle is not ready`（原文拼写）并返回失败。
- 0x27402cb4 起：若 `PhotoPath` 存在则走文件/path 读取（`tvconfig` 前缀、vfs/fat），
  否则用内建 logo 流程；最后得到 `(addr,size)` 并 0x27402ee4 `bl 0x274a3130`（分配/对齐）。
- 0x27402ff4 `bl 0x274427d0(addr,size)`：该 wrapper = 0x274512c4(设置全局) + 0x274512b4(取回全局)，
  返回“logo 源缓冲地址”。[B]
- 0x27403008 把 `DispXY/Stretch` 打包，0x27403014 `bl 0x2740233c`（`showLogo`）。
- `showLogo` 返回非 0 时记错误并退出；否则记录 `[AT][MB][Show Logo]`（在 MsApiDisplay_Logo 内）。[B]

### 2.6 `showLogo`（0x2740233c）→ `MsApiDisplay_Logo`（0x27441184）

1. 取 `src_info`（sp+0xf8）：`u32Addr` = 上一步 `r2`；宽/高/行距由全局 getter
   0x27451254 / 0x27451274 / 0x27451294 给出；`u32ColorFmt=0xe`（YUV422，代码常量）。[B]
2. 取 `dst_info`（sp+0xe4）：`u32ColorFmt` 由 0x2744f0ac 填；宽高被 clip 到 panel 尺寸
   （比较 r5->[+0xc] 的 panel 函数返回值）。[B]
3. **0x27402848 `bl 0x27401dec` = `MsApi_GetLogoAddrs(&addr, &len)`**：
   - 0x27402888 `dst_info.u32Addr = [sp+0x10c]`（MsApi_GetLogoAddrs 的返回值）。
   - 失败则 `get bootlogo addr error`。
4. **gopidx 选择**（0x274028c4 起）：`getenv("bootlogo_gopidx")` →
   `simple_strtoul`，否则 `Read_MiscSetting_ToFlash`（0x2740f658）取 misc 结构偏移 +4 的
   `m_u8LogoGopIdx`；随后 0x274028fc `bl 0x2741c470`（`isBootToRecovery`），
   0x27402908 `movne r5,#0` → **recovery 时强制 0**。日志
   `[%s] GOP Boot Logo Index %d`（0x27402914）。
5. 0x2740295c `bl 0x27441184`：`MsApiDisplay_Logo(gopIdx, rect*, src_info*, dst_info*,
   dispX, dispY, stretchH, stretchV, ...)`，栈参数来自 sp+0x8c/0x90 打包。[B]

`MsApiDisplay_Logo`（0x27441184）：

- 0x2744120c 校验 `dst_info->u32Addr`（0x274bbc58）；
- 0x27441234 `bl 0x2744f1f8`（辅助）；0x2744123c **`bl 0x2744f350` = `MsDrvGOP_Init(gopIdx)`**
  （全二进制仅两处调用：这里与 `do_create_osdlayer` 的 wrapper）；
- 0x27441240 `bl 0x274963d0`（未定名辅助）；0x27441250 `bl 0x2744f228`（接收 src/dst info 的
  后续配置入口，具体语义未展开）；
- 0x27441254 起对 src/dst 的 colorFmt 字段做移位变换（`ubfx` 拆字节重排）；
- 0x274412d0 `bl 0x2740f658` 读 misc，取 `m_u8MirrorMode`（[sp+0x21]）：
  1 → `<<set_mirror V & H ON!!>>` 并 0x274fade0/0x274facdc；2 → `<<set_mirror V ON!!>>`；
  3 → `<<MOD H_Mirror Enable!!>>` 等；然后 0x2744f6d8 **`MsDrvGOP_Show`**；
- 最后日志 `[AT][MB][Show Logo][%lu]`。[B]

### 2.7 `MsDrvGOP_Init`（0x2744f350）

| 步 | 地址 | 动作 |
|---|---|---|
| 1 | 0x2744f39c / f3ac / f3b4 | 调 0x274fb390(0x2744f008)、0x274fb438(0x2744f010)、0x274fb4dc(0x2744f018)；这三个函数是**桩**（分别 `mov r0,#0;bx lr`、`mov r0,#0x60;bx lr`、空），对应源码里的 XC/OSD 三个回调位置 → **mboot 不做真实 XC/OSD 合成** |
| 2 | 0x2744f3c4–f3e4 | 用 `g_IPanel`（全局对象指针 0x276b9694）的方法取 width/height/HStart，填栈上 `GOP_InitInfo` |
| 3 | 0x2744f3e4–f430 | 把 `sp+0x40/44/48/4c` 高 8 位清零（RB/Regdma 置 0），并把若干字段字节清 0 |
| 4 | 0x2744f434 | `bl 0x274f9c48` = `MApi_GOP_GWIN_SetForceWrite(1)` |
| 5 | 0x2744f440 | **`bl 0x274fb974(&info, gopIdx)` = `MApi_GOP_InitByGOP`** |
| 6 | 0x2744f448 | `bl 0x274fa4d8` = `MApi_GOP_GWIN_SwitchGOP(gopIdx)` |
| 7 | 0x2744f4c4 | `bl 0x274fbaa8(gopIdx, g_miu)` = `MApi_GOP_MIUSel`，MIU 来自全局 `[0x276b2b00+0xc48]` 指向的字节（`BOOTLOGO SET GOP MIU[%d]`） |
| 8 | 0x2744f4cc | `bl 0x274fa0c4(0)`（输出颜色类；`MApi_GOP_GWIN_OutputColor`） |
| 9 | 0x2744f4d0 起 | `getenv("GOP_SET_MUX")` → 解析 → `MApi_GOP_GWIN_SetMux`；env 不存在则走 misc 分支，见 §4.2 |
| 10 | 0x2744f640 | `bl 0x274f9c48(0)` = `SetForceWrite(0)` |
| 11 | 0x2744f674 | 返回（pop 在 0x2744f678） |

日志：`BOOTLOGO SET GOP INDEX[%d]`（0x2769a078）、`BOOTLOGO SET GOP MIU[%d]`（0x276892e3）。
函数内**没有** `bootlogo_gopidx` 字符串引用（其引用见 §1.2 全量 xref：只有 0x274028c4、0x27426220）。[B]

### 2.8 `MsDrvGOP_Show`（0x2744f6d8）

调用形态 `Show(gopIdx, dst_info, ..., dispX, dispY)`（r0=gopIdx, r1=dst_info, r2/r3 与栈参数为
stretch/disp 信息）。下列调用点全部在 `0x2744f6d8..0x2744fb58`（[B] 逐条 bl 目标），
wrapper 名称由各 wrapper 内部日志字符串回读：

| 调用点 | 目标 | 回读到的 API 名 / 作用 |
|---|---|---|
| 0x2744f74c | 0x274f9c48 | `MApi_GOP_GWIN_SetForceWrite(1)` |
| 0x2744f754 | 0x274fa4d8 | `MApi_GOP_GWIN_SwitchGOP(gopIdx)` |
| 0x2744f75c | 0x2740f658 | `Read_MiscSetting_ToFlash` |
| 0x2744f774/780 | 0x27474b14 | 读面板/路径信息（辅助） |
| 0x2744f79c | 0x274fa5d0 | 内部日志含 `MApi_GOP_GWIN_GetFreeWinID` / `MApi_GOP_GWIN_SetGOPDst` 的 helper |
| 0x2744f7ac/7c8 | 0x274fc238 | 含 `MApi_GOP_GetChipCaps` 日志的 caps 读取 |
| 0x2744f990 | 0x2744f10c | 辅助 |
| 0x2744f994 | 0x274fa898 | 含 `MApi_GOP_GWIN_GetFreeFBID` / `Destroy32FB` 的 helper |
| 0x2744f9a4 | 0x274fa6b0 | 含 `MApi_GOP_GWIN_GetFreeWinID` / `GetFree32FBID` 的 helper |
| 0x2744fab0 | 0x274fb038 | `MApi_GOP_GWIN_Map32FB2Win` |
| 0x2744fabc | 0x274fb134 | `MApi_GOP_GWIN_Get32FBInfo` |
| 0x2744fae8 | 0x274fa9d8 | `MApi_GOP_GWIN_SetBlending` / `Set_STRETCHWIN` |
| 0x2744faf4 | 0x2749f168 | `getenv("osdcEnableFlag")`，与 `"0x1"` 比较 |
| 0x2744fb44 | 0x274fbe4c | `MApi_GOP_SetConfigEx`（仅当 `osdcEnableFlag==0x1`，日志 `OSDC Disable,normal case set OSD before gamma`） |
| 0x2744fb4c | 0x274f9c48 | `SetForceWrite(0)` |
| 0x2744fb58 | 0x274fa0dc | `MApi_GOP_GWIN_Enable` |

- 0x2744fb44 那条受 env `osdcEnableFlag` 控制；本机 env 为 `osdcEnableFlag=0x0`，
  所以这条 `SetConfigEx(..., 9, ...)` 在本机不会走。[B][R: env]
- 0x2744f75c 之后还有 misc 驱动的 mux/path 选择（0x2744f79c 前），细节未逐条闭合。[?]
- 这与源码“SetForceWrite→SwitchGOP→SetStretch→SetGOPDst→CreateFB→MapFB→Blending→
  SetForceWrite(0)→Enable”的**模式**一致，但本板调用名/地址以上表为准。[B][I]

---

## 3. 正常 p8 与 recovery 的显示初始化差异

| 维度 | 正常 p8 | recovery | 证据 |
|---|---|---|---|
| 命令来源 | `MstarProcess` 启动队列（0x2748f2a4） | `bootcheck` → `boot_mode_recovery`(0x2741b564) 直接 `run_command` | [B] |
| 触发 | `do_bootcheck` 判非 recovery | `do_bootcheck` 0x2741c7f0 跳转表 → 0x2741c848 `bl 0x2741b564` | [B] |
| panel | `panel_pre_init`（队列第 7） + `panel_post_init`（队列后段） | `panel_pre_init`（在 recovery 函数里显式） | [B] |
| `xc_init`/`runtime_pm` | 队列中跑 | 在 recovery 函数跑 | [B] |
| bootlogo | 队列中的 `bootlogo ...`（是否带路径取决于 `BootlogoFile`） | `bootlogo 0 0 1 1 <BootlogoFile 或 _BootlogoFile>`（0x2741b630–0x2741b688） | [B] |
| **gopidx** | env `bootlogo_gopidx`（本机=2），否则 misc `m_u8LogoGopIdx` | **强制 0**（showLogo 0x27402908） | [B] |
| **logo 目标缓冲** | `delaylogo=true` 且非 recovery → “delay” 校验路径：用 `MI_BOOTLOGO_BUF_ADR`(id 0x18)，校验容量；失败再试 env `bootlogo_buffer` 或 `E_MMAP_ID_PVR_DOWNLOAD` 分区 | 非 delay 路径：先试 id 0x18，失败回退 id 0x10 `MI_GOP_GWIN_RB_ADR`（默认 0x09C77000） | [B] |
| 结束 | `bootcmd`（mmc read dtb/boot; bootm） | `recoverycmd` 或默认 `mmc read.p 0x45000000 recovery 0x00800000; bootm 0x45000000` | [B] |
| 是否置 `E_MMAP_ID_RECOVERY_BUFFER_ADR` | 否 | 0x2741b68c–0x2741b6a4：若 env 存在则 `bl 0x2742f0c0(1)` | [B] |

**可确认的运行态差异**：恢复路径（Linux）`0x1F2405F8=0x42`、`0x1F26216C=0x0002`；
Android 正常路径 `0x1F2405F8=0x81`、`0x1F26216C=0x00C2`。[R，转引]

---

## 4. 环境变量/参数的读取与写入路径

### 4.1 `bootlogo_gopidx`

- **读取点只有两处**（全量字符串 xref）：
  1. `showLogo` 0x274028c4（`ldr` 字符串 0x276895ea，0x274028cc `bl 0x2749f168` = `getenv`）；
  2. `do_create_osdlayer`（`osd_create` 命令的另一条链）0x27426220。
- 回退：`Read_MiscSetting_ToFlash(0x2740f658)` → misc 结构 +4 字节（`m_u8LogoGopIdx`）。
- recovery 覆盖：`isBootToRecovery()`（0x2741c470，读全局 boot mode；mode==2 分支）为真 → 0。
- **下游**：showLogo 把 gopidx 作为 r0 传给 `MsApiDisplay_Logo` → `MsDrvGOP_Init` → `MApi_GOP_InitByGOP`
  →（`Ioctl_GOP_Init`）→ `HAL_GOP_Init`；再到 `MsDrvGOP_Show`。`MsDrvGOP_Init` 内**无** env 读取。[B]
- `do_create_osdlayer`（`osd_create` 命令）走同一 env/misc 规则，但**不**做 recovery 强制 0，
  然后 0x27426284 `bl 0x2744235c` → 0x2744237c 调 `MsDrvGOP_Init`。该命令用于脚本/调试，
  不在正常启动队列中。[B]

### 4.2 `GOP_SET_MUX`

- 读取：`MsDrvGOP_Init` 0x2744f4d0 `getenv("GOP_SET_MUX")`。
- 解析（0x2744f528–0x2744f56c）：逐字节，只在 `'0'..'9'` 时记录；遇到 `:` 等非数字即跳过；
  每个数字写入 `(byte 值, byte 序号)` 对，序号即 mux 编号；最后 `[sp+0x6c]` 写计数。
  `2:0:1:3` → `(Gop=2,Mux=0),(Gop=0,Mux=1),(Gop=1,Mux=2),(Gop=3,Mux=3)`、count=4。
- 调用：0x2744f63c `bl 0x274fa1c0(sp+0x60, 0xd)` = `MApi_GOP_GWIN_SetMux(cfg, 13)`；
  0x274fa1c0 再通过 0x274bc370 下发（命令号 8），最终到 `HAL_GOP_GWIN_SetMUX`。
- **env 缺失分支**（0x2744f570 起）：`bl 0x2740e388(sp+0x50)` 读 misc（`[sp+0x50]==1` 与否），
  分别构造 `GOP_MuxConfig` 并调用 **0x274fa368(sp+4, 0x34)** 或 **0x274fa1c0(sp+0x60, 0xd)**。
  旧笔记只写了 env 分支，漏了这个默认分支。[B]
- 写入值推断：GOP_MUX 为 3 个 3-bit field（mux0..2），`2 | 0<<3 | 1<<6 = 0x42`；
  与 Linux 运行态 0x42 一致。Android 运行态为 0x81（Android 重新配置）。[I][R]

### 4.3 `delaylogo`

- 唯一消费点：`MsApi_GetLogoAddrs`（0x27401dec）：
  - 0x27401e44 `getenv("bootargs")`；0x27401e58 `strstr(bootargs, "delaylogo=true")`；
  - 0x27401e6c `isBootToRecovery()`；0x27401e70/0x27401e74：`delaylogo=true && !recovery`
    → 走 0x27401fb4 “delay” 分支；否则（无 delaylogo 或 recovery）→ 0x27401e78 非 delay 分支。
- **delay 分支**（0x27401fb4）：
  - 先构造名字 `E_MMAP_ID_BOOTLOGO_BUFFER`，0x27401ff8 取 id 0x18 `MI_BOOTLOGO_BUF_ADR`；
  - `If_LogoBufSize_OK`（0x27401ae0，内部 `Cal_DecLogoSize` 0x274018b8）校验容量；
  - 容量不足 → 0x27402080 `getenv("bootlogo_buffer")`；无该 env 则改用
    `E_MMAP_ID_PVR_DOWNLOAD`，经 0x2742c0f4 / 0x2742c3a0 取分区大小；
  - 仍不足：日志 `Fail to delay bootlogo because the size of buffer is less than 0x%x Align_1KB(...)`，
    返回失败（-1）。
- **非 delay 分支**（0x27401e78）：取 id 0x18，失败则回退 id 0x10
  `get_map_addr_from_env(0x10, 0x9c77000, ...)`（`E_DFB_FRAMEBUFFER_ADR` 日志）；
  成功后 0x27475bfc 求 MIU 并 `BOOTLOGO SET GOP MIU[%d]`。
- **未发现**“delaylogo 为真就不显示”的分支：showLogo 仍会走 `MsApiDisplay_Logo`/`MsDrvGOP_Show`。
  因此 `delaylogo` 在本板二进制里的可确认作用只有“缓冲选择 + 容量校验 + 回退”，
  是否还有 Android 侧语义（kernel 读 `delaylogo=true`）不在本报告范围。[B][?]

### 4.4 `GOPDst`

- 在 mboot 中**没有** `getenv("GOPDst")`；字符串 `"GOPDst"` 只作为函数名
  `HAL_GOP_GetGOPDst`（0x27650374）的一部分出现在 HAL 日志里（引用点 0x2750e9c8）。
- 值 `GOPDst=3` 在 `bootargs` 里，由 Android/Linux 消费；mboot 的 `MsDrvGOP_Show` 自己按
  其内部逻辑设 dst（源码里为 `E_GOP_DST_OP0`）。**mboot 不读该 env**。[B]

### 4.5 `MIRROR`

- mboot 不 `getenv("MIRROR")`（字符串无独立引用）；镜像行为来自
  `Read_MiscSetting_ToFlash` 的 `m_u8MirrorMode`（在 `MsApiDisplay_Logo` 0x274412d0 处读取），
  然后调 0x274fade0(1)/0x274facdc(1)/... 做 H/V mirror 或 MOD H mirror。[B]
- `MIRROR=0` 是 bootargs 给 Android 的；mboot 侧与之无直接关系。[B]

### 4.6 `recovery_fbaddr`

- mboot **不读取** env `"recovery_fbaddr"`；该字符串只出现在 `syncMmap2bootargs`
  类函数里，用来**写入 bootargs**：
  - 0x27423984 `0x27420b74("recovery_fbaddr", 1)`（同步/移除条目）；
  - 0x2742465c 用 `"%s=0x%llx"` 拼 `recovery_fbaddr=0x...`（地址取自 mmap；
    源值即 env `MI_AN_RECOVERY_BUF_ADR`=0x2D100000 / id 0x1c），再 0x274246b0
    `0x27420fc4("recovery_fbaddr", ..., 1)` 写回 bootargs，失败日志
    `sync ENV_RECOVER_BUFFER fail`。
- ⟹ cmdline 里的 `recovery_fbaddr=0x2D100000` 是 mboot 由 **`MI_AN_RECOVERY_BUF_ADR`**
  派生并写入 bootargs 的，不是从 cmdline 读回。旧文档把它当作“来自 cmdline 的显存地址”时，
  应补充这个上游。[B]

---

## 5. 内存与地址空间

### 5.1 MMIO / 寄存器窗口

| 项 | 地址 | 来源 | 说明 |
|---|---|---|---|
| GOP RIU 窗口基址 | `0x1F200000` | [B] mboot 数据 0x276c2934、0x276c2d80 均出现 `0x1F200000` | 运行态 probe 以 0x1F200000 为 RIU 映射基（`display-linux-scmux` 等） |
| GOP_MUX（gop0 global） | `0x1F2405F8` | [B][R] | GOP_REG 公式见 `mstar-gflip.c`；运行态 0x42(Linux)/0x81(Android) |
| Mode1/VOP 寄存器 | `0x1F26216C`（逻辑 reg id `0x102fb6`） | [B] mboot HAL；[R] 0x2/0xC2 | 逻辑 id 通过 `HAL_GOP_Write16Reg`(0x2750cc34) 的间接寻址落到物理地址 |
| 时序块 | `0x1F262010` | [S] `mstar-gflip.c`（Linux 侧写 HS_PIPE 时读 HStart） | 属参考/运行态 |
| GOP 寄存器 bank | `0x1F240400` 起（GOP0 global），每 bank 0x200 | [R] `android-gop-dump.txt` 与 [S] 公式 | mboot 端未直接给物理地址 |

- mboot 数据里出现 `0x1F200000`、`0x1F000000`、`0xBF600000` 等（0x276c2d80 附近），
  与 RIU/DRAM 映射上下文一致，但该表用途未逐项闭合。[?]

### 5.2 保留/缓冲 RAM（来源：env；mboot 通过 mmap 表 id→env 名读取）

mboot 的 mmap 表在 0x276b3d88，每个 12 字节：`{id, 策略名, env 名}`；`get_map_addr_from_env`
（0x27420ab4）会拼 `_ADR`，`0x2742081c`/`0x2741f934` 处理名字与值。[B]

| mmap id | 策略名 | env 名 | 在板值 |
|---|---|---|---|
| 0x10 | E_DFB_FRAMEBUFFER | `MI_GOP_GWIN_RB` | `0x2D100000` / `0x1000000` |
| 0x18 | E_MMAP_ID_BOOTLOGO_BUFFER | `MI_BOOTLOGO_BUF` | `0x24E00000` / `0x1000000` |
| 0x1c | E_MMAP_ID_RECOVERY_BUFFER | `MI_AN_RECOVERY_BUF` | `0x2D100000` / `0x2000000` |
| 0x1b | E_MMAP_ID_MBOOT_MEM_USAGE | `MI_MBOOT_MEM_USAGE` | `0x07400000` / `0x2400000` |
| 0x1d | — | `MI_AN_LZO_MEM_USAGE` | env dump 未见 |
| （env 中另有） | — | `MI_DISP_AUTO_DOWNLOAD` | `0x25E0C000` / `0x32E000` |
| （env 中另有） | — | `MI_MENULOAD_BUF` | `0x23FB8000` / `0x20000` |
| （env 中另有） | — | `MI_CM4_VOICE` | `0x30F00000` / `0x200000` |
| （env 中另有） | — | `MI_DISPOUT_DEMURA` | `0x2C93C000` / `0x300000` |
| （env 中另有） | — | `MI_DISP_FRC_R2` | `0x31D03000` / `0x500000` |

- **mboot 自身镜像**：`0x27400000..0x276d0040`（0x2d0040），与 `bootcmd` 的 `boot` 读地址
  `0x25000000` **不重叠**；但 `0x25000000` 与 `MI_BOOTLOGO_BUF`（0x24E00000..0x25E00000）
  **重叠**，并与 `MI_DISP_AUTO_DOWNLOAD`（0x25E0C000..）相邻/重叠。
  ⚠ 若 `bootcmd` 先把 boot 读入 `0x25000000`，它会踩掉 `0x25000000..0x25E00000` 的
  bootlogo 缓冲（16 MB 中的后 14 MB）。这是**当前 env 的实测配置**，是否厂商原状未知；
  与 `delaylogo=true`“把 logo 留在 DRAM 给 Android”的意图直接冲突，建议单独核对 env 来源。[B][?]
- `dtb` 读地址 `0x23000000`（1 MB）不与上述重叠。
- `recoverycmd` 把 recovery 镜像读到 `0x45000000`（8 MB）——注意不是
  `MI_AN_RECOVERY_BUF_ADR=0x2D100000`；两者关系本轮未闭合（可能分别给“recovery 分区
  加载地址”和“recovery_framebuffer”）。[?]
- `stagecmd` 读 boot 到 `0x30000000`（32 MB）。

### 5.3 logo 缓冲的实际使用链

- 目标缓冲地址：`MsApi_GetLogoAddrs` 写入 `dst_info.u32Addr`（showLogo 的 sp+0xe4）；
  本机正常路径取 `MI_BOOTLOGO_BUF_ADR=0x24E00000`，recovery 回退可能取
  `MI_GOP_GWIN_RB_ADR=0x2D100000`。
- 容量校验：`If_LogoBufSize_OK(0x27401ae0)` ↔ `Cal_DecLogoSize(0x274018b8)`，
  `delaylogo` 路径要求 logo 尺寸对齐到 1 KB。
- 源缓冲：`do_bootlogo` 解出的 logo 地址经 0x274427d0（0x274512c4 保存全局 / 0x274512b4 取回）；
  showLogo 把它作为 `src_info.u32Addr`。
- `MI_GOP_GWIN_RB` 在 `get_map_addr_from_env` 的**代码默认值**是 `0x09C77000`
  （0x27401f18 的字面量），仅当 env `MI_GOP_GWIN_RB_ADR` 缺失时使用；本机 env 存在。[B]

---

## 6. 寄存器写入（mboot 侧可确认部分）

> mboot 的 GOP HAL 用“逻辑寄存器号 + 间接寻址”访问，物理地址需经 `HAL_GOP_Write16Reg`
> （0x2750cc34）里的块映射求得。只有少数逻辑号/物理地址在本轮闭合，其余列“未闭合”。

| 物理地址 / 逻辑 ID | 字段/bit | 写入函数/API | 写入时机 | 运行态值 | 证据 |
|---|---|---|---|---|---|
| `0x1F2405F8` GOP_MUX | 3×3-bit（mux0..2） | `MsDrvGOP_Init`(0x2744f350) → `MApi_GOP_GWIN_SetMux`(0x274fa1c0) → `HAL_GOP_GWIN_SetMUX` | bootlogo 初始化（`GOP_SET_MUX` 存在） | Linux `0x42`；Android `0x81` | [B] env 解析 + API；[R] Linux 0x42；[I] 0x42=2\|0<<3\|1<<6 |
| `0x1F26216C`（ID `0x102fb6`） bits[6:7] | Mode1 enable（mask 0x00C0，置 0x40） | `HAL_GOP_SetGOPEnable2Mode1`(0x2750dec8)（写 mask 0xC0/0x40） | 仅 property 0x0A 路径；**bootlogo 路径不可达** | Linux `0x0002`；Android `0x00C2` | [B] 调用链；[R] 转引 |
| `0x1F26216C` bits[1:0] | VOP path | 0x27510650（经 0x2750b814） | 不在 bootlogo 路径 | 2（两边一致） | [B][R] |
| `0x1F26216C` 整字 | PowerState restore | 0x2750f66c（保存/恢复表，含 0x102fb6 全字） | 未在 bootlogo 路径调用 | — | [B] |
| GOP_InitInfo `RB/Regdma`（栈） | 高 8 位清 0 | `MsDrvGOP_Init` 0x2744f3e4–f430 | 每次 GOP init | — | [B] |
| GOP 控制/窗口/色彩/时钟 等 | 逻辑 reg id 若干（0xb80/0xb82/0xb86/0xb88/0xb8a/0xbfe/0x1ffe/0x1ff8…） | `HAL_GOP_Init`(≈0x2750ce80)、`Ioctl_GOP_Init`(约 0x274e7594 起)、`MsDrvGOP_Show` 的 MB 调用链 | bootlogo 初始化/显示 | 未逐项对应 | [B] 调用存在；物理映射 [?] |
| 回调注册（非 MMIO） | 3 个桩 0x2744f008/10/18 | 0x274fb390/438/4dc | `MsDrvGOP_Init` 开头 | — | [B] |
| GOP MIU 选择 | 全局字节（`[0x276b2b00+0xc48]` 指向） | `MsDrvGOP_Init` 0x2744f4c4 → `MApi_GOP_MIUSel`(0x274fbaa8) | GOP init | 运行态未取 | [B] |
| `0x1F260018` 等 OSD 位 | — | mboot 未见直接写（OSD/SC 回调为桩） | — | Android 0xF800 / Linux 0xD800（旧文档） | [B] 间接：[I] mboot 不参与 |

**Mode1 0xC0 结论**：

- `0x102fb6` 的写点只有：`HAL_GOP_SetGOPEnable2Mode1`（0x2750dec8，mask 0x30/0xC0/0x300/0x3000/0xC000）、
  VOP path（0x27510650，bits[1:0]）、PowerState restore（0x2750f66c，整字）、以及
  0x2750e0bc 处的读/写辅助。
- `HAL_GOP_SetGOPEnable2Mode1` 唯一被 `MDrv_GOP_SetGOPEnable2Mode1`(0x27500c38) 调用，
  后者唯一被 0x274eb734 调用；0x274eb734 位于 **`Ioctl_GOP_SetProperty`** 函数（0x274eaa94，
  函数内多处引用 `"Ioctl_GOP_SetProperty"`）。该函数唯一调用者是 0x274f94a8
  （`MApi_GOP_SetProperty`），而 **0x274f94a8 在 mboot 二进制里没有任何直接 `bl` 调用者**。
- `MsDrvGOP_Init`、`MsApiDisplay_Logo`、`MsDrvGOP_Show`、`MApi_GOP_InitByGOP` 的代码里都没有
  对 SetProperty/SetGOPEnable2Mode1 的调用。⇒ 在 MBoot 的 bootlogo 路径上，**没有静态路径**
  写 `0xC0`。
- 因此 DISPLAY-SCAN §122/§123 中“0xC0 可能由 bootloader 写入”的候选**应下调**：当前证据更支持
  Android 侧（property 0x0A 或 PowerState 搬运）；但“MApi_GOP_SetProperty 无直接调用者”
  也可能意味着它由未识别的函数指针表调用，故不能 100% 排除。[B][?]

---

## 7. 对既有分析与通用源码的复核

### 7.1 已确认正确的部分

- `MsDrvGOP_Init` 0x2744f350 调用 0x274fb974（`MApi_GOP_InitByGOP`），gopidx 由参数传入，
  函数内无 `bootlogo_gopidx`：**确认**（xref 仅 0x274028c4、0x27426220）。
- `showLogo` 的 `bootlogo_gopidx` → `m_u8LogoGopIdx` → recovery 强制 0：**确认**（0x274028c4–0x27402908）。
- `do_create_osdlayer` 同样的 env/misc 优先级（0x27426220），但**无** recovery 强制 0：
  **确认**，旧文未提及该差别。
- `MsDrvGOP_Init` 只对一个 gopIdx 调 `MApi_GOP_InitByGOP`：**确认**（0x2744f440 单点调用）。
- `MsDrvGOP_Show` 的参数形态（gopIdx, dst_info, …）：**确认**，但函数起始是 **0x2744f6d8**
  （旧文写“约 0x2744f6d0 起”，差 8 字节，不影响结论）。
- `GOP_MUX` 由 bootloader env `GOP_SET_MUX` 设定，Linux 运行态 0x42：**确认**（本节 §4.2）。

### 7.2 需要纠正/补充的点

1. **“delaylogo=true 才会读取 bootlogo_gopidx”（来自通用源码 `MsDrvGOP_Init` 的 if）在在板
   二进制里不成立。** 在板 `showLogo` 0x274028c4 无条件 `getenv("bootlogo_gopidx")`；
   `delaylogo` 只在 `MsApi_GetLogoAddrs` 里出现（一个读点）。因此“不带 delaylogo 时 gopidx 落回 0”
   （旧文 §81 注意事项）是错误的推论 —— 不带 delaylogo 时仍会读 env/misc，只有 recovery 才强制 0。
2. **旧文把 `delaylogo` 描述为 GOP 索引的选择条件**（§81“delaylogo=true 时才会读取
   bootlogo_gopidx”）是把参考源码的内部 `if (bDelayLogo)` 当成了本板行为，需要删除。
3. **`GOP_SET_MUX` 的 env 缺失分支被漏掉**：在板二进制有 `getenv` 失败后的 misc 默认路径
   （0x2744f570，调 0x274fa368 或 0x274fa1c0）；旧文只描述了 env 分支。
4. **旧文 §81/§115 的 asm 地址口径**：若引用 `mboot-2026-12-05.asm` 的地址，必须减 0x2400
   才是 VA（本文使用的都是 VA）；不要把 asm 地址与 mboot-an.py 的 VA 混用。
5. **`recovery_fbaddr` 的来源**：旧文按 cmdline 解释；在板二进制显示它由
   `syncMmap2bootargs` 从 `MI_AN_RECOVERY_BUF_ADR` 派生并写入 bootargs（§4.6）。需补上游。
6. **`GOPDst=3` / `MIRROR=0` 不是 mboot 读取的 env**：它们只是 bootargs 内容，给 Android/Linux；
   mboot 的 mirror 来自 misc `m_u8MirrorMode`，GOP 目标由 `MsDrvGOP_Show` 内部决定。
7. **Mode1 0xC0 的 bootloader 候选证据不足**（§6）。旧文 §123 的“0xC0 可能是 bootloader 正常路径
   留下的”目前没有在板二进制路径支撑。
8. **mboot 的 XC/OSD 回调是桩**（0x2744f008/10/18），所以“mboot 初始化了 SC/OSD 合成”这类
   说法不成立：mboot 只通过 GOP 直出；SC/TG/OSD 由 Android 侧初始化。

---

## 8. 已确认 / 推断 / 未确认

### 已确认（[B] 直接证据）

- mboot 镜像布局、`MstarProcess` → 启动命令队列 → `run_command("bootlogo ...")` 的执行模型。
- 正常启动命令顺序（含 `panel_pre_init`、`bootlogo`、`panel_post_init`）。
- recovery 由 `do_bootcheck` 转入 `boot_mode_recovery`，其内部显式跑
  `frcup/panel_pre_init/xc_init/runtime_pm/bootlogo`，并以 `recoverycmd` 收尾。
- `bootlogo_gopidx` 的两个读取点、回退到 `m_u8LogoGopIdx`、recovery 强制 0。
- `MsApi_GetLogoAddrs` 的 delaylogo 判定、id 0x18/0x10 的选取与回退、`bootlogo_buffer`/PVR 回退。
- `MsDrvGOP_Init` 的调用序列与 `GOP_SET_MUX` 解析。
- `GOPDst`/`MIRROR` 在 mboot 中无 getenv；`recovery_fbaddr` 由 mboot 写入 bootargs。
- Mode1 写者集合与“bootlogo 路径不可达”的静态结论。

### 推断（[I]，需动态复核）

- `GOP_SET_MUX=2:0:1:3` → GOP_MUX=0x42（3 个 field 的有效值；4 对解析、count=4）。
- `delaylogo=true` 的实际效果仅缓冲选择/容量校验，最终显示仍由 `showLogo`→`MsDrvGOP_Show` 完成。
- bootcheck 之后命令队列是否继续（正常路径）取决于 `do_bootcheck` 返回值（未逐条反汇编其
  返回路径；结构上与源码 `ret` 一致）。

### 未确认 / 静态无法闭合（[?]）

1. `HAL_GOP_Init`/`Ioctl_GOP_Init`/`MsDrvGOP_Show` 里每个逻辑寄存器号到物理地址的映射与写入值
   （`HAL_GOP_Write16Reg` 的块映射未逐 case 展开）。
2. `HAL_GOP_GWIN_SetMUX` 的函数体未能按名定位（"HAL_GOP_GWIN_SetMUX" 字符串无代码 xref），
   “写 0x1F2405F8 且值为 0x42”是 env/API/运行态/通用源码四路吻合的推断，尚未逐指令验证。
3. `m_u8LogoGopIdx` 的存储介质与写入时机（旧文称 E_DB_MISC / dbtable idx 10；本轮仅确认
   `Read_MiscSetting_ToFlash` 的 +4 偏移与调用点，未独立验证 dbtable 表项）。
4. `bootcmd` 是否为厂商原值；`boot` 读地址 0x25000000 与 `MI_BOOTLOGO_BUF` 的重叠是否
   导致 `delaylogo` 缓冲被覆盖；`stagecmd`/`recoverycmd` 地址与 mmap 的关系。
5. `panel_pre_init` 内部的 PNL/TCON 表内容（panel.ini 选择、`Init_TCON_Panel` 的实际调用点）。
   `Init_TCON_Panel` 字符串在本二进制中无代码 xref，只有字符串表。
6. `bootcheck` 的返回值/恢复判定细节（`do_bootcheck` 全部 case 未逐条展开）。
7. `MsDrvGOP_Show` 内部各 `MApi_GOP_*` 子调用的完整参数/写入值（已确认调用存在，未逐项抄录）。
8. 是否还有通过函数指针表调用 `MApi_GOP_SetProperty`（0x274f94a8）的路径，从而间接写 0xC0。

---

## 9. 直接回答任务问题

**Q1：mboot 正常 p8 与 recovery 路径的显示初始化差异？**

- 触发/入口：正常走 `MstarProcess` 启动队列；recovery 由 `do_bootcheck` 的 recovery case
  直接调 `boot_mode_recovery`。
- 命令集合：正常队列多了 `bootcheck/wdt_enable/qhb_check/loadcm4/if_boot_to_pm/unlockcmi/
  mmc slcrelwrchk/readArmFw/readKL/panel_post_init/bootKL`；recovery 函数显式跑
  `frcup/panel_pre_init/xc_init/runtime_pm/bootlogo` + `recoverycmd`。
- 显示关键差异：**gopidx 正常取 env `bootlogo_gopidx`=2 / misc，recovery 强制 0**；
  正常 `delaylogo=true` 走“delay”缓冲校验路径（`MI_BOOTLOGO_BUF` 0x24E00000），recovery 走非 delay
  路径（先 `MI_BOOTLOGO_BUF`，失败回退 `MI_GOP_GWIN_RB` 0x2D100000）；正常有 `panel_post_init`，
  recovery 没有；正常结束于 `bootcmd`，recovery 结束于 `recoverycmd`。

**Q2：哪些寄存器/内存在 Android 交接前已由 bootloader 设定？**

- 内存：`MI_BOOTLOGO_BUF`（0x24E00000，16 MB）中的 logo 数据/目标缓冲、GOP MIU 选择、
  GOP_InitInfo（面板宽高/HStart，RB/Regdma=0）；`MI_GOP_GWIN_RB` / `MI_AN_RECOVERY_BUF`
  （0x2D100000）作为回退/恢复缓冲；`MI_MBOOT_MEM_USAGE` 0x07400000 等 mmap 只是 env 声明，
  本轮未看到 mboot 写入它们的代码。
- 寄存器：**可确认** GOP_MUX（0x1F2405F8=0x42，由 `GOP_SET_MUX` 决定）、GOP 实例/窗口的
  `HAL_GOP_Init` 系列写入（部分逻辑寄存器号已见，物理映射未闭合）、GOP 目标/缩放/混合（`MsDrvGOP_Show`）、
  面板/TCON（`panel_pre_init` → `MsDrv_PNL_Init`）。
  **不确认**：0x1F26216C 的 0xC0（静态链倾向非 bootloader）、0x1F260018 OSD 位、
  以及 HAL_GOP_Init 的逐寄存器值。

**Q3：静态无法闭合的调用？**

见 §8 “未确认”1–8。最关键三条：
(a) `HAL_GOP_GWIN_SetMUX` 函数体与 GOP_MUX 写入的逐指令验证；
(b) 逻辑寄存器号→物理地址（`HAL_GOP_Write16Reg` 0x2750cc34 的块映射）与 `HAL_GOP_Init` 写入值；
(c) `MApi_GOP_SetProperty` 是否存在未识别的函数指针调用（决定 0xC0 能否来自 bootloader）。

---

## 10. 附：本轮用到的函数/常量速查

| 名称/作用 | 地址 |
|---|---|
| `getenv` | 0x2749f168 |
| `simple_strtoul` | 0x274ba228 |
| `run_command`（0x274a9a18；按“接收命令串+0、返回命令成败”的调用方式识别，字符串名未直接确认） | 0x274a9a18 |
| `Read_MiscSetting_ToFlash` | 0x2740f658 |
| `isBootToRecovery` | 0x2741c470 |
| `MstarProcess` | 0x2763ed74 |
| `Add_Command_Table` | 0x274006ac |
| `getFirstCmd` | 0x27400860 |
| 正常启动命令表构建 | 0x2748f2a4 |
| `do_bootcheck` | 0x2741c530（switch 0x2741c7f0，recovery 调用 0x2741c848） |
| `boot_mode_recovery` | 0x2741b564 |
| `bootlogo` 命令（`do_bootlogo`） | 0x27402ab4 |
| `showLogo` | 0x2740233c |
| `MsApi_GetLogoAddrs` | 0x27401dec |
| `If_LogoBufSize_OK` | 0x27401ae0 |
| `Cal_DecLogoSize` | 0x274018b8 |
| `MsApiDisplay_Logo` | 0x27441184 |
| `MsDrvGOP_Init` | 0x2744f350 |
| `MsDrvGOP_Show` | 0x2744f6d8 |
| `MApi_GOP_InitByGOP`（wrapper） | 0x274fb974 |
| `MApi_GOP_GWIN_SetMux` | 0x274fa1c0 |
| `MApi_GOP_GWIN_SwitchGOP` | 0x274fa4d8 |
| `MApi_GOP_GWIN_SetForceWrite` | 0x274f9c48 |
| `MApi_GOP_MIUSel` | 0x274fbaa8 |
| 回调注册 wrapper | 0x274fb390 / 0x274fb438 / 0x274fb4dc |
| 三个桩回调 | 0x2744f008 / 0x2744f010 / 0x2744f018 |
| `do_create_osdlayer`（`osd_create` 命令） | 0x27426050 |
| `MsDrv_PNL_Init`（日志标签所在函数） | 0x27474b28 |
| `panel_pre_init` 命令 | 0x2743fc70 |
| `HAL_GOP_SetGOPEnable2Mode1` | 0x2750dec8 |
| `MDrv_GOP_SetGOPEnable2Mode1` | 0x27500c38 |
| `Ioctl_GOP_SetProperty` 函数 | 0x274eaa94 |
| `MApi_GOP_SetProperty` wrapper | 0x274f94a8（无直接 bl 调用者） |
| `HAL_GOP_Init`（日志标签所在函数，约） | 0x2750ce80 |
| `HAL_GOP_Write16Reg` | 0x2750cc34 |
| VOP path 写点 | 0x27510650 |
| PowerState save/restore | 0x2750f66c |
| GOP_MUX 物理地址 | 0x1F2405F8 |
| Mode1/VOP 物理地址（ID 0x102fb6） | 0x1F26216C |

> 全文地址均为 **VA**（=0x27400000+(fileoff−0x2400)）；换成 `.asm` 文本地址需 **+0x2400**。
