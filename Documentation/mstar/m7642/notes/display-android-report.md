# M7642 / TCL 65S535D：Android 侧显示通路逆向 —— 结题报告

> 编写日期：2026-12-06（第 18 轮自主推进结束时归档）
> 结论一句话：**通路已完全查清，但"让 mainline 内核把 GOP 窗口内容送上这块面板"在黑盒条件下无法达成。**
> 本文只写本会话实测到的东西；凡未测过的，明确标注"未实测"。

---

## 1. 结论摘要

1. **Android 的显示驱动不在 vmlinux 里，而在两个可加载模块里**：
   `mik.ko`（导出 `MI_DISP_*`）与 `utpa2k.ko`（25 MB，导出 `MApi_GOP_*` / `MApi_PNL_*` / `MApi_XC_*`）。
   因此"内核里没有显示写者"这个早期结论只对 vmlinux 成立，是**错**的修正对象。
2. **时序（vsync）可以起**：回放 `Hal_SC_ip_Init_for_internal_timing` + `Hal_SC_sw_db` 后，
   `REG_GOP_INT`（`0x1F240420`）以 60 Hz 跳变（实测 120 次/2 秒）。
3. **SC 有一层写保护**：解锁序列 `Hal_SC_set_write_limit` 使"抄不过去"的项从 511/1873 降到 99/1873。
4. **但 GOP 窗口的内容始终没有到达面板**：纯红、四象限、100×100 小块三种内容都无反应；
   `GOP_MUX` 两态对照无差异；面板内容只会随 `MDrv_XC_3D_LoadReg` 之类的写入改变"图案细节"。
5. **运行期的显示不经过 MDB 位翻转接口**（30 万次采样零变化），所以"录波形回放"没有素材。
6. 剩余缺口全部落在**必须执行厂方 `utpa2k.ko` 内部逻辑**的地方：SC/mixer 的每窗口基址表（经 `UtopiaIoctl` RPC）、
   以及 init 阶段才写入的那 99 个寄存器。

---

## 2. 通路拓扑（实测确定，模块级）

```
Android 用户态
  libmmdisp.so / HWC / HIDL mstar.hardware.mmdisp@1.0-service
        │
        ▼
  MI_DISP_Init / EnableWindow / Flip / ApplySetting / DisableBootLogo     [mik.ko]
        │
        ▼
  MApi_GOP_GWIN_* / MApi_GOP_DWIN_* / MApi_PNL_* / MApi_XC_*              [utpa2k.ko]
        │   （这些 API 的实现是 UtopiaIoctl(handle, cmd, arg) 的 RPC 分发）
        ▼
  显示寄存器（GOP 实例 / OSD mixer / TG / SC / PAD-GPIO）
```

* `mik.ko` 的 1481 个未定义符号里含 `MApi_GOP_GWIN_Enable`、`MApi_GOP_GWIN_Create32FB`、
  `MApi_GOP_GetInfo` 等 —— 这是"驱动在模块里"的直接证据。
* `.ko` 是 **AArch64 ET_REL**，符号表完整（utpa2k.ko 有 30458 个符号），
  因此可用 objdump/nm/readelf 做静态分析；但**关键路径是 RPC，静态抽不出写序列**。

---

## 3. 已达成（可复现）

| 项 | 证据 |
|---|---|
| 完整通路拓扑与模块归属 | 符号表 + 调用图（`tools/host/ko-calls.py`）|
| 1298 条厂方寄存器操作的表化 | `mstar-pnl-tables.h`（`tools/host/ko-writes.py` 从 `utpa2k.ko` 抽取）|
| 内核模块能在本内核加载并回放 | `drivers/video/fbdev/mstar-pnl.c`，`insmod` 返回 0 |
| 时序可起 | `REG_GOP_INT` 60 Hz（修正偏移后实测）|
| SC 写解锁 | 未落地项 511 → 99（逐项回读比对）|
| Android 运行态真值 | gop0/window0 = `0x4051`/`0x2F9A0000`/1920×1080/pitch 1920；OSD `0xF800`；TG 3840×2160 |
| GPIO 表 | 从内核 Image dump 出每个 pad 的 (index, bit) 三元组 |
| MMIO 资源表 | 资源号 → 物理基址（PM=`0x1F000000` 4 MB、non-PM=`0x1F200000` 2 MB、`0x2000/0x2001` 另两个 2 MB 区）|

---

## 4. 排除清单（每条都有实测依据，勿重试）

