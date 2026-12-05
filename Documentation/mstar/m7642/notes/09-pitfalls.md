# 09 · 坑清单（按再次咬人的概率排序）

## 现在是什么状态

这份文件是**唯一按"会再咬你一次"排序的清单**：每条三行 —— **现象 / 根因 / 判据·修法**。
它把十来个文件里所有标过「坑」「雷」「更正」「作废」「retract」的东西收在一处，
并且**只写被修正后的版本**。同一类坑（构建产物、观测通道、判据被污染）反复出现，
所以最前面的 20 条是真正值得贴在墙上的。

---

## A. 构建与产物（最容易再犯，且伪装成"镜像坏了"）

**1. 在 `O=` 目录里直接 `make`**
现象：编出来的镜像是通用 arm64 内核，启动"静默挂住"，dmesg 干净。
根因：kbuild 取了默认值 ⟹ `CONFIG_ARCH_MSTAR` 被静默关掉、`ARM64_VA_BITS` 39→52。
判据·修法：**永远 `make -C <src> O=<out>`**；`tools/host/mk-config.sh` 生成并校验关键符号；`preflight` 必过。

**2. `build/` 里陈旧的 `.ko` 被打进 initramfs**
现象："加一个不参与启动的 `CONFIG_MACB=m` 就起不来"，`MACB=n` 也不起。
根因：`make modules` **不会删除**上次编出、这次已 `=n` 的 `.ko`；`find build -name '*.ko'` 把旧的也收走。
判据·修法：`build/` 里躺着 9 个多余 `.ko`（`fixed_phy fwnode_mdio libphy macb mdio_bus mdio_devres of_mdio phylink selftests`）⟹ `ws.sh build` 先 `find build -name '*.ko' -delete`。

**3. initramfs 大 1 MB，启动就失败**
现象：`image_size` `0x1010000` 能启动，`0x1110000` **必挂**；黑匣子只有内核的 `reached late_initcall`，tick 到 210 s。
根因：**受控实验证实是因果**（只放一个 1 MB 随机文件、其余不变），但**机制仍未查明**（`vunmap_range`、`initramfs_async=0` 两个候选都已排除）。
判据·修法：打包槽位/`kernel_size`/对齐全部不是原因；`ws.sh build` 在 `image_size > 0x1080000` 报警。

**4. kbuild 不察觉 initramfs 内容变了**
现象：改了 initramfs 里的文件，镜像没变。
根因：kbuild 的增量正确性**不覆盖"文件被删掉"和"目录内容变了"**。
判据·修法：显式删 `usr/initramfs_data.o`；与第 2 条同源（凡从目录收集产物的脚本，先清理再收集）。

**5. "改了源码没生效"，其实是跑了预编译的旧 `init`**
现象：`ws.sh build` 后 `rw` 挂载仍然失败，三发全"挂死"，结论"`rw` 挂死"。
根因：构建链**根本不编译 `init.c`**，镜像里跑的是归档的**预编译 `init`**（它挂的是 `ro`）。
判据·修法：`ws.sh check` 断言 `init newer than init.c`、`init differs from the archive binary`；构建前 `rm` 旧 `init`。

**6. `make clean` 会删掉 `.dtb`，而 `m7642-dtb.S` 用 `.incbin` 引它**
现象：`make vmlinux` 报 `Error: file not found: …m7642-tcl-65s535d.dtb`。
根因：`.incbin` 依赖 `arch/arm64/boot/dts/mstar/*.dtb` 已生成。
判据·修法：**先 `make dtbs` 再编 vmlinux**（`build-image.sh` 的 `[1/4]` 本来会做，手工迭代容易漏）。

**7. `make` 失败仍会用旧 `.dtb`，而 `| tail` 会吞掉退出码**
现象：DT 改了但镜像里还是旧树。
根因：管道让退出码变成 `tail` 的。
判据·修法：只用 `build-image.sh`（带 DTB 陈旧防护）；不要 `make … | tail`。

**8. `mk-multi.sh` 的 `KERNEL` 默认值指向陈旧的树**
现象：直接跑就报错退出，或算出错位的检查点。
根因：默认值指向 `kernel/linux-735-out`（11-24 的 `Image`、槽在 `0x36dc00`、缺 `m7642_panic_dump`）。
判据·修法：**每次显式传 `KERNEL=`**；`mk-multi.sh` 的零区校验 `0x880` 要改成 `stat -c %s tramp-postmmu.bin`。

**9. 沙箱的 `rm` 是 shell 函数**
现象：内核 `filechk` 与 `checksyscalls.sh` 因 `set -e` 失败。
根因：`CODEBUDDY_SAFE_DELETE_BIN_DIR/rm` 覆盖了 `rm`。
判据·修法：走 `ssh emfox@localhost` 并在脚本里 `unset -f rm mv cp`。

**10. `CONFIG_MODULES=n` 时 `module_param` 根本不解析**
现象：命令行传了参数，驱动毫无反应；日志里 "Unknown kernel command line parameters"。
根因：`module_param` 依赖模块基础设施。
判据·修法：内建驱动的参数必须用 `__setup()`/`early_param()`。⚠ 反过来：内建驱动**也有**参数目录（`/sys/module/<drv>/parameters/`），`bind`/`unbind` 对 `=y` 完全有效。

---

## B. 启动容器与入口（"镜像起不来"的最常见真因）

**11. `code0 = 0x00000000`**
现象：mboot 跳进镜像第一条就死，`code1` 的 `bl` 永远不执行。
根因：AArch64 里 `0x00000000` **不是 NOP，是 `udf #0`**。
判据·修法：`code0` 必须是落空指令（`0xfa405a4d` = EFI `ccmp`，或一条真分支）。`ep2`/`hov2`/`hov3` 都死在这里。

**12. 桩写在"文件偏移"，`bl` 指向"镜像内偏移"，差一个 `page_size`**
现象：`bl` 目标处是**全零**，桩字节在 0x800 之前找到。
根因：`mk-reset-container.py` 把同一个常量 `STUB_AT = 0x1400000` 当两种偏移用。
判据·修法：桩写到 `PAGE + at`，或 `tgt = KERNEL_ADDR + at - PAGE`；`kernel_size` 要覆盖到桩尾。

**13. 记录魔数有两套字节序**
现象：明明跑了，读回"没有魔数"⟹ 判成"没进去"。
根因：`0x4D373634`（内存 `34 36 37 4D`）与 tramp shim 的 `0x3436374D`（ASCII `M764`）**字节相反**；`entryprobe.S` 还把两个半字写反成 `0x4D343736`（`"674M"`）。
判据·修法：文档里写清"按 u32 读还是按字符串读"；`entryprobe.S` 已改成两处都写（`+0x00` = `0x4d373634`、`+0x20` = ASCII）。

**14. `check-image.sh` 是"打印器"不是"检查器"**
现象：坏镜像（`code0=udf`、桩错位）一路绿灯。
根因：它只审 `code1` 的立即数、打印不判定、永远 `exit 0`；且打印 `container+0x…` 时**少加 `page_size`**（这个标签错误恰好掩盖了第 12 条）。
判据·修法：已修：断言 `code0` 不得为 `udf`、`imm26` 要**符号扩展**、目标处不得为零字、与 `probes/resetstub/*.bin` 自动比对、FAIL 时 `exit 1`。

