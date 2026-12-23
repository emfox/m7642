# 11 · HWC/MI_OSD 静态分析（原始代理报告，2026-12-23 19:38）

> 本文件是子代理产出的静态分析原始报告，供反汇编/地址证据追溯。**动态复核以
> [09-DYNAMIC-VERIFY-2026-12-23.md](09-DYNAMIC-VERIFY-2026-12-23.md) 为准**。
> 本报告写作时尚不知道 19:20 的 HWC 重启动态结果，因此其“Mode1/CSC writer
> unresolved”的 U1 需要按下述动态结果更新：
> - HWC 进程重启期间抓到 16 次 `Ioctl_GOP_SetProperty`，其中 3 次
>   `MDrv_GOP_SetGOPEnable2Mode1 → HAL_GOP_SetGOPEnable2Mode1`；Mode1 的
>   bits `0xC0` 确实由 HWC/MI_OSD 进程启动路径写。fresh boot 的 `0xC2` 低 2
>   位来源仍未闭合。
> - 后续第二轮重启（filter 加入 CSC 控制函数）中 `MDrv_GOP_SetCSCCtrl`、
>   `MHal_GOP_SetCSCCtrl`、`MHal_GOP_GWIN_SetColorMatrix` 都是 0 次；CSC `0x30`
>   不是 HWC 启动通过这些命名函数写入的（更可能是 bootloader/更早的一次性
>   初始化；精确写者仍未闭合）。
> - 本报告关于 active class（HWComposerOSD → HWComposerDisplayHalMiOsd →
>   HWComposerMiWrapper）、GWIN key 不被解析、HWC→MI_OSD 每帧路径、GFLIP 只做
>   GetVsync、可见 W_RBLK 落在 FBDEV GOP pool 的结论均被动态/静态支持。

---

# M7642 / TCL 65S535D Pro — HWC → MI_OSD → GOP static analysis

- Date: 2026-12-23
- Scope: static analysis of the stock Android 9 HWC path. No adb/TV access, no register writes, no source changes.
- Inputs used: `hwcomposer.m7642.so`, `mstar.hardware.hwcomposer.composer@2.3-service`, `mstar.hardware.hwcomposer.composer@2.3.so`, `libhwc2on1adapter.so`, `libhwc2onfbadapter.so`, `libmi3.so`, `libutopia.so`, `hwcomposer13.ini`, `mstarhwc-service.rc`, `utpa2k.ko`, `mik.ko`, and the supplied dynamic evidence.
- Conventions:
  - **[P]** proven directly from binary/disassembly/strings/relocations in this report.
  - **[I]** inferred from static code + known dynamic facts.
  - **[U]** not closed statically; the exact dynamic test is named.

## 0. Answers to the seven questions (summary)

1. **Active HWC implementation class = `HWComposerOSD`.** It is selected for the primary display in `HWCDisplayDevicePrimary::loadHardWareModules` (0x255c0), and it allocates/owns `HWComposerDisplayHalMiOsd` at `[this+4]` (0x2e9b8). `HWComposerDisplayHalMiOsd` owns an embedded `HWComposerMiWrapper` at its own `+4` (0x3ab76). They are not alternative selectable classes for the primary path; `HWComposerMiWrapper` is the MI_OSD API helper layer. **[P]**
2. **`HWC_GOP_IN_HWWINDOW0 = 0` is read; `HWC_GWIN_IN_HWWINDOW0` is never read by this HWC.** The plugin reads `DirectFBRC:DFBRC_LAYERCOUNTS`, `DirectFBRC:DFBRC_LAYER%d_GOPINDEX` and `hwcomposer:HWC_GOP_IN_HWWINDOW%d` (default 255), then remaps the GOP value into the `HWCMIWinInfo.eLayerId` used for MI_OSD layer creation. The `HWC_GWIN_IN_HWWINDOW%d` string does not exist in the binary, so the `.ini` GWIN line is inert. Window0→GOP0 is therefore expected; a separate GWin0 value is not taken from that key. **[P]** for GOP0 read/absence of GWIN parser; **[I]** for GWin0 as the ordinary window-0 default, supported by runtime GOP0/win0.
3. **Per-frame path:** `HWComposerDisplayHalMiOsd::init` starts `osdDisplayWorkThread`; `osdDisplayWorkThread` → `display` → `hwcMiDisplay`; `hwcMiDisplay` invokes `HWComposerMiWrapper` methods, which call `MI_OSD_LayerBeginConfig`, `MI_OSD_WindowCreate`, `MI_OSD_WindowSetRect`, `MI_OSD_LayerSetAttr`, `MI_OSD_WindowFlipByExternSurface`, `MI_OSD_LayerApplyConfig`, etc. The apparent absence of a direct `bl` to `MI_OSD_WindowFlipByExternSurface` is a Thumb→ARM veneer artifact: the direct `bl` sites exist and go to 4-byte **`bx pc`** veneer entries. **[P]**
4. **MI_OSD/kernel GOP writes:** `MApi_GOP_GWIN_SwitchGOP` (called from Begin/ApplyConfig) sends GOPIoctl 0xc03 → `Ioctl_GOP_Select` → `DLC_adp_Init` → `MDrv_GOP_GWIN_SetGwinInfo`. That function is the static source of per-window DRAM addresses (`HAL_GOP_SetDram_Addr`, the W_RBLK candidate) and per-window 16-bit registers (`HAL_GOP_Write16Reg`: format/alpha/geometry candidates). `MApi_GOP_SetConfigEx` is a separate resize/config ioctl path and does not directly write the DRAM address in its own code. CSC has a conditional `MHal_GOP_GWIN_SetColorMatrix` branch inside `SetGwinInfo`; the per-frame trace says that branch is not taken. **[P]** for chain; **[I]** for exact W_RBLK/format/alpha register attribution.
5. **Mode1 / CSC writers are not closed.** Mode1 has exactly one static path: `GOPIoctl` command 4 → `Ioctl_GOP_SetProperty` → `MDrv_GOP_SetGOPEnable2Mode1` → `HAL_GOP_SetGOPEnable2Mode1`; MI_OSD (`mik.ko`) does not import that API, and HWC imports no GOP API. The per-frame trace also shows no SetProperty/Mode1. So Mode1 `0xC2` is **not** written by the HWC→MI_OSD per-frame path. CSC control has a path through the same `Ioctl_GOP_SetProperty` (`MDrv_GOP_SetCSCCtrl`), and a conditional matrix path inside `SetGwinInfo`; neither appears per-frame. The final writer/timing (bootloader vs another libutopia user vs init-time MI_OSD) remains **[U]**.
6. **GFLIP in HWC is vsync-only.** `HWComposerDevice::eventWorkThread` (0x1f028) itself opens `/dev/gflip` with `__open_2(..., 2)` at 0x1f0f2 and calls `ioctl(fd, 0xC0043214, ...)` at 0x1f218; `0xC0043214` is the GetVsync command (known from the existing board/flow notes). The HWC binary contains no imports/calls to `MHal_GFLIP_SetFlipToGop`, `MHal_GFLIP_SetTLBFlipToGop`, or `_MDrv_GFLIP_SetGwinInfo`. **[P]** for open/ioctl and missing GFLIP setter symbols; **[I]** that the `hwcVsyncThread` task name is this HWC thread.
7. **MI_OSD/config/buffer relationship:** HWC calls `createMiOsdLayer` with the `MI_OSD_LayerInfo_s` embedded at `HWCMIWinInfo+4`, whose `eLayerId` is the value obtained from the HWC_GOP/DFBRC mapping, and `MI_OSD_WindowCreate` with the window descriptor derived from that same `HWCMIWinInfo`. HWC does not pass a string such as `directfb_frame1`; it uses numeric MMAP IDs with `MI_SYS_GetMmapLayout`: ID `0x15c` (348) is explicitly logged as `E_MI_SYS_MMAP_ID_AN_HWC_GOP_BUF` in `initHWCFramebuffer` (0x3c4f9), while ID `0x15b` (347) is logged as `E_MI_SYS_MMAP_ID_AN_FBDEV_GOP_BUF` in `getFramebufferMemoryInfo` (0x3c93d). The observed visible W_RBLK values (0x2F100000–0x30F00000) are in the **FBDEV** GOP pool, not the HWC GOP pool (0x28F3A000–0x2A73A000) per the existing memory map. This is important for the Linux port. **[P]** for the code/IDs/logs; **[I]** for which pool actually supplies the currently scanned-out buffer.

