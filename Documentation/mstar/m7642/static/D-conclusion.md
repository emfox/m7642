# 静态结论（2026-11-27 16:2x）：把下一次上机的次数从 4 次压到 2 次

> **⚠ 跑镜像的入口变了（2026-12-01 20:0x）**：现在用 `tools/host/boot-file.sh <tag>` 从
> `/boot/our.img` 启动（[RULES.md](../RULES.md) §1）。本文里"把镜像弄上板"的步骤属于**旧做法**
> （刷 recovery 槽 + BCB），已统一存档在 [OLD-recovery-slot.md](OLD-recovery-slot.md)；
> 本文其余内容（原理 / 判据 / 当轮记录）不受影响。


> 本文件是**行动单**。细节在 `static/A-container-audit.md`（容器审计）、
> `static/B-ladder-design.md`（检查点阶梯设计）、`static/C-recovery.md`（恢复路径）、
> **`static/E-implementation.md`（实现规格，已修正 B 的三处常量）**。
> 全程零上机：设备整机断电（插座实测 `False`），没有刷写、没有 adb、没有红外。
> 结论按 RULES §0.1 标 **实测 / 推论 / 推测**。

## 〇、一句话

HANDOFF §2.2 让下一班人先跑 `ep2`，**`ep2` 起不来**——而且不是"mboot 没进我们的镜像"，
是镜像本身有三处机械错误（`code0=udf #0`、桩错位 `page_size`、桩里魔数字节序错）。
`hov3` 同病。按原计划跑，只会拿到一个假的"未进入"结论，然后去改根本没错的加载路径。

三处缺陷已修（工具 + 桩 + 审计脚本），并已重出一张**结构上正确**的等价镜像 `ep3`
（§三）。下一次上机仍然只有**两次**，但第一次的答案是真的。

## 一、静态查实的三处致命缺陷（实测：反汇编 + 字节比对）

`mk-reset-container.py` 生成的容器，`bootm` 的行为是：把 `kernel_size` 字节从**文件**
偏移 `page_size(0x800)` 拷到 `kernel_addr(0x20280000)`，然后跳到 `kernel_addr`。
所以**第一条执行的指令是 code0**（文件偏移 0x800），code1（0x804）只有在 code0 顺落时才会执行。

| # | 缺陷 | 证据 | 后果 |
|---|---|---|---|
| 1 | `code0 = 0x00000000` = **`udf #0`** | objdump：`800: 00000000 udf #0` | mboot 跳到 kernel_addr 立刻**未定义指令异常**，code1 的 `bl` 永远不执行 |
| 2 | 桩写在**文件**偏移 `0x1400000`，而 `bl` 目标是 **PA** `kernel_addr+0x1400000`（= 文件 `0x1400800`） | 桩字节在 `0x1400000` 找到、目标处**全零** | 就算 code0 正常，也跳进零页 |
| 3 | `entryprobe.S` 的 `M764` 两个半字反了 → 存储值 `0x4d343736`（字节 `36 37 34 4d` = "674M"） | 与 `handover.S`/`read-cands.sh`/`HANDOFF §2.2` 的 `0x4d373634` 都不一致 | 就算跑到了，读回时"没有魔数"⟹ 又一次假阴性 |

- 受影响的镜像：**`ep2`、`hov3`（缺陷 1+2）、`hov1`/`hov2`（更早的 code1 错）**。
- **`ep1` 是正确的**：`code0=0xfa405a4d`（EFI `ccmp`，顺落）、`code1=bl→PA 0x21680000`、
  桩 100 B 与 `entryprobe.bin` 逐字节相同。它本来就是 §2.2 想做的实验。
- `bl1`/`bl2`/`base1`/`base2`/`chan1`/`up7`/`wb-*` 的入口**全部 PASS**（`推论`：
  入口这一层没有问题，`code1` 早已指向 tramp 的 `_start_fdt`，它会在 `primary_entry`
  之前把 `M764`/`FDT ` + `x0..x5`/`x30` 写进 `0x23090000`）。

⟹ **`ep2`/`hov3` 从未被执行过**，HANDOFF §二 2.2 的"入口是 `bl 0x21680000`"不成立。

## 二、由此改掉的三个工具（已落地，可 `git diff` 复核）

