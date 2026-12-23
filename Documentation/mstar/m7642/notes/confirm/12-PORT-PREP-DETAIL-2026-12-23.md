# 12 · 移植准备详细报告（原始代理报告，2026-12-23）

> 本文件是子代理产出的详细移植准备报告（872 行，含逐行源码引用和测试清单）。
> 面向交接的摘要与 lead 审阅意见见
> [10-PORT-PREP-2026-12-23.md](10-PORT-PREP-2026-12-23.md)。
> **重要：** 本报告中的“删除 fb4k@30000000、保留 0x2F100000 / 0x30244000 两个
> 精确快照”是需 owner 确认的建议，并非已批准改动；10 文档 §4 说明了 4K 缓冲
> 预留的权衡。并且本报告写作时尚不知道 19:20 的 HWC 重启动态结果（见 09/11）：
> Mode1 bits 0xC0 已确认由 HWC 进程启动路径写；CSC 控制函数在重启中未被调用。

---

# M7642 / TCL 65S535D Pro — display port preparation (target A)

Read-only preparation report. No board, adb, bootloader, or running-system access
was used. The only file created is this report. Source was inspected in:

- `/home/emfox/coding/m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-gflip.c`
- `/home/emfox/coding/m7642-build/kernel/linux-full/drivers/video/fbdev/mstar-pnl.c`
- `/home/emfox/coding/m7642-build/kernel/linux-full/arch/arm64/boot/dts/mstar/m7642-tcl-65s535d.dts`
- `/home/emfox/coding/m7642/baseline/base006/` config/DTS baseline and the reference reports listed in the task.

New stock-Android dynamic findings supplied for this task are treated as **facts**.
Older report values that are not re-confirmed here are marked as reference evidence.
This report does not claim that the lower-half-band cause is solved.

---

## 0. Bottom line

The current `mstar-gflip.c` is **not** the Android-normal visible GOP writer. It drives
one fixed window and has the following concrete target-A conflicts:

1. **Instance/routing**: source default is GOP **2**; target A is GOP **0**.
   The DTS `mstar,gop-instance = <0>` is inert: it is a child of `&ehci3`, the driver
   registers a hand-built platform device with `dev.of_node == NULL`, and the `enable`
   parameter must be set. Target A requires `gop_instance=0`.
2. **Window attributes**: format 5, geometry and size already match, but the driver
   deliberately clears blending (W_CTRL0 bit14) and writes only the low byte of
   W_ALPHA. Target is **W_CTRL0=0x4051**, **W_ALPHA=0x80FF**. C_CSC is hard-coded
   to **0x000D**; target A needs **0x0030**.
3. **Routing**: `GOP_MUX` is never written and `Mode1` (`0x1F26216C`) is never written.
   Target snapshot is GOP_MUX **0x81**, OSD enable **0xF800**, Mode1 **0xC2**.
   It is not yet proven which of these are individually required for GOP0/mux1.
4. **Per-frame path**: the driver's timer writes GFLIP-style FWR/fire and toggles
   W_RBLK by one pixel. On stock Android, GFLIP is only the **vsync source**; visible
   window updates come from the MI_OSD worker (`DLC_adp_Init ->
   MDrv_GOP_GWIN_SetGwinInfo`, `WindowReSize -> MApi_GOP_SetConfigEx`). There were
   zero GFLIP window/flip setters in 5 s. The Linux timer must not be the A2 basis.
5. **Memory**: `fb4k@30000000` (0x30000000–0x321FFFFF) overlaps the Android visible
   buffer snapshot at **0x30244000**; `0x2F100000` is not reserved at all. Remove
   the `fb4k` node and reserve both exact GOP0 buffer regions.
6. **Build state**: `baseline/base006/kernel/config.used` contains neither
   `CONFIG_FB_MSTAR_GFLIP` nor `CONFIG_FB_MSTAR_PNL`; the working display experiment
   config (`work/disp-phase1/config.used`) has both as `=m`. An image must actually
   contain the driver before any register test means anything.

Important non-finding: despite the DTS `stride = <7680>`, `attach_fb()` passes
**width**, not stride, as the pitch argument. For the current 1920-wide 32-bpp
simple-framebuffer the driver writes **W_PITCH=0x0780** and **W_SIZE=0x7E9000**,
which agree with the Android snapshot. Do not "fix" these to 7680/0x1FA4000.

Recommended first iteration: **DT reservations first**, then a **module-only,
GOP0 window-only diagnostic** (blending/alpha, CSC 0x30) with `flips_per_sec=0`.
Do not add GOP_MUX/Mode1/SC writes in that first step. Only after readback and an
image/no-image result should Mode1, then GOP_MUX/OSD, be added.

---

## 1. Current Linux implementation — verified source facts

### 1.1 Activation and build state

`mstar-gflip.c` (linux-full, 2026-12-10) is built from `CONFIG_FB_MSTAR_GFLIP`
(`drivers/video/fbdev/Kconfig` entry, tristate, depends on `FB` and `OF`).
Relevant observations:

- `gop_instance` is a read-only module parameter with default **2**
  (`mstar-gflip.c:129-131`). `#define GOP_INSTANCE 2` (`:113`) is unused.
- The `gflip` DT node is at `m7642-tcl-65s535d.dts:323-336`, nested under `&ehci3`,
  and sets `mstar,gop-instance=<0>`. It is not populated as a platform device:
  the node's parent is not in the device-tree population match table and `ehci3`
  does not recurse into children. The driver is registered manually by
  `mstar_gflip_module_init()` (`:619-644`) with a hand-built resource and therefore
  has no `of_node`; `of_property_read_u32()` at `:537-543` always fails. Thus the
  DT instance/window values are currently dead and the runtime instance comes
  from the `gop_instance` module parameter.
- `enable` is a module parameter, default false (`:613-617`). For a built-in image
  the cmdline prefix is **`mstar_gflip.`** (module name uses an underscore), not
  `mstar-gflip.`; the `pr_info` at `:622` prints the wrong hyphenated form.
- The current tree's probe calls `devm_ioremap_resource()` (`:524-527`). The
  `display-phase1` experiment source variant replaces this with `devm_ioremap()`
  and comments that the former fails with `-EBUSY` because the manually registered
  platform device's resource is already in the resource tree. A 2026-12-22
  display-experiment log (kernel 7.4.0-rc6+, not base006) shows the driver
  probing with `mstar_gflip.enable=1`; `work/disp-phase1/config.used` has the
  driver as `=m`. Treat that as an existence proof that a module build can probe,
  not as a target-A result. **Reconcile this before building the first test
  image**: use `devm_ioremap()` or otherwise avoid double-claiming the RIU range.
- `base006/kernel/config.used` has no `FB_MSTAR_GFLIP`/`FB_MSTAR_PNL` entries;
  `work/disp-phase1/config.used:3028-3029` has both as `=m`. The base006
  storage-enabled image therefore cannot exercise either driver as configured.

### 1.2 Timing and other modules