---

## 1. Service, libraries and active class selection

### 1.1 Service and module load

- `mstarhwc-service.rc` runs `/vendor/bin/hw/mstar.hardware.hwcomposer.composer@2.3-service` as `vendor.hwcomposer-2-3`.
- The service's `DT_NEEDED` entries include `mstar.hardware.hwcomposer.composer@2.3.so`, `libhwc2on1adapter.so`, `libhwc2onfbadapter.so`, `libhardware.so`, `libhidlbase.so`, etc. It does **not** link `hwcomposer.m7642.so` directly. The HWC1 module is therefore brought in through the HWC2→HWC1/HWC2-on-fb adapters / `libhardware` path. The known process map proves the final loaded module is `/vendor/lib/hw/hwcomposer.m7642.so`. **[P]** for NEEDED/rc; **[I]** for the exact `hw_get_module` call site (the loaded map is the confirmation).
- `hwcomposer.video.ext.so` is not in the supplied HWC process map and is not needed for the primary path; the primary composition path is in `hwcomposer.m7642.so`.

### 1.2 Primary display constructs `HWComposerOSD`

`HWCDisplayDevicePrimary::HWCDisplayDevicePrimary` (0x25300) calls the base `HWCDisplayDevice` constructor with `r2 = 1` (0x2530e), i.e. the primary physical display type. Its `loadHardWareModules` (0x255c0) then does:

```
255c4: ldr   r0, [r4, #0x54]
255c6: cmp   r0, #1
255c8: bne   0x2568c                 ; not this path
255ca: ldr   r0, [r4, #0x1ac]
...
255d0: movs  r0, #0x7c               ; sizeof(HWComposerOSD) candidate
255d2: bl    _Znwj
255da: bl    0x484e8                 ; internal PLT for HWComposerOSD::C1
255e2: str   r5, [r4, #0x1ac]
```

The internal stub 0x484e8 is annotated by relocation/PLT resolution as `_ZN13HWComposerOSDC1ER23HWCDisplayDevicePrimary` (relocation at GOT 0x59460; PLT target). Thus the primary path allocates and constructs **`HWComposerOSD`**. **[P]**

`HWComposerOSD::C1` (0x2e98c) in turn allocates 0x70 bytes and constructs `HWComposerDisplayHalMiOsd`:

```
2e9ac: bl   0x48eb8       ; internal PLT -> HWComposerOSD::init (called later)
2e9b0: movs r0, #0x70
2e9b2: bl   _Znwj
2e9b8: bl   0x48ec8       ; internal PLT -> HWComposerDisplayHalMiOsd::C1
2e9be: str  r0, [r4, #4]  ; [HWComposerOSD + 4] = MiOsd instance
```

Resolving 0x48ec8 through its veneer gives PLT 0x1d154, labeled `_ZN25HWComposerDisplayHalMiOsdC1ER23HWCDisplayDevicePrimary@plt`. **[P]**

`HWComposerDisplayHalMiOsd::C1` (0x3ab64) constructs the MiWrapper subobject at `this+4`:

```
3ab74: adds r0, r4, #4
3ab76: bl   0x4a018       ; internal PLT -> HWComposerMiWrapper::C2Ev
3ab82: ... store vtable/display pointer fields ...
3abb8: bl   0x4a028       ; internal PLT -> HWComposerDisplayHalMiOsd::init
```

0x4a018 resolves to PLT 0x1df04 (`_ZN19HWComposerMiWrapperC2Ev@plt`). Therefore:

```
HWComposerOSD (0x2e98c)
  +4 -> HWComposerDisplayHalMiOsd* (0x3ab64, size 0x70)
          +4 -> HWComposerMiWrapper embedded object (0x412f8 / 0x1df04)
```

The MiOsd constructor has no other callers in `hwcomposer.m7642.so`; the PLT/relocation for its constructor is only associated with the OSD constructor path. There is no evidence that the primary path chooses `HWComposerDisplayHalMiOsd`, `HWComposerOSD`, and `HWComposerMiWrapper` as alternative top-level classes. The only viable reading is: **top-level = `HWComposerOSD`; `HWComposerDisplayHalMiOsd` is its MI_OSD display HAL; `HWComposerMiWrapper` is the MI_OSD API helper embedded inside the MiOsd object.** **[P]**

### 1.3 What the classes do

- `HWComposerOSD` has the HWC2-facing presentation/composition methods (`present`, `initHWCCompositor`, `presentToCompositionThread`, etc.) and reads many system properties in `init` (0x2ea38).
- `HWComposerDisplayHalMiOsd` has the MI_OSD-specific init/config/window/display work (`init` 0x3abc8, `display` 0x3cc38, `hwcMiDisplay` 0x3d1bc, `osdDisplayWorkThread` 0x3cb2c, `present` 0x3b619).
- `HWComposerMiWrapper` is the thin wrapper around libmi3: `createMiOsdLayer`, `createMiOsdWindow`, `createMiOsdSurface`, `setMiOsdConfig`, `doMiOsdWindowFlip`, `setBlending`, etc.

---

## 2. `hwcomposer13.ini`: what is read and what is ignored

The two supplied ini files are byte-identical (md5 `b03a33a3cac9e703e6792402da28de0e`), containing:

```ini
[hwcomposer]
HWC_GOP_IN_HWWINDOW0 = 0;
HWC_GWIN_IN_HWWINDOW0 = 0;
```

### 2.1 Read path in `HWComposerDisplayHalMiOsd::init` (0x3abc8)

The ini parser calls are in the init function and use keys resolved from string literals:

