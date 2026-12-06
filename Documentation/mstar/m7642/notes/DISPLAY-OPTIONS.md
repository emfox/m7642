# 显示线归档之后：还剩哪些可能（2026-12-06 晚）

> 这份文件写给"归档之后还想再想一步"的人。
> 它**不是**结题报告（那是 [`display-android-report.md`](display-android-report.md)），
> 也**不是**交接（交接在 [`../HANDOVER.md`](../HANDOVER.md) §10）。
> 它的唯一职责是：把"已排除"里那些**证据不足**的项挑出来，并给出可判定的实验。
>
> 纪律照 `RULES.md`：一次一个变量、判据要可核对、上机前先静态。

> **2026-12-06 23:0x 更新（优先读这条）**：从 `reference/m7642-hal/`（**m7642 自己的** GPL 源码）里
> 挖出了本案一直缺的三条：`REG_GOP_MUX_TRIGGER = word 0x7C, BIT(14)` ⟹ **`0x1F2405F0`**；
> 提交位按实例映射（gop0=bit12 … gop4=bit4，而 gop4 的位在 `0x5F0` 不在 `0x5FC`）；
> 以及**使能窗口前必须 `mdelay(1)`**（厂方注释：否则 GWIN 会抓到垃圾）。
> 详见 [`gop-enable-protocol.md`](gop-enable-protocol.md)。**这三条已补进驱动且编译通过**，
> 它们现在取代 §3 成为头号待验证项 —— 我们过去每一次"使能窗口"都同时缺这三条。

---

## 0. 三句话

1. 归档的叙事是"通路已查清、黑盒条件下不可达"。但归档依赖的一个关键前提
   ——**"SC/mixer 的输入源选择只能经 RPC，静态抽不出写序列"**——**在 2026-12-06 晚被反汇编直接否证**：
   那几个函数是普通的 `ldrb/strb → RIU+固定偏移` 读-改-写，见 §4。
2. 归档里被反复引用的一条"地址不存在"（`0x1F205xxx` 在 Android 真值表里也是 0）
   **是测量盲区造成的，不是测量结果**：该区间因为"读即挂总线"被列入不可读白名单，见 §2-③。
3. 因此至少有三条**没被真正试过**的路（§3 的 A/B/C），全部**不需要**拿厂方源码、**不需要**改 Android 分区、
   **不需要**串口。代价是 1–3 次上电，判据是"左上角是不是红块"。

---

## 1. 三份文档的结论互相冲突（先说清楚，否则会绕圈）

| 文档 | 时间 | 叙事 |
|---|---|---|
| `notes/display-vendor-seq.md` §7 | 12-06 11:0x | 「配置层面已经自洽（三窗口→`0x24E00000`、三路 mux 全开、2× 放大生效），**先确认屏幕上到底是什么**」 |
| `notes/display-android-flow.md` §1–§69 | 12-06 21:58 | 那个问题**已经回答了**：零干预状态下 console 已改写 `0x24E00000`（前 1 MiB 497,366 非零字节），面板仍是原 logo（§30）⟹ GOP 取数确实没到屏 |
| `display-android-report.md`（原 `SESSION-HANDOVER.md`，已并入 `../HANDOVER.md` §10.1）| 12-06 22:04 | 「18 轮否证，归档」 |
| `HANDOVER.md` §十 | 12-06 22:04 | 「归档为研究结论，不再有可执行的软件步骤」 |

⟹ 以后不要再回到 vendor-seq §7 的"先看看屏幕"——那一问已有答案（§30），**屏幕是旧的、且不随我们的缓冲变**。
但也**不要**把"归档"读成"已被证明不可能"：归档报告的排除表里，至少有四条是**推理排除**而非实测排除（§2）。

---

## 2. 四条硬矛盾 / 证据不足处（每条都可判定）

### ① 面板到底读不读 `0x24E00000`？

* `display-write-path.md` §56.1：缓冲填成全白，屏幕却是绿底雪花 ⟹ "**面板读的绝对不是这块缓冲**"（推理很硬）。
* 同文件 §22.2：在 60 Hz 下踢 `0x1F240604`（窗口地址低半字）±1 像素，**下半屏的黑条宽度高频变化、上半屏冻结**。
  若面板不读该地址，这个现象无从解释。
* `display-android-flow.md` §18：地址 `0x24E00000` ↔ `0x2D100000` 切换，**画面明显不同**。

