# M — 第三颗核为什么起不来：厂方走的是 PSCI，不是 spin-table 邮箱

2026-11-28。**改写** [smp.md](../smp.md) §三/§八 的结论。

> 一句话：**我们一直在一条这台机器的固件没有启用的协议上做实验。**
> 厂方 `mstar-spin-table` 的邮箱代码是真的、逐字对得上，但它在 **`tee_mode=optee`** 的机器上
> 被内核自己在运行时**覆盖成 PSCI（`smc` → ATF）**。而本机的厂值 cmdline 里就有 `tee_mode=optee`。

---

## 1. 厂方 4.9 的真实路径（源码 + 反汇编双重证据）

### 1.1 `cpu_ops.c` 会无视 DT

`~/coding/m7642-build/kernel/mstar-4.9/arch/arm64/kernel/cpu_ops.c:128-185`：

```c
int __init cpu_read_ops(int cpu)
{
	const char *enable_method = cpu_read_enable_method(cpu);   /* 先读 DT */
#ifdef CONFIG_MP_PLATFORM_ARM_64bit_PORTING
	if (TEEINFO_TYPTE == SECURITY_TEEINFO_OSTYPE_OPTEE) {
		...
		input_param.a0 = 0xb200585b;              /* TEE fast call */
		isPSCI = tee_fast_call_cmd(&input_param);
		if (PSCI_RET_SUCCESS == isPSCI) {
			_ms_psci_ops_set();               /* 设 conduit = SMC */
			cpu_ops[cpu] = cpu_get_ops("psci");   /* ← DT 的 enable-method 被无视 */
		}
	}
#endif
	if (!enable_method) return -ENODEV;
	cpu_ops[cpu] = cpu_get_ops(enable_method);        /* 只有非 OPTEE 才轮到邮箱 */
}
```

`_ms_psci_ops_set()`（`drivers/firmware/psci.c:873-892`）把 `invoke_psci_fn = __invoke_psci_fn_smc`，
并填 **标准 PSCI 0.2 ID**：`CPU_SUSPEND=0x84000001`、`CPU_OFF=0x84000002`、`CPU_ON=0x84000003`。
（它开头还 `printk("[CPU_PSCI] %s %d")`，这就是 rescue bin 里能查到该符号的原因。）

`TEEINFO_TYPTE` 来自 `early_param("tee_mode", ...)`（`drivers/mstar2/drv/cpu/arm64/generic/memory.c:413-434,718`）。
**本机厂值 cmdline 里有 `tee_mode=optee`**（`../factory49-entry.md:195-215`，实测采集）。

### 1.2 邮箱代码确实存在（所以我们复刻得没错，但用错了地方）

`.../hal/m7322/cpu/arm64/platsmp.c:177-208`：`secondary_lo = pm_base + (release_addr << 1)`，
三个 32 位写 `{pa_pen & 0xffff, pa_pen >> 16, 0xbabe}`，然后 `sev()`。
`0x100510` 不是 SRAM 地址，而是 **RIU 的 16 位字 0x510**（`RIU = pm_base + 0x200000`，
`arch/arm64/include/asm/mstar_strmisc.h:6`）⟹ PA **`0x1F200A20`**，与我们算的一致。

反汇编核对（`ref/m7642-dt/prebuilt_kernel`，`mstar-spin-table` 的 ops 结构在 VA `0xffffff800917e188`）：

```
prepare_cpu @ 0xffffff8008087168:
  ldr  x0, [x1, w19, uxtw #3]   ; cpu_release_addr[cpu]
  cbz  x0, <error>
  add  x0, x0, x0               ; addr << 1
  ldr  x2, [x2, #72]            ; mstar_pm_base
  add  x0, x0, x2               ; pm_base + (addr<<1)
  ... and w5, w5, #0xffff ; str w5, [x0]
```

### 1.3 两处必须更正的旧结论