| Key string | String VA | Code site(s) | Notes |
|---|---|---|---|
| `DirectFBRC:DFBRC_LAYERCOUNTS` | 0x52ead | `iniparser_getunsignedint` at 0x3ac94 | read as unsigned, default 0 |
| `DirectFBRC:DFBRC_LAYER%d_GOPINDEX` | 0x52eca | key formatting at 0x3acb2; `iniparser_getunsignedint` at 0x3acca | loop count from LAYERCOUNTS |
| `hwcomposer:HWC_GOP_IN_HWWINDOW%d` | 0x52f4a | key formatting at 0x3ad3c; `iniparser_getint` at 0x3ad48 and 0x3adea | loop index starts at 0; default 255 |

Evidence:

- `DirectFBRC:DFBRC_LAYERCOUNTS` is loaded into `r3` at 0x3ac8a and passed to the inset at 0x3ac94 after the helper call.
- In the loop, the format literal at 0x3b3e4 resolves to `DirectFBRC:DFBRC_LAYER%d_GOPINDEX` (0x52eca). The `iniparser_getunsignedint` call at 0x3acca reads that key.
- The second phase formats `hwcomposer:HWC_GOP_IN_HWWINDOW%d` (0x52f4a) using the helper at 0x3bde8, then calls `iniparser_getint(dict, key, 255)` at 0x3ad48 and again as the loop advances at 0x3adea. Values equal to 255 mean "no more key". `0` is accepted because it is not the sentinel.
- The parsed values are sorted and remapped through the DFBRC tree/map (0x3ae00 `std::sort`; 0x3ae16–0x3ae6e tree lookup/replacement). For each entry a `HWCMIWinInfo` is created (0x3af24) and the resolved value is stored at `HWCMIWinInfo+4` (0x3af44), then logged with 0x52fd1:
  `HWComposerDisplayHalMiOsd::%s: miWin[%d] eLayerId = %d`.
- If the value is 5, the code logs 0x53008:
  `... the hwcMiWin[%d] has no gop&gwin maybe there is no hwcini file`.
  This is a sentinel/warning, not an error for value 0.

The log string at 0x52f0e (`the layer%d gop index is %d`) confirms that the GOP value read from the key is logged as a GOP index while the code resolves it to a layer eLayerId. The exact tree key/value roles in the DFBRC mapping are not fully decompiled; the observable facts are: HWC reads `HWC_GOP_IN_HWWINDOW0` as an integer GOP assignment, does not read any GWIN key, and stores the remapped value as `eLayerId` for the first `HWCMIWinInfo`. **[P]**

### 2.2 The GWIN key is absent from the binary

A strings scan and a dynamic-symbol scan show **no** occurrence of `HWC_GWIN_IN_HWWINDOW`, `HWC_GWIN`, or any format string that could construct it. Only the GOP key string exists:

```
0x52f4a  "hwcomposer:HWC_GOP_IN_HWWINDOW%d"
```

Therefore the line `HWC_GWIN_IN_HWWINDOW0 = 0;` in `hwcomposer13.ini` is not consumed by `hwcomposer.m7642.so`. It cannot affect GWin selection in this build. **[P]**

### 2.3 Window0 → GOP0 / GWin0

- The key index is the **HWC window ordinal**. The code formats the key with index 0 and parses it (0x3ad3c–0x3ad48), so HWC window 0 is assigned GOP index 0 when the value is `0`. **[P]**
- The value is then transformed to a layer id and stored in the `HWCMIWinInfo` used to create an MI_OSD layer. Thus the MI_OSD layer for the first HWC window is selected from GOP 0 via the DirectFBRC layer/GOP mapping. The visible runtime GOP0/win0 is the expected result of this single-window primary configuration. **[P]** for GOP0 assignment; **[I]** for the final MI_OSD window/GWin 0.
- The GWIN value is not an input. If the final visible window is win0, that comes from the window ordinal/default and MI_OSD's layer/window mapping, not from `HWC_GWIN_IN_HWWINDOW0`. Do not treat the GWIN ini line as an effective porting knob. **[P]** for "not read"; **[U]** for the exact MI_OSD-internal field that maps window 0 to GOP0/GWin0.
- The ini contains no resolution/format/alpha keys. 1920x1080 is not established by this ini. The primary display/HAL defaults and timing properties establish it (e.g. `HWComposerOSD::init` has property/iniparser default width/height paths with 1920/1080; `HWCDisplayDevicePrimary` initializes 1920x1080 geometry in the base constructor at 0x25338–0x25370). So the visible 1920x1080 device is **expected to be the GOP0/win0 primary window**, but its size comes from display configuration, not from `hwcomposer13.ini`. **[P]** for no resolution keys/defaults; **[I]** for the mapping.

---

## 3. HWC → MI_OSD call graph and per-frame presentation

### 3.1 Wrapper API call sites (resolved through veneers)

The HWC binary is stripped of local names but exports the class methods. The `bl` targets below were resolved by following the Thumb→ARM veneers to the libmi3 PLT entries (see §3.2):

| HWC wrapper / caller | Call site | Resolved libmi3 API |
|---|---:|---|
| `HWComposerMiWrapper::createMiOsdLayer` (0x4185c) | 0x4187c | `MI_OSD_GetLayerHandle` (PLT 0x1e660) |
| | 0x41962 | `MI_OSD_LayerCreate` (PLT 0x1e678) |
| | 0x4189c, 0x418b0, 0x4190a, 0x4191e, 0x41926 | `MI_OSD_LayerDestroy` (failure/cleanup paths) |
| `HWComposerMiWrapper::createMiOsdWindow` (0x41a1c) | 0x41a32 | `MI_OSD_WindowCreate` (PLT 0x1e684) |
| `HWComposerMiWrapper::updateMiWindowRect` (0x41aa0) | 0x41aae, 0x41ac0, 0x41aca | `MI_OSD_WindowSetRect` (PLT 0x1e690) |
| `HWComposerMiWrapper::createMiOsdSurface` (0x41bf4) | 0x41c0a / 0x41c12 / 0x41c18 | `MI_OSD_BeginDraw` / `MI_OSD_SurfaceCreate` / `MI_OSD_EndDraw` |
| `HWComposerMiWrapper::setMiOsdConfig` (0x41ee4) | 0x41ef0, 0x41f04, 0x41f0c | `MI_OSD_LayerBeginConfig` (PLT 0x1e6cc) |
| | 0x41f3c, 0x41f4e, 0x41f56 | `MI_OSD_LayerApplyConfig` (PLT 0x1e6d8) |
| `HWComposerMiWrapper::doMiOsdWindowFlip` (0x41fec) | 0x42000, 0x42016, 0x42020 | `MI_OSD_WindowFlipByExternSurface` (PLT 0x1e6e4) |
| `HWComposerMiWrapper::enableMiOsdLayerDisplay` (0x41ddd) | 0x41de8 etc. | `MI_OSD_LayerShow` / `MI_OSD_LayerHide` |
| `HWComposerMiWrapper::updateMiLayerCustomerSize` (0x41b44) | 0x41b56 etc. | `MI_OSD_LayerSetCustomSize` |
| `HWComposerDisplayHalMiOsd::init` (0x3abc8) | 0x3aff4 | `HWComposerMiWrapper::createMiOsdLayer` (via PLT 0x1df64) |
| | 0x3b274 | starts the `osdDisplayWorkThread` thread |
| `HWComposerDisplayHalMiOsd::osdDisplayWorkThread` (0x3cb2c) | 0x3cc0a/0x3cc12 etc. | `HWComposerDisplayHalMiOsd::display` |
| `HWComposerDisplayHalMiOsd::display` (0x3cc38) | 0x3cef8 | `HWComposerDisplayHalMiOsd::hwcMiDisplay` |
| `HWComposerDisplayHalMiOsd::hwcMiDisplay` (0x3d1bc) | 0x3d3bc, 0x3d53a | `HWComposerMiWrapper::createMiOsdWindow` |
| | 0x3d37c, 0x3da5a | `setMiOsdConfig` |
| | 0x3d60e, 0x3d880 | `createMiOsdSurface` |
| | 0x3d79a, 0x3d7c6, 0x3d80a, 0x3d890 | `doMiOsdWindowFlip` |
| | 0x3d372, 0x3da50 | `enableForceWrite` |
| | 0x3d3a6, 0x3d3fc, 0x3d970, 0x3d9bc, 0x3d9de | `enableMiOsdLayerDisplay` |
| | 0x3d456, 0x3d5bc, 0x3d5fc | `SetMiOsdAFBC` |
| | 0x3d712 | `setGOP3DMode` |
| | 0x3d906, 0x3d91e, 0x3d93e | `setBlending` |