⟹ 三者不能同时成立。判据：填满整幅缓冲（不是前 1 MiB）→ 只踢 `HEND`（不动地址）→ 再只踢地址。
**若"踢地址"仍然改画面，则面板确实在读窗口缓冲**，那么 §56.1 的"读不到"结论就要换成"读到了，但寻址/偏移/ring 让它读到错位的一段"。

### ② "只有三类改动会改画面" 与 "GOP 窗口不在通路上" 互相打架

`§55.1` 说只有 OSD 使能位、窗口像素格式位、H/V 缩放比会改画面。但**格式位是 GOP 窗口寄存器**
（`CTRL0[7:4]`）。窗口寄存器能改画面 ⟹ 窗口至少在通路上；而"窗口内容不出现" ⟹ 通路在更后面被替换。
两者相容的唯一解释是：**窗口的"配置"被消费了，窗口的"取数结果"被丢弃**（欠载/underflow，或取数源被换成内部生成）。

⟹ 判据：读 GOP global 的只读状态位（`0x0E RDMA_HT` 及其邻域）——**在写入窗口后是否出现 underflow / FIFO 空 标记**。
若出现，"缺的是取数"就有了硬件证据，方向从"配 mux"改为"给取数引擎喂数据"。

### ③ "SC 输入源地址不存在"是**盲区**，不是结论

原 `SESSION-HANDOVER.md` §3（现 `../HANDOVER.md` §10.1）与报告 §4 都把"SC 的 DE 模式寄存器"判为不存在，依据是
「目标地址 `0x1F2606xx`/`0x1F205xxx` 在 Android 真值表里也是 0」。
但同一批文档的 `display-android-flow.md` §53.2 明确记着：
**`0x1F200000..0x1F210000` 属于"读即挂总线、被 Android 看门狗重启"的禁区**，只允许读白名单三个区间。
`0x1F205xxx` 整个落在禁区里 ⟹ **它从来就没进过真值表**。
「不在表里」被当成了「表里是 0」，再被当成「地址不存在」。这是本项目历史上第三次同类错误
（前两次：`gop-poll` 步长错、`0x1F205000` 实为 GE 块）。

### ④ "RPC 抽不出写序列"——见 §4，已被否证

---

## 3. 没被真正试过的可能性（按代价排序）

### A. 缺失的那个"输入源选择"是**两三个字节**，而且我们从来没写过它

反汇编直接给出（§4 有指令级证据）：

| 寄存器 | 位域 | 语义（由反汇编推断） | 谁写 |
|---|---|---|---|
| `0x1F205C04` | `[7:4]` | 主窗口的**窗口号**（`Hal_SC_mux_set_mainwin_ip_mux` 第一参数）| `Hal_SC_ip_set_ipmux`、`Hal_SC_mux_set_mainwin_ip_mux`、`Hal_SC_mux_set_*` 一族 |
| `0x1F201754` | `[5:2]` | 同一次调用里的 **mux 值**（`ubfiz #2,#4`，掩码 `0x3C`）| 同上 |
| SC 实例私有区 `+0x5442` | 32 位计数 | 命令队列的**写入下标** | `Hal_SC_mux_set_mainwin_ip_mux` |
| `+0x5446 + idx*8` | u32 | 命令字 **`0x00102E02`** | 同上 |
| `+0x544A + idx*8` | u16 | 参数 = `mux << 4 \| 原低半字节` | 同上 |
| `+0x544C + idx*8` | u16 | 参数 = `0x00FF` | 同上 |

为什么不可能是"已经试过"：`tools/host/ko-writes.py` **只认 `strh`（见 §4-③）**，
所以这 1076 条里**一条字节写都没有**；`mstar-pnl-tables.h` 回放的从来不含这几处。

**判据**：先在 Android 上**单次**读 `0x1F205C04` 与 `0x1F201754`（各 1 次 4 字节读，不是扫描），
确认值非 0 且 `[7:4]`/`[5:2]` 合理；再在我们的内核里把同样的值写进去，看画面。
**代价**：2 次上电 + 1 次 adb 会话。**风险**：这两个地址在"读即挂"区间内 —— 所以**只单点读**、每读一次确认 `uptime`。
**若成立**：整个显示线复活的成本 ≈ 两个字节。
**若不成立**：说明还有第四级选择（SC 实例私有区的命令队列即线索）。

### B. 补齐字节宽度后重抽一遍写序列（**已于 22:2x 执行，见 §8**）