| 文件 | 改动 |
|---|---|
| `tools/host/mk-reset-container.py` | 桩写到 `page_size+at`（容器偏移语义）；`code0` 改成 `b 桩`（两种入口假设都对）；`kernel_size` 覆盖到桩尾；**写盘前自检**：解码 code0/code1 断言目标 == 桩 PA、断言桩字节确实在目标处 |
| `probes/resetstub/entryprobe.S` | 魔数改为 `0x4d373634`（与 `read-cands.sh`/HANDOFF 表一致），并额外在 `+0x20` 再写一份 ASCII 序 `0x3436374d`，两种读法都能命中；112 B |
| `tools/host/check-image.sh` | 新增断言：`code0` 不得为 `udf`；`code1` 目标按 `page_size` + **符号扩展**计算（旧版少加 `page_size`，恰好掩盖缺陷 2）；目标处不得为零字；与 `probes/resetstub/*.bin` 自动比对；**FAIL 时 exit 1** |

`check-image.sh` 现在对 `ep2`/`hov3` 明确 `FAIL (2)`，对 `ep1`/`ep3`/`chan1`/`bl1` `PASS`。
（`aarch64-buildroot` 工具链已就位，全套离线可跑。）

## 三、现在就能用的镜像：`m7642-ep3.img`

```
~/coding/m7642-build/out/m7642-ep3.img   （32 MiB，结构已静态校验 PASS）
桩：112 B @ PA 0x21680000 = 写 M764/BOOT/x0/x30/x1 → 脉冲 AEON 复位 → 自旋
```
它回答**一个问题**，且**保证盒子自己回来**（DRAM 保留 2/2 实测于同类桩）：

| 现象 | 结论 |
|---|---|
| ~2 s 后自行复位、约 20 s 回 Android、`0x23090000` 有 `34 36 37 4d`+`42 4f 4f 54`+非零 x0 | **mboot 确实加载并进入了我们刷进 recovery 槽的东西** ⟹ 故障在内核侧，走 §四 |
| 毫无反应（要人拔电） | 加载/`bootm`/staging 这条路有问题 ⟹ 回 §五，**不要**再改内核 |

## 四、把三次上电压成一次：阶梯镜像的设计结论

HANDOFF §2.3 的原计划是 `R2`/`R3`/`R4` 各一次上电，`mk-multi.sh` 加 `record+reset` 入口。
静态分析后**不需要这么做**：

1. **`wb-*` 22 张图不是阶梯，且静态不可信**（`实测`+`推论`）：它们是"记录 + 交接厂内核"，
   tramp 压在 `_raw_spin_trylock*`/`queued_spin_lock_slowpath` 的**正文**上，且无 `.meta`、
   `tramp-entries.env` 里 `TRAMP_AT` 是陈旧值（0x380c00，当前应为 0x36dc00）。
   **不许拿来当台阶**（它们没进过"已通过"表，符合 BASELINES §一·补四 的规矩）。
2. **三个落点已定位**（`推论`，`Image` 偏移 = `VA − 0xffffffc080000000`）：
   `R2 = Image+0x455048`（`primary_entry+0x10`，EL2、MMU 关、无栈）、
   `R3 = Image+0x463844`（`setup_arch+0xc`）、`R4 = Image+0x460928`（`start_kernel+0xc`）。
   三处都选序言里的 `mov x29,…`：**重放不需要任何地址**，且 `x30` 已入栈。
   ⚠ 绝不能挂在函数入口（重放 `stp x29,x30` 会把 `site+4` 当 LR → 死循环）。
3. **记录页**：`R3`/`R4` 在 MMU 打开后必须写到"一定被映射"的地方 ⟹ 用镜像尾部
   linker padding（`PA 0x208ee000`，`memblock_reserve(_text,_end)` 永久保留、
   `kernel_size=0x1400800` 会把它零填）。`R2` 另可直接写 `0x23090000`（MMU 关，Device 直写）。
4. **扳机（谁来按复位）**——这是唯一 real 的选择：
   - **`/init` 的 AEON 复位**（实测 2/2，DRAM 保留）：只有内核跑到 `/init` 才有；
   - **WDT**（`RIU+0x6000`，`实测` 2/2 能自回 Android；`?` 是否丢 DRAM）：
     只要进了我们的入口就能布防，**死了也自己回来，不用人拔电**。
   - ⚠ **证据冲突，必须先判**：`vendor-wdt-xiu.md` 说 WDT 复位丢 DRAM（读回全零）；
     `wdt-beacon.md` 说 panic→狗咬→warm reset **DRAM 保留**（pstore 127 KB 完好）。
     我的判断（`推测`）：所谓"全零"更可能是**Android 起来后把那两页清掉了**
     （HANDOFF §二 已经证明普通 DRAM 页会被 Android 清零），而不是 DRAM 掉了。
     **这一条决定阶梯只需 1 次还是 2 次上机**，见 §六 的 A/B 选择。