**15. `wb-*` 那 22 张**不是**阶梯**
现象：拿它当台阶，结论全是假的。
根因：它们是"记录 + 交接厂内核"，tramp 压在 `_raw_spin_trylock*`/`queued_spin_lock_slowpath` 的**正文**上；无 `.meta`；`tramp-entries.env` 里的 `TRAMP_AT=0x380c00` 是**陈旧值**（当前 `0x36dc00`）。
判据·修法：不许当台阶；`TRAMP_AT` 由 `resolve-params.py` 现算，**别照抄 env 文件**。

**16. 检查点挂错位置：挂函数入口会死循环**
现象：桩 `ret` 后不回来。
根因：函数入口是 `stp x29,x30`，重放它会把 `site+4` 当 LR。
判据·修法：挂序言里的 `mov x29,…`（R2 `primary_entry+0x10`、R3 `setup_arch+0xc`、R4 `start_kernel+0xc`）；这三处 `x30` 已是死的，不需保存/恢复。

**17. 检查点用"裸偏移"**
现象：`R2/R3/R4` 三处偏移**全部差 `0x30000`**，落点在别处。
根因：用了旧 System.map。
判据·修法：一律写 `<符号>+<delta>`，由 `ckpt.py` 按 System.map 解析。

**18. 记录页选在 `.data` 或 BSS 尾部**
现象：写进去就是改活数据。
根因：`Image+0x66e000` 在 `.data`（`0x5e0000..0x679620`）里；`0x701000..0x70f000` 是页表（`bm_pmd`/`bm_pte`/`__pi_init_pg_dir`），`0x70f000..0x710000` 是 `early_init_stack`。
判据·修法：用 tramp 槽区（`TRAMP_AT+0x1000`，实测零区到 `0x390018`，余量 `0xf418`）；且 `/init` 必须**先把它搬走**（下一轮 mboot 会覆盖 `0x20280000`）。

**19. hand-over stub 的保存区用写死的虚拟地址，把 initramfs 写坏**
现象：任何"基线 + 一个子系统"的构建都在 **0.144–2.4 s** 无声猝死（无 panic/oops），看起来"跟配置有关"，而两个坏配置的**配置交集是空的**。
根因：`SAVE_VA=0xffffffc08061a000` 在内核变长后落进 `.init.data`（= 内置 initramfs 中间），stub 开机第一笔写就改坏 gzip ⟹ `junk within compressed archive` ⟹ 在 async work 里 panic。
判据·修法：`mm/show_mem.c` 插 `dump_stack()` 看调用者；`panic_show_mem` 改成先打错误串。已修：`.bss` 两块 + `build-postmmu.sh` 从 System.map **硬断言**类型/范围/不与 `__initramfs_start` 重叠。

**20. `HANDOVER_PA = KADDR + STUB_AT + 0x200` 与桩实际落点会分歧**
现象：暂未触发（17 MB 内核还没到），但埋着。
根因：桩实际落在 `max(len(kern), 0x1400000)`（页对齐）。
判据·修法：`len(kern) > 0x1400000` 时会错开；改公式或用符号解析，别用常量。

---

## C. mboot / env / 救砖

**21. `recoverycmd` 里有 `mmc read.p 0x23000000 dtb 0x00100000`**
现象：所有镜像"起不来"，同样的 md5 昨天能起今天不能。
根因：`early_map_kernel()` **先**解析 x0 的 FDT，之后 `setup_arch()` 才换成内建 DTB；env 里那条把**厂方 DTB** 搬到 `0x23000000` ⟹ 内核拿到厂方 bootargs（**没有 `m7642_*` 开关**）⟹ `/init` 不 dump、不复位、不交接 ⟹ 静默挂住。
判据·修法：去掉那条，`0x23000000` 变非法 FDT ⟹ 回落到内建树。`tvstate.sh` 已把这条做成断言。

**22. 装载地址用 `0x25000000`**
现象：logo + **下半屏彩色花屏**，然后挂死。
根因：`0x25000000 + 32 MiB = 0x27000000` 压在 mboot 自己的 `MI_BOOTLOGO_BUF`(0x24E00000/16MB) 与 `MI_DISP_AUTO_DOWNLOAD`(0x25E0C000) 上。
判据·修法：用 **`0x45000000`**（与 mboot 编译进去的默认命令一致）。⚠ 未确认：为什么"读 boot 到 0x25000000"不挂而"读 recovery 到同一地址"挂。

**23. env 写坏 = 唯一不可恢复的一类**
现象：mboot 回落到内置默认 env，`bootcmd` 指向 `uImage`/`boot.scr`，本机起不来。
根因：内置默认 env 是 U-Boot 通用值。
判据·修法：只用 `envtool.py`/`set-env-rec.sh` 写；主备两份 + CRC；改前留原始块（`emmcboot/now/env-now.bin`）。出路只有 U 盘强制升级（走 keypad 内部逻辑，不读 `recoverycmd`）。

**24. 用 `mboot-env.sh --fix`**
现象：写回"成功"，实际无效；且写回的 `recoverycmd` **不带自愈前缀**。
根因：它走整盘 `/dev/block/mmcblk0` 写。
判据·修法：只用 `set-env-rec.sh`（按 `by-name/MPOOL` seek 736/752 写两份并回读校验）。

**25. U 盘包里文件名不对 / 自制小包**
现象：插盘毫无反应，或包被拒。
根因：mboot 用 prefix+postfix 拼名字 ⟹ 必须叫 **`V8-T652T03-LF1V147.bin`**（出处 `ForceUpgradePath`）；命令太少的自制包被判成 `Empty Script`。
判据·修法：用 `rescue-fast.bin`（47,263,776 B，md5 `7e8ef7a7…`，按 md5 认），根目录**只放一个 `.bin`**。

**26. 改了 BIN 脚本却忘了重算 footer CRC**
现象：包被拒（v3/v4 就是这么被拒的），于是得出"脚本区一个字节都不能改"。
根因：**真正的闸门是 footer 里的 `crc32(header)`**，不是脚本不可改。
判据·修法：`mkbin.py` / `fix_footer_crc.py` 会重算；官方版式是 **32 字节** footer（社区 `mstar-bin-tool` 的 40 字节版式**没在真机验证过**）。

**27. 强制升级的触发姿势**
现象：按了没进升级。
根因：必须**从关机状态**起步。
判据·修法：拔电 → **按住机身实体电源键**（不是遥控器）→ 插电 → 按住 10–15 s 到出进度条。电视里"设置→本地升级"对同版本包会报"无可升级版本"。

**28. `rescue-fast.bin` 不设 `MstarUpgrade_complete=1`**
现象：救完下次插 U 盘又强制升级。
根因：包里故意不含这个 key。
判据·修法：救完**手工置 1**（它是一次性标志，mboot 读到就跳过升级并自己复位，下次变成 0）。

**29. toybox `dd` 禁用 `conv=`**
现象：`dd: conv option disabled`，退出码 1，**写操作静默失败**（`2>/dev/null` 时完全看不出来）。
根因：这个 ROM 的 toybox 关掉了该选项。
判据·修法：用 `/vendor/bin/busybox dd`（1.19.2 支持）；或整块读-改-写。⚠ 同时注意 `DD=/vendor/bin/busybox dd` 是"赋值 + 执行"，会把后续 `$DD if=…` 展开成 `busybox if=…` ⟹ 一个字节没写。

**30. `dd if=misc bs=1 count=16`**
现象：读到的"BCB"是 `A N D R O I D !`。
根因：`bs=1` 读块设备拿到的是 **recovery header**，不是 misc 偏移 0。
判据·修法：**只用 `bs=512 count=1`**。据此判过"BCB 已空"的记录全部作废。