`ko-writes.py` 只抽 `strh`。同一模块里 `strb` 与 32 位 `str` 的写者数量未知，但至少
`Hal_SC_ip_set_ipmux` / `Hal_SC_mux_set_mainwin_ip_mux` / `Hal_SC_set_VOP_mux` 都在其中。
**纯离线，零上电**。产出：一份**带宽度**的写表（`(offset, width, value, func)`），
再和现有 1873 项真值表做并集，看有哪些地址从来没被比较过。
**代价**：1–2 小时。**许可**：不需要。

### C. 60 Hz 连续重写窗口参数（"事件模型"是否真的成立）

`§55.1` 的现象学结论是"改一次 → 重画一次 → 保持"，`§15.3` 说触发源是**地址变化**。
但历史上只有 `§22.2` 在**下半屏**验证过 60 Hz 踢地址（且效果只到下半屏）。
**没试过**的是：把 `ADDR_LO` 与 `HEND` 同时按 60 Hz 重写、连续 30 s，观察**整屏**。

**判据**：一整屏四象限图是否稳定（≥10 s）。**代价**：1 次上电，板侧一个定时器。
**若成立**：说明缺的不是配置而是"每帧提交"，现有 `mstar-pnl.ko` 的 16 ms 定时器正是在做这件事（`§57.3`），只是重写的是 `0x264xxx` 而不是窗口。

### D. 面板/TCON 侧的"半屏"是不是双口之一没同步

面板是 **V-by-One 8 lane 双口**（`reference/tcon/` 的 ini：`ID183_UD_VB1_8LANE_CSOT_URSA.ini`），
3840×2160 由两个 1920 宽的通道拼接。用户报告的画面长期是"**上半 logo、下半雪花**"，
而 `§54.1` 的照片量化给出"黑/噪声分界在约 52% 高度，与 1080/2160=50% 吻合"。

⟹ 一个从未被检验的可能：**两路输出里只有一路是活的**（另一路没数据 ⟹ 自由运行 = 雪花）。
**判据**：写 OSD 全关（`0x1F260018 ← 0`）时，**整屏是否一起变黑**。
若只有一半变黑、另一半仍是雪花 ⟹ 双口问题，方向完全改变。
（`§10.1` 第 1 步记录"黑（背光在）"但**没有记录是否整屏**——这正是判据缺的那一格。）

### E. 用厂方 API 当"老师"：探针调用前后做寄存器 diff

报告 §8 已证明探针能在 Android 里 `dlopen` 厂方库并调用 `MApi_*`。
那就**不需要**在 init 阶段插探针（那条要改系统分区）：在运行期调用
`MApi_GOP_GWIN_Enable/Create32FB/SetGwinInfo` 等，**每次调用前后各 dump 一次白名单区间，diff 即写序列**。
这是把"静态抽不出"换成"动态抓得到"，且完全不碰分区。
**代价**：1 次 adb 会话（Android 必须活着）。**风险**：会与 Android 自己的合成器抢寄存器 ⟹ 只做只读 diff，写操作最后做。

### F. 白嫖 mboot（它确实能把内容送上屏）

`HANDOVER.md` §二 记录：boot 槽路（`bootcmd` → p8）屏幕是**完整 logo**，recovery 路是"半 logo + 雪花"。
⟹ mboot 手里有一条**完整可用**的显示通路，而且它的 logo 缓冲地址在 env 里（`MI_BOOTLOGO_BUF_ADR=0x24E00000`）。
**没试过**：改这个 env 值指向另一块我们预先写好的缓冲，冷启动看是否显示那块内容。
**判据**：屏幕上是不是我们写的四象限图。**代价**：动 env（必须 `test-file-boot.sh all` 全绿 + 回滚块）；
**许可**：这是动 env 的实验，需要你点头。
**价值**：它不是解决方案（静态一帧），但能**证明"路由存在且可配置"**，并给出 mboot 用的那组数值 —— 那正是我们缺的"标准答案"。

---

## 4. 新证据：静态分析的两处发现（2026-12-06 晚，纯离线）

### ① `HAL_SC_ip_set_ipmux` 是普通 MMIO，不是 RPC