| 旧结论 | 事实 |
|---|---|
| `smp.md` §三"有 ack 握手，从核把 -1 写回" | **没有固件 ack**。`boot_cpu` 等的是 `secondary_holding_pen_release == INVALID_HWID`，这个值只由**内核自己的** `cpu_postboot`（`platsmp.c:134`）写回；`head.S:742-754` 的 pen 循环**只读不写**。所以 `-38` 只是"1 s 内没等到内核自己复位那个变量" |
| `smp.md` §八"热插拔前后邮箱不变 ⟹ 厂商不用邮箱" | `prepare_cpu` 只在 `smp_prepare_cpus()` 里对每个 possible CPU 调**一次**（`arch/arm64/kernel/smp.c:746-750`），热插拔只走 `cpu_boot` ⟹ "热插拔不变"是**必然**，不构成证据 |
| `confirmed-facts.md:42/281`"厂商 dts 用 PSCI" | **厂值 DTB 里没有任何 `psci` 节点**（`diag/live.dtb` 反编译：`psci` 命中 0，`mstar-spin-table` 命中 4）。正确表述是"DT 写 spin-table，内核运行时覆盖成 PSCI" |

### 1.4 一条旁证：邮箱在厂商运行时看起来根本没被 arm 过

跑着的 Android 上 `0x1F200A20` = `0x2454 0x7800 0xf4d0 0xf228`。
若走过 spin 路径，这里必须是 `{pa_pen & 0xffff, pa_pen >> 16, 0x0000BABE}` ——
**没有任何一个字是 `0xbabe`，前两字也拼不出 `.init.text` 的物理地址**（pen 在 `0xffffff8008cb3150`，
`__pa` 后低半是 `0x3150`，实测是 `0x2454`）。

---

## 2. ATF 在不在：**在**，不必再花一发去验证

| 证据 | 出处 |
|---|---|
| 分区表有 `armfw`（64 KB）与 `optee`（6 MB） | 实测 `/proc/partitions` |
| mboot 二进制里有 `smc - jump to arm_trusted_firmware`、`MultiOptee image detected.`、`armfw_real_va_addr`、`optee_real_va_addr` | `ref/emmcboot/e64.bin` 的 MBOOT 区 |
| mboot 板级信息块 `Security=OPTEE` | `../mboot-bootmode.md:13` |
| mboot 最后用 `smc #0`（r0=0x8400000f）交接 | `G-mboot-bootm.md:255` |
| 升级脚本用 `multi2optee ... armfw $(filesize)` 打包 | `tools/tv/fw/rescue.txt:38-41` |

**⟹ EL3 上有 BL31，mboot 是它的 BL33。** PSCI **实现**在不在，静态无法确证
（`armfw`/`optee` 是加密 MULTIBIN，本地没有可反汇编的镜像），但 SMC 一定**能返回**。

---

## 3. 该怎么做（按代价排序，都不需要碰硬件以外的东西）

### 3.1 ★ 第一步：只加 `psci` 节点，**不改** `enable-method`（零风险）

```dts
/ {
	psci {
		compatible = "arm,psci-1.0";
		method = "smc";
	};
};
```

`psci_dt_init()` 在 `setup_arch()` 里**无条件**执行（`arch/arm64/kernel/setup.c:363`），
与 `enable-method` 无关；失败只是 `-ENODEV`。**一次正常启动就能从 dmesg 读出固件到底有没有 PSCI。**

| dmesg | 判读 |
|---|---|
| `psci: probing for conduit method from DT.` + `PSCIv1.x detected in firmware.` + `Using standard PSCI v0.2 function IDs` | 有 PSCI ⟹ 走 3.2 |
| `Conflicting PSCI version detected.` / 版本 0.0 | 没有 ⟹ 走 3.3 |
| `psci: Trusted OS resident on physical CPU 0xN` | 记下来，那个核可能起不来（TEE 常驻） |

### 3.2 第二步：`enable-method = "psci"`（4 个核节点）

`cpu_psci_cpu_prepare()` 有判空保护（`arch/arm64/kernel/psci.c:29-37`），**即使 PSCI 没起来也只是保持单核**，
不会 NULL 解引用。期望：`CPU1: Booted secondary processor ...` ×3、`SMP: Total of 4 processors activated`。

