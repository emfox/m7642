# 交接：显示适配（2026-12-05，给新会话）

> 前置：先读 [`HANDOFF.md`](HANDOFF.md) §12（现状）与 [`RULES.md`](RULES.md) §13（上机/观测规矩）。

## 0. 一句话

**macb 冻结**（emac 可用，见 §7）。下一步只剩**显示**：现在这台电视**要么黑屏没反应、要么雪花屏**，
而显示这条线的既往结论是"内核零驱动、TCON/面板时序全由 mboot 做完，内核只接管一块已在扫描的显存"。

## 1. 底盘（已经可用的，别重做）

| 项 | 值 |
|---|---|
| 基线 | **`base003`**（`baseline/base003/`）：Debian 13.8，`/` **rw**，PID 1 = **sysvinit**，eth0 `LOWER_UP`，在线 **> 4 min 不自复位** ✓ |
| 上机 | `tools/host/ws.sh init base003 <ws>` → `build` → `image` → `verify`（≈5 min/轮） |
| 观测 | ssh 进 Debian（`root@192.168.10.61`，key `~/coding/m7642-build/keys/id_m7642`）+ dmesg 直接读 ✓<br>挂死则 `tools/host/powercycle` → Android → `tools/host/bb-read.sh` ✓ |
| Debian 侧 | 标准件 apt 装；我们自己的只有 `boot-sysvinit/{m7642-net,init.m7642}` ✓ |

## 2. 已确认的显示事实（来自 `notes/07-display-gop.md`、`notes/display.md`）

| 项 | 事实 |
|---|---|
| 链路 | SoC 内置 **TCON 直出面板**（`tcon_type_extend=ST6451D02-5`），SoC 只"喂像素" |
| 内核驱动 | **没有**：`grep -i tcon /proc/kallsyms` 零命中 ⟹ 路线是 `simple-framebuffer`/`simpledrm` |
| 显存 | 地址**不在内核**，由 cmdline 交付：`recovery_fbaddr=0x2D100000`，1920×1080×32 = 8 MB |
| 像素格式 | 每像素 32 位字，**有效色只在低 16 位（RGB565）**；GOP 自报 `a8r8g8b8` |
| GOP 快照 | 运行态全量（3 idx × 16 bank × 256 off，1241 个非零）+ 黄金态 `artifacts/gop-1f240000.txt` |
| **颜色判读** | **两次作废，别再用**（`notes/07` §5）：按 ARGB 写会整体反向；洋红=缺绿是诊断信号 |
| **recovery 无显示** | 现场确认过：原厂 recovery 真在跑（`last_log` 有 `Data wipe complete`）但**屏幕全黑** ⟹ recovery 路径 GOP/背光没初始化 |

⚠ `base003` 里 `CONFIG_FB_SIMPLE=y`、`CONFIG_DRM=y`，但 **`CONFIG_DRM_SIMPLEDRM` 没开** ⟹ 现在走的是 fbdev 那条。

## 3. 症状（用户描述）

* **要么完全没有反应**（屏幕保持原样/黑）
* **要么雪花屏**（有信号但内容不是我们写的）

⟹ 这是**两种不同故障**，别混成一个问题：前者更像"通路没开"，后者更像"通路在扫但我们给的格式/地址不对"。

## 4. 上网查到的机制（本轮新查，2026-12-05）