```
$ objdump -d utpa2k.ko --start-address=0x2b2820 ...
2b2864: ldr  x0, [literal]              ; RIU 基址指针（与 vendor-seq §1.2 同一全局）
2b286c: add  x0, x0, #0x205, lsl #12    ; → RIU + 0x205000
2b2870: ldrb w1, [x0, #3076]            ; 读字节 @ 0x1F205C04
2b2874: and  w1, w1, #0xf               ; 保留低半字节
2b2878: orr  w19, w1, w19               ; 新值 bits[7:4] | 旧低半字节
2b287c: strb w19, [x0, #3076]           ; 写回
```

### ② `Hal_SC_mux_set_mainwin_ip_mux`（报告点名的那个"缺口"）也是普通 MMIO

`0x222b40`，要点：

```
x3 = SC 实例私有基址 ; ldrb [x3+1222] 轮询状态（==1 时 MsOS_DelayTask 1ms，上限 200）
                     ; ldr  [x3+0x442] 下标，>0xF 则 printk 报错
x0 = SC 私有 + (idx<<3)
str  w6 = 0x00102E02 → [x0+0x5446]      ; 命令字
strh 0x00FF          → [x0+0x544C]
strh (mux<<4|旧&0xF) → [x0+0x544A]
str  idx+1           → [x3+0x5442]      ; 队列下标 +1
然后两条直接寄存器写：
  RIU+0x205C04[7:4] ← win
  RIU+0x201754[5:2] ← mux                ; ubfiz #2,#4，掩码 0x3C
```

⟹ 这就是"每窗口基址表 + 源选择"的真身：**一个 8 字节步长的命令队列 + 两个字节寄存器**。
`MDrv_XC_Resource_Mapping` 只是把逻辑资源号换成实例私有基址（`UtopiaResourceGetPrivate`），
**不参与**"选择哪个源上屏"。报告 §6.1 的因果链（"基址表来自 Resource_Mapping ⟹ 静态抽不出"）不成立。

### ③ 为什么以前"抽不出来"：工具只认 `strh`，而且有页白名单

`tools/host/ko-writes.py` 共 37 行，只匹配两种指令，且带一个 `PAGES` 白名单：

```python
PAGES={0x240:'GOP',0x260:'OSD',0x261:'B15',0x262:'TG',0x266:'D266',0x267:'D267',
       0x201:'CLK',0x20e:'AFBC',0x2c4:'D2C4'}      # ← 没有 0x205
...
if op=='add' and 'lsl #12' in args: ...   # 累计块偏移（页不在白名单就 pop 掉）
elif op=='strh': ...                      # 只收 16 位写，且值必须来自先前的 mov 立即数
```

三重过滤把"源选择"这一层完整地滤掉了：

1. `strb`（字节写）**不匹配**；`str`（32 位）**不匹配**；
2. 读-改-写（`ldrb → and/orr → strb`）即使换成 `strh` 也抓不到 —— 它要求值来自 `mov #imm`；
3. 即使抓到了，`0x205000` 那一页**不在 `PAGES` 白名单里**，块基址会被 `pop` 掉。

⟹ `mstar-pnl-tables.h` 的 1076 条里没有一条字节写、也没有一条来自 `0x1F205xxx`。
补上这三处是**纯离线**工作（§3-B），不需要板子。

---

## 5. 如果要做，最小序列（每步都有停止条件）

| # | 动作 | 代价 | 停在这里的条件 |
|---|---|---|---|
| 0 | 单次读 Android 的 `0x1F205C04` / `0x1F201754`（各 1 次，不是扫描）| 1 次 adb，0 上电 | 读挂总线 ⟹ **停止**，改走 D |
| 1 | 升级 `ko-writes.py` 支持 `strb`/`str`，重出写表 | 离线 1–2 h | 表里仍找不到源选择 ⟹ 走 D |
| 2 | 把 §3-A 的三个字节写进去，画面判"左上是不是红块" | 1–2 次上电 | 出现红块 ⟹ **收工**，写进驱动 |
| 3 | 60 Hz 同时重写 `ADDR_LO`+`HEND`，30 s | 1 次上电 | 稳定 ⟹ 改 `mstar-pnl.ko` 的定时器 |
| 4 | OSD 全关，看**整屏**是否一起黑 | 1 次上电 | 只黑一半 ⟹ 转双口/TCON 方向 |
| 5 | 探针在 Android 里调用前后 diff | 1 次 adb | 拿到非零写序列 ⟹ 回放到 2 |

每次上电前：`preflight.sh`；每次写前：存旧值；每次写完：`cat /proc/uptime`。

---

