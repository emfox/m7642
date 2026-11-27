# ★ 新会话从这里开始（2026-11-27 15:5x 定稿）

> 这是**总入口**。动手前先读 [RULES.md](RULES.md)（87 行，唯一规则文件，§0 是血账摘要）。
> 本文 = 现在的状态 + 下一步的确切命令 + 今天踩的坑。文末是 2026-11-26 及更早的历史，只作考古。

## 〇、一句话现状

- **设备本身起不来 Android**：81 W、无 ping、两次断电（12 s / 30 s）未恢复。BCB 已清、`bootcmd` 指厂值
  boot 槽 ⟹ 走的是正常启动，**不是**我们的镜像。原因待查（最可能 `/data` 被今天约 10 次硬断电伤到）。
- **我们的镜像自 14:0x 起全部起不来**：`bl1`（最老基线）/`base1`/`chan1`/`hov2` 同一症状 ——
  无任何 dump、停在 77–82 W。**现在没有"能起来的台阶"**。
- **今天确认的根因链**：`rescue-fast.bin` 的脚本把 `recoverycmd` 覆盖成不含
  `mmc erase.p misc`（自愈）与 `run stagecmd`（staging）的版本 ⟹ ①所有镜像静默死在 logo
  ②挂一次就永久锁死（今天 4 次插盘）。**env 已按 `mboot-env.md` §4/§7 写回并验证**，
  自愈已生效：挂死只需一次断电。
- **静态审计纠正了两个假结论**：`hov1`/`hov2` 的入口字不是 `bl`（mboot 跳进全零页），
  所以"mboot 没进我们的镜像"**从未被证实**；新的 `ep2`/`hov3` 已修正并静态校验。
- **WiFi**：USB 栈上游化 ✅、`0e8d:7663` 枚举 ✅（6 次验证，中断驱动）；**bulk 一有真实流量整机硬挂 ❌**（未解）。
- **eMMC**：读 ✅（`mmcblk0` + 分区都能枚举）；**写路径从未实现 ❌**（`emmc.md`:418 CMD24/25）。
  Android 侧写入已证明介质正常 ⟹ 问题在我们内核。

## 一、先读这几份（按顺序）

1. **[RULES.md](RULES.md)** —— 87 行，唯一规则文件；`discipline.md` 已并入（只剩指针）。
2. **[BASELINES.md](BASELINES.md)** —— §〇·补（电视侧基线状态：分区指纹/BCB/env/分区表）、
   §五（回退阶梯）、§一·补四~六（今天的记账）、§〇·补 4（可复用检查 `tvstate.sh`）。
3. **[CHANNEL.md](CHANNEL.md)** —— 观测通道：哪条复位真能用、哪些页跨复位存活。
4. **[vendor-wdt-xiu.md](vendor-wdt-xiu.md)** —— WDT / XIU 寄存器图（从厂方模块反汇编）。
5. **[smp.md](smp.md) §八**（`maxcpus=2` 全封）、**[USB-WIFI-HANDOFF.md](USB-WIFI-HANDOFF.md) §8**（WiFi 收口）。
6. **[emmc.md](emmc.md)** —— eMMC 读写现状与 P4 写计划。

## 二、下一步（按顺序，命令都在这里）

### 2.1 先把盒子弄回来

```sh
cd ~/coding/m7642
tools/host/tvstate.sh            # 电视侧状态：分区指纹 / BCB / env / 在线
```
- Android 不在时：断电 10 s → 上电 → 3 s → 红外 `POWER`（`run-image.sh` 的 `recover()` 同款）；
- 仍不行：U 盘已在机上，**按住机身电源键**再插电 10–15 s（根目录 `V8-T652T03-LF1V147.bin`
  = `backups/fix/rescue-fast.bin`，md5 `7e8ef7a7…`）；
- 救完记得：`tools/host/clear-bcb.sh` + **`tools/host/set-env-rec.sh`**（救援包会重写 env）。

### 2.2 判"mboot 到底进没进我们的镜像"（一次上电，不需要 U 盘）

```sh
tools/host/preflight.sh                                    # 必须 PASS
FAST=1 WAIT_S=150 tools/host/run-image.sh ep2 --no-readback
tools/host/tvsh.sh 'insmod /data/local/tmp/probeRW.ko addr=0x23090000 len=0x40 op=r; rmmod probeRW; cat /data/local/tmp/probeRW.out'
```
`ep2` 的入口是 `bl 0x21680000` → 100 字节桩：写 `M764`/`BOOT` + x0 + x30 到 `0x23090000`
→ 脉冲 AEON 复位（温复位保留 DRAM）→ 自愈让下一次上电回 Android。

