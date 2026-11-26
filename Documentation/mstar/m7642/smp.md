# CPU 多核启动：不是标准 spin-table

2026-11-17。影响：主线能不能把 4 个 A73 都拉起来，还是只有 1 个核在跑。

## 一、DT 事实

```
cpus {
	cpu@0 { compatible = "arm,cortex-a73","arm,armv8";
	        enable-method = "mstar-spin-table";
	        cpu-release-addr = <0x0 0x100510>; };
	... cpu@1/@2/@3 同
};
```

- **没有 PSCI 节点**（`grep psci` 全树 0 命中）；
- `enable-method` 是私有字符串 `mstar-spin-table`，不是 `spin-table`；
- release 地址 `0x100510` 落在 SRAM（内部 0x100000 区）。

## 二、源码：声明在，定义缺

`arch/arm64/kernel/cpu_ops.c` 里把 `mstar_smp_spin_table` 挂进了 `dt_supported_cpu_ops[]`：

```c
extern const struct cpu_operations mstar_smp_spin_table;
```

但**全树找不到它的定义** —— 和 `arch/arm64/arm-boards/plat-mstar` 一起缺失
（这也是当初把厂商驱动往主线搬时编译挂掉的同一个坑）。
`arch/arm64/kernel/smp_spin_table.c` 本身是**原版未改**的。

⟹ 想看协议只能反汇编。

## 三、活体内核反汇编（`artifacts/disasm/spin_*.asm`）

符号齐全：`mstar_smp_spin_table_{init,prepare,boot,postboot,disable,die,kill}_cpu`。

**`prepare_cpu`（0xffffff8008087168）开头就是关键：**

```
x1 = 0xffffff80093586a0                 ; cpu release 数组
x0 = [x1 + cpu*8]                       ; = DT 里的 cpu-release-addr
x2 = [0xffffff8009358048]               ; = mstar_pm_base（同一个 offset 72 的全局）
x0 = x0*2 + x2                          ; ← 注意：×2 再加 pm_base
x20 = x0+4 ; x19 = x0+8                 ; 后面还要写 +4 / +8 两个字
str w5, [x0]                            ; 16 位有效值写入
```

⟹ release 寄存器不在 `0x100510`，而在 **`mstar_pm_base + 2*0x100510` = `pm+0x200A20`**
（16 位编址的老规矩，和 USB 块一个套路），并且是 **3 个字**的邮箱，不是单个 64 位槽。

**`boot_cpu`（0xffffff8008cb2c60）：**

```
x2 = cpu_release_addr[cpu]
str x2, [全局 0xffffff8009354800]        ; 存一份
bl  <某个函数>
sev                                      ; 唤醒
循环：读全局与 [[0xffffff80091caa80]+0xfa] 比较；再读 release 值，== -1 则成功
返回 0 或 -0x26（-ENOSYS 量级）
```

⟹ 有 **ack 握手**（从核把 -1 写回）和超时判断，不是 fire-and-forget。

## 四、结论

1. 主线 `cpu_ops` 里的 `spin-table` **不能直接用**：它会 `ioremap(cpu-release-addr)` 并按
   64 位小端写入口地址，而这里要写的是 PM 窗口里的 3 字邮箱 + ack。
2. 需要自己写一份 ops（估 **50–100 行**）：`init_cpu` 读 DT、`prepare_cpu` 算
   `pm + 2*addr` 并填邮箱、`boot_cpu` 发 `sev` 后等 ack。协议主干第三节已经写清楚。
3. **不是结构性障碍**：3 个字各是什么（入口/栈/魔数？）还需再读 `init_cpu` 和
   `postboot_cpu` 才能定，但都在可反推范围内。

## 五、对 P0 的影响：没有

**单核能跑完 P0。** 面板显示（simplefb/GOP）和 MT7663（USB）都不需要第二个核，
WiFi 的吞吐掉一半也能用。所以：

- P0/P1 阶段：`enable-method` 直接删掉，只留 CPU0；
- P2 之后再补 SMP glue（那时已经有串口/日志了，调试成本低得多）。

⟹ 这条从"中风险、1–2 周"下调成"**P0 不阻塞，P2 后补 1–2 周**"。

## 六、主线先例：`arch/arm/mach-mstar/mstarv7.c`

同类 IP 在 ARMv7 的 MStar/SigmaStar SoC 上**主线已经支持**（`mstar,smpctrl` 绑定，
`Documentation/devicetree/bindings/arm/mstar/mstar,smpctrl.yaml`），做法是三个 16 位写：