## 6. 仍然不要重试（本节与归档排除表的关系）

归档的 22 条**大部分仍然有效**，这里只标注**证据不足、值得重开**的四条（前面 §2 的四条），其余照旧：

* 不要宽范围读 RIU（`0x1F200000..0x1F210000` 会挂总线）→ 这条**依然有效**，§3-A 只允许单点读；
* 不要建议串口/JTAG（本机没有，用户不拆机）；
* 不要改 Android 系统分区（用户已明确拒绝）；
* 不要"抄 94.7% 的寄存器就以为完事"（`§59` 已证明不够）；
* 不要把"画面变了"当成"我们的内容上屏"（`HANDOVER.md` §十一）—— 判据永远是具体特征。

---

## 7. 需要你决定的三件事

1. 要不要花**一次 adb 会话**去单点读那两个字节（§3-A / §5 步 0）？
2. 要不要我**离线**把 `ko-writes.py` 补上 `strb`/`str` 并重出写表（§3-B，不花上电）？
3. 要不要讨论**改 env 白嫖 mboot**（§3-F，证明路由存在，但动 env 有风险）？

---

## 8. B 已执行（2026-12-06 22:2x）：重抽结果

工具：**`tools/host/ko-writes-all.py`**（新增，`ko-writes.py` 保持原样以便复现旧表）。
它按"`add #page, lsl #12` 才算寄存器窗口"识别 MMIO，跟踪 `ldr literal` → `ldr [xN]` 的
两次解引用（厂商把 RIU 基址存在全局里），并识别 `ldrb → and/orr → strb` 这类读-改-写。

### 8.1 总量（`utpa2k.ko`，25.6 MB）

```
按宽度： 字节 4082 · 半字 4889 · 整字 37            （旧工具：只有半字，1076 条）
能解析出绝对地址（RIU = 0x1F000000）：4777 条
其余 4231 条基址来自实例私有指针（ptr+偏移），本次不解释
```

新出现的页（旧表里完全没有）：`0x1F206`(518)、`0x1F267`(332)、`0x1F266`(273)、
`0x1F204`(194)、`0x1F207`(183)、`0x1F223`(182)、`0x1F278`、`0x1F2E7`，
以及下面这两个关键字节所在的 `0x1F201` / `0x1F205`。

### 8.2 那两个字节的写者（旧表里一条都没有）

```
0x1F205C04  (6 个写者)
   HAL_SC_ip_set_ipmux              b   RMW   ← 就是 §3-A 说的那个函数
   Hal_SC_mux_set_mainwin_ip_mux    b   RMW
   Hal_SC_set_subwin_ip_mux         b   RMW
   Hal_XC_SetOffLineToHDMI          h   RMW   ← 离线（HDMI）路径也用这个字节
   Hal_ADC_InitInternalCalibration  h   RMW
   Hal_ADC_auto_adc_restore         b   RMW

0x1F201754  (5 个写者)
   Hal_SC_mux_set_mainwin_ip_mux    b   RMW
   Hal_SC_ip_software_reset         b   RMW
   MDrv_XC_Set420ModeUserEnable     b   RMW
   MApi_XC_Exit_U2                  b   RMW
   Hal_ADC_auto_adc_restore         b   RMW

0x1F264040  (19 个写者，含 Hal_SC_enable_window —— 那个"每窗口基址表"的真身就是这里的 bit0)
```

### 8.3 调用链（决定"该写什么值"）

```
Hal_SC_mux_dispatch  ──┬─→ Hal_SC_mux_set_mainwin_ip_mux   (w1=窗口, w2=mux)
                       ├─→ Hal_SC2_mux_set_mainwin_ip_mux
                       └─→ Hal_SC_set_subwin_ip_mux
调用点上的立即数（w2 = mux 值）：0x0, 0x2, 0x3, 0x7, 0x8；w1（窗口）取 0 或 1
dispatch 里还按"源"比较：w20 == 0x1 / 0xa / 0x14(20) / 0x15(21)

MApi_XC_SetIPMux_U2        ──→ HAL_SC_ip_set_ipmux        （**直调，不经 RPC**）
MApi_XC_Set_New_Setting    ──→ HAL_SC_ip_set_ipmux + HAL_SC_ip_set_capturesource
MApi_XC_EnableMainWindow   ──→ UtopiaIoctl(fd, 0xEE, …)   （这条**是** RPC —— 所以"RPC"说法只对公开 enable API 成立）

.rodata 里的自述字符串（可用来判语义）：
   "Only Support MAIN_WINDOW, eWindow = %d !!!"
   "[Utopia][GOP mAPI]: Set to New MVOP Mux GOP:%d"
```