| 记录页内容 | 结论 |
|---|---|
| `34 36 37 4d` + `42 4f 4f 54` + 非零 x0 | **mboot 进了容器** ⟹ 故障在内核 `primary_entry` 之后 → 走 2.3 |
| 没有/旧内容，且盒子自己回 Android | 进了但记录被覆盖（`0x23090000` 在 mboot 的 dtb 装载区 `0x23000000..0x23100000` 内，需换页） |
| 盒子挂住（一次断电） | 换 `hov3`（走厂内核交接）判 staging；仍不行则问题在 mboot 加载侧 |

### 2.3 检查点阶梯（离线预编，每档一次上电）

`R2 primary_entry` → `R3 setup_arch` → `R4 start_kernel`，每档"记录 + 温复位"，第一次录不到的就是死区。
**要做的工装**：给 `probes/handoff/mk-multi.sh` 增加一个 `record+reset` 入口（目前只有 `save`/`restore`），
桩形态照 `probes/resetstub/entryprobe.S`，把档号写进记录头。

### 2.4 之后再谈 WiFi / eMMC

- **WiFi**：`bt1r`（1 条 URB）/`bt2r`（2 条连发），usbfs 直打 MT7663 bulk 端点（不依赖 mt76），
  挂死会自愈；场景 3/4/5/6（隔 1 s / 跨页 / 8 KiB / 3 条）的源在 `initramfs/bulk-test.c`。
- **eMMC**：按 `emmc.md` P4 —— CMD24/25 单块写空白扇区 + 读回比对；安全落点候选
  `dtb` 分区内偏移 ≥ 64 KiB（真 DTB 只 23 KB）。

## 三、今天踩的坑（别再踩）

| 坑 | 教训 |
|---|---|
| 救援包把 `recoverycmd` 覆盖 | 救援后**必须** `set-env-rec.sh`；`tvstate.sh` 会查 |
| 整盘 `/dev/block/mmcblk0` 写 | **静默无效**；env 走 `by-name/MPOOL` 的 `seek=736/752` |
| 我把 env 写到 `MPOOL+0x2E000` | 用 `ref/emmcboot/e64.bin` 证明那片本来是零（无害），**偏移必须按文档** |
| 改了你 U 盘上的包名 | 不擅自改用户 U 盘；要改先说明并给回退命令 |
| `hov1`/`hov2` 入口不是 `bl` | 容器审计（`check-image.sh`）先跑，别拿无效镜像下结论 |
| 屏幕颜色当判据 | 本机无视觉通道（面板不扫我们那块 buffer） |
| `sysrq` 软复位 | 禁止（三次把 `/data` 拖进"logo→3 秒→待机"） |
| 在 RULES 上加条目而不读 discipline | 已合并成一页并由 `preflight.sh` 每发打印 |

## 四、工件清单

| 工具 | 用途 |
|---|---|
| `tools/host/preflight.sh` | 总闸（构建机 + 电视侧 + 归档镜像 md5），FAIL 拒绝刷写 |
| `tools/host/tvstate.sh` | 电视侧：分区指纹 / BCB / env / 在线（`--full` 整槽，`--record` 打印待回填值） |
| `tools/host/run-image.sh` | 唯一上机循环（push→busybox dd→槽校验→reboot recovery→读回→清 BCB） |
| `tools/host/ladder-down.sh` | 基线阶梯 `bl1`→`up7`，先跑 preflight |
| `tools/host/check-image.sh` | **离线**镜像审计（头部/入口/stub/拷贝区） |
| `tools/host/mk-reset-container.py` | 把裸机桩打成 boot 容器（会自动 `bl` 到桩） |
| `tools/host/set-env-rec.sh` | 按文档写回自愈 `recoverycmd`（`MPOOL` seek 736/752） |
| `tools/host/mboot-env.sh` | 读 env（`--fix` 修 `recoverycmd`/`bootcmd`/`WDT_ENABLE`） |
| `tools/host/env-map-check.sh` | 复核 env 两份与 mboot 读的是同一块 |
| `tools/host/clear-bcb.sh` | 清 BCB（每发收尾已自动） |
| `tools/host/check-medium.sh` | 判"写有没有落到 eMMC"（写→drop_caches→读回） |
| `probes/resetstub/*.S` | 裸机桩：`minimal`（只复位）、`handover`（记录+交接）、`entryprobe`（记录+复位） |

镜像：`out/m7642-{bl1,up7,base1,base2,chan1,hov2,hov3,ep1,ep2,mt76wdt,rp6,...}.img`；
归档：`backups/fix/rescue-fast.bin`（救砖首选）、`rescue-envfix.bin`（救砖 + 写回正确 env）、
`partitions/boot-stock-backup.bin`（厂值 boot `6272b10d…`）、`ref/emmcboot/e64.bin`（eMMC 前 64 MB）。