```c
#define MSTARV7_CPU1_BOOT_ADDR_HIGH	0x4c
#define MSTARV7_CPU1_BOOT_ADDR_LOW	0x50
#define MSTARV7_CPU1_UNLOCK		0x58
#define MSTARV7_CPU1_UNLOCK_MAGIC	0xbabe
...
writew(bootaddr & 0xffff,        smpctrl + 0x50);	/* LOW  */
writew((bootaddr >> 16) & 0xffff, smpctrl + 0x4c);	/* HIGH */
writew(MSTARV7_CPU1_UNLOCK_MAGIC, smpctrl + 0x58);	/* 解锁 */
arch_send_wakeup_ipi_mask(cpumask_of(cpu));
```

对照 m7642 的 `prepare_cpu`：**同样是三个 16 位写**（`+0 / +4 / +8`，值都 `& 0xffff`），
位置同构、只是寄存器排布不同（msc313 是 `0x4c/0x50/0x58`，m7642 是连续的三个）。
⟹ 高度可能同一个 IP 家族，邮箱三字大概率是 **{addr_low, addr_high, unlock_magic}**，
魔数在 msc313 上是 `0xbabe`。

已 dump 的 1 KB 窗口里没出现 `0xbabe`（`prepare_cpu` 只有前 0xd0 字节是有效代码），
把 `len` 加到 4096 再 dump 一次就能确认。

## 七、待办

- [ ] 扩大 dump 到 4 KB，确认 `0xbabe` 是否出现在 `prepare_cpu` / `boot_cpu` 里
- [ ] 若确认，直接照 `mstarv7.c` 改写 arm64 版 ops（工作量从"反推"降到"抄"）
- [ ] 从 mboot 侧确认从核在 `pm+0x200A20` 上到底怎么轮询（mboot 二进制在 `tv/fw/mboot/`）

## 八、2026-11-27 实测：两条已知协议都唤不醒副核（★ 结论更新）

动作：`maxcpus=2`，两种实现各跑一发（真机，`FAST=1` 整套烧写校验）。

| 镜像 | 做法 | 结果 |
|---|---|---|
| `smp2` | `mstar-spin-table`（本仓 `arch/arm64/kernel/smp_mstar_spin_table.c`，照 §三/§六 的协议：`riu + (release<<1)` 三个 32 位写 = {pen 低 16 位, pen>>16, `0xbabe`}，`sev`，等 ack） | 邮箱写入成功、**从核不回 ack**；`CPU1: failed to boot: -38`，`SMP: Total of 1 processors activated` |
| `smp4` | 同上，但把 pen 地址换成一段**无栈、只用常量**的汇编桩，桩一旦运行就把 `"M764"`/mpidr/EL/自增计数写到 `0x23090000` | 主核在 1 s 超时后读该页：**计数不变** ⟹ 从核**从未跑到我们给的地址** |
| `smp5` | 改回主线 `spin-table`（直接往 PA `0x100510` 写 64 位 pen 地址） | `CPU1: failed to come online`、`failed in unknown state : 0x0` |

补充观测（用 `probeRW` 读厂方内核运行时的寄存器）：

| 观测 | 结果 | 含义 |
|---|---|---|
| `0x1F200A20`（= `riu + 2*0x100510`）在 Android 起来后 | `0x2454 0x7800 0xf4d0 0xf228` | `0x2454` 正是 4.9 树里的 `CONFIG_DVFS_DYNAMIC_POWER_ADJUST_INIT`（DVFS CPU 供电设置），**不是 pen 地址** |
| Android 上热插拔 CPU1、CPU2（`0,2-3`→`0-3` 都成功）后同一处 | **完全没变** | 厂内核起核/热插拔**不写这个邮箱** |
| SRAM `0x100510` 附近 | 全是 `0xdeadbeef` | 厂内核也不用"SRAM 自旋表"这条路 |

**结论**：
1. `smp.md` §三 对厂方反汇编的解读**不足以解释 m7642 的起核**；m7322 的
   `platsmp.c` 公式在这颗 SoC 上写的是 DVFS 寄存器。
2. 厂内核确实能起 4 核（`/sys/devices/system/cpu/online = 0-3`）且能热插拔，
   ⟹ **存在第三种机制**（ATF/OP-TEE 的 SMC？`mbx` 邮箱块？），尚未查明。
3. **"用第二颗核当观察者"这条路暂时封了**，除非把第三种机制挖出来。
   相关代码仍留在树里（commit `21138ff79`），DT 保持主线 `spin-table`，
   这样 `maxcpus=2` 的行为与 `up7` 基线一致。

下一步（如果要继续）：反汇编厂方 `smp_boot_secondary`/`secondary_start_kernel`
调用链（kallsyms 已有符号，`probeRW` 能 dump 内核代码，见 `tools/host/dumppa.sh`），
或直接查 ATF 的 `PSCI_CPU_ON` 是否可用（SMC 试一发即可判）。