⟹ **结论**：`§3-A` 从"一个猜测"升级为"一条有名字、有参数范围、有直调入口的路径"。
仍未确定的是 **哪个 mux 值/源枚举对应 GOP** —— 那是 `Hal_SC_mux_dispatch` 的
switch 表 + `gSrcInfo[MAIN_WINDOW]` 结构要回答的，仍是**纯离线**。

> 这些常量都属于 `RULES.md` §9.2 说的"新增厂商常量"：来源是反汇编，
> **未在本机验证**，验证方法就是 §5 的实验序列。

### 8.4 `Hal_SC_mux_dispatch` 的语义（从 switch 表读出）

```
"源"参数 w20 = 1  → Hal_SC_mux_set_mainwin_ip_mux     （主窗口）
             10  → Hal_SC_set_subwin_ip_mux           （子窗口）
            100  → Hal_SC_mux_set_dipwin_ip_mux       （DIP 窗口）
              2  → Hal_SC2_mux_set_mainwin_ip_mux     （第二颗 SC 的主窗口）
          0x14 / 0x15 → Hal_ADC_set_CVBSOMux          （模拟输入，与显示无关）
主窗口那条路上出现过的 mux 槽位：**0、2、7、8**（另有寄存器传参的一处）
```

⟹ 需要试的组合从"0..15 盲扫"收缩到 **4 个槽位 × 2 个窗口号（0/1）= 最多 8 组**，
而且每组只是两个字节，**先读后写**就能把范围再砍一半。

> 注意：`w1`（写进 `0x1F205C04[7:4]` 的那个）在本函数里是"窗口号"，不是"源"。
> 真正决定"SC 从哪个输入口取像素"的是 `0x1F201754[5:2]` 的 mux 槽位。

### 8.5 为什么"槽位值"抽不出来（这是一条**结论**，不是一个待办）

追到 `Hal_SC_mux_dispatch`（`utpa2k.ko` `0x22323c`）之后，槽位不是常量：

```
MDrv_XC_Mux_GetPort(inst, 0x10, &n, &buf)     @ 0x1c5550
  base = UtopiaResourceGetPrivate(...)        // SC 实例的私有结构（内核堆，不是 .rodata）
  entry = base + 0x3000 + port*12
  *out  = ldw [entry + 0x61C]                 // 该 port 的字段
  ...   = ldw [entry + 0x620]
```

⟹ **port→槽位 的映射是 init 期间填进 RAM 结构里的运行期数据**（`SC_priv+0x3000+12*port+0x61C/0x620`），
`.ko` 的常量区、`.rodata`、任何符号表里都没有它。这和之前的"99 个 init 寄存器"是同一个缺口，
只是这次把**位置**定位到了 12 字节步长的结构上。

所以"纯离线逆出 GOP 的槽位值"**在这一点上不可能**：它是数据，不是代码。
能离线拿到的只有 §8.3/§8.4 的候选集（槽位 0/2/7/8、窗口 0/1）和写入点（两个字节）。
**决定性的那个数只能从硬件/运行期读出来。**

### 8.6 我们自己这一侧的值（已有 dump，先记下来当基线）

`~/coding/m7642-build/tmp/riu-0x1f200000.txt`（12-06 08:52，64 KB 整页）解码：

```
0x1F201750 = 0x00002120     0x1F201754 = 0x00000000   ← 主窗口 ip mux：我们这里恒 0
0x1F201758 = 0x00001110     0x1F20175C = 0x00000108
0x1F205C00 = 0x00000000     0x1F205C04 = 0x00000000   ← 窗口号字段：我们这里也是 0
```

⟹ 我们的内核**从来没写过这两个字节**（与 §4-③ 的"旧工具抽不到、回放表里没有"完全吻合）。
Android 侧的值仍然未知。

### 8.7 提醒：Android 侧的"注入通道"目前是坏的

`display-android-flow.md` §48.4 记着：LD_PRELOAD 注入在 12-06 17:x 之后失效
（linker namespace 报 `CANNOT LINK EXECUTABLE`、`su` 与 shell 的 mount namespace 互不可见、
push 到 `/sdcard` 的文件会变 0 字节）。**所以"上机读两个字节"不是一条命令的事。**