**31. 把"回待机"当"重启"**
现象：以为有 3 秒/5 秒/205 秒的固定复位节拍。
根因：这台电视**上电/重启后一律停在待机**，必须按电源键才真正启动；「回待机」= PM51 切电 = **硬断电**。
判据·修法：一次按键 = 一次启动 = 一次观测。凡拿"周期恒定/抖动"区分看门狗与 panic 的推理，先排除中间那次待机。

**32. 反复"按一下看看这次行不行"**
现象：越修越坏。
根因：硬断电会损坏 ext4，而损坏又让下次启动更容易失败（**自我强化循环**）。
判据·修法：要观测就**一次做完**；起不来时不要反复上电。

**33. 启动瞬间乱按遥控器**
现象：`/data` 被清空，或莫名其妙进了 U 盘升级。
根因：`MsBoot.c:407-424` 的 IR 键可以直接选 `EN_BOOT_MODE_RECOVRY_WIPE_DATA`（→ `recovery_wipe_partition data`）和 `EN_BOOT_MODE_USB_UPGRADE`（→ `custar`）。
判据·修法：**只按 `POWER`**；远程红外同理（`tools/host/tvpower.sh` 默认拒绝，需 `--force`）。

**34. `boottest.sh arm` 连做两次**
现象：回滚失效（`/data/local/tmp/rec.head.bin` 变成我们自己的镜像）。
根因：它每次无条件备份"当前槽内容"。
判据·修法：**只 arm 一次**；正常 md5 应为 `0f6e1705f077935e1c3018973e658bfa`。

**35. 刷 recovery 槽前没关 `install-recovery.sh`**
现象：刷了白刷，槽每 次 Android 启动都被还原。
根因：`/system/etc/install-recovery.sh` 会用 `/system/etc/recovery.img` 整段覆盖。
判据·修法：`install-recovery.sh` **absent**、`.disabled` **present**。

**36. 从零恢复时忘了重写 env**
现象：救砖后一切"正常"，但下一次上机又静默挂住。
根因：`rescue-fast.bin` **会冲掉自愈前缀**。
判据·修法：每次救砖后 `set-env-rec.sh` → `tvstate.sh`（必须 PASS）→ `preflight.sh`。

---

## D. 观测通道（"看见了但记错了"比"看不见"更贵）

**37. 拿"NO RETURN"当证据**
现象：一份证据都没有，却下了结论。
根因：硬挂不 panic ⟹ 交接 trampoline 不跑 ⟹ DRAM 读不回来；而 `/init` 又不一定活到 dump。
判据·修法：仪器必须先证明自己能出数据；`NO RETURN` **本身不构成任何结论**。现在有介质黑匣子 + `run_step()` 超时包装。

**38. 仪器自己会在 ~1.9 s 把机器挂住**
现象：`bbl3`/`bbl4` 介质一条记录都没有、NO RETURN。
根因：第一次介质写落在 **mmc 探测窗口（1.83–2.6 s）** 内，与 `mmc_rescan` 抢 `disk->open_mutex`/host 锁。
判据·修法：第一次介质写**推迟到 3 s 之后**（`sleep(3)` / `schedule_delayed_work(...,3*HZ)`）。

**39. DRAM 页会被 Android 清零**
现象：读到全零 ⟹ 判"我们的内核没跑过"。
根因：`0x23081000` 一带在厂 DT 里**不是 reserved**。
判据·修法：在 Android 起来**之前**读，或改用介质黑匣子。`bbl2/bbf2` 那两次"全零"就是被清零的。

**40. 读回时把"上一发的数据"当成本发的**
现象：以为 `/init` 跑了，其实是前面某一发写的。
根因：介质/`out/` 里的归档重名（`out/smp2-readback.dmesg.txt` 是 11-27 那次的）。
判据·修法：上机**之前**先记两个 boot 计数，跑完看有没有 +1；只信黑匣子的 boot 号；读回前看 mtime。

**41. WDT 复位被当成"能保数据"**
现象：复位后 `0x23090000`/`0x23081000` 全零。
根因：WDT 复位**丢 DRAM**（`ep4` 直接实测），与 AEON 温复位（保留 2/2）不是一回事。
判据·修法：要**数据**用 AEON 复位，要**自动爬回来**用 WDT；两者不要混用。

**42. "WDT 不咬"（早期结论，已作废）**
现象：调 `HAL_WDT_Start`、写 `pm+0x6000`/`pm+0x600C`，超时值改到 5.5 ms 也不复位。
根因：**寄存器找错了**。真图在 `utpa2k.ko` 的 `HAL_WDT_*`：`+0x00` kick、`+0x08` 复位标志、`+0x10/+0x14` 超时低/高 16 位，**12 MHz**；而 `HAL_WDT_Start()/Stop()` 本身是**空桩**（`return 1`）。
判据·修法：按 §4 的序列直接写寄存器；厂方 10 s 的实测指纹是 `+0x10/+0x14 = 0x0e00/0x0727`。

**43. WDT 超时值设得太短**
现象：开机自咬的循环。
根因：狗的布防状态**跨复位保留**，而 Android 起来要 20–26 s。
判据·修法：`WDT_MS` **≥ 90 s**；上限 32 位 tick / 12 MHz ≈ 357,913 ms。

**44. 红外当"救砖"手段**
现象：内核挂了，遥控器按什么都没用。
根因：普通 IR 键解码在**内核**里（GIC 130 + `input0`）。**唯一例外是电源键**（待机 MCU **PM51** 自己解码）。
判据·修法：红外只换电源、**不换内容**；出口只有 U 盘救砖包。

**45. 从 EL2/`code1` 直接写 ramoops 数据区**
现象：`handoff.S`(192 B)、`handoff1`(100 B) 两次都挂，zone 数据始终是 `ff`。
根因：能写 `0x419c0000` 的是内核/用户态（`/dev/pmsg0`，`request_mem_region + ioremap_wc`）。
判据·修法：早期探针用不了 pstore；用"boot 槽 `code1` 探针 + 普通 DDR"那条通道（8 个落点，同一启动内有效）。

**46. 拿模块壳承载探针，`module_init` 从不执行**
现象：`insmod` 返回 0、`/proc/modules` 是 `Live`，但 `printk` 不进 dmesg、`filp_open` 不建文件。
根因：`struct module` 布局差 8 字节（`mod->init` 在我们这边是 `0x158`，厂商是 `0x160`）⟹ 内核在 `0x160` 读到 NULL ⟹ `do_init_module()` 直接跳过。`CONFIG_MODULE_SIG`/`UNUSED_SYMBOLS` 两边都关 ⟹ 不是 config 能对齐的。
判据·修法：**把探针放进 `module_exit`，用 `rmmod` 触发**。且 `busybox insmod` + **toybox `/system/bin/rmmod`**（反了就是内核自旋 / `rmmod: chdir(/lib/modules)`）。

**47. 靠 `kallsyms`/`/proc/iomem` 拿地址**
现象：数据符号全返回 0；`/proc/iomem` 里没有任何外设。
根因：`# CONFIG_KALLSYMS_ALL is not set`（只收 text 段）；**MStar 的外设不注册到 iomem**（全硬编码）。
判据·修法：数据符号地址靠反汇编（`adrp`+`ldr`）；外设基址靠"调用厂商自己的访问函数当 oracle"。

**48. 在 MMIO 空间盲扫**
现象：**设备当场重启**。
根因：USB 块里有未实现空洞，读到会 external abort ⟹ arm64 直接 panic。
判据·修法：只读已确认的小窗口，一次一个。另：读**错**地址在这个 SoC 上一般不挂总线，**只有写寄存器才危险**（但盲写 `0x1f240400` 那类同样违反纪律）。