`HWComposerMiWrapper::createMiOsdLayer` first calls `MI_OSD_GetLayerHandle` (0x4187c), then `MI_OSD_LayerCreate` (0x41962); it does not create a window. Window creation is separate in `hwcMiDisplay`. **[P]**

### 3.2 Why `MI_OSD_WindowFlipByExternSurface` has no obvious direct `bl`

A naive scan for `bl 0x1e6e4` finds nothing because the imported call is compiled through a 16-byte Thumb→ARM veneer:

```
0x42000:  bl   0x4a8e8              ; Thumb call to the veneer marker
0x4a8e8:  78 47 c0 46               ; Thumb: bx pc ; nop   (0x4778 = bx pc)
0x4a8ec:  e59fc000                  ; ARM: ldr ip, [pc]   (literal at 0x4a8f4)
0x4a8f0:  e08cf00f                  ; ARM: add pc, pc, ip
0x4a8f4:  fffd3df0                  ; literal
```

At 0x4a8ec the ARM sequence computes 0x4a8f8 + 0xfffd3df0 = **0x1e6e4**, the PLT entry for `MI_OSD_WindowFlipByExternSurface`. The three calls from `doMiOsdWindowFlip` therefore are direct calls to that API, not indirect function-pointer calls. The same veneer mechanism is used for `MI_OSD_LayerCreate` (0x4a858 → 0x1e678), `MI_OSD_WindowCreate` (0x4a868 → 0x1e684), and all other libmi3 imports. **[P]**

### 3.3 Per-frame flow (user-space HWC side)

- `HWComposerDisplayHalMiOsd::init` (0x3abc8) creates the MI_OSD layer objects and starts a worker thread at 0x3b274 via `make_shared<thread>(&HWComposerDisplayHalMiOsd::osdDisplayWorkThread, this)`.
- `osdDisplayWorkThread` (0x3cb2c) calls `display` (0x3cc38), which calls `hwcMiDisplay` (0x3d1bc).
- `hwcMiDisplay` is the central per-frame configurator: it copies current window state, creates a window if needed, creates a surface if needed, calls `setMiOsdConfig` (LayerBeginConfig/LayerApplyConfig) and `doMiOsdWindowFlip` (WindowFlipByExternSurface), and updates geometry/blending/alpha settings.
- `HWComposerOSD::present` (0x2f608) may either hand work to its composition thread or call into its MiOsd member (`[this+4]`) depending on the runtime flags/properties; the MI_OSD-specific periodic work is the `osdDisplayWorkThread` path above. **[P]** for static calls; the exact scheduling/order is dynamic.

### 3.4 Kernel-side flow implied by the dynamic trace

The known dynamic trace fits the static kernel graph:

```
HWComposerMiWrapper::setMiOsdConfig
  -> MI_OSD_LayerBeginConfig -> MApi_GOP_GWIN_SwitchGOP (GOPIoctl 0xc03)
  -> MI_OSD_WindowReSize / MI_OSD resize path -> MApi_GOP_SetConfigEx
  -> MI_OSD_LayerApplyConfig -> MApi_GOP_GWIN_SwitchGOP (GOPIoctl 0xc03)
  -> MApi_GOP_GWIN_SwitchGOP -> UtopiaIoctl -> GOPIoctl -> Ioctl_GOP_Select
       -> DLC_adp_Init -> MDrv_GOP_GWIN_SetGwinInfo
  -> MApi_GOP_SetConfigEx -> UtopiaIoctl (cmd 2) -> GOPIoctl -> Ioctl_GOP_SetConfig
```

`DLC_adp_Init` is invoked from `Ioctl_GOP_Select`, `GOP_MapFB2Win`, `GOPOpen`, and itself (dynamic trace). `MDrv_GOP_GWIN_SetGwinInfo` is called from five sites in `DLC_adp_Init` (relocations at 0x34d414, 0x34d68c, 0x34dd84, 0x34e35c, 0x34e5f8). **[P]** for static callers; matching the dynamic trace.

---

## 4. What the MI_OSD/kernel path writes into GOP registers

### 4.1 `MApi_GOP_GWIN_SwitchGOP` → `Ioctl_GOP_Select` → `DLC_adp_Init`

Static evidence from `utpa2k-full-disasm.txt`:

- `MApi_GOP_GWIN_SwitchGOP` at 0x367e78. It builds a small message and calls `UtopiaIoctl(client, 0xc03, msg)` at 0x367ee8. It does **not** directly write GOP registers. **[P]**
- `GOPIoctl` (0x361fd8) dispatches command `0xc03` to `Ioctl_GOP_Select` at 0x362b68. **[P]**
- `Ioctl_GOP_Select` calls `DLC_adp_Init`; `DLC_adp_Init` (0x34afc4) calls `MDrv_GOP_GWIN_SetGwinInfo` five times, `MDrv_GOP_GWIN_SetWinFmt`, `MDrv_GOP_GWIN_OutputColor` (12×), `MDrv_GOP_GWIN_EnableProgressive`, mirror functions, `MDrv_GOP_SetTLBAddr` (2×), `MDrv_GOP_GWIN_UpdateReg`, etc. **[P]**
- Consequently the per-frame `LayerBeginConfig`/`LayerApplyConfig` → `SwitchGOP` path reaches the GOP window register programming through the select adapter. This is the most plausible per-frame source of W_RBLK changes because `SetGwinInfo` issues `HAL_GOP_SetDram_Addr` repeatedly. **[P]** for reachability; **[I]** for W_RBLK attribution.

### 4.2 `MDrv_GOP_GWIN_SetGwinInfo` (0x37898c)

Sub-calls (relocations / symbols in the full disassembly):