**但有一条免探针的通道**：厂方自己的代码会把我们要的数值打进 printk ——
`.rodata` 里有 `"Set to New MVOP Mux GOP:%d"`、`"Only Support MAIN_WINDOW, eWindow = %d !!!"`
（`Ioctl_GOP_SetDst+0x1600` 附近就在用第一条）。所以：

```bash
adb -s 192.168.10.61:5555 shell 'dmesg | grep -iE "MVOP Mux|MAIN_WINDOW|ipmux|eWindow"'
adb -s 192.168.10.61:5555 shell 'logcat -b kernel -d | grep -iE "MVOP Mux|MAIN_WINDOW"'
```

**零写入、零注入、不用 /dev/miomap**。只要有那条打印，槽位值就直接到手；
没有的话（ring 已冲掉）再谈修注入通道或换数据通道。

---

## 15. 2026-12-06 深夜状态汇总（写给下一个人）

### 15.1 今晚新增的"已排除"（都有实测，别再试）

| 假设 | 依据 |
|---|---|
| 厂方使能三件套（`mdelay(1)` / `MUX_TRIGGER` / 提交位）是根因 | 全部实现后上机，画面不动（`gop-enable-protocol.md` §10）|
| 面板不读 GOP 缓冲是 `mstar-pnl` 干扰造成的 | 只加载 gflip 重测，仍不动（§11）|
| 换实例（gop0 而不是 gop2）| 现场显示两个实例的 window0 都指向 `0x24E00000` 且都使能，都没反应（§11.1）|
| `0x1F201754` 的 mux 槽位（0/2/7）| 试过，无差别（§10 T3/T4）|
| `0x1F205C04` 的 ipmux 值（1..8）| 逐个写、各 1.5 s，全程无变化（§12）|
| 透明色位 | 清掉无变化（§10 T5；代码已按厂方改为清）|
| 改 `mik.ko` 的写序列 | `mik.ko` 的 MMIO 写 = 0（§14.3）|
| 用 Android `dmesg` 白拿真值 | 厂方那几条打印在 Android 运行态**从不执行**（§13）|

### 15.2 今晚新增的"已知陷阱"

1. **Android 侧读寄存器会把整机读挂**：`/dev/miomap` 能开（0666），但自己 `MAP_FIXED` 两次都触发重启；
   厂方是经 `MDrv_MMIO_Init` / `HAL_MMIO_GetBase` 逐区登记的。工具已入库
   （`tools/host/riu-read-and.c`、`riu-read-one.c`），但**先复刻厂方映射再试**（§14）。
2. **要读的那两个字节就在"读即挂"区间里**（白名单见 `flow §53.2`）。
3. **脏树构建**：`ws.sh build` 现在把 `kernel git: <sha> [clean|DIRTY(n)]` 写进 `.meta` 并告警（§1.1）。
4. **preflight 只认 Android** 的时代结束：`Debian 13.x + misc 全零` 也算 PASS（`RULES.md` §8）。

### 15.3 还剩三条路（都需要新能力，不是新实验）

1. **复刻厂方映射纪律**，在 Android 上读出 `0x1F201754` / `0x1F205C04` 的真实值
   （最便宜，但要照着 `MDrv_MMIO_Init` 的 11 次区域登记来写）；
2. **修好 LD_PRELOAD 注入通道**（linker/mount namespace 三连，见 `flow §48.4`），
   然后用 `probe*.so` 调厂方 getter（`HAL_SC_ip_get_ipmux` 之类，可能读的是影子副本、不碰危险地址）；
3. **拿厂方 `mhal_sc.c`**（用户提供的 4.9 树只有 m7322）。

### 15.4 今晚交付的代码/工具

| 路径 | 作用 |
|---|---|
| `tools/host/ko-writes-all.py` | 按宽度抽 MMIO 写（字节/半字/整字 + RMW 识别），1076 → 9008 条 |
| `tools/host/riu-read-and.c` / `riu-read-one.c` | Android 侧寄存器读取（安全区优先 / 单地址带标记）|
| `ws.sh` | `.meta` 记录内核 git 状态；脏树告警 |
| `preflight.sh` | 增加 Debian 等价分支 |
| `drivers/video/fbdev/mstar-gflip.c` | trigger / `mdelay(1)` / 提交位 bank / OSD mux / 透明色 / 对齐 / RMW |