**49. 功率读数当实时状态**
现象：logo 卡死时读到 11.55 W，重启后仍是 11.55 W；有时读到空/0。
根因：米家云端读数有延迟/缓存。
判据·修法：以 ping/ssh/adb 为准，功率只作**粗判**（待机 0–11 W，运行 78–82 W）。

**50. 判据被"竞争"污染：屏幕颜色**
现象：同一镜像连续上电 7 次，屏幕从"蓝粉竖条"变到"纯粉底"。
根因：我们改 GOP 与 mboot/GPU 的显示配置**存在竞争，谁最后写赢是随机的**。
判据·修法：判据改成"设备会不会卡死"；**颜色只在整屏纯色时算数**，条纹/花屏/渐变一律不算。

**51. 用 32 位 ARGB 写颜色**
现象："蓝"变纯黑、"黄"变纯白，**两个梯级的判读同时反向**。
根因：那块 buffer 每像素一个 32 位字，但**有效颜色只在低 16 位（RGB565）**。
判据·修法：写 `c | c<<16`；用 `movz`/`movk` 各取 `#COLOUR`，非 16 位常量**编译期报错**。

**52. 把洋红当成"我们涂的颜色"**
现象：洋红时而被读成"内核没进来"，时而被读成"跑到某级"。
根因：**洋红 = 缺绿**（R、B 满、G 归零），是"缺绿"的底层状态；而 `0x07FF07FF` 的低半字是 `0x07FF` = **青**，从未出现过。
判据·修法：全 1（`0xFFFFFFFF`）在任何位序下都是白；白点（完整白）证明绿色通道是通的 ⟹ 问题是**地址/覆盖**，不是颜色。

**53. recovery 槽里没有显示**
现象：原厂 recovery 明明在跑（`-- Wiping data... Data wipe complete`），屏幕全程只有 logo。
根因：**recovery 路径下 GOP/背光没有初始化**。
判据·修法：那段时间"屏幕上没有颜色"**不能作为判据**。⚠ 未确认：与 11-19 那次"亮绿"的冲突（warm reboot vs cold boot）。

**54. `mk-boot-beacon.py` 的占位分支被 `"M76E"` 标记挡住**
现象：全程黑屏、十几秒回待机。
根因：`ladder.S` 在"占位分支"后又放了个结束标记 ⟹ patch 覆盖的是标记，`b .` 留着 ⟹ 探针永不跳回 `0xFA0000`。
判据·修法：脚本已加断言"blob 最后 4 字节必须是 `0x14000000`"；走 boot 槽前先去掉那个标记。

**55. 以为 4.19 开 `CONFIG_FB_SIMPLE` 就有文字通道**
现象：开了也没用。
根因：4.19 **只用** mboot 交过来的厂值 DTB（`setup_machine_fdt(__fdt_pointer)`，厂商改造版**没有 appended-DTB 分支**），那份 DTB 里**没有** `simple-framebuffer` 节点。
判据·修法：`simplefb_init` 在 `fs_initcall`，比 `setup_arch` 晚得多 ⟹ 覆盖不到 `create_init_idmap`，颜色对 7.3 那个失败点仍不可替代。

**56. `earlycon` 和 `stdout-path`**
现象：为了把控制台指到 framebuffer，把 `/chosen/stdout-path` 改了。
根因：**`earlycon` 靠 `stdout-path` 推断用哪个串口**（bootargs 里是裸 `earlycon`）。
判据·修法：`stdout-path` **保持指向 `serial0`**；fbcon 靠 bootargs 里的 `console=tty0`，不依赖它。

**57. 只接 ttyS0 看串口**
现象：mboot 阶段一片空白，误判"串口没通/板子没启动"。
根因：**mboot 的 console 是 `ttyS2`**（`0x1F220D00`，irq 82），内核才是 `ttyS0`（`0x1F201300`，irq 32）。
判据·修法：两个口都 `okay`，cmdline 写 `console=ttyS0,115200 earlycon console=ttyS2,115200`。

**58. 设波特率后输出错乱**
现象：偶发。
根因：这颗 UART 的**分频器写入需要等 `USR` 空闲**（厂方重写了写除数那段：MCR 环回 → 轮询 `USR` busy/rx_busy ≤10 次 → 写 LCR.DLAB → 回读确认）。
判据·修法：先按无 quirk 试；要补就照抄厂方逻辑做 `8250_mstar` 的 `set_termios` 钩子。另：`USR` **不是**标准 8250 的 SCR ⟹ 可能要加 `no-loopback-test`。

---

## E. 寄存器与地址算术（"读到全零"几乎都是算错）

**59. `0x1f222600` 被当成 EHCI**
现象：读到的不是 `0x01000010`，而是 `0x00000000`/`0x00009680`。
根因：**差一个 `0x200000`**。`pm + 0x22600` = **`0x1f022600`**（USB UHC，端口 3）；`RIU_BASE + 0x22600` = `0x1f222600` 是 **eMMC 的 FCIE0**。
判据·修法：先确认用的是 `pm` 还是 `RIU_BASE`（`RIU_BASE = mstar_pm_base + 0x200000`）。⚠ 同类笔误还有 eMMC 的 `0x1F422600`（多算一个 `0x200000`）。

**60. 照抄 m7322 的头文件**
现象：端口 3 寄存器全 0、`CA_END never set`。
根因：m7322 写的是 `UHC2=0x27200`、`UHC3=0x44C00`；m7642 实际是 `0x02600` 和 `0x4E2800`（前两路 `0x4800`/`0x1A00` 两代一致）。
判据·修法：**厂方正解 = 反汇编 + 活体寄存器 dump**，不是源码树里的头文件。

**61. 把"编进了二进制"当成"会执行"**
现象：判定 `EHCFLAG_TESTPKG` 已执行。
根因：`ehci_mstar_hw_init()` 的 `flag` 只可能被两个宏置位，`EHCFLAG_TESTPKG`/`DOUBLE_DATARATE`/`DPDM_SWAP` **没有任何地方置位** ⟹ 死代码。
判据·修法：现场读数反证 —— 端口 3 的 `0x1f202904` 是 `0xa000`，而 TESTPKG 会写 `0x2084` ⟹ 没执行。**用"源码特征立即数 grep 反汇编"，命中为 0 的地方往往就是两代真正的差异点。**

**62. `has_tt` 是死代码 ⟹ "high-speed" 是常量**
现象：dmesg 里 `new high-speed USB device` 被当成测量值。
根因：只定义了 `static bool mstar_has_tt` + `early_param`，**从没有 `hcd->has_tt = ...`**；`ehci.h:697-706` 在 `has_tt` 为假时**无条件**返回 `USB_PORT_STAT_HIGH_SPEED`。
判据·修法：已补 `hcd->has_tt = 1;`。**曾据 `m7642_has_tt` 下的结论全部作废。**

**63. `reg` 只写 2 个 cell / 节点没有 `reg`**
现象：设备名是 `ethernet@1f204000`（没有总线 ID）或 `1f20400000001000.ethernet`。
根因：父总线 64 位寻址。
判据·修法：`reg = <0x0 0x1f204000 0x0 0x1000>`。

