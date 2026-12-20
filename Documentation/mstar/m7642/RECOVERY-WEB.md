# RECOVERY-WEB.md —— mboot 写坏后的救砖方案（网上资料汇总 + 对本机的落地）

> **结局（2026-12-20 19:50）**：已恢复。走了 §三 的 A/C 路线（¥105 Mstar USB Debug Tool +
> 官方 ISP Utility V5.1.2 的 eISP By SRAM 窗口），写回 mboot 与重建分区表；
> 最终在 tv shell 里写回**原版分区表**后，屏幕与 Android 均正常。
> 事故经过/损失/教训见 [INCIDENT-2026-12-11-emmc.md](INCIDENT-2026-12-11-emmc.md)，
> 物证见 `m7642-build/20261220-分区表mboot复原-存证/`。

> 起因：本人 2026-12-11 误写导致 **mboot（user 区 0x200000..0x3FFFFF）与 MStar 分区表（LBA0..63）** 被清零，
> 症状：**黑屏、无背光、U 盘升级无反应**（因为"按键进升级模式"的逻辑在 mboot 内部）。

## 一、网上方案的核心结论（多处独立来源一致）

| 来源 | 关键结论 |
|---|---|
| [如何读emmc里的引导程序 / EMMC芯片电视主板直写厂家引导程序](https://blog.csdn.net/weixin_39875832/article/details/110422359) | **MStar 引导存放位置 = boot1 区 + user 区 `0x200000` 处**；RT809H 有专用模式 **`EMMC_AUTO_ISP_BOOT_MST`**（MStar 单 eMMC 方案直写引导）；厂家引导由 `2_rom_emmc_boot.bin`（→BOOT1 区）与 `4_mboot.bin`（→user 区）两个文件组成 |
| [巧修看尚 C32KD110 主板卡LOGO（dzdu）](https://www.dzdu.com/forum.php?mod=viewthread&tid=699948) | "厂家 mboot 存放于 **boot1 区** 和 EMMC 的 **user 区 200000-3FFFFF 地址段**"；实操：在板上找到 **CMD/CLK/D0/GND** 点，ISP 彩线焊上、断开 CLK 通讯，插 RT809H 的 ISP 口，选 **`EMMC_AUTO_ISP`** 操作 |
| [RT809H EMMC 自定义地址读写（Boardor）](https://boardor.com/blog/advanced-usage-of-emmc-read-write-custom-address) | `EMMC_AUTO_ISP`（免拆飞线）支持**自定义地址写**，可在 User 区任意偏移写入 |
| [Hisense 维修手册 9150A641GSV](https://conocimiento.gruponewsan.com.ar/Base%20de%20Conocimiento/HISENSE/TV/9150A641GSV/Manual%20de%20tecnico%209150A641GSV.pdf) | "USB 升级失败、整机崩溃且串口无打印 ⟹ 维修人员**必须先把 Mboot 程序烧进 EMMC**，再插 U 盘升级" |
| [MStar 平台 SPI_NOR/eMMC 量产排查（myxincm）](https://www.myxincm.com/share/XnWesAad7EUYv0g5) | 黑屏无打印/变砖的常见根因之一即"**eMMC 侧 Mboot 没写到方案规定的地址段**"；ISP 工具（MStar ISP Utility 4.5.x~5.0.x）按方案版本选 |
| [Mstar9632 制作量产 emmc 母片](https://developer.aliyun.com/article/1489565) | mboot 与全盘镜像的量产复制流程（`mbootnize`），侧面印证 mboot 是独立、独立地址段的产物 |

**与本机原厂流程完全吻合**（`rastack/web/mboot/sboot/boot_emmc.txt`）：

```
mmc write.boot 1 0x20400000 0 0x12800      # rom_emmc_boot.bin → boot1 区（本机完好，未损坏）
mmc write      0x20500000 0x1000 0x200000  # mboot.bin → user 区 LBA 0x1000 = 字节 0x200000，长度 0x200000
```

⟹ **user 区 0x200000..0x3FFFFF 就是 mboot**，网上的"0x200000 地址段"与此逐字一致。

## 二、对本机：只需要写两段

| 写入位置（user 区字节偏移）| 内容 | 文件 | 大小 | md5 |
|---|---|---|---|---|
| **0x000000** | MStar 分区表 + LBA0 descriptor（LBA0..63）| `ptable64.img` | 32,768 | `959e63e1f431170de16c673c8aac3d35` |
| **0x200000** | **mboot（2 MiB）** | `mboot-2MiB.bin` | 2,097,152 | `b719da705e5809fd42f1127f5df047ec` |

若编程器只能整块写：用 `head8MiB.img`（8,388,608，md5 `8aad87454e28bd100f36282429133323`）一次写到偏移 0
（它包含上面两段，且把 p1 后 3 MiB 也用备份还原；LBA64..4095 厂商裸头区填零）。

**不要动** boot1 区（`rom_emmc_boot.bin` 完好），也不要动 0x400000 以后的任何内容（全部完好）。

## 三、可选的实施路线

| 路线 | 做法 | 备注 |
|---|---|---|
| **A. RT809H 免拆 ISP（推荐）** | 板上 eMMC 的 **CMD/CLK/D0/GND** 飞线 → RT809H ISP 口 → `EMMC_AUTO_ISP` → **User 区、自定义地址** 写 §二 两段 | 家电维修店普遍有 RT809H；dzdu 那篇就是同平台实操 |
| **B. 拆焊 eMMC 用编程器写** | 取下 BGA eMMC，转接座写入 §二 两段，装回 | 最彻底，风险在拆焊 |
| **C. MStar ISP Utility（厂方工具）** | 用 MStar 的 USB 调试板/烧录板 + `ISP_Tool`，按方案版���写 mboot | 需要厂方烧录板与对应版本工具，通常只有服务商有 |
| **D. TCL 售后** | 把本文件 + `ptable64.img` + `mboot-2MiB.bin` 交给售后 | 他们有 C 的工具 |

## 四、注意（来自资料的坑）

1. **加密/高安方案**：部分 MStar 板"普通编程器无法绕过厂家加密"。本机我们写的是**本机自己 dump 出来的原始 mboot**
   （2026-11-17，含 `MBoot_IN=MMC_FLASH`、`Mstar.Key.Bank` 字符串），不是自制镜像 ⟹ 签名/校验应能通过。
2. **U 盘升级文件名**：本机 TCL 侧 mboot 用 prefix+postfix 找包（前缀 `V8-`、后缀 `.bin`），只放 `MstarUpgrade.bin` 不会被读
   （见 `RESTORE-STICK.md`），恢复后仍适用。
3. **写前备份**：让维修方先把 user 区 0..0x7FFFFF 与 boot1 区完整 dump 一份留底，再写。

## 五、恢复后的验收

1. 上电应出现 TCL logo + 背光；
2. 进 Android（数据未受损，userdata 里还有我们的 `/boot/our.img` 与 p12 黑盒记录）；
3. `cat /proc/partitions` 应见 26 个分区；
4. 之后 `tools/host/boot-file.sh ts3` 回到调试镜像，继续 FCIE 驱动工作。

## 八、loader（EISP 辅助文件）的采购渠道（2026-12-11 检索）

ISP_Tool 写 eMMC 必须配**平台专用的 4 个 EISP 文件**（两组 loader + 两组数据），
loader 与 SoC/机芯绑定，换机芯必须换 loader。公开渠道：

| 渠道 | 商品/内容 | 备注 |
|---|---|---|
| [zndswx 海信 MSD668(MT9632) 引导数据 4 个文件 + ISP_Tool_V4.96 + 配置](https://www.zndswx.com/post/30982.html) | 正是"4 个 EISP 文件 + 工具"的完整形态 | 售价 19.8 维修币；机型是 MT9632 |
| [ifix：康佳各平台引导烧录工具手册](http://www.ifix.net.cn/forum.php?mod=viewthread&tid=113050) | 明示"**MT9652 常用工具+引导+解绑+文档** 已上传" | 同 SoC，需论坛账号/积分 |
| [ifix：雷鸟 65R645C（M9652CH）eMMC 备份数据](http://www.ifix.net.cn/forum.php?mod=viewthread&tid=118091) | 整片 eMMC 备份（V8-T652T03-LF1V186）| 同软件家族；注意 RPMB |
| [emmc.wang 求购引导数据](https://emmc.wang/forum.php?authorid=2&mod=viewthread&page=1&tid=595) / [按 BOM 售卖的示例](https://emmc.wang/thread-281-1-1.html) | 按 BOM/板号/主控报价，可选"809H 备份"或"官方线刷引导" | 例：30 金钱起 |
| [forosdeelectronica 帖](https://forosdeelectronica.com/threads/mstar-isp-utility-como-alternativa-a-rt809f-h.185001/page-3) | 西班牙维修圈：必须用"**该板对应的 4 个 EISP 文件**"，随整机服务固件发放 | 印证 loader 是板级专用 |

**我们的短板**：`muninn_EISP_*`（2017 年 scaler 时代命名）与 MT96xx 的"编号辅助文件"是两代东西；
`rastack/`、`tools/` 全树无 loader，也无 ISP 工具包。

**结论（保持）**：自己凑 loader + JIG + ISP 触发 + 解绑，未知项太多；
**有 RT809H 的维修店用我们自带的数据写两段**仍是最确定、最便宜的路径。

## 九、已到手：康佳 MT9652 工具包（2026-12-11）

来源：ifix 购买的 `MT9652 常用工具+引导+解绑+文档.rar`（1.32 GB），解出到
`m7642-build/mt9652-isp/`。**loader 缺口已填**：

| 文件 | 大小 | 用途 |
|---|---|---|
| `ISP_Tool.exe` | 2,308,096 | 烧录工具（Windows，需 I²C 串口板）|
| **`9652_EISP_boot.bin`** | 5,148 | **loader 1（boot 区）** |
| **`9652_EISP_mboot.bin`** | 8,220 | **loader 2（user 区）** |
| `rom_emmc_boot.bin`（康佳）| 223,088 | 数据：boot 区（**我们的 boot 区完好，不用写**）|
| `mboot.bin`（康佳）| 3,310,592 | 数据：user 区 → **换成我们的** |
| `解绑软件/*.bin` + `说明.txt` | — | 换 CPU/EMMC 后的绑定解除 |

**同芯片验证**：康佳 `mboot.bin` 里的字符串是
`MBOT-1106.0.10.1426731`、`Board=MT167B_10AT_MT5888_M7642`、`MBoot_IN=MMC_FLASH`，
与我们的 dump 同格式；两者 chunk 头都是 `RomStart=0x2400, RamStart=0x27400000`：

| | 文件大小 | payload |
|---|---|---|
| 康佳 mboot | 3,310,592（3.16 MB）| 3,300,624（3.15 MB）|
| **我们的 p1 dump** | 5,242,880（5.00 MB，整分区）| 2,949,184（2.81 MB）|

⟹ **数据槽（user 区）直接放我们的 `mboot-part-full.bin`（整 MBOOT 分区 5 MiB）**。

### 官方文档要点（`MT9652 常用工具及文档.docx`）

1. **串口板必须先烧固件**：`MProg.exe` → `Usb_tool_KONKA.ept` → erase → 写入
   （**`.ept` 不在包里**，通常随"支持 I²C 的串口板"一起卖）；
2. 烧 mboot：串口板连接主板与 PC → 打开 `ISP_Tool.exe` → 确认 Config 两个参数 →
   点 **Connect**（成功有提示）→ **加密板（2019-12-23 之后 MediaTek）**需先让
   "**DBBus access node is enabled successfully**" → 点 **emmc** → **more** →
   按 **1/2/3/4 顺序** 选 4 个 bin → 关闭 → **Run**；
3. **空板或 mboot 进不去时**：可**省略** 之前串口里 `du` 那一步 —— 正是我们的情况；
4. 文档原话：**"对于硬件未损坏的主板，即使 mboot 无法进入，也可以通过刷写 mboot，再刷写
   MstarUpgrade.bin 来修复"** ⟹ 我们的场景在官方支持范围内；
5. 刷完 mboot 后通常还要用 `MstarUpgrade.bin` 做一次 U 盘升级才开机（我们已有 V8 包）。

### 仍然缺的

| 项 | 状态 |
|---|---|
| **支持 I²C 的串口板（带 Konka 固件）** | ❌ 包里只有驱动流程，没有 `.ept` 与板子 |
| 板上**调试口（4 pin）物理接入** | ❌ 需开壳（无需焊接，可用探针/夹子）|
| 加密板的 DBBus 步骤是否受阻 | ❓ 未知，试了才知道 |
| 分区表（LBA0..63）| 我们仍是零；若 EISP 的 user loader 在写 mboot 时**一并重建分区表**则自动解决，否则需另想办法 |

## 十、康佳包里还有哪些有用资源（2026-12-11 盘查）

| 资源 | 大小 | 有用性 |
|---|---|---|
| `ISP_Tool.exe` | 2.3 MB | ✅ 含 `@Tvemmcloaderservice`（TV eMMC loader 模式）|
| `9652_EISP_boot.bin` / `9652_EISP_mboot.bin` | 5,148 / 8,220 | ✅ **就是缺的那两个 loader** |
| `mboot.bin`（康佳）| 3,310,592 | ⚠ 同 SoC（`MT5888_M7642`）、同格式，但**不同板/屏参**，不能用于我们 |
| `rom_emmc_boot.bin`（康佳）| 223,088 = `0x36770` | ⚠ 我们 boot 区完好，不需要 |
| `解绑软件/*.bin` | 8.79 / 8.78 MB | ⚠ 康佳的绑定解除包；**方法**可借鉴（TCL 需自己的）|
| `MT9652 常用工具及文档.docx` | 584 KB | ✅ 完整流程 + 加密板 DBBus 步骤 + 空板注意事项 |
| **`MstarUpgrade.bin`（2.9 GB 整机包）** | 2,925,551,648 | ✅ **它的头部脚本是金矿**（见下）|

### 整机包脚本暴露的厂方刷写配方

```
mmc slc 0 1
mmc rmgpt                                   ← 删除分区表
createMbootBak                              ← 建立 MBOOT/MBOOTBAK(=MPOOL) 相关项
mmc create tvcertificate 0x00800000
mmc create eeprom_a 0x00100000
...（共 26 项，name + size）
# File Partition: mboot
mmc write.boot 1 0x55000000 0 0x36770       ← 写 boot 区（rom_emmc_boot，0x36770 = 223,088）
mmc write.p 0x55000000 MBOOT 0x355A00       ← 写 MBOOT 分区（0x355A00 = 3,496,448）
# File Partition: mbootbak
mmc write.p 0x55000000 MBOOTBAK 0x355A00
setenv bootcmd mmc read.p 0x23000000 dtb ...\; mmc read.p 0x25000000 boot ...\; bootm ...
```

**关键结论**：MStar 的分区表是 mboot 用 `mmc create` 现建出来的，不是出厂固化的。
⟹ 只要 **mboot 能跑**，我们就可以用**自写的升级脚本**把分区表按 TCL 的真实布局重建
（名字/大小来自 `PARTITIONS-BACKUP.txt` + `notes/confirmed-facts.md` 的 26 项）。

这也解释了"空板只烧 mboot 也能救"：整机升级脚本第一步就是 `mmc rmgpt` + `createMbootBak` + `mmc create`。