5. **对 B 文档的两处修正**（我复核了内核源码）：
   - `0x23090000` 在 `R3`/`R4` 未必不可达：`reserved_pg_dir` 里 `map_fdt()` 把 FDT 起
     `MAX_FDT_SIZE = 2 MiB` identity 映射（`0x23000000..0x23200000`），TTBR0 直到
     `setup_arch` 里 `cpu_uninstall_idmap()`（`arch/arm64/kernel/setup.c:332`）才换成零页。
     `R3`/`R4` 都在这之前 ⟹ **identity VA = PA 大概率可写**（`推论`，未实测）。
     但不要拿它当唯一通道：仍按 B 的方案写镜像 padding，`0x23090000` 只作冗余。
   - `R2` 处只需要"记录 + 布防 WDT + 返回"，**不需要** `dc`/栈/EL1 系统寄存器
     （本机 MMU 关时 `dc ivac` 会 data abort）。

## 五、恢复路径（`C` 的静态结论，摘要）

- **归档里那份 env 不合规**（`实测`）：`e64.bin` 里主备两份 env 无 `mmc erase.p misc;` 前缀，
  **`stagecmd` 这个键根本不存在**，`verify=n`、`upgrade_mode=null`。但它是 **11-19 19:3x 的快照**，
  **证明不了现在**。⟹ 任何一次"能碰到 Android"的上机，都先跑 `set-env-rec.sh` + `tvstate.sh`
  复核，别信历史。
- **`misc` 语义已从源码坐实**（`实测`）：`MsBoot.c:435` 读 `misc` 偏移 0、`strlen==13` 且等于
  `boot-recovery`，**全程不写回** ⟹ "非消费式" = 只读不写，拔多少次电都一样。
  `MsBoot.c:251` 只校验 `recoverycmd` 前 4 字节 `"mmc "` ⟹ 自愈前缀机制成立。
- **死因排序**（`推测`，按可能性）：①`/data` 被硬断电写坏（内核在跑、init 挂）②Android 其实起来了
  但 WiFi 死（"无 ping"可能是假阴性）③停在**原厂 recovery UI**（无 adbd、不认遥控，症状完全吻合）
  ④init 前内核卡住 ⑤mboot 卡 logo ⑥PM51 待机（**81 W 已基本排除**，待机 4–11 W）。
  最强的一条过滤器（`实测`）：14:1x Android 正常 → 14:4x 81 W，中间**没有任何写入操作**
  ⟹ `boot`/`dtb`/`misc`/`recovery`/env 的静态内容不可能变了。
- **`/data` 无法离线检验**：superblock 在字节 3,920,430,080，`e64.bin` 只到 67,108,864。
- 工具陷阱：**`mboot-env.sh --fix` 走整盘 `mmcblk0` 写（静默无效）且写回的 `recoverycmd` 不带自愈
  ⟹ 只用 `set-env-rec.sh`**。`WDT_ENABLE` 在 mboot 全树**没有读者**（真正生效的是 `WDT_TIMEOUT`）。
- `tvstate.sh` 的 `BOOT_FP`/`DTB_FP` 仍是 32 个 0（`:36-37`），遇零只打印 `(TBD)`、
  既不 PASS 也不 MISMATCH ⟹ "boot 内容不对"这条**永远无法机检**。归档可先给候选值（`推论`）：
  `md5(boot[0:16MiB]) = 6734c79f52cb6c82f3c5d490729dc6da`、
  `md5(dtb[0:32KiB]) = d47f1ef1315b9215d0b6f6972b9d9a27`；下次任一上机跑
  `tvstate.sh --record` 落"实测"值。

## 六、最小上机计划（两次，第二次按第一次的答案分叉）

### 第 0 步：零风险观测（不刷任何东西，1 次上电）