| Callee | Number of call sites | Static significance |
|---|---:|---|
| `HAL_GOP_SetDram_Addr` | 10 (0x378c68, 0x378c88, 0x378ed8, 0x378ef8, 0x378f38, 0x3792b4, 0x3792d4, 0x379454, 0x37949c, 0x3794c0) | writes DRAM/framebuffer addresses for the selected GOP/GWin/plane. Strong W_RBLK candidate. |
| `HAL_GOP_Write16Reg` | 5 (0x378ca4, 0x378e68, 0x378f4c, 0x379150, 0x3792ec) | writes 16-bit per-window registers. The instruction stream computes offsets like `(window_index << 6) + 0x41000 + 0xf12` (0x378c8c–0x378c9c) and `0x71f12` (0x3792dc–0x3792e4). These are format/alpha/geometry register candidates. |
| `GOP_SetGopGwinHVPixel` | 3 | programs horizontal/vertical pixel position or phase. |
| `HAL_GOP_GetDram_Addr` | 1 | readback/compare before write. |
| `HAL_GOP_GetBPP` | 3 | format/bpp calculation. |
| `MHal_GOP_GWIN_SetColorMatrix` | 2 (0x378b18 and 0x3790a0) | CSC matrix programming, conditional on window color-matrix state. |

The code at 0x378af8–0x378b18 reads a word from the window descriptor at `[x3+0xa]` and either calls `SetColorMatrix` with a value or with a zero/clear argument at 0x379094–0x3790a0. The dynamic per-frame trace shows no `MHal_GOP_GWIN_SetColorMatrix` call, so the currently executed descriptor/path does not enter the color-matrix branch. That means the visible CSC is **not re-written by this per-frame path** (it may have been written during an earlier open/select or by a different component). **[P]** for the call sites/branch; the exact register offset mapping requires HAL register knowledge and remains **[I]/[U]**.

### 4.3 `MApi_GOP_SetConfigEx` (0x370888)

This is a user-side ioctl builder, not a direct register writer:

- It switches on its argument (`w1`) and builds payloads for subcommands (seen values: `9`, `0x401`, `2`, plus `0`, `1`, `8`, `0x200`, `0x201`, `3`, `0x401`), then calls `UtopiaIoctl(client, 2, message)` for all of them.
- `UtopiaIoctl` (0x2ee8) calls the module's ioctl function pointer (`[client->... + 96]`) with the command and message. For utpa2k this is `GOPIoctl`; command 2 routes to `Ioctl_GOP_SetConfig` (0x362bcc → 0x35b4d8).
- The per-frame resize path in `mik.ko` (`_MI_OSD_WindowReSize` internals; the ftrace name is ambiguous because four filtered entries carry the same name) calls `MApi_GOP_SetConfigEx` with subcommands `9`, `0x401`, and `2`, as seen at `mik.ko` offsets 0x17cc64/0x17cc70, 0x17cf18/0x17cf44, and 0x17db8c/0x17db94. These are window/resize geometry/config operations. They do **not** appear to carry the DRAM base address that changes each frame; that is handled by the SwitchGOP/select path. **[P]** for code path; **[I]** for what fields each subcommand modifies.

### 4.4 What could explain the visible window (format5 / CSC 0x30 / alpha 0x80FF / W_RBLK changes)

- **W_RBLK changes**: per-frame `SwitchGOP` → `Ioctl_GOP_Select` → `DLC_adp_Init` → `SetGwinInfo` → `HAL_GOP_SetDram_Addr`. This is the only static MI_OSD per-frame path that repeatedly sets DRAM addresses. **[I, with strong static support]**
- **format5 / alpha 0x80FF / geometry**: `SetGwinInfo`'s `HAL_GOP_Write16Reg` and `GOP_SetGopGwinHVPixel`/`Enable...`/`OutputColor` calls, and possibly `DLC_adp_Init`'s `SetWinFmt`; these functions consume the window descriptor that originates from HWC's MI_OSD window info. The HWC ini has no format/alpha keys, so the values must come from HWC/MI_OSD layer/window attributes (Android layer pixel format/alpha), not from `hwcomposer13.ini`. The exact mapping of each value to a register is not decoded here. **[P]** path; **[I]** attribution; **[U]** exact register-level field mapping.
- **CSC 0x30**: not per-frame. The candidate writers are:
  1. `MDrv_GOP_SetCSCCtrl` via `Ioctl_GOP_SetProperty` (see §5), which is not called by MI_OSD in this build; and
  2. `MHal_GOP_GWIN_SetColorMatrix` via `MDrv_GOP_GWIN_SetGwinInfo`, reachable at init/select but not taken in the per-frame trace.
  Static cannot distinguish whether 0x30 was written at GOP open/init, by the bootloader, or by another user-space GOP client. **[U]**
- **Mode1 0xC2**: not per-frame and not reachable from MI_OSD's imported API set (see §5). **[U]**

## 5. Mode1 and CSC writers: static reachability

### 5.1 Mode1

- `MDrv_GOP_SetGOPEnable2Mode1` at 0x3769d0 has exactly one call site: 0x35ba3c inside `Ioctl_GOP_SetProperty` (0x35b718). **[P]**
- `HAL_GOP_SetGOPEnable2Mode1` at 0x386c70 has exactly one caller: `MDrv_GOP_SetGOPEnable2Mode1` at 0x376a78. **[P]**
- `Ioctl_GOP_SetProperty` has exactly one caller: `GOPIoctl` (0x361fd8), at 0x362488, for GOPIoctl command 4 (`w19 == 4`). **[P]**
- `mik.ko` (the MI_OSD/GOP consumer for this path) has **no** relocations to `MApi_GOP_SetProperty` or to any Mode1 setter; its GOP imports are only the APIs listed in §4 and related window/config APIs. HWC has no direct GOP imports at all. **[P]**
- The dynamic per-frame trace (5 s) has no `Ioctl_GOP_SetProperty`, `MDrv_GOP_SetGOPEnable2Mode1`, or `HAL_GOP_SetGOPEnable2Mode1`. **[Known dynamic fact]**

Therefore Mode1 0xC2 is **not written by the HWC→MI_OSD per-frame path**. The remaining possible writers are outside this path: a libutopia user calling `MApi_GOP_SetProperty` (or the GOP ioctl directly), or the bootloader/mboot (which has `HAL_GOP_SetGOPEnable2Mode1`), or another init-time HWC call not present in this module's import set. This report cannot identify which, and does not claim one. **[U]**

### 5.2 CSC

- `MDrv_GOP_SetCSCCtrl` at 0x382ad0 has exactly one call site: 0x35bc3c inside `Ioctl_GOP_SetProperty`. It is therefore reachable only through the same GOPIoctl command 4 path as Mode1. **[P]**
- `MHal_GOP_GWIN_SetColorMatrix` at 0x38a928 has exactly two call sites: 0x378b18 and 0x3790a0, both inside `MDrv_GOP_GWIN_SetGwinInfo`. It writes via `HAL_GOP_Write16Reg` (21 call sites inside the function) and is the only color-matrix setter in the path. **[P]**
- The per-frame trace has no `MHal_GOP_GWIN_SetColorMatrix`. **[Known dynamic fact]**

Thus CSC is also **not re-written per frame**; the 0x30 value was set before the traced window or by a component outside the per-frame path. The two candidate mechanisms above cannot be ordered statically. **[U]**

### 5.3 Remaining gap and exact dynamic test