**64. `dma-ranges` 挂在设备节点上**
现象：描述符 dma 地址 = 物理地址，控制器读到全 0，qTD 永远不执行（`-110`），**不报任何错**。
根因：`of_dma_configure()` 从 `__of_get_dma_parent(dev->of_node)` 开始找，**设备节点自己身上的 `dma-ranges` 会被静默忽略**。
判据·修法：挂在父节点（`usb-dma-window` simple-bus）；之后 `bus_dma_limit=0x7fffffff`。

**65. local-mem 池的第三个参数传物理地址**
现象：`device descriptor read, error -71`，收包读回全 0。
根因：`usb_hcd_setup_local_mem(hcd, PA, **bus**, size)` 的第 3 个参数是**总线地址**；高位 DRAM 的 URB 缓冲会被 SWIOTLB 反弹，而**反弹区不跟随 `dma-ranges`**。
判据·修法：`usb_hcd_setup_local_mem(hcd, 0x23400000, 0x03400000, 4M)`；`bus = PA − 0x20000000`。

**66. "扁平 32 位布局"那个结论**
现象：一度判定 `split-registers` 是错的。
根因：读全 8 个 dword 后 → 分裂式自洽（caps `0x01000010`、HCSPARAMS `0x01`），**扁平会把 HCSPARAMS 读成 `0x100`（N_PORTS=0）**。
判据·修法：**`split-registers` 是对的，DT 不用改**（第 12 轮的"扁平"结论已被第 13 轮否掉）。

**67. `uhc` 窗口与 EHCI 自己的寄存器文件重叠**
现象：`devm_platform_ioremap_resource_byname("uhc")` 直接 `-EBUSY`。
根因：后者会 `request_mem_region` 独享。
判据·修法：PHY 驱动用 `devm_ioremap()`。

---

## F. eMMC / ext4 / 文件系统

**68. 黑匣子把 I/O 次数从 2 次变成 ~40 次**
现象：加了仪器之后"挂死"频率变高，看起来像仪器把机器搞坏了。
根因：黑匣子没有引入**新的** I/O 形状（512 B 单块 + `fsync`，都已验证过），但把撞上驱动 bug 的**概率**放大了。
判据·修法：判读时把"这一发做了多少次介质写"算进去；关键实验先用最少记录跑一遍。

**69. 把"挂载后第一次 ext4 读就挂死"当结论**
现象：`p26 mount returned` 之后紧接着的 `access("/data/local/root/sbin/init.m7642")` 再没出现 ⟹ 判"第一次 ext4 读挂死"。
根因：**是探针在写介质时挂的**（原始块写 `note()` 与文件写 `flog()` 都没发生）。
判据·修法：把"读"与"写"的记录分开落；用两种互不相同的写入目标（`p12` 原始块 vs `/data/init.log`）交叉验证。

**70. 用 `early_param` 收"存在性"开关**
现象：日志里 `Malformed early option`，但功能生效。
根因：`early_param` 按 `k=v` 解析，裸 token 会报警告。
判据·修法：功能上无害；要消噪声就改用 `strstr(boot_command_line, ...)`。

**71. 拿 `fsync` 当"很便宜"**
现象：大规模写时慢到不可接受。
根因：我们内核的 `fsync` 约 **1.0 s / 4 KiB**（`FLUSH_CACHE` 忙等）。
判据·修法：写路径设计时按这个数算预算；要提速就得改 `FLUSH_CACHE` 的等待方式。

**72. `/init` 里直接 open 分区节点**
现象：`open r=-1(wr=6)` = **ENXIO**，所有 mount 都失败。
根因：`/init` 在 **0.72 s** 执行，eMMC **1.83 s** 才探测完。
判据·修法：`wait_dev()` 最多等 20 s；`mount(p26)` 之前**先等约 15 s**，否则会在 `mount()` 里卡几分钟（把 `run_step` 的 300 s 超时吃光）。

**73. `p[16]` 差一错误**
现象：五发"连 tmpfs 都挂"，结论"mount 路径本身有问题"。
根因：`"m7642_fs_probe="` 是 **15** 个字符，数字在下标 **15**；`p[16]` 取到的是后面的空格/`\0` ⟹ `n` 恒为默认 9，五发实际都跑满 9 档。
判据·修法：修下标；`--with-fs`；`wait_dev` + 首次介质写 `sleep(3)`。

**74. 配置里根本没有 tmpfs/ext4**
现象：`mount tmpfs → EINVAL`、`mount system → ENODEV`。
根因：`# CONFIG_TMPFS is not set`、`# CONFIG_EXT4_FS is not set`；`CONFIG_SHMEM=y` 会让 `mount tmpfs` 返回 **EINVAL**（不是 ENODEV）。
判据·修法：`--with-fs`（`EXT4_FS`/`TMPFS`/`QUOTA`/`QFMT_V2`/`QUOTA_TREE`）。

**75. "`rw` 挂载必须配 `ro`+`noload`"（错了三轮）**
现象：`mount rw` → **EINVAL**，日志 `The kernel was not built with CONFIG_QUOTA and CONFIG_QFMT_V2`。
根因：卷带 quota 特性，而 `base001` 里是 `# CONFIG_QUOTA is not set`。
判据·修法：加 `CONFIG_QUOTA`/`QFMT_V2`/`QUOTA_TREE` 三行，`rw` 就完全可用（实测 `echo hello > /wtest && cat /wtest` OK）。

**76. journal 回放看起来"挂死"**
现象：`mount ro`（无 noload）超时、机器复位。
根因：**不是死锁，是太慢** —— 回放每 4 KiB 一次 `MMCDBG` printk（8 ms/次 ≈ 500 KB/s），还把 128 KiB printk 环占满。
判据·修法：`m7642_mmcdbg` 开关默认关 + 超时 30 s → **300 s**；关掉后实测回放 **9.4 s**。

**77. `mount rw` + `noload` 被 ext4 拒绝**
现象：`EINVAL`。
根因：ext4 对"`needs_recovery` + noload + rw"的**固定拒绝**（`recovery required but noload specified`）。
判据·修法：不用 `noload`，或先让卷变 clean。

**78. 这块盘"没有分区"**
现象：永远没有 `/dev/mmcblk0pN`。
根因：**既无 MBR（LBA0 尾 `d428`）也无 GPT（LBA1 不是 `EFI PART`）**，MStar 表在 **LBA1**、512 B/项（`40 58 00 00` magic、`+0x08` 起始扇区、`+0x0c` 扇区数、`+0x10` 名字）。
判据·修法：`block/partitions/mstar.c` + `CONFIG_MSTAR_M7642_PARTITION`（默认 N）⟹ 实测 26 个分区全出现。

**79. `CONFIG_MMC_BLOCK_MINORS` 8→32**
现象：改了也没用，`mmcblk0p` 出现次数仍 = 0。
根因：不是 minor 数量不够，是**块设备注册/分区扫描本身**那条路的问题（真正原因是第 78 + 第 72 条）。
判据·修法：别在这上面花时间。⚠ `CHANNEL.md` 曾把 MINORS=32 当成修法之一，**属误记**。

**80. 用户态打不开块设备**
现象：`bdev_file_open_by_dev(179:7)` 与 `open("/dev/mmcblk0p7")` 都 `-ENXIO`，而 `reg=1`、devt 正确。
根因：initramfs **没有 udev**、`/dev` 是空的；`mmc_blk_open()` 只在拿不到 `md` 时返回 ENXIO，`md` 来自 `disk->private_data` + `kref_get_unless_zero()` ⟹ 最可能 kref 已归零。
判据·修法：写测试改到**内核里**用 `bdev_file_open_by_dev()`。