## 五、设备恢复速查

1. `tools/host/tvstate.sh` 看状态；不在 Android → 断电 10 s / 上电 / 3 s / 红外 POWER；
2. 仍不就插 U 盘 + 按住机身电源键；救完 `clear-bcb.sh` + `set-env-rec.sh`；
3. 每次上机前 `preflight.sh`；每发结束确认 BCB 已清。

---

# 历史（2026-11-26 及更早，只作考古）

## 一、五项成绩

| # | 目标 | 状态 | 证据 |
|---|---|---|---|
| 1 | 零风险扫描 | ✅ **完成** | 11 个分区全 ext4；DTS 原无网络节点；厂 DTB 的 emac 节点/IRQ/寄存器窗口已提取 |
| 3 | reboot | ✅ **完成并验证** | `arch/arm64/kernel/m7642-restart.c`：整块 RIU 映射 + `mdelay(1)` + AEON_SW_RESET，实测自行复位回 Android，全程无插座/红外 |
| 4 | 网络 | ✅ **驱动完全工作** | MT7663U（USB `0e8d:7663`）。1-bit 通道两次测量均 TRUE：网卡存在 ✓、**有非零 MAC** ✓ ⟹ USB 枚举 + 固件加载 + 芯片初始化 + EEPROM 读取全部成功。只差 userspace 关联/IP |
| 2 | 长时运行 | ⬜ 未完成 | 见第三节 —— **障碍是可观测性，不是内核本身** |
| 5 | ext4 / 根文件系统 | ⬜ 未完成 | 见第四节 —— eMMC 写不落盘，根因未定 |

**五项完成三项。**

## 二、★ 最重要的更正：内核一直是正常的

用 1-bit 通道做的自证实验（`memtest`，见 `confirmed-facts.md` §36.16）：

```
/init: mmap("/dev/mem", 0x23081000) → 写 8 个已知值 → msync → 同启动内读回比对
       一致 → reboot()；不一致 → 挂住（panic=0 让 panic 挂住而非重启）
```

结果 **盒子自己回来了** ⟹ 判定 TRUE ⟹ 三条同时成立：

1. **`/init` 确实执行了** ✓
2. **`/dev/mem` 写 RAM 成功** ✓
3. 内核**没有**"卡在 initcall"、**没有**"15–20 秒必死"

⟹ **唯一的失败环节是"数据跨交接存活"** ✗ —— 厂内核（Android）启动时会把
`0x23081000` 这块普通 System RAM 分配并清零。
当年那条"写到 `0x23081000` 再交接读回"的通道能work，是因为**那时的 Android 恰好没碰那页**，
它从来不是可靠通道。

## 三、可观测性：三条路，只有一条可靠

| 方案 | 状态 |
|---|---|
| 普通 DRAM 页（`0x23081000`/`0x23082000`） | ❌ 被 Android 清零（复刻文档做法验证过，§36.17） |
| DRAM 空洞（`0x43000000`） | ❌ 背后没有内存，写不进去（§36.06） |
| **ramoops 注入**（让 Android 的 pstore 读我们） | 🚧 **接近成功**，见第五节 |
| **1-bit 通道** | ✅ **唯一已验证可靠、可立即使用** |

### 1-bit 通道（务必先读这段）

```
echo 0 > /proc/sys/kernel/panic   ← 关键：panic 后挂住而非重启
sleep N
条件真 → reboot()  → 盒子自己回来 ✓
条件假 → 挂住      → 盒子卡死 ✗
```

前提由 `kernel/panic.c:727` 的 `if (panic_timeout > 0)` 保证。
内核提前死亡也只会挂住，不会被误判为"真"。
**每次上机回答一个是非问题** —— 慢，但确定。

## 四、第 5 项：eMMC 写

### 已确认的两个根因层

1. **页缓存**：`pwrite()` 到块设备只进页缓存，不 `sync`/`fsync` 就等于没写
   （早期所有"写不落盘"的测试因此**什么都没发出去**）
2. **写缓存**：`mmc_init_card()` 会开 `EXT_CSD_CACHE_CTRL`，数据只进卡的易失缓存，
   唯一落盘路径 `FLUSH_CACHE` 由 R1b 忙等驱动、在这里会挂死
   ⟹ 修法 `CONFIG_M7642_DISABLE_CACHE`（在 `->init_card()` 里清 `cache_size`）

### 但排除了两层之后仍然不落盘