The static graph proves the **absence** of Mode1 and CSC writes from the per-frame MI_OSD path, but not the writer of the current values.

To close it:

1. Use ftrace/kprobes (with `current->comm`, `GOPIoctl` cmd, and arg values) on:
   - `Ioctl_GOP_SetProperty`
   - `MDrv_GOP_SetGOPEnable2Mode1`
   - `HAL_GOP_SetGOPEnable2Mode1`
   - `MDrv_GOP_SetCSCCtrl`
   - `MHal_GOP_GWIN_SetColorMatrix`
   - `GOPIoctl` (print command number; especially cmd 4 vs 0xc03/2)
2. Capture from **cold boot through HWC service start**, then again during a **HWC/SurfaceFlinger restart** while continuing to read `0x1F26216C` and `0x1F240880`.
3. If the values change during boot before HWC starts, the writer is bootloader/another early service. If they change only on HWC restart and the trace shows SetProperty/SetCSCCtrl, the writer is a user-space GOP client outside the perframe MI_OSD path. If they never change across HWC restart, they are bootloader/persistent configuration. This is the exact decision test; absent it, the report keeps the writer unresolved.

---

## 6. GFLIP role (static)

### 6.1 HWC opens `/dev/gflip` itself

`HWComposerDevice::eventWorkThread` (0x1f028) contains:

```
1f0ea: ldr  r0, [pc, #1196]        ; GOT/string pointer for "/dev/gflip"
1f0ee: movs r1, #2                 ; O_RDWR
1f0f0: add  r0, pc
1f0f2: bl   __open_2
...
1f208: ldr  r2, [pc, ...]          ; output/arg buffer
1f20c: movw r1, #0x3214
1f212: movt r1, #0xc004            ; r1 = 0xC0043214
1f218: bl   ioctl
```

The string loaded at 0x1f598 resolves to VA **0x4c66a = "/dev/gflip"**, and the error string at 0x1f5a0 is `HWComposerDevice::%s: FATAL:not able to open file:%s, %s`. The ioctl request is **0xC0043214**, which the existing flow notes identify as GFLIP `GETVSYNC`/`_MDrv_GFLIPIO_IOC_GetVsync`. The runtime trace shows exactly this call chain from the task named `hwcVsyncThread`:
`ioctl -> _MDrv_GFLIPIO_IOCtl -> _MDrv_GFLIPIO_IOC_GetVsync -> MDrv_GFLIP_WaitForVsync`. **[P]** for open/ioctl; **[I]** for the match of the HWC thread name.

The HWC binary also contains the string `hwcVsyncThread` at 0x56b50. A direct reference to it was not located through a simple literal/reloc scan (the thread name may be passed via a helper or embedded in a thread-creation object), so assigning that exact name to `eventWorkThread` is inferred from the dynamic task name and the unique `/dev/gflip` user in this module. **[I]**

### 6.2 No GFLIP window/flip writers in HWC

- HWC's dynamic symbol table has no imports named `MHal_GFLIP_SetFlipToGop`, `MHal_GFLIP_SetTLBFlipToGop`, `MDrv_GFLIP_SetGwinInfo`, or `MDrv_GFLIP_SetFlipInfo`. The only imported GFLIP-related operation is the raw `ioctl` at 0x1f218 (and the raw open).
- No code in HWC calls GFLIP SetFlip/SetTLB/Gwin functions, and the dynamic 5 s trace shows zero calls to those kernel functions. Therefore HWC's normal GFLIP use is **vsync acquisition only**. Window configuration and W_RBLK updates are via MI_OSD/GOP, not GFLIP. **[P]**

`libutopia.so` does contain `/dev/gflip` and GFLIP APIs (strings at 0x74e071 and 0x776810), but the HWC module does not import/call those APIs in this path. Their presence in the process is not evidence that the primary display path uses them. **[P]** for HWC's own imports; **[I]** for unused-in-path.

---

## 7. MI_OSD config / buffer relationships and Linux porting implications

### 7.1 Layer and window creation arguments

- `HWComposerDisplayHalMiOsd::init` calls `HWComposerMiWrapper::createMiOsdLayer` at 0x3aff4 (via PLT 0x1df64) for each `HWCMIWinInfo` created from the parsed config. The layer-information object starts at **`HWCMIWinInfo+4`**; `HWCMIWinInfo+4` is where the resolved GOP→layer value is stored as `eLayerId` (0x3af44). The out-parameter for the layer handle is passed separately. The exact first-window path is therefore:
  `HWC_GOP_IN_HWWINDOW0=0` → (DFBRC layer/GOP mapping) → `HWCMIWinInfo.eLayerId` → `MI_OSD_LayerCreate(layerInfo, &handle)`. **[P]** for the code sequence and field offset; **[I]/[U]** for the internal DFBRC map semantics and how MI_OSD binds eLayerId to GOP0/win0.
- `MI_OSD_WindowCreate` is called from `hwcMiDisplay` via `HWComposerMiWrapper::createMiOsdWindow` with a window descriptor derived from the `HWCMIWinInfo`. The HWC binary does not separately pass "GOP" and "GWin" as scalar arguments at this call; those are fields of the MI_OSD layer/window descriptor/PAL. The `HWC_GWIN_IN_HWWINDOW0` ini value is not among the inputs. **[P]** for the call and lack of GWIN key; **[U]** for exact descriptor offsets of GOP/GWin.
- `HWC_GOP_IN_HWWINDOW0=0` being accepted and window 0 being the only primary HWC window is consistent with the visible GOP0/win0. The GOP0 part is statically anchored; the win0 part is inferred from the single-window default and runtime. **[P]/[I]**

### 7.2 Buffer heap: HWC_GOP_BUF vs FBDEV_GOP_BUF

The HWC module contains both heap identifiers in log strings:

- 0x52ab5: `... Invalid mmap layout E_MI_SYS_MMAP_ID_AN_HWC_GOP_BUF with id = %d, len=%d`
- 0x52d00: `... Invalid mmap layout E_MI_SYS_MMAP_ID_AN_FBDEV_GOP_BUF with id = %d, len=%d`
- 0x52d8a: `... E_MI_SYS_MMAP_ID_AN_FBDEV_GOP_BUF MmapLayout in miu=%d, phyMemAddr[...] ...`

The relevant calls in `HWComposerDisplayHalMiOsd::initHWCFramebuffer` (0x3c4f9):

- It zeroes a 72-byte `MI_SYS_MmapLayout` and calls `MI_SYS_GetMmapLayout(0x15c, &layout)` at 0x3c51e (ID **0x15c = 348**).
- On failure/errored layout it logs the string at 0x52ab5, i.e. the code associates ID 348 with **`E_MI_SYS_MMAP_ID_AN_HWC_GOP_BUF`**.
- It maps the physical pages with `MI_OS_Pa2CachedVa`/`MI_OS_Pa2NonCachedVa` and stores the virtual address, physical address, and length.

`HWComposerDisplayHalMiOsd::getFramebufferMemoryInfo` (0x3c93d):