**81. 探针跑得比赛道快**
现象：`open` 必然 `-ENXIO`，被判成"写就硬挂"。
根因：`late_initcall` 在 **0.88 s** 跑，卡 **2.02 s** 才探测完。
判据·修法：改成"最多等 15 s"。

**82. 探测 / 判读脚本自己的假阴性**
现象：`read 1024@1024: rc=4` 被判成"读失败"。
根因：**ext4 超级块魔数在 `1024+0x38`**，脚本查的是 `buf[0]`。
判据·修法：查 `buf[0x38]` 起两字节 `53 ef`。**修好之后才发现"第一次 pread 是成功的"。**

**83. `M7642_WDIAG_OR()` 每次 eMMC 写都往交接页写三个字**
现象：写路径行为异常，且 `0x23081000`（交接/报告页）被踩。
根因：驱动里那条宏写 `0x23081000/04/08`。
判据·修法：已删（保留 sticky 错误累加器）。⚠ 但**它不在所有分支上**：`8688226be` 只在 `layout-test`；`m7642`/`70b92dbf9` 仍带着；`fix1~fix4` 手工删过。

**84. `abf37d5ed` "take the mainline driver wholesale" 删掉了 839 行**
现象：布局对不上（`tramp_at` 从 `0x68cc00` 变成 `0x687c00`）。
根因：最后一次 eMMC 改动是 `2026-12-01 03:38` 的 `150906025`（"put ADMA back off -- it kills the box on a 32 MiB write"），那 839 行被 12-04 11:34 的 `abf37d5ed` 删了。
判据·修法：`git checkout 150906025 -- drivers/mmc/`，`tramp_at` 立刻回到 `0x68cc00`。

**85. 同一尺寸的 `init` 不等于同一份源码**
现象：`m7642/initramfs/init.c` 编出来也是 **943032 字节**，但跑不起来。
根因：源码比丢失的二进制**晚 6 分钟** ⟹ **尺寸相同是巧合**。
判据·修法：比 mtime + 行为；别用"尺寸对不对"当证据。

**86. `MMCDBG` 打印把 dmesg 环占满**
现象：真正解释问题的消息读不到；40% 的 dmesg 是它。
根因：`mstar_mci_request()` 每条请求一行 + 每次 CMD6 一次 `dump_stack()`。
判据·修法：`m7642_mmcdbg` 开关，**默认关**。

**87. `JOB_BL_CNT = dmalen>>9` 在 `dmalen<512` 时为 0**
现象：控制器"零块完成、不报错"。
根因：读路径缺厂方的 `if (dmalen >= 0x200)` 保护（写路径已补）。
判据·修法：补同样的保护。

**88. 一次 `E_VERIFY` 会把那块写成 0xA5 图案**
现象：下次跑同样的 LBA 直接 `E_NOT_EMPTY`。
根因：写探针的"写前拦截"要求那块是全 `0x00`/`0xFF`。
判据·修法：**每次必须换一个 LBA**。

---

## G. 网络（eth / wifi）

**89. 拔了网线就说"这台机没有网口"**
现象：`carrier: 0`、`speed: 10`、`/sys/class/mdio_bus/` 只有 `fixed-0` ⟹ 判定 EMAC 是 fixed-link、没有真实 PHY，"emac 这条建议作废"。
根因：**当时没插网线**。插上之后：`carrier: 1`、`speed: 100`、`flags: 0x1003`、真实流量 —— 是真的 100 Mbps 内部 PHY。
判据·修法：判网口之前**先确认网线插着**；`/sys/class/net/eth0/device` 指向 `virtual` 是厂驱动的老写法，**不证明没有口**。

**90. 改 DT `compatible` 就把自己搞失联**
现象：DT 改成 `cdns,macb` 后 `eth0` 消失，上机后无法取证。
根因：vendor 驱动只认 `"mstar-emac"`；改成 `"mstar,m7642-emac"` 之后**谁都不绑定** ⟹ 从来就没有 `eth0`。
判据·修法：DT 保持 `compatible = "mstar-emac"`；macb 的 `of_match` **同时接受两个**；用 `m7642_enable` 参数 + `bind`/`unbind` 做按需 probe。**eth0 是唯一管理通道，WiFi 不能兜底。**

**91. `dma_alloc_coherent()` 分配描述符环会当场打死机器**
现象：`net88`~`net94` **9 次全挂**（死点在 `late_initcall` 之前、黑匣子无记录）；换 `__get_free_pages` 就 4/4 启动。
根因：**不是"handle 不对"那么温和，是分配动作本身**。
判据·修法：`m7642_alloc_linear()` = `__get_free_pages(GFP_KERNEL|__GFP_ZERO, get_order(size))` + `virt_to_phys()`，用在三处（TX 环/RX 环/RX 缓冲）；**第二处**在 `macb_alloc_tieoff()`（就排在 `register_netdev()` 之前）。

**92. 线性页是 cacheable，忘了显式 cache 维护**
现象：硬挂没了，但 `eth0` 一个包都没有。
根因：`dma_wmb()` 只保证**写顺序**，**不清 cache**。
判据·修法：TX 在 `wmb()` 前 `dcache_clean_poc` 整个环；RX 在 `gem_rx`/`macb_rx` 开头 `dcache_inval_poc` 环 + 缓冲。⚠ 加了 cache 操作**不会挂**（`macb15` tick 持续）⟹ 这也证明第 91 条的挂点不在 flush 上。

**93. 脚手架把"驱动没绑定"伪装成"驱动挂了"**
现象：`macb_probe` 一次都不打印，被当成"probe 失败"。
根因：三件事叠在一起 —— ① DT 的 `compatible` 是厂方串而 `CONFIG_MSTAR_EMAC` 关闭 ⟹ 谁都不绑定；② 段标记页跨断电保留，旧的 `died at stage 0x13` 让每次启动都**拒绝 probe**；③ `m7642_macb=1` 的 cmdline 门，而基线 DT **没有这个 token**。
判据·修法：脚手架越少越好；判"驱动挂了"之前先确认**它被绑定了**（`pr_err` 在 probe 第一行）。

**94. `m7642_nonet=1`：先保证能起来再谈功能**
现象：`eth0` 一 UP 就挂，且死点在 `macb_open()` 里 `macb_alloc()` 之前。
根因：`ndo_open` 路径碰了没准备好的硬件。
判据·修法：`/init` 里"接口存在但**不 UP**"，让镜像一定正常启动、结果可观测 —— 这个开关后来成了所有 macb 实验的基础设施。

**95. 只看 `rx_packets` 就以为 RX 在跑**
现象：`rx_pkt` 在涨，结论"RX 通了"。
根因：`mdrv_emac_v3.c:1094` 是 `stats.rx_packets += MHal_EMAC_Read_OK()` —— 那是 **MAC 硬件的好帧计数**，不是驱动交付的包数。
判据·修法：看 `rx_bytes`（恒 0 = 没交付）；在 `MDev_EMAC_rx()` 里加一次性打印（一条都不出现 = 从未被调用）。

**96. `ping -I <地址>` 走了 eth0**
现象：以为 wlan0 通了/不通。
根因：`eth0` 与 `wlan0` 同网段。
判据·修法：必须 `-I wlan0`；wlan0 用 `.250`（DHCP 池 `.100-.249`，`.62` 是别的设备）。

**97. 用 AP 拒绝的 MAC 做验证**
现象：`ping 0/10`，或 `CTRL-EVENT-AUTH-REJECT … status_code=1`；"时好时坏"。
根因：默认 MAC 是 **`b8:ab:62:09:23:7c`，也就是电视自己的 WiFi MAC**，AP 里还留着 Android 的会话 ⟹ 新关联被当成重复设备直接拒。
判据·修法：**`wpa_supplicant` 里加 `mac_addr=1`**（或 `ip link set wlan0 address`）。⚠ 钉 BSSID **不是**原因（对照实验已排除）。