`emmcbit` 探针（`DISABLE_CACHE=y` + `pwrite` + `sync` + 同启动内 `pread` 比对）：
**判定 FALSE**，而且事后读 LBA 61000000 是**全零**。

⟹ 写数据通路本身还有问题（DMA / 描述符 / 块大小），需要读寄存器才能定位 ——
而这又回到"没有观测通道"的问题。**所以先解决观调通道，再回来查 eMMC。**

## 五、ramoops 注入：当前最有希望的一条路

### 关键事实（全部实测得到）

Android 的 ramoops 参数：

```
mem_address  = 0x41900000      mem_size     = 1 MiB
record_size  = 0x40000         console_size = 0x40000
pmsg_size    = 0x40000         ftrace_size  = 0
ecc          = 0               dump_oops    = 0
```

`pstore` **已经挂载**在 `/sys/fs/pstore`（现在为空）。

### 真实 zone 布局（由厂内核 `fs/pstore/ram.c` 推导，不是猜的）

```c
dump_mem_sz  = size - console_size - ftrace_size - pmsg_size;   /* = 0x80000 */
max_dump_cnt = dump_mem_sz / record_size;                        /* = 2 */
```

| 地址 | zone |
|---|---|
| `0x41900000` | record #0 |
| `0x41940000` | record #1 |
| **`0x41980000`** | **console** ← 应该写这里 |
| `0x419C0000` | pmsg |

**ramoops 只覆盖 `0x41900000..0x41A00000`，越界会落进"没有内存的空洞"并挂死**
（我试过写四个 zone，越界了，结果挂死）。

### 之前的失败原因

一直往 `0x41940000` 写"console 格式"记录 —— 那实际是 **record #1（dmesg 区）**，
**必须带 `====` 的 kmsg 头**，没带就被 `post_init` 判无效并 zap
（读回时 sig=`DBGC` 保留、size 归零，正是 `persistent_ram_zap` 的行为）。

### 下一步（两条，二选一）

**A. 直接写 `0x41980000`**（真正的 console zone），格式同 `psinj5.c`：
`sig=0x43474244 | start=n | size=n | 文本`，然后 `reboot()`，Android 一起来立刻看
`/sys/fs/pstore`。

**B. 让内核代劳**（更稳）：把 cmdline 改成
```
ramoops.mem_address=0x41980000 ramoops.mem_size=0x40000 ramoops.console_size=0x3fff4
```
让我们内核的 `persistent_ram` 代码自己记账，格式和边界一定合法。

## 六、方法学：三条硬纪律

### 1. 烧写必须四项校验

```
本地 md5 → 推送 md5 → dd 输出字节数 → 槽前 4K md5
```

任一步失败即**中止，不产生任何结论**。已固化到 `tools/host/run-tag.sh`。

- **`adb push` 会静默失败** ⟹ 必须用**唯一文件名**（固定的 `t.img` 会让旧文件掩盖失败）
- **`su -c '<命令>'` 内层必须单引号**，双引号静默失败（这条曾让几十轮实验全白做）
- **`dd` 要加 `conv=notrunc`**

### 2. Android 会把 recovery 分区还原

测试后槽里又出现原厂镜像 `8575bff3…`。
⟹ **每次测试必须"刷完立刻重启"**，不能刷完再等。

### 3. 先静态分析，别急着上机

今天两个最大的坑（eMMC 写缓存、`CONFIG_NETDEVICES`）都是子代理**只读代码**找到的，
而我做了几十次硬件实验才走到同一步。ramoops 的 zone 布局也是读代码一行推出来的。

## 七、仓库与工具

| 工具 | 用途 |
|---|---|
| `tools/host/run-tag.sh` | **四校验的上机循环，首选** |
| `tools/host/probe-cycle.sh` | 旧版循环（校验不如上面严） |
| `probes/handoff/mk-multi.sh` | 生成探针镜像 |
| `probes/configs/m7642-735-wifi.config` | 带 WiFi 的完整配置 |
| `~/coding/m7642-build/fw-mt7663/` | MT7663 固件（从设备取出，未入库） |
| `~/coding/m7642-build/kernel/mstar-4.9` | 厂内核源码（静态分析用） |

设备当前状态：**Android 正常；recovery 槽为 `base15`（`609d72b5…` 校验通过）**。

## 八、下次接手的第一步

1. 读本文件 + `discipline.md` 的 §0/§1/§2
2. 确认设备状态：`adb connect 192.168.10.60:5555` → `getprop sys.boot_completed`
3. 按第五节 **A 或 B** 做 ramoops 注入 —— 通了就有完整 dmesg 通道
4. 通道通了之后，第 2 项和 eMMC 写都会变得可查