1. **MStar 的显示术语与启动痕迹**（真实 MStar 电视启动日志）：
   `MDrv_PNL_Init`、`g_ptr_XCExtendRiuBaseAddr = 1F600000`、`GOP Boot Logo`、
   `TCON_2in1_ADDR`、`MIU0_DQS`、`===== set bootargs =====`
   —— 见 [emmc.wang 的 M7332 启动日志](https://emmc.wang/archiver/tid-4072.html?fid-5.html) ✓
   ⟹ 术语对得上：**panel init 与 GOP 是两个模块**，Riu 扩展基址 `0x1F600000` 值得和我们的窗口对照。
2. **mboot 自己就是显示通路的第一手初始化者**（MStar OAD/OSD 文档里的流程）：
   `panel_init` → `hdmi_init` → `get_addr_from_mmap("E_DFB_FRAMEBUFFER")` →
   `MsDrvGFX_Init` → `MsDrvGOP_Init` → `MsDrvGOP_Show`
   —— 见 [OAD 升级详解（含 OSD/mboot 流程）](https://raw.githubusercontent.com/seminar/televison_back/b49c1ddc73bce8752d73e8de6637460485f6436e/tv_src/OAD/USB&OAD%E5%8D%87%E7%BA%A7%E8%AF%A6%E8%A7%A3.pdf) ✓
   ⟹ **显存地址由 mboot 自己的 memory map（`E_DFB_FRAMEBUFFER`）决定**，logo 也是它画；
   这正好解释"cmdline 里的 `recovery_fbaddr` 是**另一条路径**的地址" ⚠️
3. **引导文件与屏参绑定**：升级包文档明确写 mboot.bin「关联到电视机的显示屏分辨率等相关参数」，
   每块主板升级前必须升对应引导文件 —— 见 [eserviceinfo 升级说明](https://www.eserviceinfo.com/pdfview.php?fileid=100211) ✓
   ⟹ 支持"**recovery 与 boot 是两套显示接口/两套初始化**"这个假说。
4. **社区先例**：`linux-chenxing` 生态里有 MStar SoC 跑主线 + "hacking to make framebuffer work" 的树
   —— [maniekx86/linux_msd781x](https://github.com/maniekx86/linux_msd781x) ✓（MSD7816/7818，6.7-rc 分支）
5. MT9652 是电视 SoC 家族，机芯/配屏对照表可用于确认本机配屏与同族机型的差异
   —— [MT9652 机芯机型对照表](https://www.guromao.com/chipset-ref/MT9652/page/2/) ✓

**综合假说（待验）**：
* **recovery 路径**：mboot 不初始化 GOP/背光 ⟹ 屏幕黑；
* **boot 路径**：mboot 用 `E_DFB_FRAMEBUFFER` 初始化 GOP 并画 logo ⟹ 有扫描输出；
* 我们自己的镜像**走的是 recovery→BCB 这条路** ⟹ 天生没有显示；而"雪花"可能是在**半初始化**状态下
  接管了扫描缓冲（格式/stride/地址不对），或者时序还在但像素格式不是 RGB565。

## 5. 第一轮实验建议（每条都要能落到 dmesg/寄存器，不靠颜色）

1. **先量"内核这边到底有没有接管"**（现在有 ssh，不必看屏幕）：
   `dmesg | grep -iE "simplefb|simpledrm|fb0|gop"`、`ls /sys/class/graphics/`、
   `cat /proc/fb`、`cat /sys/class/graphics/fb0/virtual_size`
2. **抓三种状态的 GOP 全量**（同一个脚本、同一批寄存器）：
   * Android 正常启动（adb 在位，**这是"已知可用"的参照** ⭐ 最值钱）
   * 我们的镜像进 Debian（现在）
   * 出现雪花时
   然后与 `artifacts/gop-1f240000.txt` 的黄金态做 diff（`tools/host/gop-diff.sh`）
3. **确认 `recovery_fbaddr` 与 GOP 实际扫描地址是否一致**：GOP bank0/1 里的 base/stride/geometry
   与 `0x2D100000`、1920×1080 对齐；不一致就说明"我们写的那块内存不是它在扫的那块" ⟹ 雪花/黑屏都能解释
4. **对照 `0x1F600000`**（MStar 日志里的 `XCExtendRiuBaseAddr`）与我们的 RIU 窗口，确认没有遗漏的显示窗口
5. **判据（怎么算成功）**：不是颜色，而是
   `simplefb/simpledrm probe ok` + `/sys/class/graphics/fb0` 存在 +
   GOP 寄存器与 Android 参照一致 + 人眼一次确认面板亮 ✓

## 6. 别踩的坑

* **颜色判读通道已作废两次**（`notes/07` §5）—— 不要再用"屏幕上涂个颜色"当判据
* **recovery 槽里没有显示** —— 在那里做的任何屏幕实验都不可读（`notes/display.md` §十）
* **`module_init` 从不执行**（`notes/display.md` §二）—— 那个"读寄存器"的年代留下的坑，探针要用 `rmmod` 触发 `exit`
* **`/tmp` 会被清**、**adb 极不稳**（先 `kill-server && start-server && connect && sleep 2`，RULES §13.6）
* `notes/07` §5 里那条"显存只认低 16 位"是**结论**：写 ARGB 会让判读整体反向

## 7. macb 冻结说明（不要在这条线上继续花时间）

macb 的 RX 一开 `RE` 就整机停；厂方的**使能尾部已逐条照抄**仍死 ⟹ 差异在 probe 阶段
（`MDev_EMAC_init` 的 `HW_Reg_init`+`MemInit`）。完整状态见 `notes/06-ethernet.md` 开头的现状块
与 `notes/vendor-emac-regtrace.md`。**emac（厂方驱动）可用**，所以网络不受影响 ✓

## 8. 仓库现状（接手前核对一次）

* `m7642`：`master` 已推远端；`patches/base003/` = **8 个桶 243 条，每桶都能独立 `git am` 到 `988117cc1`** ✓
* `linux-git`：`5g-attempts` 单分支、**243 条**、工作区干净；原 200 条历史在 tag `presplit-2026-12-05` ✓
* `base003` 的 `kernel/patches/` 是**拆分前**导出的 198 条（按时序仍可复现 base003）✓