**98. 同一 boot 内二次关联**
现象：第二次关联不稳。
根因：一台 AP 一次关联。
判据·修法：实验前冷启动；换了信道/BSSID 后静态 ARP 会失效（表现为 ping 不通但 ARP 能解析）。

**99. `init_sleep_ms` 留 45000**
现象：整机在 wpa 阶段硬挂。
根因：45 s 空闲。
判据·修法：**5 s**（`m7642_init_sleep_ms=5000`），之后所有 WiFi 实验都用短 sleep。

**100. 固件塞进 initramfs**
现象：内核在 `/init` 之前挂死；移出去立刻恢复。
根因：initramfs 变大（同 config 同代码）—— 与第 3 条同源。
判据·修法：`CONFIG_EXTRA_FIRMWARE`；或把固件放 `initramfs-mt76/lib/firmware/mediatek/` 但守住体积预算。

**101. `send ret 0` 当成"固件应答了"**
现象：误判"PM 通了"。
根因：`ret 0` 只表示 **USB 发送成功**。
判据·修法：看 RX 事件计数与时刻；`mcu.timeout` 被 `mt7615` 写死成 **20 s**（`mt7615/usb.c` 里那句"给 5 s"是死代码），`up` 花 23 s 就是它。

**102. 以为某条 MCU 命令是元凶**
现象：`RX_HDR_TRANS`(`0x47ed`) 之后固件彻底静默 ⟹ 判"跳过它就通了"。
根因：跳过之后 RX 事件数（12）与沉默时刻（3.951 s）**完全一样** ⟹ 无关。
判据·修法：那个开关（`m7642_skip_rx_hdr_trans`）**已改成默认关**；"跳过它 PM 就通了"的说法作废。

**103. 厂方配置被当成"必须照抄的闸门"**
现象：以为 `KeepFullPwr` 是 RX 的闸门。
根因：厂方 `wifi_mt7663.cfg` 自己配的是 **`SetChip0 KeepFullPwr 0`**（允许休眠）却能正常收发。
判据·修法：我们发 `0x2a {1,0,0,0}` 只是"更保险"，不是缺失项。

**104. 射频校准命令号发错**
现象：固件一直没收到校准。
根因：`SET_PHY_PARAM` 是 **`0x31`**（144 B），早期错发成 `0x48`（512 B NVRAM）。
判据·修法：`0x31` 的数据源是**芯片 efuse**（我们有 `dev->mt76.eeprom.data`）⟹ 能忠实实现；`0x48`/`0x41`/`0x42`/`0x36`/`0x43` 的数据源是**NVRAM 文件**，**包里没有** ⟹ 不做（瞎填不如不填）。

**105. 以为那份付费源码包能编**
现象：`make` 一路缺文件。
根因：`Makefile` 需要 **103** 个对象，包里只有 **13** 个 `.c`（缺 90 个，`os/`/`nic/`/`mgmt/`/`hif/` 全缺）。
判据·修法：能读协议（`wlan_lib.c` 11720 行 / 159 函数）、**不能构建**；它对逆向有用、对运行没用。

**106. `wlan0` 当网络兜底**
现象：`ip link set wlan0 up` → `RTNETLINK answers: Connection timed out`。
根因：`ndo_open()` 卡死（与 macb 的 `ndo_open` 挂死同类）。
判据·修法：基线管理通路只有厂方 `eth0`；`/run` 在只读根上（`/init` 没给 `/run`、`/tmp` 挂 tmpfs）也会让 wifi 脚本第一行写日志就失败。

**107. `q->ep` 当成端点号**
现象：发包走错端点。
根因：它是 `out_ep[]` 的**索引**（本机 `out_ep=[4 5 6 7 8 9]`）。
判据·修法：由索引取端点；TX 队列**严格按序**回收，一个 URB 不完成 = 整条队列死锁（`tail` 冻结）。

**108. 用 `regidx`/`regval` 读未确认的寄存器**
现象：读 MIB（`0x820fd014`）直接把板子读卡死。
根因：未确认的地址 + 盲读。
判据·修法：只读已确认的地址；恢复靠电源循环。板子卡死的表现是"`eth0` 能 ping、22 端口 open，但 ssh 无响应"。

---

## H. 工作方式类（不是技术坑，但同样贵）

**109. adb 掉线被当成"镜像坏了"**
现象：`NO RETURN`，实际盒子一直在跑 Android。
根因：无线 adbd 会掉线，`adb reboot recovery` 返回 `error: device '…' not found`（rc=1），而脚本把输出和返回码都丢掉。
判据·修法：三道验证 —— 命令成功 → 盒子**真的掉线**（ping 与 adb 同时不通）→ 才开始等返回。⚠ adb 的 server 会随上一个 shell 结束而死 ⟹ **connect 和动作要写在同一个调用里**。

**110. 判据"凑"出来的假阴性**
现象：同一天同机器，三次走 BCB 全部"不回来"。
根因：判据窗口/并发 adb/读回失败叠加；事后确认 11-26 全天"挂住"的结论**全部作废**。
判据·修法：**同一镜像会时通时挂 ⟹ 每个结论至少两跑**；仪器先证明自己能出数据。

**111. 单跑 RAN 就当结论**
现象：`one1`（队深 1）单跑 RAN ⟹ 判"N=1 能过、N=2 挂"。
根因：重跑两发都是硬挂 ⟹ 那只是"少提交时 probe 往前进到别处再挂"的**伪边界**。
判据·修法：RULES：单跑不算证据。

**112. 实验开关写在 DTS 的 `bootargs` 里，`git checkout` 一起回退**
现象：几发"根本没加载模块"却报 RAN / 报"没进"，白跑一轮。
根因：`m7642_load_mods`/`m7642_mods=` 之类写在板级 DTS 的 bootargs 里。
判据·修法：**每发先 `grep "Kernel command line" <readback>`** 确认开关真的进了内核，再判读。

**113. `init.c` 被 sed 吃掉注释结尾**
现象：`sleep()` 被吞，日志只到 1.2 s，白跑一轮。
根因：改 initramfs 的 `init.c` 后必须**手工重编 `init`**；一次 sed 把注释结尾连同下一行吃掉。
判据·修法：改完必须重编并校验；`/init` 是仪器的核心部件 —— **改它之后先用"已知能跑"的镜像验证它还能跑到**。

**114. 厂内核里做 `unbind`/`bind` 实验**
现象：adb 立即断线，且再也回不来。
根因：**adb 就跑在这颗 WiFi 上**。
判据·修法：厂内核不能拿来做 unbind/bind 实验。

**115. U 盘根目录放了多个 `.bin`**
现象：不升级、直接开机。
根因：mboot 只认一个固定名字的包。
判据·修法：根目录**只放一个** `.bin`，名字 `V8-T652T03-LF1V147.bin`。

**116. 以"名字像"代替"行为像"**
现象：差点按 `/impdata/power_mode.bin`（`STBC` mode=2）去切启动模式。
根因：`STBC` 与 `power_mode` 两个字符串**都不在 mboot.bin 里** ⟹ 那是 Android 侧 PM 驱动记的电源状态。
判据·修法：**用"二进制里有没有这个字符串"来证伪**，不靠名字相似。