`mstar-pnl.c` maps the same RIU window and replays the vendor tables
(`Hal_SC_ip_Init_for_internal_timing` 35 ops, `MDrv_XC_3D_LoadReg` 804 ops,
`Hal_SC_sw_db` 237 ops), then repeats `Hal_SC_sw_db` every 16 ms
(`mstar-pnl.c:66-102`). It does **not** write GOP_MUX, Mode1, the GOP window, or
the CSC control/word. It is a separate SC/TG replay, not the target-A window or
per-frame mechanism. Whether it is needed while the bootloader's timing is still
running is unverified; treat it as an A/B variable, not as part of the first test.

### 1.3 Register addressing used by the driver

For GOP instance `n`, the driver's bank encoding gives:

```
global bank base = 0x1F240400 + 0x600*n
window bank base = 0x1F240600 + 0x600*n
CSC bank base    = 0x1F240800 + 0x600*n
```

The driver's current default instance is 2, so its current physical banks are
global `0x1F241000`, window `0x1F241200`, CSC `0x1F241400` (CSC control word
`0x1F241480`). Target instance 0 uses `0x1F240400`, `0x1F240600`, `0x1F240800`
(CSC control `0x1F240880`).

GOP0 window-0 target addresses (for reference):

| Field | Address |
|---|---:|
| W_CTRL0 | 0x1F240600 |
| W_RBLK_L / W_RBLK_H | 0x1F240604 / 0x1F240608 |
| W_HSTR / W_HEND | 0x1F240610 / 0x1F240614 |
| W_VSTR / W_VEND | 0x1F240618 / 0x1F240620 |
| W_PITCH | 0x1F240624 |
| W_ALPHA | 0x1F240628 |
| W_SIZE_L / W_SIZE_H | 0x1F240640 / 0x1F240644 |
| C_CSC | 0x1F240880 |

Routing/side-band registers (all instance-0/global):

- GOP_MUX = `0x1F2405F8` (five 3-bit fields, mux0..4).
- GOP_BANK_SEL / UpdateReg = `0x1F2405FC`.
- GOP_BANK_SEL_EX / mux trigger = `0x1F2405F0` (driver sets bit14).
- OSD enable = `0x1F260018` (bit `15-mux`).
- IPSel2SC = `0x1F260014`.
- Mode1/VOP path = `0x1F26216C`.
- Timing read-only block = `0x1F262010..0x1F26201C`.

### 1.4 Exact current writes

`mstar_gflip_init()` (`:246-258`), then `set_dst_op0()` (`:279-285`) and
`blending_off()` (`:288-292`) in probe:

- GOP global CTRL0 `0x1F240400+0x600n`: clear bit0 (reset), clear bits1|2
  (HVSYNC reserved), clear bit10 (RGB output), set bit14 (HSYNC mask), clear
  bit11 (transparent) later. It preserves bits3/4 and bit15 from whatever was
  there; it does not write the Android snapshot 0x4018 directly.
- GOP global CTRL1: write **0x4100**, then set bits[3:0] to **2** → final
  **0x4102** for a clean boot. Android normal GOP0 is reported as **0x0002**
  (reference evidence); the high byte is later cleared by some vendor path that
  Linux does not replicate.
- RATE = `0x0018`; BW bits: set `0x1f00`, then low byte to `0xd0`; OLDADDR clear
  bits0/1.
- G_SRAM_BORROW (`0x1F240474`): clear bit14. In the in-board binary,
  `_HAL_GOP_GWIN_SetDstPlane(dst=3)` clears bit11 of this same word (reference
  evidence). Linux may leave bit11 at whatever the bootloader had.
- G_INT (`0x1F240420`): set bit1 (VSYNC enable).
- G_HS_PIPE (`0x1F24043C`) is **not written** (the `mstar_gflip_set_pipe_delay()`
  function exists at `:265-273` but is `__maybe_unused` and never called). Android
  writes HS_PIPE through SetGOPDst/SetPipeDelay; prior attempt hung the board when
  the driver wrote a computed value. This is a deliberate difference and a known
  risk, not a completed fix.
- Blending: W_CTRL0 bit14 is cleared; W_ALPHA low byte is set to 0xFF with mask
  0xFF, so the high byte is **preserved** (it may happen to remain 0x80 from the
  bootloader; the driver does not establish it).
- Mux trigger: bit14 of `0x1F2405F0` is set through bank0
  (`mstar_gflip_mux_trigger()`, `:196-206`).
- GOP_MUX (`0x1F2405F8`) is only **read** in `mstar_gflip_osd_mux_enable()`;
  it is never written.
- G_BANK_SEL / G_BANK_SEL_EX in `commit()`/`fire()` are accessed through
  `g->bank_global`, not bank0 (`:173-188`, `:233-240`). For instance 0 that is
  bank0 and correct; for the current default instance 2 it is not the documented
  global bank-select address. The `display-phase1` tree fixes this to bank0.
  This matters when interpreting every previous GOP2 experiment.

`mstar_gflip_show()` (`:325-360`), called only from `attach_fb()` with
`(addr, width, height, pitch=width, bpp=stride/width)`:

- W_CTRL0 format field bits7:4 = **5** for 32 bpp (9 for 16 bpp current code).
- W_RBLK_L/H = framebuffer physical address (current simple-fb region base
  **0x24E00000**; this is the Linux buffer, not Android's 0x30244000).
- W_HSTR=0, W_HEND=1920 (0x0780), W_VSTR=0, W_VEND=1080 (0x0438).
- W_PITCH = aligned(width, unit) = **0x0780** for the current 1920-wide,
  4-bytes/pixel path. W_SIZE = pitch*height*bpp = **0x7E9000** (L=0x9000, H=0x007E).
  These values match Android normal; the DTS stride 7680 is not written to the
  pitch register.
- C_CSC = **0x000D** via a full 16-bit write, for every instance. Android GOP0/1
  use **0x30**; GOP2 uses 0x0D (reference evidence). This is a direct target-A
  conflict.
- It does not write W_ALPHA, enable, blending, or GOP routing.
- `mstar_gflip_scaler()` (`:372-396`) reads `0x1F262010..1c` and writes
  HSZ=960, VSZ=1080, HSTR=0, VSTR=0, HSTRCH=0x800, VSTRCH=0x800. For the current
  1920x1080 source and 3840x2160 panel these are the expected stretch/scale values
  (reference snapshot also reports scale 0x800).

`mstar_gflip_enable(g,true)` (`:294-317`): delay 1 ms, set W_CTRL0 bit0, clear
global CTRL0 bit11. `attach_fb()` then calls the one-shot commit (FWR pulse),
mux trigger, and fire. These one-shot calls are current driver behavior; only the
per-frame use is contradicted by the new Android evidence.

### 1.5 Per-frame behavior in current source

If `flips_per_sec` is non-zero (`default 0`), `mstar_gflip_flip_tick()`
(`:410-427`):

- pulses FWR via `mstar_gflip_commit()`,
- writes W_RBLK = `g->addr ^ (bpp==2 ? 2 : 4)` (a one-pixel offset, **not a new
  frame address** and not 32-byte aligned),
- calls `mstar_gflip_fire()` to set the per-instance ack bit.

With the default `flips_per_sec=0`, no timer runs; any observed image then comes
from the one-shot configuration, not from the flip timer. If an experiment set
`mstar_gflip.flips_per_sec>0`, its one-pixel address is an important confounder:
the vendor SetGwinInfo aligns addresses to 32 bytes, so that address would violate
the expected alignment.

### 1.6 What the driver does *not* write

- GOP_MUX (0x1F2405F8), no 5-field write.
- Mode1/VOP path (0x1F26216C).
- IPSel2SC (0x1F260014).
- SC1 main-window mux (0x1F201754), SC1 window (0x1F205C04), SC window enable
  (0x1F264040).
- OSD enable as a full value: `mstar_gflip_osd_mux_enable()` scans only mux
  0..2 (not 3/4) and ORs only the bits for muxes whose field equals the instance.
  It can never produce the full Android 0xF800 by itself; bits for other GOPs
  must come from elsewhere. Under the current default instance 2/GOP_MUX 0x42 it
  ORs bit15 only.
- Color CSC matrix values (`0x1F240800..0x1F24083F` etc.).
- PNL/TCON registers (those are in mstar-pnl, not here).

### 1.7 Current DTS memory reservations and memory nodes

`m7642-tcl-65s535d.dts` has:

- Three memory nodes (`:133-146`):
  - `memory@20200000`: 0x20200000 + 0x21600000 (ends 0x41800000)
  - `memory@54400000`: 0x54400000 + 0x49600000
  - `memory@180000000`: 0x180000000 + 0x40000000
  These correspond to the LX_MEM/LX_MEM2/LX_MEM3 values; the sum is 0xE9600000
  (2732 MiB), and the 2026-12-22 display log reported `Memory: 2797568K`
  (2732 MiB), consistent with these nodes being active in that image.
- Reserved memory:
  - `m7642-channel@23081000` 0x31000 (no no-map; debug channel).
  - `ramoops@41700000` 1 MiB.
  - `framebuffer@2d100000`: 0x7E9000, no-map. This is the recovery/legacy
    1920x1080x4 region and the `recovery_fbaddr=0x2D100000` value. The Linux
    simplefb currently uses 0x24E00000 instead, so this is a reserved fallback.
  - `bootlogo@24e00000`: 0x1000000, no-map. This is the current simple-fb
    memory-region (1920x1080, 32 bpp, stride 7680, format a8r8g8b8) and is the
    buffer Linux actually points GOP at.
  - `fb4k@30000000`: 0x2200000 no-map, no consumer. It covers 0x30000000 through
    0x321FFFFF and therefore **contains the Android visible window buffer
    snapshot 0x30244000**. It is not related to any simple-framebuffer
    `memory-region` in the DTS. It is the conflict to remove.
- Missing: any reservation for **0x2F100000** (historical GOP0 visible buffer)
  and any direct reservation for **0x30244000** (current Android GOP0 visible
  buffer). The latter is protected only accidentally by the bogus fb4k range.

The Android live DTB's `memory@20200000` is only 0x08000000 and has no
`reserved-memory`; the mobile vendor kernel uses MI/LX_MEM/buf_tag accounting
instead. Standard Linux does not parse `LX_MEM*`, `total_memory`,
`recovery_fbaddr`, `GOPDst`, `MIRROR`, or `tcon_type_*`. Therefore:

- the Linux DTB — not the live Android DTB — must be the active DTB for Linux;
- the expanded memory nodes and explicit reserved-memory nodes are what make
  0x2D100000/0x2F100000/0x30244000 reachable and non-allocatable;
- if any test image passes the live Android DTB, only 128 MiB is described and
  none of these reserved nodes exist; such an image cannot safely test target A.

### 1.8 Buildability observations

- `mstar-gflip` currently depends on a simple-framebuffer node and
  `of_reserved_mem_lookup()`; the simplefb memory-region is the `bootlogo` node.
- The current driver supports one static framed buffer only. There is no
  `fb_pan_display`, no buffer-change API, and no double-buffer support. The only
  address-changing code is the timer's XOR hack.
- `mstar_gflip_remove()` only stops the timer and disables the window; it does
  not restore any bootloader routing/window state. Removing/reloading the
  module is not a transparent restore; reboot is the reliable rollback.

---

## 2. Target A reference values (Android normal) and conflict matrix

Target A is GOP0 window 0. Reference snapshot (provided facts plus prior
in-board snapshots, marked where prior evidence is used):

| Item | Android normal target | Current Linux | Status |
|---|---|---|---|
| GOP instance/window | GOP0 win0 | default GOP2 win0; DT <0> inert | **conflict** |
| W_CTRL0 | **0x4051** (fmt5, blending, enable) | fmt5; blending bit14 cleared; enable bit0 set → effectively **0x0051** when other bits are 0 | **conflict** |
| W_RBLK | dynamic (snapshot 0x30244000; history 0x2F100000), 32-byte aligned | simplefb 0x24E00000; timer XORs 2/4 bytes if enabled | Linux must use its own buffer; timer is **wrong mechanism** |
| W_HEND/VEND | 0x0780/0x0438 | same | match |
| W_PITCH | 0x0780 (pixels) | 0x0780 via width arg | match |
| W_SIZE | 0x7E9000 | 0x7E9000 | match |
| W_ALPHA | **0x80FF** | writes low byte 0xFF only; high byte inherited | **conflict/unproven** |
| C_CSC | **0x30** | **0x000D** full write | **conflict** |
| CSC matrix (0x1F240800..) | unknown static values | not written | unknown; do not synthesize |
| GOP_MUX | 0x81 (5×3-bit) | never written; prior boot snapshot 0x42 | **deferred**; mux1→GOP0 in both 0x42 and 0x81 |
| OSD enable | 0xF800 (bits15..11) | instances' bits ORed; loop only mux0..2; prior Linux 0xD800 | **verify**, likely bit14 already present |
| Mode1/VOP path | 0xC2 (low2=2, mux1 Mode1 bits6:7) | never written; prior Linux 0x02 | **first routing candidate** |
| IPSel2SC | 0x0808 | not written; same in prior Linux snapshots | verify; probably already correct |
| SC1 mainwin/window/SC window enable | 0x0C / 0x0630 / 0x2C01 (prior) | untouched | **do not blindly copy**; SC1 source 0x64 is main video, not proven GOP OSD |
| GOP global CTRL1 | 0x0002 (prior) | write 0x4100 + low2 → likely 0x4102 | verify after target window works; defer |
| HS_PIPE | 0x011C (prior) | deliberately not written | known risk; do not set from formula |
| Per-frame visible writer | MI_OSD worker at ~60 Hz; GFLIP only GetVsync | hrtimer GFLIP FWR/fire + XOR | **wrong mechanism** |
| Per-frame Mode1/CSC-matrix writes | none seen | none | keep static |
| Buffer ownership | vendor MI_OSD dynamic | simplefb static at 0x24E00000 | Linux uses its own; A2 API needed |

Prior evidence caveat: the 0x42 GOP_MUX, 0xD800/0xA000 OSD enable, 0x02 Mode1,
0x0002 CTRL1 and 0x011C HS_PIPE values come from earlier Linux/Android snapshots
in the reference reports, not from the new stock-Android dynamic run. They must be
re-captured in the same boot as any test.

### 2.1 What the current driver gets right

- Format 5 and the 1920x1080 geometry/pitch/size for the current 32-bpp simplefb.
- Scaler source window and 0x800/0x800 ratios.
- OSD mapping read uses GOP_MUX (but not write) and the mux trigger bit14 at the
  address the vendor uses.
- The split between static window attributes and separate addressing is a sound
  model; only the implementation of both halves is incomplete/wrong.

### 2.2 The GFLIP fact changes the A2 design

The stock stack:

```
HWC process (hwcomposer.m7642.so -> libmi3/libutopia) opens /dev/mik!osd and /dev/gflip
  per-frame visible GOP0 window update:
     graphic_mi_work -> MI_OSD_LayerBeginConfig -> MApi_GOP_GWIN_SwitchGOP
                      -> DLC_adp_Init -> MDrv_GOP_GWIN_SetGwinInfo
                      -> MI_OSD_LayerApplyConfig -> MApi_GOP_GWIN_SwitchGOP
                      -> _MI_OSD_WindowReSize -> MApi_GOP_SetConfigEx
  GFLIP:
     only _MDrv_GFLIPIO_IOC_GetVsync -> MDrv_GFLIP_WaitForVsync
     zero SetFlipToGop / SetTLBFlipToGop / SetGwinInfo calls in 5 s
```

Therefore:

- The Linux driver must not use `/dev/gflip`'s flip/FWR path as the visible window
  address update mechanism. The correct conceptual model is an in-driver
  `set_gwin_info` equivalent that writes the GOP window registers for the new
  buffer, plus whatever commit the GOP requires. GFLIP's role is only vsync.
- Updating the address does not require rewriting Mode1 or the CSC matrix; the
  dynamic trace saw no per-frame Mode1/color-matrix setters. A1 (format, geometry,
  CSC control, blending) is static; A2 (W_RBLK) can be per-frame.
- The current hrtimer's GFLIP fire/ack toggling is not equivalent to the MI_OSD
  path and must not be treated as validated by Linux's earlier "it displays"
  experiments.

---

## 3. Facts vs hypotheses

### 3.1 Facts (source/dynamic)

**From the provided stock-Android findings**

- HWC is `/vendor/bin/hw/mstar.hardware.hwcomposer.composer@2.3-service`; it loads
  `hwcomposer.m7642.so`, `libmi3.so`, `libutopia.so`; opens `/dev/mik!osd` and
  `/dev/gflip`.
- Both `/vendor/etc/hwcomposer13.ini` and `/system/etc/hwcomposer13.ini` set
  `HWC_GOP_IN_HWWINDOW0=0` and `HWC_GWIN_IN_HWWINDOW0=0`.
- The visible GOP0 window attributes are rewritten at ~60 Hz by the MI_OSD kernel
  worker (`graphic_mi_work`); the trace names and 20 cycles/2 s are as above.
- GFLIP's only observed runtime use is GetVsync; no SetFlipToGop/SetTLBFlipToGop/
  SetGwinInfo in 5 s.
- `/proc/fb`: fb0 = built-in `MStar FB`, fb1 = vendor `MStar FB0`; fb0 is
  1920x1080 32bpp, fb1 has virtual_size 1280x2160 32bpp. Visible GOP0 UI is not
  the built-in fb0 pan display (and fb1's 1280x2160 virtual geometry is not the
  1920x1080 visible window).
- Android bootargs include `total_memory=3145728`, `LX_MEM=0x21600000`,
  `LX_MEM2=0x54400000,0x49600000`, `LX_MEM3=0x180000000,0x40000000`,
  `recovery_fbaddr=0x2D100000`, `GOPDst=3`, `MIRROR=0`, `tcon_type_pmu=CS602`,
  `tcon_type_gamma=CS602`, `tcon_type_extend=ST6451D02-5`,
  `root=/dev/mmcblk0p22`, `init=/init`.
- The live Android DTB has a `memory@20200000` of only 0x08000000, no standard
  `reserved-memory` node, buf_tag heap quotas (e.g. `directfb_frame1` max
  0x1200000, `mali_gop`), and no `fb4k@30000000` node. The 0x2D100000/0x2F100000/
  0x30244000 regions lie in the Linux LX_MEM-covered memory.
- Android normal GOP0 win0: format5, blending, W_ALPHA=0x80FF, W_SIZE=0x7E9000,
  C_CSC=0x30, GOP_MUX=0x81, OSD enable 0xF800, Mode1 0xC2, W_RBLK dynamic
  (0x30244000 snapshot, 0x2F100000 historical).

**From the Linux source/DTS inspection**

- Driver default instance 2; DT instance 0 is not read; `enable` default false;
  base006 config does not include either display module.
- Current window writes: fmt5, geometry/pitch/size, CSC 0x000D, blend off/alpha
  low byte only; no GOP_MUX/Mode1/SC writes.
- GOP_BANK_SEL access via `g->bank_global` (wrong for non-zero instances);
  GOP0 is correct.
- DTS `fb4k@30000000` overlaps 0x30244000; no reservation of 0x2F100000;
  0x2D100000 and 0x24E00000 are reserved; simplefb points at 0x24E00000.
- Linux `mstar-pnl` replays its tables every 16 ms but does not touch GOP_MUX,
  Mode1, the GOP window, or CSC control.
- The 2026-12-22 display-experiment log shows the driver probing GOP2, the
  expanded memory map (`Memory: 2797568K`), and the fb4k reservation; it does not
  show a solution.

### 3.2 Hypotheses (not proven)

- **H1 (lower half)**: The lower-half stripes are caused by the selector/routing
  path (GOP instance → mux1 → SC/TCON/second channel), not by pitch/size.
  Supporting: source geometry/size match Android. A one-time target window test
  with no SC changes will test whether the upper half changes.
- **H2**: The missing Mode1 mux1 enable bits (`0xC0` in 0x1F26216C) prevent GOP0
  from reaching the same output path, even though it is mapped to mux1.
  Distinguish by setting only Mode1 0xC2 after the window-only test.
- **H3**: GOP_MUX 0x81 is not strictly required for GOP0/mux1 because bootloader
  0x42 also maps mux1→GOP0. Writing it is a whole-system alignment change, not a
  proven requirement. Distinguish by not writing it in the first test and then
  changing only the mux0/mux2 fields or the full 0x81 and observing.
- **H4**: The current OSD enable already has bit14 (prior Linux snapshots 0xD800),
  so writing the full 0xF800 may be unnecessary for this one window. Full 0xF800
  also enables GOP1/GOP2 paths; do not set it until their windows are confirmed
  disabled.
- **H5**: The missing lower half could be a TCON dual-port / second-channel or SC
  WINDOW enable issue. PNL/TCON 19-point baseline matching Android makes a basic
  PNL timing difference less likely, but does not cover dual-port/window routing.
- **H6**: CSC 0x30's bit5 and the CSC matrix are static per-instance state from a
  path not identified. Full word 0x30 may fix color; if it changes color wrongly,
  restrict the change to bit4 and investigate bit5/matrix separately.
- **H7**: A2 can be implemented by direct W_RBLK writes plus the same commit that
  the bootloader/MI_OSD path uses, without GFLIP. Whether a GFLIP-style FWR pulse
  or an MI_OSD `SetConfigEx`-style commit is needed is unverified.
- **H8**: The GOP may need a per-frame "apply/refresh" rather than only static
  registers. The Android MI_OSD worker runs every frame, and the old driver notes
  claimed a frame was produced only when window registers changed. If a static
  test image freezes or does not update when fb0 content changes, a periodic
  re-apply of window info (not a dummy one-pixel address) may be required.
  Distinguish with a live `/dev/fb0` change test.
- **H9**: 0x2F100000 and 0x30244000 are dynamic/stale Android buffers; their
  exact values are snapshots, not fixed addresses. Reserving the ranges is only
  to prevent Linux reallocation, not because Linux should program them.
- **H10**: The lower-half bands may be a memory-overrun artifact if the timer was
  ever enabled (one-pixel XOR violates alignment and the GOP ring fetch). This is
  testable by confirming `flips_per_sec=0` and reading back W_RBLK/W_SIZE.

None of H1–H10 is established by this read-only inspection.

---

## 4. Memory / DTS plan (priority 0)

### 4.1 Reservations to apply

In `arch/arm64/boot/dts/mstar/m7642-tcl-65s535d.dts` under `/reserved-memory`:

- **Delete** the `fb4k: framebuffer@30000000` node (current lines 229-238). It has
  no consumer, overlaps the visible buffer, and makes the reservation map lie
  about ownership.
- **Keep** `framebuffer@2d100000` (0x7E9000, no-map); it is the legacy/recovery
  buffer and the cmdline `recovery_fbaddr`.
- **Keep** `bootlogo@24e00000` (0x1000000, no-map); it is the active simple-fb
  buffer and the Linux test buffer.
- **Add** a reservation for the historical/current dynamic GOP buffers:
  - `gop-buf@2f100000` `reg = <0x0 0x2f100000 0x0 0x7e9000>`; no-map.
  - `gop-buf@30244000` `reg = <0x0 0x30244000 0x0 0x7e9000>`; no-map.
- Do not change `chosen/framebuffer@24e00000` in this step; it remains the
  simple-fb source. It is 16 MiB, enough for W_SIZE 0x7E9000.
- Do not add reservations for the whole LX_MEM, and do not reserve the entire
  former fb4k range. Only known display buffers and the two dynamic snapshots.
- All new ranges lie inside `memory@20200000` and below 4 GiB; they do not overlap
  each other or the existing 0x24E00000/0x2D100000 ranges.
- Add/adjust comments so 0x2F100000 and 0x30244000 are labeled "not Linux-owned;
  reserved only to prevent allocation while stale display state may exist".

Expected boot log (`OF: reserved mem:`), after the patch:

```
0x2d100000..0x2d8e8fff (8100 KiB) nomap ... framebuffer@2d100000
0x24e00000..0x25dfffff (16384 KiB) nomap ... bootlogo@24e00000
0x2f100000..0x2f8e8fff (8100 KiB) nomap ... gop-buf@2f100000
0x30244000..0x30a2cfff (8100 KiB) nomap ... gop-buf@30244000
```

and no line for `0x30000000..0x321fffff`.

**Confidence and owner confirmation.** These are recommendations, not changes
made by this report.

- **Remove `fb4k@30000000`: high confidence** in the technical finding: no code
  or DT phandle in the inspected Linux tree references it, it is absent from the
  Android DTB, and it overlaps the observed visible buffer at 0x30244000. It
  should be removed or relocated. **Owner sign-off is still appropriate** because
  an out-of-tree consumer, a future 4 K framebuffer plan, or a bootloader-side
  use of 0x30000000 was not observable read-only; confirm those before deleting
  the reservation outright.
- **Reserve 0x2F100000 and 0x30244000: high confidence this is the safe minimum**
  once Linux can allocate the memory they occupy: both are observed GOP0
  buffers, both lie inside the expanded Linux memory node, and neither is
  protected correctly today (0x30244000 only incidentally by the bogus fb4k
  range). Without these reservations the page allocator can hand out memory
  that a stale display path or a future GOP0 buffer may still use. **Confidence
  that these two exact ranges are the complete set of dynamic buffers is only
  medium**; the Android allocator is dynamic and not exhaustively observed
  (the prompt's `directfb_frame1`/`mali_gop` heaps are examples). **Owner
  confirmation is requested** on the reservation policy and on whether any
  additional Android-display heap must be excluded before the first target-A
  test. Removing fb4k without adding the 0x30244000 node would be a safety
  regression.

### 4.2 Why standard reserved-memory/no-map is the right mechanism here

- Linux has no MStar MI memory manager or MI mmap/buf_tag heap allocator. The
  vendor kernel's LX_MEM/buf_tag rules are not parsed by mainline. If Linux were
  to use the full memory without reservations, the page allocator could hand out
  a buffer that GOP/TCON is still reading, or overwrite the Android visible
  buffer during early boot. The result is display corruption or memory corruption.
- DT `reserved-memory` is processed by the generic OF reserved-memory code before
  the page allocator is usable. `no-map` removes those pages from both the page
  allocator and the linear map, so no cacheable alias can race with a scanout
  DMA. That is appropriate for scanout memory. CPU access for console/simplefb
  goes through simplefb's own `ioremap_wc()` (the DTS already notes this), not the
  linear map.
- For Linux-owned dynamic scanout buffers, use a Linux allocation (CMA /
  `dma_alloc_coherent` with a 32-bit DMA mask, or a dedicated shared-dma-pool).
  Do not try to model vendor `buf_tag` heaps. The GOP's W_RBLK registers hold a
  32-bit physical address, so any such buffer must be contiguous, 32-byte
  aligned, and below 4 GiB. The current 0x24E00000 simplefb is a valid example.
- `LX_MEM`/`LX_MEM2`/`LX_MEM3`, `total_memory`, `recovery_fbaddr`, `GOPDst`,
  `MIRROR` are ignored by mainline. If the board's memory layout changes between
  boot configurations, generate the matching board DTB. Do not add ad-hoc
  cmdline memory parsing as a display fix; if validation is wanted, add a
  read-only early check that compares the DT memory nodes with the LX_MEM
  tokens and refuses to run the display driver on mismatch. The current board
  has a fixed layout, so static DTS nodes are simplest and least risky.
- The stock Android DTB is not a usable substitute: its 0x08000000 memory node
  covers only 0x20200000–0x281FFFFF, so 0x2D100000/0x2F100000/0x30244000 would
  not even be RAM in Linux. Ensure the Linux image uses the Linux DTB. The
  existing 2026-12-22 log confirms the expanded memory nodes were active for
  that image.

---

## 5. Target A implementation plan

### A1. Static window configuration (do before routing and before A2)

Write these only when the window is disabled or during probe:

1. Stop/disable the window (or confirm W_CTRL0 bit0 is 0 for this window) so no
   partially updated frame is scanned.
2. Program GOP0 win0:
   - W_CTRL0 format bits7:4 = 5; ultimately **0x4051** (blending bit14, enable
     bit0). Separate format/blend from enable so the window can remain disabled
     until the rest is set.
   - W_RBLK = Linux buffer physical address, 32-byte aligned (for the first test
     use simplefb base **0x24E00000**; do not hard-code 0x30244000).
   - W_HSTR=0, W_HEND=0x0780; W_VSTR=0, W_VEND=0x0438.
   - W_PITCH=0x0780; W_SIZE=0x7E9000 (L=0x9000, H=0x007E).
   - W_ALPHA=**0x80FF** (write both bytes; do not rely on the bootloader high
     byte).
   - C_CSC=**0x0030** for GOP0 (per-instance mapping: GOP0/1 0x30, GOP2 0x0D).
     This is a full-word snapshot match; the bit5 meaning and CSC matrix remain
     unknown. If color becomes wrong, A/B only bit4 versus the full word before
     touching any CSC coefficient registers.
   - Keep the existing scaler values (HSZ 960, VSZ 1080, H/VSTR 0, H/VSTRCH
     0x800) unless readback against Android shows a difference.
3. Enable the window (bit0) and preserve the vendor's 1 ms settle before enable.
   The current `mstar_gflip_enable()` does this; retain it.
4. Commit once. The current one-shot commit/mux-trigger/fire is what the driver
   already does; keep it as-is for the first test. The only firm requirement is
   that the per-frame timer is off.
5. Log the final values before/after so a no-image result still produces data.

`C_CSC` must not be written per frame and Mode1/color matrix must not be written
per frame. The current `show()` writes C_CSC once, which is the right lifecycle.

### A2. Per-frame address updates

Design an explicit in-driver helper separate from A1, e.g.:

- `mstar_gflip_set_gwin_addr(g, dma_addr_t phys)`:
  validate the address is < 4 GiB, 32-byte aligned, and belongs to a current
  contiguous buffer with known size >= W_SIZE from A1; then write W_RBLK_L/H.
  Do not change format, geometry, CSC, alpha, blending, GOP_MUX, OSD enable or
  Mode1.
- Call it from a real presentation event (fbdev `fb_pan_display`/DRM atomic
  commit or equivalent), not from an internal timer with a made-up address.
- Determine commit semantics empirically: test a single W_RBLK write with no
  FWR/fire, then with the single W_CTRL/UpdateReg commit if needed. Android's
  visible update path uses `MDrv_GOP_GWIN_SetGwinInfo` (plus `SetConfigEx` for
  resize) and no GFLIP setters; do not use GFLIP `SetFlipToGop` semantics.
- If tearing appears, add vsync synchronization (GOP interrupt or GFLIP's
  GetVsync-sourced timing) rather than toggling the address early.
- The driver must refuse/reuse the previous buffer if a new address is invalid;
  never point the GOP at an arbitrary or unaligned address. For safety, hold a
  lock around the register sequence and ownership reference on the buffer.
- If Android's 60-Hz worker shows the GOP requires a repeated window-info
  application even when the address is unchanged, implement a periodic re-apply
  of the *same* window info (or the vendor SetConfigEx equivalent) rather than
  the current XOR-address hack. This is an open design question (H8), not a
  license to revive GFLIP flips.

### Routing (GOP_MUX / OSD / Mode1 / SC/TCON)

Order of investigation, not a single blind write:

1. With the window-only A1 test, read back GOP_MUX, OSD enable, Mode1 and the
   OSD/SC path. If the window cannot be observed, add **Mode1** first:
   target **0x00C2** at 0x1F26216C. Implement as a read-modify-write: preserve
   other mux bits, set bits[7:6] for mux1 and set VOP path bits[1:0]=2 (0x00C2
   when the other bits are zero). Do this once, not per frame.
2. If still no image, consider GOP_MUX. Note that 0x42 maps mux1→GOP0 already,
   so it may not be the blocker. If writing, use all five 3-bit fields and the
   exact target 0x81, log old/new, and call the mux trigger. Do not use a
   3-field writer.
3. Recheck OSD enable at 0x1F260018. For a single GOP0 window, bit14 (mux1) is
   the minimum. Full 0xF800 enables other GOP paths; verify GOP1/GOP2 windows
   are disabled (their W_CTRL0 bit0=0) before writing it. The driver's current
   scanner only covers mux0..2; if full alignment is needed, fix the five-field
   scan rather than hard-coding.
4. Only after the above, investigate SC/TCON. The 0x1F201754 SC1 mainwin mux
   0x0C / 0x1F205C04 SC1 window 0x0630 / 0x1F264040 SC window enable 0x2C01 are
   Android-normal values, but the trace identifies SC1's source 0x64 as main
   video, not the GOP OSD input. Do not copy them into mstar-gflip as if they
   were the GOP path. First find which SC input/window carries mux1/GOP0 OSD and
   which TCON port carries the two 4K halves. Then change only that field.
5. PNL/TCON: the 19-point baseline was reported equal between Android normal and
   Linux; keep it fixed. `tcon_type_pmu/gamma/extend` are vendor kernel
   parameters not parsed by mainline. If mstar-pnl is loaded, verify its table
   matches the installed TCON183/ST6451D02-5 panel; do not assume the bootargs
   are consumed by Linux.

Useful fixed-read checks, at the same boot/time:

- 0x1F2405F8 GOP_MUX = 0x81 target (0x42 prior boot).
- 0x1F260018 OSD enable = 0xF800 target; at least the mux1 bit.
- 0x1F260014 IPSel2SC = 0x0808 on both sides.
- 0x1F26216C Mode1 = 0xC2 target.
- 0x1F240400/404 GOP0 CTRL0/CTRL1; 0x1F24043C HS_PIPE.
- 0x1F2405FC BANK_SEL; 0x1F2405F0 mux trigger.
- 0x1F240600/604/608/614/620/624/628/640/644 window registers.
- 0x1F240880 C_CSC.
- 0x1F201754/0x1F205C04/0x1F264040 and PNL/TCON 0x1F206000/404/494/4B0/580,
  0x1F223C00/04.

---

## 6. Recommended first patch / iteration

The smallest safe progression has two commits in the same test image. The driver
commit is module-only and activates only when explicitly loaded with
`gop_instance=0`; nothing is enabled automatically at boot.

### Commit 1 — DTS memory safety only (no display code)

File: `arch/arm64/boot/dts/mstar/m7642-tcl-65s535d.dts`

1. In `/reserved-memory`, remove the `fb4k: framebuffer@30000000` node
   (`reg = <0x0 0x30000000 0x0 0x2200000>; no-map;`).
2. Add two no-map nodes exactly covering the dynamic GOP buffers:
   - `gop-buf@2f100000`: `<0x0 0x2f100000 0x0 0x7e9000>`
   - `gop-buf@30244000`: `<0x0 0x30244000 0x0 0x7e9000>`
   Keep `framebuffer@2d100000` and `bootlogo@24e00000` unchanged. Do not move
   the simple-framebuffer pointer or change the memory nodes in this commit.
3. Boot the image **without loading** mstar-gflip (and ideally without
   mstar-pnl). Expected serial lines: reserved-mem lines for 0x2D100000,
   0x24E00000, 0x2F100000 and 0x30244000, and **no** 0x30000000..0x321FFFFF
   line. Confirm the display is unchanged from the previous boot (bootloader
   still in control). This isolates the DTS change and is the lowest-risk test.

### Commit 2 — GOP0 window-only diagnostic (module path)

Files/functions in `drivers/video/fbdev/mstar-gflip.c`:

1. `mstar_gflip_probe()` mapping: replace `devm_ioremap_resource()` with
   `devm_ioremap()` (mirroring the display-phase1 probe-fix), or otherwise
   avoid double-claiming the already-inserted platform resource. Verify the probe
   actually prints the `GOP ... banks` line instead of failing `-EBUSY`.
2. `mstar_gflip_probe()` blending choice: if `g->instance == 0`, call a new
   `mstar_gflip_blending_on()` instead of `blending_off()`:
   - W_CTRL0: set bit14, preserving format bits.
   - W_ALPHA: write **0x80FF** with mask 0xFFFF.
   For instance 2 keep the current behavior. This changes only the window
   attribute path, not routing.
3. `mstar_gflip_show()` C_CSC: choose per instance:
   `g->instance == 2 ? 0x000D : 0x0030` (GOP0 uses 0x0030). Still a full write,
   still once only. Optionally log the selected value.
4. For the target window, disable bit0 before reprogramming if it was enabled,
   then let the existing `mstar_gflip_enable(g, true)` re-enable after config.
   This avoids a partially programmed window at the moment of switching.
5. Add readback logging in probe/attach: instance, global/window/CSC banks,
   GOP_MUX, OSD enable, Mode1, final W_CTRL0, W_ALPHA, C_CSC, W_RBLK, W_HEND,
   W_VEND, W_PITCH, W_SIZE, and HS_PIPE. No writes to the routing registers.
6. Guard/avoid the software flip timer for this test: require and pass
   `flips_per_sec=0` (default). Do not use `flips_per_sec>0`; the XOR address is
   not a valid frame. Do not remove the experimental timer in this commit unless
   you also decide the A2 design; simply keep it disabled and do not treat it as
   validated.

No changes in this commit to: `GOP_MUX`, `Mode1`, `OSD enable` value,
`IPSel2SC`, `SC1`, `TCON/PNL`, `GOP global CTRL1`, or the CSC matrix.

Build/config for the test:

- Use `CONFIG_FB_MSTAR_GFLIP=m` (not `=y`) so the module can be loaded after
  serial/SSH is up; do not put `mstar_gflip.enable=1` in the bootargs for this
  first test. The module may be present in the image but not loaded.
- Leave `CONFIG_FB_MSTAR_PNL=m` absent from the test load until the window test
  is understood. base006's config currently has neither symbol; the test build
  must add the gflip symbol explicitly.
- Test through the existing serial U-Boot/`our.img` path, without writing boot
  partitions or the TV's stock Android images.

Test command (after boot, over serial/SSH; exact module path depends on the image):

```
insmod .../mstar_gflip.ko enable=1 gop_instance=0 flips_per_sec=0
dmesg | tail -n 80
```

Expected (if the first probe path is used):
- `GOP 0 window 0 ... (banks 0/1/2)`.
- `framebuffer 1920x1080 stride 7680 at 0x0000000024e00000, format a8r8g8b8`.
- final W_CTRL0 should be **0x4051**; W_ALPHA **0x80ff**; C_CSC **0x0030**;
  W_RBLK = **0x24e00000**; W_PITCH **0x780**; W_SIZE **0x7e9000**.
- OSD enable/mux values are logged, not changed; no claim that they are target
  values until read back.
- Display result: record which of (a) full correct image, (b) same upper-half
  only/striped, (c) blank, (d) wrong colors only, (e) no change from bootloader
  is observed.

This first driver test intentionally does **not** test GOP_MUX or Mode1. It
isolates the window attributes and the instance choice. If the image is still
absent, the next small patch is Mode1 (0xC2), then, only if needed, GOP_MUX/OSD.

Rollback:
- Module writes are volatile RAM/register state; no persistent storage is
  changed. If the image is wrong but serial/SSH works, `rmmod mstar_gflip`
  (which disables the window and stops the timer) or power-cycle. A reboot with
  the module not loaded returns to the bootloader's display state. The stock
  Android boot path is unaffected.
- Keep a known-good previous `our.img` and the stock Android boot path. Do not
  put the target image in the only bootable slot; do not flash the bootloader or
  partitions.
- If the module causes a hang before userspace (unexpected for these register
  values), use the already-working serial U-Boot path to boot the previous image
  or stock Android. The first test has no bootloader edits, so recovery is the
  same as a normal image rollback.
- Never pass `flips_per_sec>0` for this test. Never set the W_RBLK timer address.

---

## 7. Required dynamic verification before a larger change

Before adding SC/TCON writes, full A2, or a bigger route change, collect these
on the next boot/test image. They should be from the same boot and, where
possible, same frame context.

1. **Active DTB and memory layout**
   - `/proc/device-tree/memory@20200000/reg` (must be the expanded 0x21600000,
     not the live Android 0x08000000).
   - presence and ranges of all reserved-memory child nodes; boot log
     `OF: reserved mem` must contain the two new 8.1 MiB nodes and not fb4k.
   - if CONFIG_ARCH_KEEP_MEMBLOCK is on, check the memblock reserved list;
     otherwise use the boot log and DT.
   - `/proc/meminfo` should be consistent with the expanded memory (~2.7 GiB
     total before reservations), not ~128 MiB.
2. **Probe/activation state**
   - confirm the test image contains `CONFIG_FB_MSTAR_GFLIP=m`, the module loads,
     and `mstar_gflip.enable=1`/`gop_instance=0` are effective.
   - capture the dmesg probe and target register readbacks (list in §6).
   - if probe fails, capture the exact error (especially -EBUSY from resource
     mapping) before changing any display register.
3. **Actual window register readback**
   - GOP0 win0 values after load: W_CTRL0, W_ALPHA, C_CSC, W_RBLK, HEND, VEND,
     PITCH, SIZE. Verify they are not just "written" but read back from hardware.
   - GOP_MUX, OSD enable, Mode1, IPSel2SC, GOP global CTRL1/HS_PIPE at the same
     time. The prior values (0x42/0xD800/0x02/0x0002/0x11C) must be re-confirmed.
4. **Static image liveness**
   - Change content in `/dev/fb0` (e.g. switch fbcon text / clear the screen /
     draw a moving test pattern) while only one window config has been written.
     If the displayed image does not update, determine whether a per-frame
     `GwinInfo` re-apply is needed; do not assume a one-shot write suffices.
     This tests H8 before writing A2 code.
5. **Window-only result**
   - If full image appears: the problem was in the window attributes/instance
     for that path. Still verify color with CSC 0x30 vs a bit4-only variant and
     verify no bands when changing content.
   - If only upper half or blank: do not proceed to SC writes yet. First try
     Mode1 as a one-time RMW (0x00C2) and re-test; then inspect GOP_MUX, OSD
     enable, and the actual GOP/OSD-to-SC path. Record the result of each step.
6. **Mode1 semantics**
   - verify 0x1F26216C low2 = 2 already and bits6:7 = 0 before; after setting,
     bits6:7 = 1 and no other Mode1 bits were changed (unless the full target is
     deliberately applied). Confirm whether the image changes and whether it
     requires the full GOP_MUX/OSD set.
7. **GOP_MUX/OSD**
   - decode all five 3-bit fields from 0x1F2405F8; do not use a 3-field view.
   - check W_CTRL0 of GOP1/GOP2 windows before considering full 0xF800; only
     enable muxes actually needed if other windows are live.
   - confirm mux1→GOP0 in the current boot value (0x42 maps mux1→GOP0 too).
8. **SC/TCON path**
   - determine which SC input/window the visible GOP0/mux1 OSD uses. Capture
     `0x1F260014`, `0x1F260018`, `0x1F201754`, `0x1F205C04`, `0x1F264040` and
     the relevant SC window/mux states in Android normal vs Linux.
   - use ftrace/kprobes for `Hal_SC_mux_set_mainwin_ip_mux`,
     `Hal_SC_enable_window`, `HAL_GOP_SetGOPEnable2SC` and the provenance of the
     mux1/GOP OSD path. Do not add SC1 0x0C/0x0630 writes until the source of
     SC1's 0x64 is confirmed not to be the main video path (the current reference
     says it is main video, not GOP OSD).
   - TCON dual-port/second-channel state and panel links: verify whether the
     lower half is a second-channel enable/route issue. Only after the GOP
     window is known good should TCON/SC changes be considered.
9. **mstar-pnl A/B**
   - record its register writes with/without the module; determine whether it is
     needed to keep the timing generator/vsync alive, and whether its 16-ms
     `sw_db` replay changes any SC register relevant to the route.
   - confirm the replay table's panel/TCON identity is TCON183/ST6451D02-5, not a
     different panel variant, because mainline does not consume
     `tcon_type_*`.
10. **A2 commit semantics** (before any larger A2 change)
    - with a stable valid buffer, test a single W_RBLK change (two reserved
      buffers with distinct solid patterns) with no FWR/fire, then with the
      minimal commit needed. Inspect BANK_SEL/FWR behavior and tearing.
    - verify no per-frame Mode1/CSC-matrix writes are introduced.
    - confirm the current GOP liveness behavior from item 4 so the A2 design
      does not rely on a nonexistent refresh trigger.
11. **Build/reproducibility**
    - document the exact kernel tree/config used; do not mix the current
      `linux-full` driver with the `display-phase1` probe-fix branch without
      reconciling their source diffs (devm_ioremap, bank0 Fire/commit,
      InitGopPart, fmt9→fmt1 for 16 bpp). The available display-experiment log
      and the tree under test must be the same source.

---

## 8. Ordered test checklist

1. Build the memory-only DTS commit. Boot via serial/`our.img`, no gflip module.
   Pass criteria: serial alive, SSH alive, reserved-mem prints include
   0x2F100000 and 0x30244000, no fb4k 0x30000000 line, display unchanged. If this
   fails, stop and fix the DTB/memory state; do not proceed to display writes.
2. Add the GOP0 window-only driver patch, build as `=m`. Boot without loading the
   module. Pass criteria: no driver activity, no boot regression.
3. `insmod ... enable=1 gop_instance=0 flips_per_sec=0`. Capture full dmesg and
   register readback. Pass criteria: probe success, banks 0/1/2, W_CTRL0
   0x4051, W_ALPHA 0x80ff, C_CSC 0x0030, W_RBLK 0x24e00000, W_PITCH 0x780,
   W_SIZE 0x7e9000, no timer activity.
4. Observe the display. If full image, record success and go to liveness (step 5).
   If upper-half/blank, record the exact register set and proceed to step 6.
5. Live fb0 change test. If the image updates, the window mechanism is live; if
   not, H8 is active and A2 needs a per-frame re-apply design. Do not enable the
   XOR timer.
6. Only if step 4 failed: add Mode1 0x00C2 once (RMW: low2=2, bits6:7=1), retest.
   Capture before/after. If this yields the image, record the successful minimal
   set; do not add SC writes just because Android also has them.
7. If Mode1 alone fails: inspect/change GOP_MUX (exact five-field 0x81) and the
   0x1F260018 bits needed for GOP0/mux1. Retest after each single change. Do not
   write all 0xF800 until GOP1/GOP2 windows are known disabled.
8. If window+Mode1+mux+OSD all read as target but no full image: stop guessing.
   Trace the actual GOP/OSD SC input and dual-port/TCON path. Compare Android
   normal vs Linux for the listed SC registers and ftrace events. Do not write
   SC1 0x0C/0x0630 or TCON registers blindly.
9. After a stable image, A2: add the explicit address-update helper and test
   with two Linux-owned contiguous 0x7E9000 buffers. Confirm no tearing, no
   invalid addresses, and that only W_RBLK changes. Check that output shows the
   new buffer and no partially fetched ring. Test with the timer disabled.
10. Only then consider full Android-normal register parity for the remaining
    static registers (CTRL1, HS_PIPE, SC1, TCON, etc.) one at a time. Keep
    rollback: no module loaded => bootloader display state; module unload => our
    window disabled; previous image => full rollback.

---

## 9. Summary of risks and unknowns

- **Highest risk**: writing GOP_MUX/SC/TCON in the same patch as the window test
  would produce a blank display with no way to attribute it. Keep the first
  driver test window-only, and make each later register group a separate
  parameter/patch.
- **Memory risk**: if the active DTB is the Android 128-MiB one or if fb4k is not
  removed, Linux can allocate over or conflict with display memory. Verify the
  active DTB and boot log before any display test.
- **Configuration risk**: base006 does not build the drivers; a test image with
  no `CONFIG_FB_MSTAR_GFLIP` or with `mstar-gflip.enable` (wrong hyphen)
  inactive will appear to "not change anything" for build reasons.
- **Attribution risk**: the driver's old per-frame GFLIP commit/fire and one-pixel
  XOR address could be responsible for prior observations. Do not carry those
  results forward until the timer is off and the bank-0 Fire/commit difference
  for non-zero instances is reconciled.
- **Unknown but critical**: (a) whether GOP0's output needs Mode1 0xC0 or a
  different SC/TCON route; (b) the source/meaning of CSC 0x30 bit5 and the CSC
  matrix; (c) whether GOP requires a periodic window re-apply; (d) the true
  GOP/OSD-to-SC input; (e) the dual-port/dual-channel origin of the lower-half
  bands; (f) whether `mstar-pnl` is required or is an independent confounder.
- **Do not claim**: that the lower-half stripe cause is resolved, that writing
  0x81/0xC2/0x30 is necessary without readback, or that the source's pitch/size
  formulas are wrong. The static source shows pitch/size already matching for
  the current 1920x1080 32-bpp simplefb.
