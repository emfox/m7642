# mstar-mci / eMMC 移植补丁系列（从 kernel `linux-git` 导出）

导出命令（可重复）：

```sh
cd ~/coding/m7642-build/kernel/linux-git
git format-patch -o ~/coding/m7642/Documentation/mstar/m7642/patches m7642..5g-attempts -- drivers/mmc/
```

`0001`..`0040` 覆盖：Linux 7.3.5 基线、`mstar-mci` 的 FCIE eMMC 宿主驱动移植、bring-up 修补、
`__mmc_switch`/`mmc_set_timing` 的 eMMC 支持、DMA mask 32-bit + CMD6、`init_card` 的 CMD6/HS/cache/BKOPS、
`BUS_POLL`/`BUSY_LEVEL` 开关、`max_segs=1`（非 ADMA 路径一次只搬 `sg[0]`，否则 32 MiB 写会越过边界）、
以及 2026-12-04 的两条：reset 的 `while(1)` 加真实出口、请求路径换回厂方的 `ClearEvents()`（会 W1C `SD_STATUS`）。

## 当前状态（2026-12-04，务必先读）

**这个系列还不是一个"能跑"的移植** ✗。在 TCL 65S535D Pro（m7642）上：

| 步骤 | 结果 |
|---|---|
| 驱动 probe / `mmcblk0` + `p1..p26` 注册 | ✅ 正常（分区表解析器在 `block/partitions/mstar.c`）|
| 原始块读（`pread` 1024@1024）| ✅ **第一次成功**（返回数据）|
| **紧接着的第二次块读** | ❌ **挂死**（无 panic、`hung_task` 也不报，CPU 在转圈）|
| `mount(p26, ext4)` | ⚠️ **间歇**：有时 ~15 秒成功、有时不返回；**一次失败会毒化下一次** |
| 挂载后任何写（原始块 / 文件）| ❌ 失败 |

参考基线（只以二进制存在，见 `../baseline-artifacts/`）在同一块板子上 **读、挂载、`switch_root` 全部正常**，
其根文件系统表现为 `ext4 (ro,relatime,norecovery)` ⟹ READ-ONLY + `noload`，从不写。

## 已知的、还没修的具体差异

1. **`ClearEvents_Reg0()` vs `ClearEvents()`** —— 已在本系列最后一条修回厂方行为（W1C `SD_STATUS[5:0]`），
   **但实测没有解决挂死** ✗（第一次读成功、第二次仍挂）。
2. **三个编译开关**与厂方不同（`ENABLE_FCIE_ADMA` / `ENABLE_eMMC_INTERRUPT_MODE` / `ENABLE_EMMC_ASYNC_IO`
   厂方全为 1、这里全为 0）⟹ 读写走的是厂方**从未编译过**的 `#else` 分支。
   实测：ADMA=1 会在第一次 32 MiB 写时打死机器；中断=1 **编译不过**（缺 `E_IRQ_NFIE = E_IRQL_START + 5`，
   厂方硬编码 MStar legacy 中断层；正确做法应改用 DT 的 IRQ + `platform_get_irq()`）。
3. **四行 `while(1)`**：`eMMC_hal_v5.c` 的 `ClearEvents`/`ClearEvents_Reg0`/`Reset` 两段，
   `probes/pending/m7642-fcie-stuck-bound.patch` 里有带寄存器打印 + `panic()` 的版本。
4. **读路径缺厂方的 `if (dmalen >= 0x200)` 保护** ⟹ `dmalen<512` 时 `JOB_BL_CNT=0`（"零块完成、不报错"）。

全部背景见 `../emmc.md`、`../static/L-ext4-path.md`、`../static/O-instrument.md`、`../confirmed-facts.md`。