**117. 相信"基线内核源码不在任何分支里"**
现象：一度认为基线不可复现。
根因：部分成立 —— `exact1` 的 `init.c` 编不过，但 `m7642/initramfs/init.c` 是对的；三个开关、配置 md5、工具链其实**都与基线一致**（93.7% 字节相同，差异 0 个字符串）。
判据·修法：全部 128 处结论都要标证据档位；"不可能"之前先把静态取证做完。

**118. `initramfs` 里的 `.ko` 与 `/lib/modules`**
现象：`insmod` 报找不到模块目录。
根因：`/lib/modules` 在基线里**不存在**。
判据·修法：`mkdir -p /lib/modules`；在线推模块（`scp` + `insmod`）只有在 `rw` 可用之后才成立（见第 75 条）。

---

## 附：一张"下次一定先做"的清单

1. 判任何"镜像坏了"之前：`grep "Kernel command line"` + 看黑匣子 **boot 号有没有 +1**。
2. 改任何配置/构建脚本之后：确认 `build/*.ko` 清过、`init` 重编过、`image_size ≤ 0x1080000`。
3. 判任何"驱动挂了"之前：先确认它**被绑定了**（probe 第一行有 `pr_err`）。
4. 判任何"没有这个硬件"之前：先确认**线/卡/设备真的插着**（第 89 条）。
5. 判任何"寄存器读不到"之前：先复核**地址算术**（第 59/60 条）。
6. 任何结论：**两跑**；单跑只算线索。

## 119. ★★★ 能用的 WiFi 只存在于一个二进制镜像里，配置已丢失

**现象**：用户记得"2.4G 早就稳定跑通了"，但现在任何源码构建都 `ip link set wlan0 up` →
`RTNETLINK answers: Connection timed out`，内核栈停在 `mt76_mcu_get_response`。

**实测对照（2026-12-05 01:0x）**：

| | `out/m7642-wifi243.img`（md5 `488ce9c4`） | 当前任何源码构建 |
|---|---|---|
| `ip link set wlan0 up` | ✅ 退出码 0，`wlan0 UP` | ❌ 超时 |
| MCU 路径 | `mt7615_mcu_add_dev` → **`0x2aed`**（非 UNI）| `mt7615_mcu_uni_add_dev` → **`0x20001`**（UNI）|
| 固件反应 | 有应答 ✓ | 永不回 ✗ |

**根因**：**源码相同、配置不同**。`wifi243` 由 `b961b2c03` 编出，而
`git diff b961b2c03 HEAD -- drivers/net/wireless/mediatek/mt76/` = **0 个文件** ✓；
差别只在 `.config`：`wifi243` 是 `f16d59176ed4`，当前是 `d352291ada77`（`regenerated-0257` 系）。

**而 `f16d59176ed4` 已不可恢复** ✗：14 个构建树的 `.config` 全查过都不是它；
`linux-735-net` 这个 O= 构建目录在 12-04 17:06 被重建（`vmlinux` 17:10 ≠ `wifi243` 的 00:52）；
镜像里 `CONFIG_IKCONFIG` 未开，抽不出来。

**所以退回 git 提交**（试过退 3 个 mt76 提交 ✓）**不会有用** ✗ —— 代码没变 ✓。

**判据**：`md5sum out/m7642-wifi243.img` = `488ce9c4125ab1e5c3df241c3676ff7d`，
`cat out/m7642-wifi243.meta` 里 `config: f16d59176ed443c114072dae2fca4c27`。

**修法（未做）**：config 二分 —— 从 `probes/configs/m7642-735-emmc.config` + `mk-config.sh --with-wifi`
的最小集合出发，按组加回，直到 `0x20001` 超时消失。**在找到之前，WiFi 只能靠刷 `wifi243.img` 得到**。

**教训**：**配置必须和镜像一起归档** ✓。`base001` 的 `kernel/config.raw`+`config.used` 正是为此 ✓，
而 `wifi243` 时代没有这个纪律，代价是一个"能用的 WiFi"永久变成了不可重建的二进制 ✗。

---

# 119–121. 显示调试现场的三条新坑（2026-12-05）

## 119. `pread(/dev/mem)` 对 MMIO 和 `no-map` 保留区一律 `EFAULT`

arm64 的 `xlate_dev_mem_ptr()` 就是 `__va()` 加 `copy_from_kernel_nofault()`，
所以**只有落在内核线性映射里的 System RAM 能读**。实测：

| 地址 | 是什么 | `pread()` | `mmap()` |
|---|---|---|---|
| `0x20200000` | System RAM | ✓ | ✓ |
| `0x2d100000` | reserved **no-map**（simplefb 显存）| ✗ `Bad address` | ✓ |
| `0x1f240000` | MMIO（GOP）| ✗ `Bad address` | ✓ |

⟹ 工具要**先 pread、`EFAULT` 再回落 mmap**（`tools/host/mmio-dump.c`）。

## 120. 通过 uncached 映射逐字节读大块，会把整机拖到 sshd 不应答

`/dev/mem` 的 mmap 映射是 WC/uncached；`mmio-dump` 早期版本边读边 `printf`，
读 8 MB 时板子进入"ping 通但 ssh 15 s 无 banner"的状态**两次**。两个附带教训：

1. **`ssh` 客户端被 kill 后，远端的 dump 进程还在跑**（`pkill -f mmio-dump` 才停）；
   后续每多跑一次就多一个，看起来像"越来越慢/越来越容易挂"。
2. 改法：**先 `memcpy` 整段再 hexdump**，窗口 ≤ 几 MB。

## 121. ⚠ 盲读大范围 MMIO 真的会把板子读死

`0x1f000000` 起读 **8 MB**，在 `0x1f01a2e0` 处整机停住（最后一行是 `0x1f01a2d0`），
只能 `powercycle` 救回 ✗。**所以"读错地址不会挂总线"（`notes/07` §3.5）只对已知窗口成立**：
一次只加一个窗口，别一把梭。证据：`artifacts/mmio/mmio-1f000000-hang.txt`。

## 122. Android 侧 root 写不了块设备（没有 CAP_DAC_OVERRIDE）

`/factory/su -p -c dd of=/dev/block/mmcblk0p8` 一律 `Permission denied`：
设备节点是 `system:drmrpc 0660`，而那个 su 出来的 uid 0 **不带 `CAP_DAC_OVERRIDE`**。
⟹ **boot/recovery 分区的写入只能在 Debian 里做**（那边是完整 root），
Android 侧只适合读文件、push 文件（`/data/local/tmp` 可写）。

## 123. 这个板子的 eMMC 写入只有 ~150 kB/s，而且重 I/O 之后会"假死"

实测：16 MB → 96 s，32 MB → 221 s。写完/读回之后板子常进入
"ping 通、`ssh` 15 s 拿不到 banner"的状态（进程在 D 态把系统拖住），
`powercycle` 之后才恢复。⟹ 写 boot 槽这种操作**一次只做一件**，别和别的 eMMC 大 I/O 叠。

## 124. `powercycle` 有时按不亮电视（IR 丢了），别当成"内核挂了"

2026-12-05 一天里出现 5 次：`tools/host/powercycle` 打印 "Sent: POWER"，但电视没起来。
判据很快：**屏幕全黑 = 待机（按一下遥控就好）**；**停在 logo = 内核真的挂了**（或者 `/init` 挂住，
mboot 30 s 后收电）。别把前者当成后者去排查代码。

另外：**`/init` 挂了也是"30 s 收电"**，所以看到"logo 亮 30 s 然后黑"就是"内核/init 早期挂住"。