- Calls `MI_SYS_GetMmapLayout(0x15b, &layout)` at 0x3c95e (ID **0x15b = 347**).
- Its error path logs the string at 0x52d00, associating ID 347 with **`E_MI_SYS_MMAP_ID_AN_FBDEV_GOP_BUF`**.

The known memory map (from the provided notes) places:

- `MI_AN_HWC_GOP_BUF`: 0x28F3A000–0x2A73A000 (`0x1800000`), corresponding to HWC's ID 348 `E_MI_SYS_MMAP_ID_AN_HWC_GOP_BUF`.
- `MI_AN_FBDEV_GOP_BUF`: 0x2F100000–0x30F00000, corresponding to ID 347 `E_MI_SYS_MMAP_ID_AN_FBDEV_GOP_BUF`.

The observed visible W_RBLK values (0x30244000, 0x2f9a2000, 0x2f100000) are all in the **FBDEV** range, not the HWC_GOP range. Statically, HWC's own `initHWCFramebuffer` uses HWC_GOP_BUF, but the observed scanned-out buffer is in FBDEV_GOP_BUF. Therefore, unless a runtime remap is in play or another component supplies the address, the visible buffer is from the FBDEV GOP heap (consistent with the earlier note that 0x30244000 only fits `MI_AN_FBDEV_GOP_BUF`). This is an important porting fact: **do not assume the visible W_RBLK comes from HWC's `E_MI_SYS_MMAP_ID_AN_HWC_GOP_BUF` allocation**. The exact supplier of the visible buffer (vendor fbdev, HWC's use of `getFramebufferMemoryInfo`, or SurfaceFlinger buffer) is **[U]** without a dynamic buffer-ID trace. **[P]** for the ID/log mapping; **[I]** for the visible-buffer-pool conclusion.

`directfb_frame1` is not a string in `hwcomposer.m7642.so`; it is a DTB `buf_tag`/heap name in the Android normal DTB (as recorded in the supplied dynamic notes). HWC does not pass heap names around; it asks MI_SYS for numeric MMAP IDs. The Linux port must preserve or adapt the numeric MI_SYS mmap layout IDs and the memory layout, not look for the DTB name in HWC code. **[P]** for absence in HWC strings; **[I]** for the numeric-ID mechanism.

### 7.3 What this implies for the Linux port

1. The stock Android HWC path uses **MI_OSD** as the compositor/window writer into GOP; it does not use GFLIP for flips/config. Therefore replacing GFLIP alone will not make the primary display path work: the Linux implementation must either retain/port the MI_OSD → GOP path (mik/utpa2k behavior) or implement equivalent GOP window configuration and per-frame buffer address updates in DRM/KMS or a user-space compositor.
2. The primary mode is 1920x1080 / ARGB8888 (format 5), on GOP0/win0 per the config/runtime. The mode/format/alpha are HWC/MI_OSD layer properties, not values in `hwcomposer13.ini`. A port that keeps `hwcomposer13.ini` must still reproduce the HWC property/layer state that selects 1920x1080 and the ARGB format.
3. `HWC_GWIN_IN_HWWINDOW0` is a dead key for this HWC build. A port should not use it to select GWin; any GWin selection must come from the MI_OSD layer/window mapping or the platform config that HWC actually reads.
4. The visible buffer pool is likely the FBDEV GOP heap, not HWC_GOP_BUF. The Linux memory reservation must cover the actual FBDEV_GOP_BUF region (0x2F100000–0x30F00000) and the HWC GOP pool (0x28F3A000–0x2A73A000) if both paths are retained, and must honor the MI_SYS mmap IDs and alignment/buffer layout. The Android DTB's `buf_tag` heap names (e.g. directfb_frame1) are quota metadata, not something HWC reads by name.
5. Mode1 and CSC 0x30 need a separate initialization strategy. They are not maintained by the MI_OSD per-frame path. Before porting, determine with the dynamic test in §5.3 whether they come from the bootloader/mboot or from a user-space GOP property client, and reproduce that initialization in the Linux boot/display bring-up rather than relying on the MI_OSD path.

---

## 8. Proven / inferred / unresolved

### 8.1 Proven from static binary + supplied dynamic facts

- **P1.** Primary display path constructs `HWComposerOSD` (`loadHardWareModules` 0x255c0; primary display type 1).
- **P2.** `HWComposerOSD::C1` allocates 0x70 and constructs `HWComposerDisplayHalMiOsd`, storing it at `+4` (0x2e9b0–0x2e9be); the MiOsd constructor constructs the embedded `HWComposerMiWrapper` at its `+4` (0x3ab76).
- **P3.** `HWC_GOP_IN_HWWINDOW%d` is read by `HWComposerDisplayHalMiOsd::init` (0x3ad3c–0x3ad48/0x3adea), default 255; `DirectFBRC:DFBRC_LAYERCOUNTS`/`DFBRC_LAYER%d_GOPINDEX` are also read.
- **P4.** No `HWC_GWIN_IN_HWWINDOW` string exists in `hwcomposer.m7642.so`; the `.ini` GWIN line is not parsed by this module.
- **P5.** HWC's wrapper methods import and call `MI_OSD_GetLayerHandle`, `MI_OSD_LayerCreate`, `MI_OSD_WindowCreate`, `MI_OSD_WindowSetRect`, `MI_OSD_LayerSetAttr`, `MI_OSD_LayerBeginConfig`, `MI_OSD_LayerApplyConfig`, `MI_OSD_LayerShow/Hide`, `MI_OSD_WindowFlipByExternSurface`, `MI_OSD_SurfaceCreate/BeginDraw/EndDraw/SurfaceDestroy`, etc. The call sites are in §3.1. (`MI_OSD_LayerSetAttr` is called from `hwcMiDisplay` at 0x3da74/0x3da8e/0x3da9e.)
- **P6.** `HWComposerMiWrapper::doMiOsdWindowFlip` (0x41fec) directly calls `MI_OSD_WindowFlipByExternSurface` three times; the calls are hidden behind Thumb `bx pc` veneers (e.g. 0x42000 → 0x4a8e8 → PLT 0x1e6e4).
- **P7.** `HWComposerMiWrapper::createMiOsdSurface` uses `MI_OSD_BeginDraw`/`SurfaceCreate`/`EndDraw`; `setMiOsdConfig` uses `MI_OSD_LayerBeginConfig`/`LayerApplyConfig`.
- **P8.** `MApi_GOP_GWIN_SwitchGOP` sends GOPIoctl 0xc03 → `Ioctl_GOP_Select` → `DLC_adp_Init` → `MDrv_GOP_GWIN_SetGwinInfo`. `SetGwinInfo` calls `HAL_GOP_SetDram_Addr` (10 sites) and `HAL_GOP_Write16Reg` (5 sites), plus `MHal_GOP_GWIN_SetColorMatrix` (2 sites).
- **P9.** `MDrv_GOP_SetGOPEnable2Mode1` has exactly one caller, `Ioctl_GOP_SetProperty` at 0x35ba3c; `MDrv_GOP_SetCSCCtrl` has exactly one caller, `Ioctl_GOP_SetProperty` at 0x35bc3c; `Ioctl_GOP_SetProperty` is reached from `GOPIoctl` command 4 at 0x362488. `mik.ko` does not import the SetProperty/Mode1 setters; HWC imports no GOP API.
- **P10.** `mik.ko` imports `MApi_GOP_GWIN_SwitchGOP`, `SetConfigEx`, `SetWinInfo`, `SetConfig`, etc., but not `MApi_GOP_SetProperty` or a Mode1/CSC property setter.
- **P11.** `HWComposerDevice::eventWorkThread` opens `/dev/gflip` and issues `ioctl(..., 0xC0043214, ...)` only; HWC contains no GFLIP SetFlip/SetTLB/Gwin imports.
- **P12.** `HWC_GOP`/`DFBRC` parsing is at `HWComposerDisplayHalMiOsd::init` offsets 0x3ac94, 0x3acb2, 0x3acca, 0x3ad3c, 0x3ad48, 0x3adea; `HWC_GOP_IN_HWWINDOW0=0` is accepted (sentinel is 255).
- **P13.** `initHWCFramebuffer` calls `MI_SYS_GetMmapLayout(0x15c=348)` and its log string names `E_MI_SYS_MMAP_ID_AN_HWC_GOP_BUF`; `getFramebufferMemoryInfo` calls `MI_SYS_GetMmapLayout(0x15b=347)` and logs `E_MI_SYS_MMAP_ID_AN_FBDEV_GOP_BUF`.
- **P14.** Observed visible W_RBLK values (from supplied dynamic facts) lie in the FBDEV GOP pool range, not the HWC GOP pool range.

### 8.2 Inferred (static + dynamic, not fully decoded)

- **I1.** Window0's GWin index is 0 because it is the first/only primary HWC window; the GWIN key is not an input. (Needs MI_OSD field mapping for final proof.)
- **I2.** `HAL_GOP_SetDram_Addr` writes the window's base address (W_RBLK); `HAL_GOP_Write16Reg` writes format/alpha/geometry fields; the observed format5/alpha0x80FF originate from HWC/MI_OSD window properties. (Function names/call sites are strong, but exact register numbers were not decoded.)
- **I3.** The task named `hwcVsyncThread` is the HWC `eventWorkThread` thread; only the thread-name string reference is unresolved.
- **I4.** The visible scanned-out buffer is from the FBDEV GOP pool, not HWC_GOP_BUF, based on address ranges. (Exact supplier/buffer ID needs dynamic trace.)
- **I5.** The 0xc03 `SwitchGOP` path is the per-frame trigger for W_RBLK changes; the `SetConfigEx` path is geometry/config.

### 8.3 Unresolved

- **U1.** Exact writer and timing of Mode1 = 0xC2 and CSC control = 0x30. Static shows they are not in the MI_OSD per-frame path; dynamic test in §5.3 is required. (Candidates: bootloader/mboot; another libutopia/GOP property client; init-time `SetGwinInfo` matrix branch.)
- **U2.** Exact `MI_OSD` internal mapping from `HWCMIWinInfo.eLayerId` to GOP/GWin indices, and whether window 0 corresponds to GWin0 through a hard-coded default or a layer descriptor. The GWIN ini key is definitively unused by HWC.
- **U3.** Exact register offsets written by `HAL_GOP_Write16Reg` for format/alpha/blend/geometry; mapping to physical `0x1F240xxx` registers and to the visible `0x1F240880=0x30` CSC control.
- **U4.** Which component supplies the visible buffer address in the FBDEV GOP pool (HWC `getFramebufferMemoryInfo`, vendor `mstar_fbdev_mi`, or another client), and how that relates to `E_MI_SYS_MMAP_ID_AN_HWC_GOP_BUF` used by `initHWCFramebuffer`.
- **U5.** The exact HWC thread-name assignment for `hwcVsyncThread` (string exists; direct reference not found); not material to the GFLIP conclusion.

## 9. Quick evidence appendix

- `hwcomposer.m7642.so` Build ID `58ab7194acfd48adb67a0ccb3a6e1162`, md5 `0c075351e1364225273ebe07e15c5edf`.
- `hwcomposer13.ini` and `system-hwcomposer13.ini`: md5 `b03a33a3cac9e703e6792402da28de0e` (identical).
- `mik.ko` md5 `b359a428e281612cb03f315475581935`; `utpa2k.ko` md5 `4a31f2e8f4ea962b89bc63577ab7ac1a`; both `vermagic=4.9.118+ SMP preempt mod_unload modversions aarch64` (stock Android 9 kernel line). Copies under `m7642-build/vendor-mods/` and `m7642/tools/tv/kernel-lab/vendor-modules/modules/` have identical md5/BuildID.
- HWC service md5 `2bc2f676f015c517a0350cb9a7405019`; HIDL lib `mstar.hardware.hwcomposer.composer@2.3.so` md5 `4cba0ed8d25f938583eefb839634dda2`.
- Key HWC addresses: `HWComposerDevice::initPrimaryDevice` 0x1ef5c; `HWCDisplayDevicePrimary::loadHardWareModules` 0x255c0; `HWComposerOSD::C1` 0x2e98c; `HWComposerDisplayHalMiOsd::C1` 0x3ab64; `HWComposerDisplayHalMiOsd::init` 0x3abc8; `osdDisplayWorkThread` 0x3cb2c; `display` 0x3cc38; `hwcMiDisplay` 0x3d1bc; `HWComposerMiWrapper::createMiOsdLayer` 0x4185c; `createMiOsdWindow` 0x41a1c; `setMiOsdConfig` 0x41ee4; `createMiOsdSurface` 0x41bf4; `doMiOsdWindowFlip` 0x41fec; `eventWorkThread` 0x1f028; `initHWCFramebuffer` 0x3c4f9; `getFramebufferMemoryInfo` 0x3c93d.
- Key utpa2k addresses: `DLC_adp_Init` 0x34afc4; `MApi_GOP_GWIN_SwitchGOP` 0x367e78; `MApi_GOP_SetConfigEx` 0x370888; `MDrv_GOP_GWIN_SetGwinInfo` 0x37898c; `MDrv_GOP_SetGOPEnable2Mode1` 0x3769d0; `HAL_GOP_SetGOPEnable2Mode1` 0x386c70; `Ioctl_GOP_SetProperty` 0x35b718; `MDrv_GOP_SetCSCCtrl` 0x382ad0; `MHal_GOP_GWIN_SetColorMatrix` 0x38a928; `GOPIoctl` 0x361fd8; `HAL_GOP_SetDram_Addr` 0x3895f8; `HAL_GOP_Write16Reg` 0x385598.
- Key strings: 0x52f4a `hwcomposer:HWC_GOP_IN_HWWINDOW%d`; 0x52ead `DirectFBRC:DFBRC_LAYERCOUNTS`; 0x52eca `DirectFBRC:DFBRC_LAYER%d_GOPINDEX`; 0x52fd1 `miWin[%d] eLayerId = %d`; 0x53008 no-gop/gwin warning; 0x4c66a `/dev/gflip`; 0x4c6fc open-failure format; 0x56b50 `hwcVsyncThread`.
- The full HWC/Wrapper call graph and the `utpa2k` relocations were recovered with the vendor library's `bl` veneer convention (`0x4778 = bx pc`), not with adb or TV access.