```
# 前提：拔掉 U 盘（避免按键触发升级/wipe），插座上电，只按红外 POWER
tools/host/tvpower.sh status     # 先看是不是在待机
```
红线（RULES §2 + `C` §5）：`MsBoot.c:407-424` 的红外键能触发 **wipe data / USB 升级**，
所以**只按 POWER，别试别的键**；也**不要**连着按（那是硬断电，会自我强化地伤 `/data`）。
一次上电同时回答：待机与否 / 3 s 回待机(~10 W) / 卡 mboot logo / 走到文字或 recovery UI /
Android 起来但 adb 不通。**顺带**：只要 adb 通了，立刻 `tvstate.sh --record` 把 boot/dtb 指纹落下来。

### 第 1 步：一次上电，判"mboot 到底进没进我们的镜像"

```
tools/host/preflight.sh                       # 必须 PASS
FAST=1 WAIT_S=150 tools/host/run-image.sh ep3 --no-readback
tools/host/tvsh.sh 'insmod /data/local/tmp/probeRW.ko addr=0x23090000 len=0x40 op=r; rmmod probeRW; cat /data/local/tmp/probeRW.out'
```
（`ep3` 与 `ep1` 是同一件事，`ep3` 多写了 ASCII 序魔数、`code0` 也做了硬保证。`ep1` 可作对照。）

### 第 2 步：阶梯。分两种，按第 1 步的答案选

- **若第 1 步"进了"** → 做**阶梯镜像 L1**（B 的设计 + 本节修正），一次上电拿全 3~4 档：
  入口 shim 记录 → `R2`/`R3`/`R4` 追加记录到镜像 padding → `/init` 把记录拷到
  `0x23090000`/`0x28000000`/`0x54400000` 三页 → AEON 复位。
  - **死在中途**的风险用 WDT 兜（`R2` 布防、各档重设，超时值编码档号，**回来快慢就是档号**）。
    WDT 是否需要"先判它丢不丢 DRAM"，取决于 §四.4 那一条证据冲突是否要在这一发里解决。
- **若第 1 步"没进"** → 回加载路径（`C` §6 的 A–E 五分支），**一行内核代码都不要改**。

### 为什么这样最省

| 方案 | 上电次数 | 每次代价 | 假结论风险 |
|---|---|---|---|
| HANDOFF 原计划（ep2 → hov3 → R2/R3/R4） | ≥4 | 可能每次都要人拔电/插盘 | **高**（ep2/hov3 必挂，且原因与加载路径无关） |
| 本文件（ep3 → L1） | **2** | 第一次 ~1 min 自回，第二次 ≤2 min 自回 | 低（入口已静态校验 + 运行期硬断言） |

## 七、还没做、但静态就能做完的（下一步，规格见 [E](E-implementation.md)）

0. ✅ 已修：`mk-multi.sh` 的零区校验 `0x880`（比 blob 还短）→ 改成按 blob 实际长度；
   `PLAIN=1` 冒烟通过。**注意它的 `KERNEL` 默认值是陈旧的 `linux-735-out`，必须显式传**。
1. B 的 stub（`~/coding/m7642-build/tmp/rec-stub.S`）接进 `tramp-postmmu.S`：
   新增 `rec0/rec1/rec2/wdt` 四个入口（`.org 0xa00..0xd00`）。
   ⚠ 落点必须用**符号 + 偏移**解析：`primary_entry+0x10` / `setup_arch+0xc` / `start_kernel+0xc`
   （B 的裸偏移是按另一棵树算的，差 `0x30000`）。
   ⚠ 记录页**不能**用 B 的 `Image+0x66e000`（在 `.data` 里），也不能用
   `[__bss_stop,_end)`（放着页表和早期栈）；用 tramp 槽区 `TRAMP_AT+0x1000`。
2. `probes/initramfs-init.c`：加"把 tramp 槽区那 4 KiB 记录拷到
   `0x23090000`/`0x41700000`/`0x54400000`"；复位逻辑**已经有了**
   （`m7642_reset_after_dump` 在 cmdline 里，走的是实测 2/2 的 `sw_reset()`）。
3. `probes/handoff/bisect.sh` / `wb-*`：已在文件头与 `BASELINES.md` 标注**不可用**，
   避免下一班人再拿它们当台阶。
4. §四.4 的 WDT/DRAM 判别：那一发本身很小（`/init` 同时写 `0x23090000` 与 ramoops pmsg
   `0x419c0000`，装狗不喂），可以**并进第 2 步**，不必单独上电。