| 假设 | 为何排除 |
|---|---|
| 窗口地址/位宽/几何/格式错 | 与 Android 逐字对齐后，纯红/四象限/100×100 三种内容均无反应 |
| GOP 实例选错 | gop0 / gop1 / gop2 三个实例都配过 |
| OSD 使能 | `0x1F260018 = 0xF800`（5 路 mux 全开）|
| `GOP_MUX` | 两态对照（`0x81` vs `0x42`），用户确认"一模一样" |
| SC 未配置 | 解锁后 1873 项中 94.7% 与 Android 一致 |
| 缺"提交" | `sw_db` 单次 / 周期（16 ms）/ 多次都试过 |
| 时序没跑 | `GOP_INT` 实测 60 Hz |
| SC 的 DE 模式开关 | 目标地址 `0x1F2606xx` / `0x1F205xxx` 在 **Android 真值表里也是 0** ⟹ 地址不存在 |
| TCON 处于自测/图案模式 | 面板内容随 SoC 的 SC 写入而变 ⟹ TCON 在正常接收 |
| MDB 协议可录 | 运行期三个接口寄存器 30 万次采样零变化 |
| SW-I2C 直读 TCON | 16 条总线全部 rc=0 且缓冲区未被写入（签名/前置未知）|

---

## 5. 关键实测数据

### 5.1 Android 运行态（gop0）

```
CTRL0 = 0x4018    GOP_INT = 0x00BA
window0: CTRL0=0x4051 (32bpp+bit14+使能) addr=0x2F9A0000 HEND=1920 VEND=1080 PITCH=1920
gop2 window0: CTRL0=0x0060（禁用）
OSD 0x260018 = 0xF800    MUX 0x2405F8 = 0x81
TG: HStart 0xA8 / HEnd 0xFA7（3840）、VStart 0x27 / VEnd 0x896（2160）
```

### 5.2 写入可行性（写 `0x5A5A` 回读）

```
0x1F264040  ✓ 完全可写      0x1F264840 (gamma LUT) ✓ 完全可写
0x1F260018  ✓ 完全可写      0x1F240600  部分位固定
0x1F26060C  ✗ 读恒 0        0x1F260790  ✗ 读恒 0
```

### 5.3 解锁前后（1873 项逐项比对）

```
解锁前 不一致 511 项
解锁后 不一致  99 项（剩余多为"部分位可写"或常读 0）
```

### 5.4 GPIO 表（从内核镜像 dump，24 字节/项 = 三组 (index,bit)）

```
pad  89: (0x0F68,b0)(0x0F68,b1)(0x0F68,b2)      ← PM bank
pad 143: (0x322B86,b2)(0x322B86,b1)(0x322B86,b4) ← EXT bank（TCON 的 SCL）
pad 144: (0x322C10,b2)(0x322C10,b1)(0x322C10,b4) ← EXT bank（TCON 的 SDA）
```

---

## 6. 剩余缺口与原因

1. **GOP→SC/mixer 的连接方式**：由 `Hal_SC2_mux_set_mainwin_ip_mux` / `Hal_SC_enable_window` 的
   **每窗口基址表**决定，基址来自 `MDrv_XC_Resource_Mapping`，且整条路径经 `UtopiaIoctl` 的 RPC 分发。
   **静态分析无法得到"写序列"**（`MHal_XCMdbIoctl_EchoCmd` 是 `strsep`/`strcmp` 的文本命令解析器）。
2. **init 阶段写入的那 99 个寄存器**：只在启动时写一次（运行期 MDB 接口零变化），
   不修改系统分区就无法在 init 时刻插入探针。
3. `utpa2k.ko` 是 **4.9 内核模块**，无法装入本 7.3 mainline 内核（`struct module` 布局不同）。

---

## 7. 要继续需要什么

* 厂方 `kernel/fusion/mstar2/hal/m7642/` 下的 **`mhal_sc.c` / `mhal_gpio.c` / `mhal_xc.c`**（哪怕只是其中一段）；
* 或者允许修改 Android 系统分区，在 init 阶段插入探针（用户已明确拒绝）；
* 或者把 `utpa2k.ko` 移植/仿真到本内核（工程量以月计）。

**本机没有串口，用户也不接受拆机接 JTAG** —— 因此不把硬件调试通道列为可行项。

---

## 8. 资产清单

**代码**

| 文件 | 用途 |
|---|---|
| `drivers/video/fbdev/mstar-pnl.c` + `mstar-pnl-tables.h` | 从 `utpa2k.ko` 抽出的 1076 条写，`insmod` 即可起 60 Hz 时序 |
| `drivers/video/fbdev/mstar-gflip.c` | GOP 驱动（16bpp、缩放、软件每帧翻转；默认禁用）|
| `tools/host/ko-writes.py` | 从 `.ko` 抽常量写序列（走 objdump，ET_REL 不能用文件偏移）|
| `tools/host/ko-calls.py` | 用 `R_AARCH64_CALL26` 重定位建调用图 |
| `tools/host/riu16.c` | RIU 窗口 16 位读/写（`--andb/--orb`）|
| `tools/host/memfill4.c` `fb-pattern` `gop-poll` `gop-kick` `riu-pagesum` `riu-wrscan` | 板侧工具 |

**文档**

* `notes/display-android-flow.md` §1–§69：全部实测记录（含三次自我误判的更正）
* 本报告

**探针（Android 侧，注入通道）**

```
经 LD_PRELOAD 注入 32 位 Android 进程，dlopen("/data/local/tmp/libutopia.so") 后调用厂方 API
⟹ 可读 RIU 寄存器、可调 MApi_*/MDrv_MMIO_*、可枚举 MMIO 资源表
```