### 3.3 若 PSCI 不在：才回到邮箱，但补三件确实没做过的事

1. 只读 dump `0x1F200A00..0x1F200A60`（96 B）与 Android 上的同名区域对比 —— **最便宜、信息量最大**；
2. 把 `sev` 换成/加上 **GIC wakeup IPI**（ARMv7 同族主线用的是 `arch_send_wakeup_ipi_mask()`，
   `arch/arm/mach-mstar/mstarv7.c:101`；若 park 循环是被中断打断才查邮箱，`sev` 永远无效）；
3. 改用 **16 位写**（这个 IP 原生 16 位字寻址）。

### 3.4 若全失败

那机制就在固件里且内核侧不可达（`armfw`/`optee` 是加密 MULTIBIN，mboot 只在启动时跑一次）。
此时唯一出路是让 mboot 在交接前放核（我们改不了 mboot，改坏了没有纯软件救砖路径），
或者接受单核——`smp.md` §五已经论证 P0/P1 不需要多核。

---

## 4. 证据分级

| 结论 | 档位 |
|---|---|
| 厂方 `cpu_read_ops` 在 OPTEE 下覆盖成 PSCI | **实测**（源码 + `_ms_psci_ops_set` 的符号/常量） |
| 本机 cmdline 有 `tee_mode=optee` | **实测**（厂 cmdline 采集） |
| ATF 存在 | **实测**（分区表 + mboot 二进制里的字符串与 `smc` 交接） |
| 邮箱地址 `0x1F200A20`、三字、`0xbabe` | **实测**（源码 + 反汇编 + 厂方寄存器读数） |
| 本机固件**实现**了 PSCI | **推测（高）**——取决于 ATF 的构建配置，本地无镜像可查 |
| 邮箱在厂商运行时没被 arm 过 | **有对照的推论**（Android 上的读数里没有 `0xbabe`） |

---

## 5. ✅ 2026-11-28 02:0x：**4 个核都起来了**

按 §3.1 + §3.2 做（DTS 根下加 `psci` 节点 + 四个 CPU 的 `enable-method = "psci"`），
并把 bootargs 里的 **`maxcpus=1` 去掉**（它是 11-27 起就在的临时限制，不是硬件限制），
一次上机（tag `smp2`）拿到：

```
psci: probing for conduit method from DT.
psci: PSCIv1.0 detected in firmware.
psci: Using standard PSCI v0.2 function IDs
psci: Trusted OS migration not required
psci: SMC Calling Convention v65535.65535
smp: Bringing up secondary CPUs ...
CPU1: Booted secondary processor 0x0000000001 [0x411fd090]
CPU2: Booted secondary processor 0x0000000002 [0x411fd090]
CPU3: Booted secondary processor 0x0000000003 [0x411fd090]
smp: Brought up 1 node, 4 CPUs
SMP: Total of 4 processors activated.
```

顺手的变化：eMMC 探测从 **1.83 s** 提前到 **0.69 s**（多核后 `mmc_rescan` 不再和单核抢时间）。

### 过程中的两个坑（都别再踩）

1. **`maxcpus=1` 藏在 bootargs 里**：11-27 起它一直在。加完 `psci` 节点后第一发（`smp1`）
   仍然是 `Total of 1 processors activated`，看着像"PSCI 认到了但起不来"——其实是自己限制的。
   **判读 PSCI 之前先 `grep maxcpus` 那张镜像的 cmdline。**
2. **归档镜像重名**：`out/smp2-readback.dmesg.txt` 是 **11-27 那个老 `smp2`** 的残留，
   里面是邮箱路径的 `CPU1: no ack`，差点被当成"这次也没起来"。**读回之前先看 mtime，
   或者干脆只信介质黑匣子的 boot 号。**

### 结论

`smp.md` §八 的三条实测（邮箱无 ack、stub 不被执行、SRAM 是 deadbeef）现在有了统一的解释：
**固件走的是 PSCI，邮箱那套协议在这台机器上根本没被 arm 过。** 邮箱代码保留在树里，
但它不是这台机器的路径。
