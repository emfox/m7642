> **2026-12-26 重组（note 449）：** 新增12-dts-incremental-v1（DTS-only：eMMC/FCIE/IR/RTC/GPU/display节点，基于v4）；13-drivers按subsystem含binding+driver、无DTS（emmc-fcie/input-ir/rtc/gpu/display）；watchdog已在v4不重复；local fallback排除；DTS增量需在driver series后应用。

> **2026-12-26 DTS v4已发送（note 448）：** 6封（cover+5 patches）全部成功；Message-ID <20261226145004.5-1-emfox@debian.org>；To arm-soc，Cc MStar/DT/arm64/watchdog/lists；含watchdog Kconfig和UART warning说明。

> **2026-12-26 UART0 reg-shift实测（note 447）：** 本板DT reg-shift=3/reg-io-width=4；8-bit LSR@0x1f201328/32c=0x60；IIR/MCR/MSR在+0x10/+0x20/+0x30；vendor uartclk=123MHz。v4保持reg-shift=3和123MHz；dtbs_check限制来自dtschema reg.yaml，需dtschema/UART绑定方案，不改事实。

> **2026-12-26 MAINTAINERS收窄（note 446）：** 移除mstar目录/共享mstar.yaml通配；条目改名ARM/MSTAR M7642 TV SoC SUPPORT，仅F m7642.dtsi和m7642-ffalcon-65s*；其它MStar mxxx不匹配；M7642 binding仍在共享mstar.yaml，由Daniel/DT review。

> **2026-12-26 MAINTAINERS绑定路径（note 445）：** v4 MAINTAINERS加入F: Documentation/devicetree/bindings/arm/mstar/；get_maintainer对DTS/binding均列Emfox+DT+lists。M:意味着未来patch会Cc并期望review/ack，但非硬门槛；arm-soc/DT仍可apply。

> **2026-12-26 DTS v4 changes清理（note 444）：** v3→v4原仅watchdog Kconfig；按意见删除m7642.dtsi文件头UART0注释，Changes只留watchdog Kconfig+UART注释清理两条；第4 patch变，第5/第1/2不变；Ack/Signoff保留。

> **2026-12-26 v4收件人修正（note 443）：** v4主送改为arm-soc maintainers（Arnd/Krzysztof/Alexandre/Linus）；MStar Daniel/Romain、DT、arm64、watchdog和lists放Cc；watchdog patch若单独发则To Wim/Guenter。patch内容不变。

> **2026-12-26 DTS v4 final（note 442）：** 按v3+watchdog Kconfig生成5-patch v4：两个Conor Acked binding+watchdog Kconfig+SoC/board DTS；cover/all patch含Emfox Signed-off；SEND.md含arm-soc/watchdog最终To/Cc。旧v4 base 11归档；未发送。

> **2026-12-26 v4 base/display v1拆分（note 441）：** 上游只发过v3；本地v4/v5未发送。现拆为09-dts-v4=11 patches（无display memory/GOP）和11-display-dts-v1=4 patches（GOP IDs/binding/DTS/MAINTAINERS），10-display=2 driver patches。v4 base与display v1的dtbs_check都只剩serial警告；旧v4/v5归档superseded。

> **2026-12-26 拆分+gate-only落地（note 440）：** 09-dts-v5=14 patches（bindings+DTS）；10-display-drm-kms=2 patches（clk gate+DRM driver）。GOP gate改root/unparented，source mux不建模；disp8实机通过，dtbs_check仅既有serial警告；TV恢复disp7。

> **2026-12-27 OPPO源码MSTAR_CLKM检查（note 439）：** realme-tv-4.19无.gitmodules、drivers/mstar2空；kernel_mstar的drv/clkm只有Kconfig，无clkm.h/实现；仅mst_devid设备号/Makefile引用；mhal_gflip只有CKG_GOPGx source位。OPPO源码同样缺clock manager，goal保持blocked。

> **2026-12-26 OPPO/Realme源码（note 438）：** 找到realme-tv-4.19.tar.gz（drivers/mstar2为空目录）和kernel_mstar.tar.gz（mstar2完整但drv/clkm只有Kconfig，MSTAR_CLKM无实现；mhal_gflip只有CKG_GOPGx source位）。plat-mstar/clock.c是通用CPU桩。仍无GOP parent/rate表；需clkm实现/datasheet/预编译clock manager。

> **2026-12-26 全部可见在板二进制搜索（note 437）：** vendor 39 modules、/vendor/bin 264文件、/vendor/lib64、vendor kernel、MBOOT全部搜索；仅utpa2k有GOP名字/source，均无clock manager频率表。MBOOT 0x1f201600引用是PM/clock gate，0x1f201700是eMMC/FCIE；vendor kernel无绝对时钟地址。rates仍不可得。

> **2026-12-26 Web搜索（note 436）：** 找到MST786同族datasheet确认CKG_GOPG0 source名字（odclk_p/idclk2_p_gate/idclk1_p_gate/XTAL），但无M7642/MT9652 parent/rate表；公开M7642资料只有eMMC PLL等补丁。不能用MST786表冒充M7642；GOP source mux仍不可安全建模。

> **2026-12-26 MBOOT反汇编（note 435）：** MBOOT 5MB、ARM32（0x2400向量/0x2460 reset）；0x1f201700/0x1f201600引用是eMMC/CLKGEN代码，无GOP ODCLK/IDCLK父速率表；MBOOT只有GOP函数名字符串。rates仍不可得。

> **2026-12-26 在板二进制反汇编（note 434）：** utpa2k HAL_GOP_SetGOPClk只写source index/0xb80/0xb82；mik/misck/pm_kara无clock manager；Android kallsyms无MDrv_CKG/CLKM；vendor-boot.img提取19.7MB ARM64 kernel字符串无ODCLK/IDCLK表。结论同note433：rates在关闭源码/bootloader，无法从可见二进制恢复。

> **2026-12-26 clock provider 剩余边阻塞（note 433）：** 连续3轮核对 vendor HAL/kernel/DTB/Android，GOP ODCLK/IDCLK父速率、CLKGEN2/1、reset/power资料缺失；UART0/RTC确认只有source mux无gate、IR无gate。GOP gates/COMMON_CLK/MAINTAINERS已补，disp7通过。goal将标blocked。

> **2026-12-26 vendor时钟进一步核对（note 432）：** mstar-4.9源码：UART0只有TOP_CKG_UART_SRC源选择、无gate（UART1/2才有gate，mainline仅UART0）；RTC为PM_CKG_RTC source switch、无gate；IR用XTAL/divider、无gate；GOP source mux的ODCLK/IDCLK父/速率仍无定义。因此UART0/IR/RTC不加clocks，GOP mux仍留待vendor资料；COMMON_CLK/GOP gates/MAINTAINERS已完成，disp7通过。

> **2026-12-26 Display剩余clock证据（note 432）：** vendor-runtime-fdt.dtb无clocks属性；utpa2k.ko只有ODCLK/IDCLK函数名无父/速率；Android clk_summary空；GOP source mux/UART/IR/RTC gate/CLKGEN2/reset/power无证据，保持未建模。已补GOP gates、COMMON_CLK、MAINTAINERS；disp7实机通过。

> **2026-12-26 Display上游缺口补齐（note 431）：** GOP gate/CLKGEN0 clock provider、GOP binding/DTS clocks、COMMON_CLK 依赖、MAINTAINERS clock/driver路径已补；disp7源码/镜像实机通过。剩余仅有证据缺口：GOP ODCLK/IDCLK1/IDCLK2父速率、UART/IR/RTC gate、CLKGEN2/1、reset/power/panel；无vendor资料不虚构。

> **2026-12-26 Display上游剩余缺口审计（note 431）：** COMMON_CLK依赖补充；GOP clock gate/source审计中，已确认UART/IR/RTC无M7642 gate证据、GOP ODCLK/IDCLK1/IDCLK2父速率无证据，不臆造；CLKGEN2 FCIE_SYN/CLKGEN1及reset/power-domain同样留待vendor资料。当前TV disp7；display series 6 patches。

> **2026-12-26 Display GOP clock gate补齐（note 430）：** CLKGEN0新增GOP0/1/2 gate IDs与gate注册；GOP binding/DTS加clocks/clock-names；mstar_drm用devm_clk_get_enabled启用；gate source mux仍保留bootloader选择。disp7 md5 21a5a97847cc2ea2adbb675e83d625e2 实机：GOP0、scaler、fb0 mstar-drmdrmfb、connector connected，无clock/display error；UART/IR/RTC仍未建模clocks，未臆造。当前TV运行disp7。

> **2026-12-26 Display共享RIU纠正（note 429）：** UART描述无误；是GOP reg过大覆盖整个RIU。最终拆成 gop 1f240000+3000/osd 1f260000+1000/stgen 1f262000+1000，`devm_platform_ioremap_resource_byname`独占；GOP clock gate在CLKGEN0，不再直接写；gflip=n。disp6 md5 bcf597f9b30f891037ffccf6d45e22a1 实机：/proc/iomem三窗口正确、GOP0、fb0 mstar-drmdrmfb、connector connected，无display error。当前TV运行disp6。共享 devm_ioremap 方案已废弃。

> **2026-12-26 Display上游收尾（note 428）：** 产物=patches/09-dts-v5（clean v5，去simplefb/display memory，加GOP binding+timing）、patches/10-display-drm-kms（4 patches：binding/DTS/drm-mstar/MAINTAINERS）；本地=03-display gflip/pnl + 08-aosp。disp4镜像md5 bd4bd46b315b84559e17ed89449ad0a2，GOP0/2GWIN/scaler1920->3840/fb0 mstar-drmdrmfb/connector connected；无display error。共享RIU改用platform_get_resource+devm_ioremap避免与gflip EBUSY。checkpatch仅剩Signed-off-by与MAINTAINERS/cover提示。TV运行disp4。

> **2026-12-26 Display上游/本地fallback边界（note 427）：** 上游栈=GOP binding/DTS/drm-mstar/MAINTAINERS；本地=03-display 的 gflip fbdev、pnl timing、08-display-aosp MI_OSD、bootlogo/gop reserved。disp2实测无 gflip/pnl/simplefb 仍显示正常。待同步 v4 DTS：旧 simple-framebuffer+display memory 与 GOP driver 不匹配，下一步生成 v5 GOP+timing 并移除 simplefb/旧 display memory。

> **2026-12-26 Display去sysfb/迁drm/mstar/实机验证（note 426）：** commit a1b2b19309da/2cf88b2b06b2/301f92a83544；驱动迁到 drm/mstar，去掉 drm_sysfb helper，标准 GEM DMA primary + display-timings connector + DRM fbdev，GOP binding/DTS 去 memory-region，DRM_MSTAR select VIDEOMODE_HELPERS。disp2 镜像 md5 99660ecb4e644bbcf3e6ccf971579b75（kernel #3）从 Android 安装成功，30s 回 Debian：GOP0 2GWIN，scaler 1920x1080->3840x2160，fb0 mstar-drmdrmfb，connector connected/enabled 1920x1080，无display error（eth0 MAC warning无关）。注意 #304 Debian initramfs 无 fcie/eMMC，boot-file 从 Debian安装无效，须从 Android 安装。当前 TV 运行 disp2。

> **2026-12-26 Display GOP驱动迁移（note 425）：** display-drm-kms worktree 已把 mstar_drm of_match 改为 mstar,m7642-gop，mstar_parse_fb 从 GOP memory-region+display-timings 取 fb/mode，固定 ARGB8888；DTS 删除 chosen/framebuffer，保留 display@1f200000 memory-region/display-timings。commit 3fcdc1259495+5280bd82ed45+636b12fe67ab。mstar_drm.o/DTB PASS；dt-validate display 无报错。尚未迁到 drm/mstar/去sysfb、未实机；TV #304 未变。

> **2026-12-26 Display GOP binding/DTS（note 424）：** display-drm-kms worktree 已加 mstar,m7642-gop binding 和 board panel(simple-panel 1920x1080)/display@1f200000 节点；commit 14f7209528e4+4380594e450a。DTB build PASS；dt-doc-validate PASS；dt-validate display 无报错（仅GPU/USB/EMAC既有warning+UART reg-shift）。当前 mstar_drm 仍匹配 simple-framebuffer；下一步迁驱动到 drm/mstar、panel mode、memory-region、DRM fbdev，pnl 留本地patch。TV #304 未变。

> **2026-12-26 Display DRM/KMS 重构设计（note 423）：** 新目标：display 按完整 DRM/KMS 上游化重构，gflip/pnl/fbdev 尽量上游，不能则本地 patch，功能覆盖不变。盘点：mstar_drm 1168行，已是 GOP KMS（plane/CRTC/connector/atomic/GEM DMA/fbdev）但匹配 simple-framebuffer、mode/fb来自 simplefb、无 panel/timing；mstar-gflip 866行 fbdev 平台驱动 mstar,m7642-gflip 无 binding；mstar-pnl 200行 module_init 硬编码 timing replay。已建 analysis/display-drm-kms worktree（690d917）。下一步 GOP binding/DTS + 驱动迁移；pnl timing 先本地 patch。当前 #304 未变。

> **2026-12-26 HDMI RX checkpoint（note 422）：** 当前#304，镜像md5 6da63e53949fb60063683689d2678d81，kernel git 690d917ef0db，TV de=1 port=0，无DIP帧；goal blocked rev12/roundsStarted137。已完成HPD/DDC/EDID、DIP函数层、CMA/SetBase0、DWIN sw_db、active/idle/after状态、pipe0确认、VOP基址、HDMI3 source/port分析。阻塞：mainline无VOP/MVOP显示输入驱动，vendor MVOP需board MMIO/OSAL/私有上下文；源选择未实现且单独写源寄存器不足。下一步确认HDMI1/HDMI3 source/port并继续VOP/MVOP。当前 #304。

> **2026-12-26 源切换寄存器差异（note 421）：** HDMI1 vs HDMI3：SCIP 52差、VOP 0差、HDMI RX 2差(0x1f000210:62e→23ee,0x1f001830:11→10)。补写HDMI3 SCIP+0x210/0x1830+clock123后dip_capture仍0 0；242c30=0,240664=0,CMA全0,de=1恢复。源选择是驱动缺口但非唯一阻塞，仍缺VOP/DIP启动。TV #304，goal active rev11。当前 #304。

> **2026-12-26 HDMI3 source/port（note 420）：** perf跟踪MDrv_XC_SetIP1SignalSource切源，采到x1=0xa,x2=2,x3=1（推测HDMI3 source=0xa,port2）；mainline port2+HPD de=0、port0 de=1；当前驱动无源选择，默认port0。需实现source0xa/port2的IP1/SCIP源选择并切HPD/EDID/de。已恢复port0 de=1。TV #304，goal active rev11。当前 #304。

> **2026-12-26 VOP基址确认（note 419）：** REG_DE_STABLE0=0x2e20c0 + HDMI_RIU 0x1f000000 = 0x1f2e20c0，确认VOP基址0x1f2e0000（之前候选正确）；写0x1f2e2638/263c/2838/283c=0x200仍不足。DE port0=1,port1/2/3=0；源切换驱动仍缺，HDMI3 source/port待确认。TV #304 de=1，无帧，goal active rev11。当前 #304。

> **2026-12-26 源/port状态（note 418）：** mainline hpd_port=0；DE: port0=1,port1/2/3=0；port sysfs只改HPD/EDID/de读取port，不设SCIP/IP1源。mainline下INPUT键4次DE不变，HDMI3 IR key not found；源切换需驱动实现。vendor入口MDrv_XC_SetIP1SignalSource(0x18fca8)->Hal_SC_ip_set_input_source、MApi_XC_SetInputSource(0x1c21f8)/MApi_XC_DIP_SetInputSource(0x11f5ec)/MDrv_XC_DWIN_SetInputSource(0x170bb0)/MDrv_HDMI_AssignSourceSelect(0x19a340)。HDMI3 source/port待确认。TV #304 de=1，无帧，goal active rev11。当前 #304。

> **2026-12-26 HDMI源切换缺口（note 417）：** 驱动mstar_hdmi_rx.c无任何SetInputSource/SetIP1SignalSource/HDMI3端口映射；只做init/HPD/EDID+DIP/SC/DWIN窗口/时钟/基址。Android MI_CAP帧因TV UI已切HDMI3；mainline测试脚本只抄Android HDMI3的0x1f260000 SCIP快照，驱动本身不切源。vendor入口MDrv_XC_SetIP1SignalSource(0x18fca8)->Hal_SC_ip_set_input_source；MApi_XC_SetInputSource(0x1c21f8)/MApi_XC_DIP_SetInputSource(0x11f5ec)/MDrv_XC_DWIN_SetInputSource(0x170bb0)/MDrv_HDMI_AssignSourceSelect(0x19a340)。HDMI3 source编码/port映射待确认。TV #304 de=1，goal active rev11。当前 #304。

> **2026-12-26 DIP pipe0确认（note 416）：** HAL SetWinProperty pipe为栈参数w20，x1非pipe；perf抓MDrv_XC_DIP_SetWinProperty x2=0、MDrv_XC_DIP_CaptureOneFrame x1=0，确认MI_CAP用pipe0；pipe1 DWIN global+20全0、0x267000 active有282非零但本次未用。mainline pipe0正确；无pipe bug。TV #304 de=1，仍无状态/帧，缺VOP/SC。goal active rev11。当前 #304。

> **2026-12-26 DIP时钟121/123（note 415）：** Android idle 0x1f201748=0（170MHz）、0x1f201764=0x121；mainline基线同0x121。此前配置写11c/11f改写bits2-4/5；按EnableCLK只OR bits0/1，测试0x123，dip_capture仍0 0；242c30=0,240664=0,0x1f201764=123,CMA全0,de=1，恢复。时钟值非缺口，仍缺VOP/SC/MVOP。TV #304 de=1，goal active rev11。当前 #304。

> **2026-12-26 VOP基址候选测试（note 414）：** Android /proc/iomem/device-tree无vop/mvop；MDrv_MVOP_SetMMIOMapBase经UtopiaIoctl注册board映射，[global+8]为ioremap虚拟0xffffff800a200000。按候选base 0x1f2e0000/0x1f000000写base+0x2000+0x638/63c/838/83c=0x200，dip_capture仍0 0、242c30=0、240664=0、CMA全0；de=1恢复。TV #304，goal active rev11。当前 #304。

> **2026-12-26 VOP/IPM捕获路径（note 413）：** 发现MApi_XC_ReadVOPData(0x17680c)->MApi_XC_Rerout_for_Capture_VOP_Data(0x1ade78)->Hal_SC_set_freezeimg/GetCurrentSetting/GetFramebufInfo/SetNewSetting/HAL_SC_set_IPM_capture_start；后者写UtopiaInstanceGetPrivate的[x1,#1032]bit15，依赖vendor SC私有上下文。还有MApi_XC_OP2VOPDESel_U2/SetVOPNBL_U2。当前DIP仍无状态/帧，缺VOP/SC输入。TV #304 de=1，goal active rev11。当前 #304。

> **2026-12-26 MVOP基址/c08时序（note 412）：** HAL_MVOP_Enable用global .bss+51da58，[global+8]=base；HAL_MVOP_RegSetBase只写传入基址；Android global=0xffffff80027f9a58,[+0]=0xffffff800ae01000(private),+8=0xffffff800a200000(ioremap VOP base)，mainline无MVOP上下文。0x266c08 Android idle/active=0x400，mainline驱动后0x90；vendor Cpature2也清0x700，trace EnableCaptureStream在Capture后设回，0x400非捕获前使能。TV #304 de=1，无帧，缺VOP/MVOP驱动。goal active rev11。当前 #304。

> **2026-12-26 VOP/MVOP缺口（note 411）：** vendor utpa2k有MDrv_MVOP_Enable_V2/SubEnable_V2/HAL_MVOP_Enable/Init；反汇编显示操作MVOP私有状态(+1592/1596/2104/2108等)和OSAL互斥，不是直接RIU；mainline无VOP驱动。DIP idle 0x242c30=7fc/active7f8/mainline0，所有可写状态已试仍0；缺VOP/SC显示输入。TV #304 de=1，无帧，goal active rev11。当前 #304。

> **2026-12-26 DIMode/PDNRMode性质（note 410）：** HAL_XC_DIP_SetDIMode(0x210530)/SetPDNRMode(0x2109d0)只改UtopiaResourceGetPrivate软件状态(+32/128/260/1584、855/856)，不写RIU硬件；MDrv_XC_DIP_Init链中DWIN函数为软件/信号量+sw_db，HAL Init硬件主要是SetOutputCapture（已实现）。故Init模式函数不会启动DIP引擎，缺VOP/SC显示输入。TV #304 de=1，goal active rev11。当前 #304。

> **2026-12-26 HAL_XC_DIP_Enable/0x267808（note 409）：** HAL_XC_DIP_Enable(0x210158)只由MDrv_XC_DIP_ConfigPipe_U2用于pipe2/3；根据DeviceOffset写0x266c08/0x267608/0x267808 |=0x400，pipe0不走。mainline 0x267808/7608/c08前为400，驱动后90；置位仍无帧。MDrv_XC_DIP_Init(0x171c80)完整链：DWIN DisableInputSource/init_swdb/Disable_IPM/EnableIPAutoCoast+HAL_XC_DIP_Init(0x210eb0,含SetOutputCapture/SetDIMode/SetPDNRMode)，mainline尚未移植。TV #304 de=1，goal active rev11。当前 #304。

> **2026-12-26 Android idle 0x240000+raw（note 408）：** idle 0x1f240000 276非零；idle-active 12差（含240604 idle4000/active2000、240608、240a0c、240a20），idle-mainline 236差。写idle 0x240全部2048word+after 0x266/242/260全窗口+CMA基址+clock11f，dip_raw仍0 0；242c30=0,240664=0,266980=3,CMA全0,de=1。active/idle状态都不能启动DIP，缺Init/Enable硬件序列及VOP/SC显示输入。TV #304 de=1，goal active rev11。当前 #304。

> **2026-12-26 0x240000窗口+raw全量状态（note 407）：** Android active 0x1f240000窗口275非零、mainline差235；新增dip_raw(仅SWReset/Cpature2/轮询)提交690d917ef0db，镜像md5 6da63e53949fb60063683689d2678d81 #304。写入active 0x240全部2048 word+after SetWinProperty 0x266/242/260全窗口+CMA基址+clock11f，dip_raw仍0 0；242c30=0,240664=0,266980=3,CMA全0,de=1。说明不是缺可写寄存器，而是DIP引擎启动/显示输入缺失。TV #304 de=1，goal active rev11。当前 #304。

> **2026-12-26 HAL SetWinProperty after状态（note 406）：** Android perf得instance, xc_callwin调用HAL_XC_DIP_SetWinProperty(g_done=1)；与active对比266000 47差、242000 21差、260000 22差；代表值266810=1/814=8004/820=1/824=8002/980=3/984=1/9fc=6004/c08=488/c0c=800/c20=fe/242c30=7fc。把86个after差异写mainline后242c30仍0、240664=0、de=1，恢复。说明242c30是DIP硬件状态不是配置，DIP仍缺VOP/SC显示输入或Init/Enable启动。TV #302 de=1，goal active rev11。当前 #302。

> **2026-12-26 4K DWIN+11f组合（note 405）：** 驱动恢复4K DWIN(0x988=f00,0x990=870)提交bb5b5692077e，镜像md5 c2fee62d86855e2c0ced700f4ceca587 #302；fcie wait/mount/bind/preflight/boot-file安装成功。配置clock=11f后dip_capture仍0 0；c40/44/cc0/cc4正确；266980=3等4K值；CMA0x9c100000全0；de=1。4K/1080p×11c/11f四组合均无帧。缺口SetWinProperty/Init/VOP SC/DWIN输入路径。TV #302 de=1，goal active rev11。当前 #302。

> **2026-12-26 GetIntrStatus地址复核（note 404）：** HAL_XC_DIP_GetIntrStatus pipe0确为0x1f240664（data+d0d80+16=0x120332 → ×2）；Android active 0x1f242c30=0x7f8是另一个DIP pipe/status，不是轮询寄存器。mainline 0x240664=0、0x242c30=0，DIP仍未运行。TV #300 de=1，driver CMA/SetBase0/DWIN sw_db/1080p窗口已实现，dip_capture 0 0、CMA全0。缺口SetWinProperty/Init/VOP SC/DWIN输入路径。goal active rev11。当前 #300。

> **2026-12-26 DIP时钟11f对照/EnableCLK反汇编（note 403）：** Hal_SC_EnableCLK_for_DIP(0x223778)只写0x1f201764 byte的bit0/1（enable OR2/OR1，disable清）；MDrv/MApi仅包装，无其它时钟寄存器。当前#300驱动+DWIN配置下把clock从11c改11f，dip_capture仍0 0；c40/44/cc0/cc4/DWIN值正确，CMA0x9c100000全0，de=1。剩余SetWinProperty/Init/VOP SC/DWIN输入路径。TV #300 de=1，goal active rev11。当前 #300。

> **2026-12-26 DWIN 1080p状态对照（note 402）：** Android DWIN状态4K(0x988=f00,0x990=870)；Unicorn按mainline显示1920x1080重跑只改0x988=780,0x990=438；驱动提交8950c6b89a96，镜像md5 65dc0e24fc623f628fb43b7ddf1086d6 #300，preflight/boot-file安装成功。dip_capture仍0 0；c40/44/cc0/cc4正确；266988=780,990=438；CMA0x9c100000全0；de=1。4K/1080p皆无帧，缺口仍是SetWinProperty/Init/VOP SC/DWIN输入路径。当前 #300，goal active rev11。当前 #300。

> **2026-12-26 Unicorn DWIN sw_db + 驱动（note 401）：** Unicorn执行Hal_SC_DWIN_sw_db(0x2015a0)得到9条写序列：266810=1,814=8002,820=1,824=8002,980|=3,984=1,988=f00,98c=1,990=870。驱动提交e0b40e6a9f08加入mstar_dip_dwin_sw_db，顺序SetOutputCapture→EnableIntr→DWIN→SetBase0→SetMiuSel→WriteReqNum→SetWinProperty1→Clear/Enable→SWReset→Cpature2。镜像md5 cf731e03daa2d6de4ee71568dfd50cb1 #298；fcie异步需等p26出现后mount/bind，boot-file安装成功。dip_capture返回0 0；c40=8000/04e0,cc0=bf48/84e0,266980=3等，CMA0x9c100000全0,de=1。仍无DIP状态/帧。当前 #298，下一步SetWinProperty/Init上游DWIN set_*。当前 #298。

> **2026-12-26 DWIN状态/Unicorn（note 400）：** 正确通过literal utpa2k+0x1728c8（.bss+4234b8）读DWIN全局，不是模块基址+0x4234b8。pipe0 20字节：q0=0x087000000f000000,q1=0x8002000180020001,q2=0x1e00200,q3=0；字段+0=0,+2=f00,+4=0,+6=870,+8=1,+a=8002,+c=1,+e=8002,+10=200,+12=1e0。已建workspace venv unicorn2.1.4/capstone5.0.7，准备仿真Hal_SC_DWIN_sw_db记录写序列。TV #296 de=1，driver CMA/SetBase0已验证，无帧；goal active rev11。当前 #296。

> **2026-12-26 选项1恢复/DWIN捕获窗口状态（note 399）：** goal blocked→active rev11。MDrv_XC_DWIN_set_capture_window(instance,pipe)只从UtopiaResourceGetPrivate窗口状态读state+8/10/12/14/16，写全局DWIN capture window（dwin+0/2/4/6，pipe*20），不写硬件；硬件刷新仍由sw_db→Hal_SC_DWIN_sw_db(0xddc)。需完整移植DIP_WINDOW资源状态/DWIN软件状态/set_prescaling_ratio/set_fetch_number_limit/set_capture_window/sw_db/Hal_SC_DWIN_sw_db。TV #296 de=1，driver CMA/SetBase0已验证，无帧。当前 #296。

> **2026-12-26 SetWindow参数/DWIN依赖（note 398）：** MDrv_XC_DIP_SetWindow(x0=instance,x1=DIP_WINDOW*,w3=pipe)读[x1+48/49/51]，写UtopiaResourceGetPrivate的软件状态后调 DWIN set_prescaling_ratio/set_fetch_number_limit/set_capture_window/sw_db，sw_db→Hal_SC_DWIN_sw_db(0xddc)。mainline无Hal_SC_DWIN/DWIN/UtopiaResource/DIP_WINDOW/VOP/SC输入实现。DWIN寄存器active=0，不能仅快照。TV #296 de=1，driver CMA/SetBase0已验证，无帧；goal active rev9。下一步继续移植DWIN窗口链并接入SetWindow。当前 #296。

> **2026-12-26 DWIN窗口瞬态（note 397）：** Android active/idle 的0x2660980/990/9a0/9b0/9c0皆0；Hal_SC_DWIN_sw_db pipe0路径会写2660980|=3等。mainline配置后单写2660980|=3再dip_capture仍0 0、de=1，恢复。证明必须完整执行SetWindow→DWIN sw_db(0xddc)窗口流，不能只补active或单个控制位。TV #296 de=1，driver CMA0x9c100000/SetBase0已验证，fcie未自动加载，无帧。下一步移植MDrv_XC_DIP_SetWindow/DWIN窗口结构。当前 #296。

> **2026-12-26 DIP SetWindow/DWIN链（note 396）：** MDrv_XC_DIP_SetWindow调用HAL_XC_DIP_2P_Width_Check、DWIN set_prescaling_ratio(0x514)/set_fetch_number_limit(0xc8)/set_capture_window(0x140)/sw_db(0x74)；sw_db→Hal_SC_DWIN_sw_db(0xddc)为实际DB硬件更新。HAL_XC_DIP_SetWinProperty(0x6fa0)仍未执行；仅DIP端函数不足，DIP状态0。当前TV #296 de=1，driver CMA0x9c100000/SetBase0已验证，fcie未自动加载，无帧。下一步移植DWIN/SC窗口链再接入SetWindow/SetWinProperty。当前 #296。

> **2026-12-26 SetBase0偏移修正/驱动CMA实机验证（note 395）：** SetBase0错写0x2660c40改为0x266c40，内核提交a5532737d4b7；构建md5 73fdfc90f7ea9c779815617c78179f1f #296。boot-file.sh新增Debian ssh-cat fallback(16e1de3)，preflight PASS，标准boot-file安装成功（BCB/电源循环，无sysrq），30s回Debian；dmesg DIP CMA pa=0x9c100000，de=1。dip_capture(不加载cma_probe)返回0 0，driver写入c40/c44=8000/04e0、cc0/cc4=bf48/84e0，恢复后de2=1，无帧。当前 #296；Init/SetWindow/SetWinProperty仍未接入。当前 #296。

> **2026-12-26 DIP SetBase0+驱动CMA（note 394）：** mstar_hdmi_rx.c 增加1MB coherent CMA（x2=PA+0x7e900）和 pipe0 SetBase0：c40/c44=x1/0x20低/高，c9c0/c4=0，cc0/cc4=x2/0x20低/(高&7fff|8000)，并接入 dip_capture 函数流；内核提交50e5550b658b，目标文件编译通过。当前TV #292停住未刷；fcie已加载，eMMC可见，misc=/dev/mmcblk0p6(8MiB)首64字节全0；cma_probe loaded PA=0x9c100000；de=1无帧。下一步构建#293，从mainline挂p26替换our.img，写boot-recovery到p6重启recovery验证。当前 #292。

> **2026-12-26 DIP函数流镜像#292实测（note 393）：** 内核 f24bee9950c9 构建 out/m7642-base007ns.img md5 deb2c78a9b5abea387a03fc5d57fad4a；电视断电恢复进Android后手动adb推送/复制到/data/local/root/boot/our.img并reboot recovery，启动 Linux #292，de=1 hpd=1 hpd_en=1，dip_capture存在。加载cma_probe+配置后调用driver dip_capture，返回“0 0”，CMA nz32=0，de=1，恢复后de2=1；无hang无帧。ws.sh verify首次未装成（ADB窗口不足）；mainline有eMMC需insmod mstar-fcie.ko，下次可直接换p26的 /local/root/boot/our.img。Init/SetWindow/SetWinProperty/SetBase0仍未接入。当前 #292；另 insmod /lib/modules/7.4.0+/mstar-fcie.ko 已验证 eMMC(mmclk0 26分区，de=1)。

> **2026-12-26 DIP函数流层进驱动（note 392）：** mstar_hdmi_rx.c 增加 pipe0 DIP 函数实现（GetIntrStatus/EnableIntr/ClearIntr/SetOutputCapture/SWReset/SetMiuSel/WriteReqNum480,0/SetWinProperty1/Cpature2/CaptureOneFrame）和 dip_capture sysfs，全部16-bit RMW、按反汇编顺序；内核提交 f24bee9950c9，目标文件编译通过。Init/SetWindow/SetWinProperty/SetBase0 未接入，新镜像未构建/刷入。当前运行仍 #290 de=1，cma_probe loaded PA=0x9c100000，无帧。下一步打包刷机验证sysfs/DE后继续函数流。当前 #290。

> **2026-12-26 DIP函数执行顺序修正（note 391）：** 停止零散补瞬态，按trace重排：SetMiuSel/SetBase0→SetWinProperty(WriteReqNum 480,0→SetWinProperty1)→SetOutputCapture→EnableIntr/ClearIntr→SWReset(无延时置/清bit0)→Cpature2→轮询。确认 HAL_SetOutputCapture pipe0 outcap0: 0x261f5c|=800, 0x2669fc=(old&3fff)|8000；EnableIntr helper0x1fe300读266c20后按mask/enable写低字节；ClearIntr写266c24低字节；CaptureOneFrame成功用status作ClearIntr mask；SWReset无DelayTask；0x267c14不是厂商写点。修正脚本后仍poll0、CMA nz32=0、状态0、de=1，恢复。下步将Init/SetWindow/SetWinProperty完整函数流接入mainline驱动。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 DIP时钟0x11c与SetWinProperty控制位（note 390）：** 已有Android日志sc-201750实测 0x1f201750=1810,754=4,758=110,75c=108,760=0,764=11c,768=10,76c=0；此前mainline一直写764=11f（多bit0/1）。改成11c并补齐750窗口其余值后，在含SetBase0双CMA、SetMiuSel26fe44、WriteReqNum0e/3c、SetWinProperty1 d80=1e0/d84=0、精确Cpature2、触发267c14=2的最全序列上仍poll0、CMA nz32=0、状态0、de=1，恢复。SetWinProperty自身有451条strh及对2669fc/9f0/c08的条件位写未执行。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 SetWinProperty1/IMI_ENABLE（note 389）：** MDrv末尾调 HAL_SetWinProperty1(inst,x1=窗口宽,w2=pipe0)；pipe0写 0x1f2660d80=low16=0x1e0、0x1f2660d84=high16=0；Android active二者均0→瞬态。HAL_XC_DIP_IMI_ENABLE仅printk无硬件写。将d80=1e0/d84=0加入含SetBase0双CMA、SetMiuSel26fe44、WriteReqNum 0e/3c(SWReset前后)、精确Cpature2、触发0x267c14=2的序列，仍poll0、CMA nz32=0、状态0、de=1，恢复。剩余HAL_SetWinProperty其余有序写+显示/VOP输入+DIP/DMA/MPool。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 DIP格式索引与WriteReqNum值实测（note 388）：** Android [x19+0x348]=2（非6），表索引2→w22=4，重算 _HAL_XC_DIP_Write_ReqNum(480,0) 写 0x2660df8低7=0x0e、0x2660dbc低7=0x3c（旧0x20/0x07错）。在精确Cpature2分支+SetBase0双CMA基址+SetMiuSel 26fe44+SC窗口对齐上，分别测试SWReset前写、SWReset前后各写、再加0x267c14=2触发；均poll0、CMA nz32=0、状态0、de=1，已恢复。下一步执行SetWinProperty/SetWinProperty1完整有序写并确认VOP/XC显示输入路径。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 WriteReqNum 实际参数（note 387）：** HAL_XC_DIP_SetWinProperty 6处调用 _HAL_XC_DIP_Write_ReqNum；perf实测入口 x1=0x1e0(480),x2=0，对应调用点0x214c28（非2145e8的480,2），x4/x5为残留。_HAL_XC_DIP_Write_ReqNum prologue w23=w1,w20=w2，w20=0走1fe638，按宽度/16计算并写多个0x266/267字段及软件[+502/+532]，具体路径尚未映射。TV mainline #290 de=1，cma_probe loaded PA=0x9c100000，无帧。下一步沿214c28映射Write_ReqNum完整写序列并执行后再Cpature2。当前 #290。

> **2026-12-26 Android软件分支字段/精确Cpature2（note 386）：** xc_memread实测 x19=0xffffff8002702b68, [x19+0x328]=0, [x19+0x356]=0, g_bSWDSGenScenario=0. Cpature2 pipe0实际路径：0x2669f0|8000, c08清bits8-10, c0c|100/200, ca4|ff；不写2669b8/267808/26780c/267c14。SetBase0双基址x1→c40/44,x2→cc0/cc4；SetMiuSel写0x1f26fe44 bit800并清c08 bit2000/c1c bit8000。mainline完整对齐+双CMA基址(8000/04e0,bf48/84e0)+26fe44 bit800+精确分支序列(SWReset后)仍poll0、状态0、CMA nz32=0、ca4/c0c bit200被清、de=1，恢复。下一步按trace执行SetWinProperty完整有序路径(SetMiuSel→SetBase0→Mux→SetMux→SetWinProperty→Write_ReqNum→SetWinProperty1→IMI_ENABLE)再Cpature2。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 SCIP窗口/SetBase0双基址/精确Cpature2顺序（note 385）：** probeRW抓Android 0x1f260000 home/HDMI3/active（74差/3active，0x260608不变）。mainline基线→active差异0x266000 133、0x242000 55、0x260000 91，共279；0x667000 active 10非零，0x133/607/067全0。SetBase0反汇编：x1→0x266c40/44，x2→0x266cc0/cc4（high|0x8000）；active四者全0。为CMA设x1=0x9c100000/0x20 (c40=8000,c44=04e0)、x2=0x9c17e900/0x20 (cc0=bf48,cc4=84e0)。按SWReset→0x2669f0|8000、0x2669b8|800、0x266c0c|100/200、0x266ca4|ff 顺序执行并轮询：poll0、CMA nz32=0、状态0、ca4与c0c bit200被清、de=1，恢复。下一步执行SetWindow/SetWinProperty/OutputCapture/EnableCaptureStream完整有序路径或验证DMA/IOMMU/显示链路。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 DIP 时序复核（note 384）：** 用户指出寄存器/内存对齐不够，有时序。反汇明确 MDrv_CaptureOneFrame: SWReset→CpatureOneFrame2→最多100次GetIntrStatus/Delay(1)/ClearIntr；之前 max2 把 stream 位写在 SWReset 前。改为 config/align→SWReset→1ms→Cpature2候选位→触发→100×poll；结果仍 poll0、CMA nz32=0、c08=0x400/c0c=0x110/267808=0x400（写高位被清）、状态0、de=1，恢复。结论：顺序问题确认但候选位不等于完整 CpatureOneFrame2 pipe0 有序RMW序列；下一步逐条执行该函数 pipe0 完整写序列。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 SC IP 窗口对照与完整 DIP active 对齐（note 383）：** 抓 Android `0x1f260000` home/HDMI3/active三态（home→HDMI3 74处、active 3处变化），确认0x1f260608不变。读mainline基线对比Android active：0x1f266000 133差、0x1f242000 55差、0x1f260000 91差，共279；另0x1f667000 active 10个非零、0x1f133/607/067全0。max2脚本保存/写279差+0x667000十值+输出捕获/stream位+EnableIntr/ClearIntr+SWReset脉冲+0x1f267c14=2后，poll全0、CMA nz32=0、状态寄存器全0、de=1；恢复后de=1。结论：DIP/显示捕获链路在mainline未完整启动，缺VOP/SC/XC/MI_DISP/VSS/MI_CAP栈；阻塞条件连续多轮不变，拟报blocked。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 SC IP helper 与 SetIP1 参数（note 382）：** SetIP1 0x17..0x1b HDMI 分支调 GetHdmiSyncMode、Mux_GetHDMIPort、HDMI_GetSourceVersion、DE_Mode_Glitch、sync_reference_edge、de_only_mode、post_glitch_removal；公共块 Hal_SC_ip_set_input_source(w1=w27,w2=w26,w3=w25,w4=w24,w5=index)，sync!=0→w27=4,w25=1，sync=0→w27=7,w25=7，w24/w26 未显式初始化（候选0x104/0x707不可靠）。0x10..0x13 ADC路径不写ip_source；0x1d..0x21→0x5；0x28/0x2b→0x3。各SC IP helper均多寄存器RMW（0x130xxx/0x201xxx/0x260xxx），非单寄存器。mainline 0x470/0x5/0x104/0x707均无帧、CMA nz32=0、状态0、de=1。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 SetIP1SignalSource HDMI 分组与 SC 输入源候选实测（note 381）：** 0x17..0x1b 为 HDMI 专用分支（GetHdmiSyncMode/Mux_GetHDMIPort/HDMI_GetSourceVersion + SC IP 设置），公共块调 Hal_SC_ip_set_input_source(w1=w27,w2=w26,w3=w25,w4=w24,w5=index)，sync!=0→w27=4,w25=1，sync=0→w27=7,w25=7，w24/w26未显式初始化；0x1d..0x21 默认分支值0x5；0x10..0x13 ADC路径。mainline 在完整DIP序列中测试 0x1f260608=0x470/0x5/0x104/0x707 均 poll全0、CMA nz32=0、de=1，均恢复。单写SC输入源不足，需完整SetIP1/SC IP/FSSSource与DIP init。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 SetIP1SignalSource HDMI 路径与 SC 输入源值 0x5（note 380）：** MApi_XC_SetInputSource_U2 调 MDrv_XC_SetIP1SignalSource(source=w20,index=w2,w3=0)。source 分支：HDMI组0x1d..0x21走默认1901fc，调 Hal_SC_ip_set_input_source(w1=5,w2=0,w3=0,w4=0,w5=index)→SC输入源 0x1f260608 mask0xf888 value0x5；非HDMI特殊源1c2088路径为0x470。mainline在完整DIP/SC/DVI/EXT序列中 RMW 0x1f260608=(old&0x777)|0x5，仍 poll全0、CMA nz32=0、状态0、de=1，已恢复。仍缺 SetIP1后续SC IP/FSSSource 与 DIP init。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 XC 输入源寄存器（note 379）：** MApi_XC_SetInputSource→UtopiaIoctl cmd0x17→U2(0x1c1810) 完整切换：MDrv_XC_SetIP1SignalSource/SetFSSSource、MHal_XC_SetOfflineSource、多个Hal_SC_ip_set_*、ADC_SourceSwitch、Hal_SC_ip_set_input_source。一般source(非0x10..0x13)调用 w1=0,w2=7,w3=0,w4=1,w5=2→组合0x470，写物理 0x1f260608 mask0xf888（(0x130304*2)+0x1f000000）。mainline RMW 0x1f260608=(old&0x777)|0x470 配合完整DIP序列仍 poll0、CMA nz32=0、状态0、de=1，已恢复。单寄存器不足，需完整 SetIP1SignalSource/SetFSSSource/SC IP 设置与 DIP init。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 SC mux/EXT DVI端口测试（note 378）：** mainline 只有 mstar_hdmi_rx+mstar_drm，无VOP/SC/XC/MI_DISP/VSS；DE-stable=1。反汇编确认 set_dipwin_ip_mux: 0x205c08高nibble=w1,0x201764 bits2-5=w2；mainwin同。MHal_XC_SetDviMux EXT 0xdf30→物理0x1f67be60低6位=port|(port<<2)，HDMI3 port3→0x0f；此前未写。mainline完整DIP序列追加 0x1f67be60低6位=0x0f 后仍 poll0、CMA nz32=0、状态0、de=1，已恢复。SC/port已补，缺 VOP/XC输入路由+DIP pipe/clock初始化。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 CpatureOneFrame2 pipe0 路径（note 377）：** 全局index4→203704→2038f0→203f48→[x19+808]分支；!=1→203928，DeviceOffset<=0x34 时 0x1f2669f0|=0x8000；==1走SC 0x1334f8 helper。公共2035bc：[x19+854]!=0 时 0x1f2669b8|=0x800；203638/20382c 对 0x1f266c08 bits8-10清零（w22=0），并依字段条件 RMW 0x1f266c0c bits0x100/0x200。解释了静态猜位不可靠。之前补 0x1f2669f0=0x8000、0x1f266c08=0x700 后 poll0、CMA nz32=0、c0c读回0x110、de=1；已恢复。TV #290，cma_probe loaded PA=0x9c100000。下一步提取完整2035bc->203638->2036xx/20382c序列映射软件状态。当前 #290。

> **2026-12-26 EnableCaptureStream pipe0 写点实测（note 376）：** MDrv w1=enable,w2=pipe；pipe0 global index4→21363c；enable=1→2137b4→pipe0→213c90→w20==4→21404c。路径发现 0x1f2669f0 bit0x8000、0x1f2669b8 bit0x800、0x1f266c08 bits8-10=0x300(+bit0x400=0x700)，另受 utpa2k软件状态/SC辅助寄存器分支。mainline 补 0x1f2669f0=0x8000、0x1f266c08=0x700 后仍 poll全0、CMA nz32=0、de=1；全恢复。结论：静态位不足，下一步提取 HAL_XC_DIP_CpatureOneFrame2 pipe0 启动写序列按序执行。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 SetOutputCapture/EnableCaptureStream 候选位实测（note 375）：** 补 `0x1f261f5c bit0x800`、`0x1f2669fc bit0x8000`；加 `0x1f267808=0x700`、`0x1f266c0c=0x310`（读回0x110，bit0x200被清）、`0x1f26780c=0x110`、`0x1f2669b8=0x800`；配合 EnableIntr 0x1f266c20=0xff、ClearIntr 0x1f266c24=0xff、SWReset 脉冲、触发0x267c14=2；轮询0x1f240664 100次全0；CMA nz32=0、de=1、恢复。仍是静态猜位不足，需提取 EnableCaptureStream/Init pipe0完整写序列。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 DIP 中断寄存器实测（note 374）：** GetIntrStatus pipe0 读 `_XC_RIU_BASE+0x240664`（.data+d0d80+16=0x120332*2），EnableIntr 写 0x1f266c20，ClearIntr 写 0x1f266c24。mainline 设 enable0xff/clear0xff、SWReset 0x1f2669fc 脉冲、触发0x267c14=2，轮询0x1f240664 100次全0；CMA nz32=0、de=1；恢复后de=1。地址对，缺 DIP Init/Cpature2 完整写序列。TV #290，cma_probe loaded PA=0x9c100000。当前 #290。

> **2026-12-26 DIP 中断函数反汇编（note 373）：** GetIntrStatus(pipe0)读内部缓存[x1+852]，否则经 utpa2k 全局/P[203540]字段+_XC_RIU_BASE 取硬件状态并缓存；ClearIntr/EnableIntr 通过 0x3610/0x3b10 等 SC 辅助写，EnableIntr 用 [global]<<8+0x133610 0xff 掩码。完整链 SWReset→Cpature2→最多100次 GetIntrStatus/Delay(1)/ClearIntr，另需 EnableIntr/EnableCaptureStream。之前mainline缺EnableIntr/poll/clear与Cpature2写序列。TV #290 de=1，cma_probe未加载，无帧。下一步反汇编 EnableIntr/GetIntrStatus 全局字段并提取 pipe0 写序列。当前 #290。

> **2026-12-26 DIP 捕获完整时序（note 372）：** 反汇编 MDrv_XC_DIP_CaptureOneFrame：SWReset→CpatureOneFrame2→最多100次 GetIntrStatus/延时1/ClearIntr；之前 mainline 只写触发位，缺完整轮询/清中断与 Cpature2 写序列。调用 SetBase0(x1=0x26b3a000) 后 0x1f266c40/44=0x9d00/0x0135（PA/0x20），确认地址算法正确。TV #290 de=1，cma_probe未加载，无帧。下一步从 HAL_XC_DIP_CpatureOneFrame2 提取 pipe0 写序列并补齐完整捕获流程。当前 #290。

> **2026-12-26 CaptureOneFrame x2 内存 dump（note 371）：** x2=0xffffffc043bc4e80；64qword 显示 __param/.rodata/模块指针等元数据，不是DIP窗口/帧几何; 无法还原。TV恢复 #290 de=1，cma_probe未加载，无帧。下一步用模块 ioremap DIP RIU 搜索 0x26b3a000/480/270 定位捕获目标，或抓 SetWinProperty全部参数。当前 #290。

> **2026-12-26 捕获上下文前4 qword（note 370）：** MDrv_XC_DIP_CaptureOneFrame x2=0xffffffc022908e80；memread 读 v0=0x300000000, v1-v3=0，未含帧PA/窗口; 需读更多偏移或抓 SetWinProperty全部参数。TV #290 de=1，cma_probe未加载，无帧。下一步继续 perf/模块还原 DIP capture 序列。当前 #290。

> **2026-12-26 perf 捕获函数参数（note 369）：** HAL_XC_DIP_CpatureOneFrame2 x1=0(pipe0),x2=0,x3=0xffffff8001246100,x6=0xffffffc06ac00000；MDrv_XC_DIP_CaptureOneFrame x1=0(pipe0),x2=0xffffffc03475e680(context),x3=0xffffff8001246100。确认MI_CAP用pipe0，SetBase0走pipe0分支。TV #290 de=1，cma_probe未加载，无帧。下一步同boot读取x2结构。当前 #290。

> **2026-12-26 SetBase0 内部 strh 断点未命中（note 368）：** perf 在 base+0x2090b8 设指令断点，opened 4 CPUs、samples=0；入口断点可命中（x1=0x26b3a000,x2=0x26bb8900,x3=0）。无法确认最终写寄存器/值；可能其他分支或内部指令断点不触发。TV 恢复 #290 de=1，cma_probe未加载，无帧。下一步 perf 抓 CpatureOneFrame2/CaptureOneFrame 入口参数。当前 #290。

> **2026-12-26 MDrv_SetWindow 指针读取（note 367）：** perf x1=0xffffffc01bdaa084；memread 读前4qword：v0=0x753a725fffffffc0，v1..v3 ASCII "nlabTrustwave_Global_ECC"；不是直接几何/帧地址字段，x1可能名字字符串或结构带名。已确认 SetBase0 PA、SetMux 7/1c、SetWinProperty 480x270、SetOutputCapture enable。TV #290 de=1，cma_probe未加载，无帧。下一步 dump更多/抓SetWinProperty全部参数。当前 #290。

> **2026-12-26 perf SetMux 参数（note 366）：** HAL_XC_DIP_SetMux x1=7(source)、x2=0x1c(dest)、x3=0；对应 0x1f205c08 高nibble=7、0x1f201764 bits2-5=0x1c，与 Android 0x77/0x11c 一致。汇总 SetBase0 x1=0x26b3a000 PA、SetWinProperty 480x270、SetOutputCapture enable; MDrv_SetWindow x1=window struct。SC mux/PA/窗口已确认，mainline 无帧仍需完整窗口寄存器/捕获序列。TV #290 de=1，cma_probe未加载。当前 #290。

> **2026-12-26 perf DIP 窗口参数（note 365）：** 扩展perf采样x0-x7。SetWinProperty x1=1,x2/x3=0x1e0(480),x4=0x10e(270),x5=0x1fa40(129600),x6=6；SetOutputCapture x1=1,x2=0,x4=0xffffff8002701348；MDrv_SetWindow x1=0xffffffc064052804(struct),x2=0x3d,x6=...2841；SetBase0 x1=0x26b3a000 PA,x2=0x26bb8900。SetMux 参数未抓到（输出截断）。TV 已恢复 #290 de=1，cma_probe未加载，无帧。需单独抓SetMux及同boot读取window结构。当前 #290。

> **2026-12-26 perf 断点抓到 SetBase0 参数（note 364）：** Android system-wide perf HW breakpoint 成功；HAL_XC_DIP_SetBase0 x0=0xffffffc04aaf3800, x1=0x26b3a000(帧PA), x2=0x26bb8900, x3=0；证明 x1 是帧物理地址，不是BA/IOMMU。perf_event_paranoid=3 root仍可开。TV已恢复 #290 de=1，cma_probe未加载，无帧。下一步用perf抓 SetMux/SetWinProperty/SetOutputCapture 参数。当前 #290。

> **2026-12-26 模块 ftrace_ops 未触发（note 363）：** xc_ftrace/xc_ftrace2 通过 kallsyms 解析 register_ftrace_function/ftrace_set_filter_ip，err=0，hook SetBase0(base+0x208ff8)/CpatureOneFrame2(base+0x203550)，ftrace_enabled=1、current_tracer=function、MI_CAP成功，但两 hook count=0、x1/x2/x3=0。无法抓 args。TV 恢复 mainline #290 de=1，cma_probe 未加载。当前 #290。

> **2026-12-26 DIP MPool BA 假设（note 362）：** CMA PA=0x9c100000，BA假设0xbc100000/0x20=0x5e08000（低8000高5e0）；写 1f667038/3c/98/9c、1f266c40/44、1f266e40/e44、1f267040/44 为 BA 值，配合 idle/active、DVI/SC、clock、触发0x267c14=2；CMA nz32仍0、DIP状态0、de=1；恢复 de=1。简单BA映射+候选寄存器不足。当前 #290，cma_probe loaded。

> **2026-12-26 XC 全局实测（note 361）：** Android 读数：_XC_Device_Offset=0、_XC_RIU_BASE=0xffffff800a000000、literal地址0xffffff80026ffbe8；utpa2k base 0xffffff800112c000（随boot变）。SetBase0 offset0对应 0x1f266c40/44，已测无帧，故基址非唯一障碍；更可能是完整 CpatureOneFrame2 序列或 MPool/IOMMU/CMA 目标地址。TV 已恢复 mainline #290 de=1，cma_probe 未加载，无帧。当前 #290。

> **2026-12-26 utpa2k 运行基址与 literal（note 360）：** Android kptr=0，utpa2k text=0xffffff800112e000、.bss=0xffffff80022de000（随 boot 变化）。xc_read 用 base 读重定位 literal：text0=0x910003fda9ba7bfd，lit738=0xffffff8002701348，lit740=0xffffff8002701be8(_XC_Device_Offset)，lit748=0xffffff8002702ee0(_XC_RIU_BASE)。xc_read3 参数缺失未读到值；TV 已恢复 #290 de=1，cma_probe 未加载。下一步最小模块读这两个地址值。当前 #290。

> **2026-12-26 Android 无 /dev/mem、无 kcore（note 359）：** Android /dev/mem 不存在；CONFIG_PROC_KCORE 未启用；CONFIG_STRICT_DEVMEM 未启用但无接口；kallsyms 目标地址0。无法读模块 BSS _XC_Device_Offset；需 perf breakpoint/Android内核模块/ftrace MPool。TV #290 de=1，cma_probe 已重载 PA=0x9c100000，nz32=0，无帧。当前 #290。

> **2026-12-26 DIP 可能依赖 MPool/IOMMU（note 358）：** mainline 无 MStar DIP/MPool/MMA 驱动；通用 IOMMU 仅默认 translated，/sys/class/iommu 空。MI_CAP 使用 MI_OS_AllocateIommuMemory/MPool，DIP 目标可能为 BA/IOMMU 地址，非 CMA PA；此前 0x667038/0x266c40 候选无效可能因此。cma_probe loaded PA=0x9c100000，TV #290 de=1，无帧。下一步反推 MPool/IOMMU 映射或 PA 模式。当前 #290。

> **2026-12-26 DIP SetBase0 候选窗口测试（note 357）：** mainline/CMA PA0x9c100000；追加候选 1f266c40/44、1f266e40/e44、1f267040/44=0x8000/0x4e0，配合 DIP idle/active、HDMI3 DVI/SC、clock 和 0x267c14=2；CMA nz32仍0、DIP状态0、de=1；恢复后de=1。候选offset不适用或触发序列不完整。当前 #290 de=1，cma_probe loaded。

> **2026-12-26 DIP SetBase0 运行时 offset（note 356）：** Android kptr_restrict=2/echo无效，/proc/kcore不存在；.bss VA=0xffffff80022dc000；kallsyms 可见 HAL_XC_DIP_SetBase0=0xffffff8001334ff8。_XC_Device_Offset/_XC_RIU_BASE 均为 BSS，运行时值；SetBase0 最终地址取决于它，候选 offset0→0x1f266c40/44（Android active 为0）。cma_probe 已重载 PA=0x9c100000，nz32=0，de=1。当前 #290。

> **2026-12-26 DIP 捕获缓冲区地址纠正（note 355）：** MI_CAP ftrace 中无 HAL_XC_DIP_SetBuffer；Android 0x1f667038/3c/98/9c idle/active 均0；0x1f133/607/067 全0；帧地址未出现在 DIP 快照。故此前 CMA 地址写 0x667038 无效，非正确目标；捕获目标由 SetWindow→SetBase0 / SetDIPRProperty（+MPool/MMA）设置。需解析 SetBase0 实际 0x133xxx 窗口/SetDIPRProperty 地址寄存器。TV #290 de=1，cma_probe 已加载 PA=0x9c100000，无帧。当前 #290。

> **2026-12-26 DIP 窗口/路由 HAL（note 354）：** HAL_XC_DIP_SetMux(w3=0) 写 0x1f205c08=(old&0xf)|(w1<<4)、0x1f201764=(old&0xffc3)|(w2&0x3c)；SetMiuSel 写 0x26fe44 bit0x800、清 0x266c08 bit0x2000、0x266c1c bit0x8000；SetBase0 将窗口基址/0x20 写 0x133xxx 窗口；SetY2R bit0x800、SetRGBSwap bit0x2000；IMI_ENABLE仅printk。cma_probe 已重载 PA=0x9c100000、nz32=0，de=1。下一步模拟 SetWindow/SetMux/CpatureOneFrame2 并轮询。当前 #290。

> **2026-12-26 Android MIT_CAP DIP ftrace（note 353）：** function tracer+filter *DIP* 抓到 171 条；MI_CAP_CaptureStart→MApi_XC_DIP_InitByDIP→DIPIoctl→MDrv_XC_DIP_Init/HAL_XC_DIP_Init/SetOutputCapture；EnableIntr/SetInterlaceWrite/SetSourceScanType/SetOutputDataFmt/EnableY2R/R2Y/SetAlpha/SwapRGB/SetDIPWinProperty/SetWindow(SetMiuSel,SetBase0,MuxDispatch,SetMux,Write_ReqNum,SetWindow1,IMI_ENABLE)/ClearInt/EnaInt；CapOneFrame→MDrv_XC_DIP_CaptureOneFrame→HAL_XC_DIP_SWReset→CpatureOneFrame2→轮询GetIntrStatus→ClearIntr；GetBufInfo/SetDIPRProperty_EX/ReleaseResource/EnableCaptureStream(disable)。TV已恢复mainline #290 de=1；cma_probe模块丢失。trace文件 logs/dip-trace-capture.txt。当前 #290。

> **2026-12-26 Android 追踪能力（note 352）：** Android debugfs/tracing 可用，但 kprobe_events 不存在；ftrace 函数追踪可用。kallsyms 可见 HAL/MDrv DIP 函数但在 [utpa2k]、地址0。已恢复 mainline #290 de=1；cma_probe 模块/CMA 缓冲区重启后未加载，需重载。下一步用 ftrace 追 DIP 调用链，再回 mainline 模拟。当前 #290 de=1。

> **2026-12-26 DIP CMA 缓冲区捕获测试（note 351）：** 加载 cma_probe.ko：CMA PA=0x9c100000/1MB，sysfs nonzero；SetBuffer 地址因子0x20，写 0x1f667038/3c/98/9c=0x8000/0x4E0。写入 clock0x11f、HDMI3 DVI/SC、DIP idle 343项、active9项、stream位、buffer、触发0x267c14=2：CMA nz32仍0、DIP状态0、de=1；恢复后de=1；模块保持加载。需完整模拟 CpatureOneFrame2/DIPIoctl cap 序列。当前 #290。

> **2026-12-26 DIP 捕获/缓冲路径（note 350）：** HAL_XC_DIP_SetBuffer 写 0x1f667038/3c/98/9c；HAL_XC_DIP_CpatureOneFrame 调 CpatureOneFrame2 并轮询 GetIntrStatus 10x；CpatureOneFrame2 写 0x2669b8 bit0x800、0x266c0c bits0x100/0x200、0x242004 bit0x4000 等。mainline 0x1f242004 基线=0x800；置 0x4000+clock0x11f+0x2669b8=0x800 后 0x242c30.. 仍0、de=1；恢复0x800/0/clock0x121 de=1。下一步写安全缓冲区到0x667038..并执行触发序列读帧。当前 #290。

> **2026-12-26 DIP stream 候选位（note 349）：** 从 HAL_XC_DIP_EnableCaptureStream 提取候选位 0x2669b8 bit0x800、0x266c0c/0x26780c bit0x100、0x267808 bits8..10、0x2669fc bit0 等；mainline 置 clock 0x11f + 0x2669b8=0x800 + 0x266c0c/26780c=0x110、写 0x267c14=2，DIP 状态仍0、de=1；恢复 clock0x121 后 de=1。需确认真实 DIP pipe 及窗口/缓冲区触发。当前 #290。

> **2026-12-26 DIP SWReset 脉冲（note 348）：** HAL_XC_DIP_SWReset pipe0 置/清 0x1f2669fc bit0（A004→A005→A004）；mainline 关键 stream 候选 2669b8=0、266c0c=10、267808=400、2669fc=a004 与 Android idle 一致；脉冲后 DIP 状态 1f242c30.. 仍0、de=1；恢复 clock 0x121、de=1。需 HAL_XC_DIP_EnableCaptureStream 真使能/触发。当前 #290。

> **2026-12-26 完整 DIP idle 写入仍不运行（note 347）：** 写入 clock 0x11f + HDMI3 DVI/SC + dip-idle 343 个非零初始化寄存器（保存旧值）后，DIP 状态 0x1f242c30..cf0 仍0；de=1；已全部恢复（clock=0x121, de=1）。仅状态/初始化字段不足，缺 SWReset / EnableCaptureStream / DIPIoctl 复位使能序列。当前 #290。

> **2026-12-26 DIP active 控制写入（note 346）：** mainline 基线全0；写 clock 0x123 + active 控制 1f26613c=5000、1f267c60=1e、c68=27、d14=11f、d24/44/dcc=811f、dec=11f 可回读；1f267c14 写2被清；DIP 状态 1f242c30..cf0 仍0，de=1；恢复后 de=1。控制可写但 DIP 未运行，需 DVI/SC HDMI3 路由 + capture stream/触发。当前 #290。

> **2026-12-26 DIP enable 已置但 pipe 未初始化（note 345）：** mainline 读 0x1f266c08/267608/267808=0x400、0x1f201764=0x121、0x1f242c30=0，使能位已置；Android DIP idle/active 0x1f242c30..=0x7fc/0x7f8。仅设 enable 位/时钟/写状态不足，需 DIPIoctl→ConfigPipe/EnableCaptureStream/HAL_XC_DIP_EnableCaptureStream 初始化及 DMA 缓冲。当前 #290 de=1。

> **2026-12-26 DIP clock bit 测试（note 344）：** `Hal_SC_EnableCLK_for_DIP` 置 0x1f201764 bit1/bit0；mainline 0x121→0x123 成功回读，但 DIP 0x1f242c30/c50/c70/c90=0x7f8 仍回读0，de=1；恢复0x121后de=1。仅 clock bit不足，还需 HAL_XC_DIP_Enable(bit0x400)/ConfigPipe 或 DIP 使能/初始化。当前 #290 de=1。

> **2026-12-26 mainline 无 DIP clock（note 343）：** mainline drm/mstar-4.9/mboot 均无 DIP clock 初始化；DIP 写 0x1f242c30/c50/c70/c90=0x7f8 回读0。DIP 使能入口：DIPIoctl→MDrv_XC_DIP_EnableCaptureStream→HAL_XC_DIP_EnableCaptureStream；MDrv_XC_DIP_ConfigPipe_U2(pipe2/3)→HAL_XC_DIP_Enable(w1=0/1)置DIP bit0x400；HAL_XC_DIP_SetPowerState是stub；MFD MVOPDIP_Enable非MI_CAP。需补 DIP clock/power、HAL enable、capture/缓冲区。当前 #290 de=1。

> **2026-12-26 DIP 写入被忽略/使能入口（note 342）：** mainline 写 0x1f242c30/c50/c70/c90=0x7f8 后回读仍0，de=1；说明 DIP clock/power未开。DIPIoctl→MDrv_XC_DIP_EnableCaptureStream(0x172970)→HAL_XC_DIP_EnableCaptureStream(0x2135a8)；MDrv_XC_DIP_ConfigPipe_U2 对 w3=2/3 调 HAL_XC_DIP_Enable(0x210158,w1=0/1)，HAL_XC_DIP_Enable 置 DIP 寄存器 bit0x400；HAL_XC_DIP_SetPowerState 是 stub。HAL_MFD_MVOPDIP_Enable 属 MFD 路径。需查 DIP enable/clock 真实寄存器。当前 #290 de=1。

> **2026-12-26 mainline DIP 未初始化（note 341）：** mainline #290 读 DIP 关键寄存器 0x1f266c04/267604/267804/261f5c/242c30..c90/667038.. 全 0，仅 DE 0x1f2e20c0=0x24；Android active 有 0x1f242c30..c90=0x7f8、667038 等 0。说明 mainline 无 DIP 初始化/时钟；需补 DIP init/clock 及捕获/缓冲区映射才能验证。当前 #290 de=1。

> **2026-12-26 mainline 完整 DVI/SC 写入（note 340）：** 写 0x1f2e7204=3040、7324=E505、7220=820、73a0=8400、205c04=610、205c08=77、201754=4、201764=11c；回读 7324=E606（硬件改写），其余一致；0x1f000210=640、de=1。恢复时先误写 DVI=0，立即按基线恢复：7204=3000、7324=C004（写C307回读C004）、7220=20、73a0=400、SC=0/0/0/121、de=1。无视觉/DIP确认。当前 #290 de=1。

> **2026-12-26 DVI 窗口实机对比（note 339）：** Android home→HDMI3 DVI 窗口仅 `0x1f2e7204 0x3000→0x3040(bit6)` 和 `0x1f2e7324 0xe707→0xe505` 变化；7218/7220/732c/73a0/6608/6c3808 不变。mainline 基线 7204=0x3000、7324=0xc307、7220=0x20、73a0=0x400（Android 0x820/0x8400）。mainline 写 7204=0x3040 成功、7324 不变、0x1f000210=0x640、de=1；恢复 0x3000 后 de=1。无视觉/DIP 帧确认。当前 #290 de=1。

> **2026-12-26 DVI mux 真实寄存器（note 338；修正 note 330）：** Hal_SC_mux_set_dvi_mux 实际用 `_XC_RIU_BASE+0x2e7000/0x2e6000/0x6c3000`：寄存器 0x1f2e7204/7218/7220/732c/73a0/0x1f2e6608/0x1f6c3808。HDMI3 E_MUX_INPUTPORT 0x53→索引3，case3 置低2位=3、+0x73a0|=0x700、+0x7218|=0xc0、+0x6608/+0x6c3808 bit15 脉冲、清 +0x7204 bit14。MHal_XC_SetDviMux 对 EXT 0xdf30 RMW（w1、w1<<2，mask 3/0xc）。mainline #290 de=1。

> **2026-12-26 SC mux HDMI 0x50..0x53 分支（note 337）：** Hal_SC_mux_dispatch(w1=input port,w2=output port)；0x50..0x53 分支令 w3=w22-0x50（HDMI3 port 0x53→索引3），调 MHal_XC_SetDviMux(w1=3)、Hal_SC_mux_set_dvi_mux(w1=3,w2=dest)，再按 dest=1/0xa/0x64/2 调 mainwin/subwin/dipwin/SC2 setter。部分路径经查表取 w2。mainwin setter 参数最终映射/编码需调用实证；当前 #290 de=1。

> **2026-12-26 E_MUX_INPUT/OUTPUT 枚举（note 336）：** `drvXC_IOPort.h` 确认 INPUT_PORT_DVI0..3=0x50..0x53（HDMI3=0x53），MVOP=0x64；OUTPUT_PORT_SCALER_MAIN_WINDOW=1、SUB_WINDOW1=0x0a、CVBS1/2=0x14/0x15、HDMI1=0x3c、OFFLINE_DETECT=0x50、DWIN=0x64。故 0x20 是 source id 候选，实际 HDMI3 port 为 0x53；DIP/DWIN 输出=0x64。需确认 setter 如何编码 0x53/端口索引 3。当前 #290 de=1。

> **2026-12-26 HDMI source/port 路径（note 335）：** `MApi_XC_Mux_GetHDMIPort`→UtopiaIoctl cmd=0x62；`MDrv_XC_Mux_GetHDMIPort`(0x175bfc) 仅接受 source 0x1d..0x21 和 0x17..0x1b，调用 `MDrv_XC_Mux_GetPort`(0x1c5550) 从 resource private +0x3000+idx*28+1564/1568/1572 读 port。`MDrv_XC_mux_dispatch` 调用点位于内部函数 0x1c5628，循环把 GetPort 的 port/source 送入 Hal_SC_mux_dispatch。HDMI3 候选 source 0x20（若 HDMI0=0x1d，待确认）；Hal_SC_mux_dispatch 的 0x1e..0x2e 分支覆盖它。当前 #290 de=1。

> **2026-12-26 mainline SC mux 写入实验（note 334）：** Android home/HDMI3 精确值：0x1f205c04=0x610、0x1f205c08=0x77、0x1f201754=0x4、0x1f201764=0x11c（note 333 已修正 0x1f201754 误读）。mainline 基线 0/0/0/0x121；写入上述 4 值回读一致、de=1、uptime 稳定；恢复基线后 de=1。无视觉/DIP 帧级确认，尚不能证明 HDMI 输入接通。当前 #290 de=1。

> **2026-12-26 mainline 0x1f000210=0x65E（note 333）：** mainline #290 de=1 读 `0x1f000210=0x65E`；Android HDMI3=0x654、home=0x4874，支持其为 HDMI/SC 状态而非 SC mux。mainline `0x1f205c04=0`、`0x1f201754=0`（Android 均为 0x610/0x110），说明 mainline 未设置 SC mux。下一步定位 0x210 写入者并测试写入 Android HDMI3 mux 值。当前 #290 de=1。

> **2026-12-26 0x210 线索纠正（note 332）：** `MDrv_HDMI_GetDEStableStatus` 的 0x210 是 `UtopiaIoctl` 命令字(cmd=0x210)，不是寄存器偏移；`Hal_HDMI_SCDCIsr` 的 +0x200/0x210 是 SCDC 状态路径偏移。Android home→HDMI3 唯一变化 `0x1f000210: 0x4874→0x0654` 的写入者/语义仍未定位；不能当成 SC 输入 mux。mainline #290 de=1。

> **2026-12-26 SC mux home/HDMI3 实测（note 331）：** Android home vs 选择 HDMI3，读 0x1f205c00/0x1f201750/0x1f000200/320/3a0/600/800 块，仅 `0x1f000210` 由 0x4874→0x0654；0x1f205c04/08、0x1f201754/64、0x1f000204/218/220/32c/3a0/608/808 均无变化。`Hal_ADC_set_mux` 经 Hal_ADC_LoadTable 走 0x29fe58 写 0x204xxx，不是 0x210。`0x1f000210` 写入者待定位；mainline 视频捕获仍未实现。当前 #290 de=1。

> **2026-12-26 SC mux 寄存器写点（note 330）：** `_XC_RIU_BASE` 变量运行时VA=0xffffff800a000000（物理基 0x1f000000）。`Hal_SC_mux_set_dipwin_ip_mux` 写 _XC+0x205c08（source<<4）与 +0x201764（dest<<2）；`Hal_SC_mux_set_mainwin` 写 _XC+0x205c04 与 +0x201754，另有 resource private +0x5000+0x442 队列；`Hal_SC_mux_set_dvi_mux` 16位读写 _XC+0x204/0x218/0x220/0x32c/0x3a0/0x608/0x808，带 DelayTask。物理地址=0x1f000000+offset。待补 SC2/subwin 与 HDMI source id。mainline #290 de=1。

> **2026-12-26 SC mux 输入路由（note 329）：** `MDrv_XC_mux_dispatch`(0x175b5c) -> `Hal_SC_mux_dispatch`(0x22323c,0x510)。后者按 source id(destination w20) 调 `Hal_ADC_set_mux`、`Hal_SC_mux_set_mainwin_ip_mux`(0x222b40)、`Hal_SC2_mux_set_mainwin_ip_mux`(0x222f90)、`Hal_SC_set_subwin_ip_mux`(0x222d70)、`Hal_SC_mux_set_dipwin_ip_mux`(0x222f20)、`Hal_SC_mux_set_dvi_mux`(0x222600)、`Hal_ADC_set_CVBSOMux` 等；setter 内部经 Utopia resource private + OPTEE pipe active + DelayTask，不是单寄存器。`MDrv_XC_HDR_SetInputSource` 调 `MDrv_XC_SetInputSourceType`(kdrv_xc stub 返回1)。下一步反汇编 setter 内部定位 SC/XC 真实寄存器。尚未完成全部逆向及 mainline 视频捕获。当前 #290 de=1。

> **2026-12-26 HDMI 逆向第四批（note 328）：** KDrv_HDMI_RX_DeInit 清零同全局状态并调 KHal_HDMI_RX_DeInit；Reset 清 packet/seamless 状态并调 KDrv_XC_SetHdmiHdr10PlusVsif、Seamless GetSpinlock/PreHandler、CFD SetFinishStatus/SetParamsReady。Set/GetSeamlessStatus 复制每端口 86B（global+0x470+port*0x56）；ResetSeamless 清 state_base+port*0x56+1144 byte。UpdateHdrPath 按 HDRType(8/16/2) 调 KHal_XC_SetHDRPath(8/6/14)；EmpHandler 调 MHal_XC_R2BYTEMSK。尚未完成全部逆向及 mainline 视频捕获。当前 #290 de=1。

> **2026-12-26 HDMI 逆向第三批（note 327）：** `KDrv_XC_HwInit` -> KDrv_HDMI_RX_Init/KHal_XC_Init/KHal_XC_InitHDR；KHal_XC_Init 写 0xf880..0xfe80 等 XC 寄存器（actual=0x1f000000+2*addr）。`KDrv_XC_CFD_GetInputSource` 只读软件表；`MDrv_XC_ConnectDisplay` -> MHal_XC_ConnectDisplay 做带宽/软件复位；`MHal_XC_SetOfflineSource` 写资源私有区 +0x46e4/e8/ec；`MDrv_XC_DisableInputSource` 走 MLoad/FSS/SetOfflineSource/CMAPatch；`MHal_XC_FSS_BankTransfer` 调 GetFssSource/Mux_GetPort。尚未完成全部逆向及 mainline 视频捕获。当前 #290 de=1。

> **2026-12-26 HDMI 逆向第二阶段（note 326）：** 已逆 `KDrv_HDMI_RX_FireCfd/UpdateCfdSetting/CheckHdrMetadata/HdrSeamlessHandler` 调用链、`KDrv_XC_CFD_Fire/SetMainCtrl`、`KHal_XC_*HDMI*`、`MApi_XC_EX_Set/DisableInputSource`（UtopiaIoctl cmd 0x17）、`MDrv_HDMI_AssignSourceSelect`（UtopiaIoctl cmd 0x20）、`MDrv_XC_DisableInputSource`（MLoad/FSS/SetOfflineSource）和 `MDrv_XC_mux_dispatch`。`mdrv_hdmi.c` 78 个 HDMI/HDCP 函数生成 `source_binary_map.tsv`：61 个简单名匹配，其余待逐个核验（内联/静态/改名）。仍未完成全部逆向和 mainline 视频捕获。当前 #290 de=1。

> **2026-12-26 HDMI 相关函数逆向第一阶段（note 325）：** 启动路线 3。`kdrv_xc-7.4.ko` HDMI 符号 65 条、`utpa2k.ko` HDMI/HDCP/DIP 清单 860 条；已反汇编 KDrv_HDMI_RX_Init/UpdateHDMIInfo/GetColorFormat/GetColorRange/GetColorDepth/QueryPacketReceiveStatus/GetEmPacket/CFD 等及 KHal/MHal 寄存器访问。确认 `mstar_pm_base=0x1f000000`，MHal_XC_R2BYTE(addr)=0x1f000000+2*addr；KHal_HDMI_RX_Init 写 6 个 XC 寄存器(bit15)，GetInputPort 读 0x1f67be60 bits[3:2]，GetHDMIVersion 端口基址表等。另有 TCL mt9653 公开 mdrv_hdmi.c（78 个 HDMI/HDCP 函数，MStar 版权）与 drvXC_HDMI_Internal.h 可作源码对照；`mdrv_hdmirx.h`/`drvXC_HDMI_if.h` 在公开树缺失。尚未完成全部逆向/主line 视频通路，goal active。

# M7642（TCL 65S535D Pro）Linux 移植 —— 当前交接（CURRENT）

> **2026-12-26 GPU 硬件加速完成：** 4 级页表 + MMU fault polling + tiler heap fault mapping 修复后，mainline #280 上 Weston headless GL 与 `weston-simple-egl`（单/多 context、runtime PM suspend/resume）均通过，`gpu sched timeout=0`、`already_owned=0`、reset=0。内核补丁已提交为 `4903c391f9dc`，见 `patches/07-gpu/0002-gpu-mstar-hwaccel-4level-mmu.patch` 与 `notes/confirm/285/286`。音频/HDMI 仍未实现（本轮实测无 `/proc/asound`/`/sys/class/sound`/HDMI 驱动日志；mstar-drm card0 显示正常）。

> **2026-12-26 INFO_BUFFER 非 0 全拒（note 324）：** 用 NDK 重编译 server 测 INFO_BUFFER=0x26b3a000(MMA frame 物理)，`MI_CAP_CaptureOne ret=3`；叠加 PA 0x42300000、malloc VA 均 ret=3，而 0 成功。此 MI_CAP 不支持 caller buffer，无法绕过 MMA；终止该路线。当前 mainline #290 de=1。

> **2026-12-26 INFO_BUFFER PA/VA 均 ret=3（note 323）：** 用 NDK r28c 重编译 UAL server；INFO_BUFFER=0 抓帧成功(0x26b3a000)，INFO_BUFFER=0x42300000(PA) 与 malloc VA 均 `MI_CAP_CaptureOne ret=3`。MI_CAP 确实使用/校验该字段但要求 MMA/MPool 注册地址；不能用普通 PA/VA 绕过 MMA。当前 mainline #290 de=1。

> **2026-12-26 memset marker 证明 preload 未生效（note 322）：** 带 `[memset-f0]` 标记的 ARM32 preload 在 micap_server 运行后 stderr 无标记，说明 0xf0 字节 memset 被编译器内联、libc memset 未被调用；此前 INFO_BUFFER preload 失败结论无效。需 NDK native caller、dlsym hook 或二进制补丁验证。当前 mainline #290 de=1。

> **2026-12-26 INFO_BUFFER 验证边界（note 321）：** `micap_server` Thumb 反汇编无显式 0xb0 store（可能 memset 后优化）；memset preload 无效果、最小 caller 在 LD_PRELOAD constructor 阶段崩溃。INFO_BUFFER 语义仍未验证；需 native NDK caller、server patch 或先验证 preload 是否生效。当前 mainline #290 de=1。

> **2026-12-26 最小 INFO_BUFFER caller 崩溃（note 320）：** ARM32 `.so` constructor 直接调 MI_SYS_Init/MI_CAP_Init 后在 open 前崩溃、Android 重启；0x42300000 全 0。该方式不能验证 INFO_BUFFER；须改 micap_server binary 或 NDK native caller。当前 mainline #290 de=1。

> **2026-12-26 INFO_BUFFER preload 失败（note 319）：** ARM32 `memset` preload 尝试在 info+0xb0 写 0x42300000，但 UAL 源码在 memset 后又 `put64(info+INFO_BUFFER,0)` 覆盖；MI_CAP 仍返回 kernel MMA frame 0x26b3a000，0x42300000 全 0。INFO_BUFFER 是否支持物理/BA 仍需改 server 或最小 caller。当前 mainline #290 de=1。

> **2026-12-26 MI_CAP INFO_BUFFER 入口（note 318）：** UAL `micap_capture_server.c` 显示 MI_CAP capture description 的 `INFO_BUFFER=0xb0`（64-bit caller buffer，0=内核分配）、`INFO_BUFFER_SIZE=0xb8`。若非 0 可绕过 MMA/IOMMU，mainline 可用 CMA 物理/总线 buffer；需改 native server/最小 caller 验证。当前 mainline #290 de=1。

> **2026-12-26 DIP PA-minus 测试（note 317）：** probe 目标 0x22300000=PA-0x20000000 读到 736/1024 非零，但重启基线同样 736 个内核指针（0xffffffc0 等），probe 前后不变；DIP 未写帧。PA/PA+0x20000000/PA-0x20000000 三种目标都无帧；停止盲试，转 MPool 表/MI_DISP/XC。当前 mainline #290 de=1。

> **2026-12-26 MPool 映射表（note 316）：** `HAL_MsOS_MPool_PA2BA/BA2PA` 为 `+/-0x20000000`；`MsOS_MPool_Add_PA2VARange` 维护最多 0xc8 个 0x48 字节映射表项，Mapping/Mapping_v2 通过内部函数建表。DIP 的 BA 需要 MPool 表项；mainline 仍需实现 MPool 或 MI_DISP/XC 路径。当前 mainline #290 de=1。

> **2026-12-26 MI_CAP 后 DIP BA 仍无写入（note 315）：** 先执行 `micap_server --once`（成功 20ms 抓帧），再运行 DIP BA 探针：API 全 1，但 PA 0x42300000 仍全 0；历史 probe 的 RIU2 映射无效。DIP 不是简单物理/BA buffer 路径，必须走 MI_DISP/XC + MPool/MMA。当前 mainline #290 de=1。

> **2026-12-26 MPool PA2BA 线性但 DIP BA 仍无写入（note 314）：** `HAL_MsOS_MPool_PA2BA=PA+0x20000000`/`BA2PA=BA-0x20000000`；把 DIP probe 目标改为 BA 0x62300000 后所有 API 仍返回 1，但 PA 0x42300000 读取 1024 words 全 0。DIP 仍需 MPool Mapping 表注册或 MI_DISP/XC 路径。当前 mainline #290 de=1。

> **2026-12-26 DIP 物理 buffer 直接测试失败（note 313）：** Android + HDMI3 下运行历史 `probe_dip22.so`，MApi_XC_DIP 全部返回 1（含 CapOneFrameFast），但 0x42300000 目标仍全 0，RIU2 映射地址为负/无效。DIP 不能直接用普通物理 CMA 绕过 MMA/IOMMU；需 MMA/MPool 或 MI_DISP/XC 路径。当前 mainline #290 de=1。

> **2026-12-26 MMA/MPool 在 utpa2k（note 312）：** Android kallsyms 确认 `MsOS_MMA_*` 与 `MsOS_MPool_*`（Mapping/PA2BA/BA2PA/VA2PA/PA2KSEG 等）全部实现在 utpa2k，vendor 源码树无实现。MI_CAP buffer 依赖 MMA/MPool；下一步验证 DIP 物理 CMA 路径（0x1f667038/03c）或提取 MPool 映射子集。当前 mainline #290 de=1。

> **2026-12-26 MI_CAP MMA/MPool（note 311）：** `mi_os_AllocateMmaMemory` 实际调用 `MsOS_MMA_Alloc/MsOS_MPool_Mapping_v2`；`PutMmaBufFd/GetMmaBufFd` 调 `MsOS_MMA_*`。buffer 由 MMA/MPool 管理。下一步测试 DIP 物理 CMA 路径（0x1f667038/03c）并补 `HAL_XC_DIP_CpatureOneFrame2` 触发。当前 mainline #290 de=1，视频捕获未完成。

> **2026-12-26 MI_CAP buffer 的 MMA/IOMMU（note 310）：** `MI_OS_IommuOperation` 使用 `mi_os_PutMmaBufFd`/`GetMmaBufFd`；`MI_OS_AllocateIommuMemory` 调 `mi_os_AllocateMmaMemory`。MI_CAP buffer 属于 MMA/IOMMU，DIP RIU 不存最终物理地址。下一步查 `mi_os_AllocateMmaMemory`/`PutMmaBufFd`，确认 DIP 能否用物理地址绕过 IOMMU。mainline #290 de=1，视频捕获未完成。

> **2026-12-26 MI_SYS/IOMMU 路径（note 309）：** `mik.ko` 内含 `MI_SYS_AllocateMmapLayout`/`MI_OS_AllocateIommuMemory`/`MI_OS_IommuOperation`/`MI_OS_Pa2NonCachedVa`；MI_CAP_CaptureOne 使用这些接口管理帧 buffer，解释了 DIP RIU 无 buffer 地址。下一步反汇编 IOMMU/MMU 窗口，评估 mainline 复用/移植或改用物理地址 DIP 路径。当前 mainline #290 de=1。

> **2026-12-26 DIP buffer 不在 RIU（note 308）：** `0x1f133000`、`0x1f667000` 在 MI_CAP active/idle 下均 0 差异，候选寄存器全 0；此前 active 窗口仅有少量控制位。MI_CAP 的 buffer 很可能由 MI_SYS/IOMMU 管理，不在 DIP RIU。下一步转查 MI_SYS/IOMMU 与 MI_DISP/XC。当前 mainline #290 de=1，视频捕获未完成。

> **2026-12-26 DIP SetBuffer 候选（note 307）：** `HAL_XC_DIP_SetBuffer` 写 `0x1f667038/03c/098/09c`（low16/high16）为 DIP buffer 候选；但 MI_CAP idle/active 的 `0x1f667000` 窗口 0 差异、候选寄存器均为 0，说明 MI_CAP 当前路径未用该函数，buffer 仍在 `SetDIPRProperty/SetWinProperty` 或 MI_DISP/XC 路径。当前 mainline #290 de=1。

> **2026-12-26 DIP output-capture 寄存器（note 306）：** `HAL_XC_DIP_SetOutputCapture` 直接写 RIU：`0x1f261f5c` bit11；结合 note 303 的 `0x1f266c04/0x1f267604/0x1f267804`，确认 DIP HAL 可直接从 utpa2k 提取。尚未定位 buffer/窗口字段与 MI_DISP/XC 输入路由；mainline #290 de=1，视频捕获未完成。

> **2026-12-26 DIP 更多窗口（note 305）：** MI_CAP active/idle 对比：`0x1f067000`、`0x1f607000` 无差异；`0x1f242000` 有 7 个 `0x7fc->0x7f8` 控制位（`0x1f242c30..cf0`，步长 0x20）。尚未定位 DIPR buffer/DMA 和输入源。当前 TV mainline #290 de=1，视频捕获仍未实现。

> **2026-12-26 DIP 运行态快照（note 304）：** Android MI_CAP stream 活动时，DIP `0x1f266000..0x1f267fff` 与 idle 相比仅 9 个 32-bit 控制/状态变化（`0x1f26613c`、`0x1f267c14/c60/c68/d14/d24/d44/dcc/dec`）；`HAL_XC_DIP_SelectSourceScanType` 的 0x1f266c04/0x1f267604/0x1f267804 在 idle/active 均为 0。buffer/DMA/源配置需继续查其他 DIP 窗口和 MI_DISP/XC。当前 mainline #290 de=1，视频捕获仍未实现。

> **2026-12-26 路线1 DIP 寄存器入口（note 303）：** `HAL_XC_DIP_SelectSourceScanType` 已确认直接写 RIU：`0x1f266c04`/`0x1f267604`/`0x1f267804` bit15；`MDrv_XC_DIP_CaptureOneFrame -> HAL_XC_DIP_CpatureOneFrame2` 不经 Utopia；下一步提取 `SetOutputCapture/SetDataFmt/SetWinProperty` 等 HAL 的寄存器序列，做 mainline DIP 测试模块。仍需 MI_DISP/XC 的 HDMI 输入路由；当前 mainline #290 de=1。

> **2026-12-26 路线 1 逆向进展（note 302）：** 确认 Android `MI_CAP` 的底层是 `MApi_XC_DIP_*`；`MDrv_XC_DIP_CaptureOneFrame` 直接调用 `HAL_XC_DIP_*`（不经 Utopia/xcker），主要 DIP 寄存器/时序函数都在 `utpa2k`。因此 mainline 有可尝试的 **DIP HAL 子集移植** 入口；但仍需逆向 `MI_DISP`/XC 的 HDMI 输入路由，且 MI_CAP 是屏幕捕获语义。当前 TV mainline #290、de=1；路线 1 继续，不再用 Android 混合方案。

> **2026-12-26 逐条核实（note 301）：** Android 侧 `libmtal`/VSS 符号齐全但 UAL `libmstar_vss_server` 运行会重启 Android；**`libmi3.so` 的 MI_CAP 路线成功**：UAL `micap_capture_server --once` 在 M7642 抓到 480×270 帧（29ms），IR `INPUT`→下×3→`OK` 选 HDMI3 后可抓到电视盒子画面；仍需 stock Android/`libmi3`/vendor kernel，**不是 mainline**。MST3367 为外置 I2C 子设备、TM9700 源码付费且非 Linux、Rockchip/Synopsys 不兼容。当前 TV 已恢复 mainline #290，de_stable=1。

> **2026-12-26 HDMI RX 全功能剩余阻塞：** 控制/PHY 路径已在 mainline #290 自动完成（HPD/EDID/默认 vendor EDID/PHY/PM 初始化、真实 HDMI3 盒子 port0 DE-stable=1）；**视频输入捕获仍必须依赖闭源 4.9 `dtv_driver`/`MTGVSS`/`MTGVDECEX_HDMI` + `mik`/`MI_CAP`/`MI_DISP` 栈**，mainline 无源码/等价实现，Android PHY/PM 读取会重启。解除需 vendor 源码/文档或接受仅控制路径交付。见 `notes/confirm/300`。

> **2026-12-26 HDMI RX 自动 EDID/HPD（#290）：** 内嵌 TV vendor 1080p EDID（md5 f489189...），驱动启动时加载并做 HPD low/high 边沿；内核提交 `c8440ac12d36`，镜像 `59834ea5...`、#290 启动自动 `de0=0x24/de=1`，sysfs EDID 读回 md5 与原文件一致。仍缺 timing/packet/HDCP 与 `dtv_driver`/`MTGVSS`/`MI_CAP` 视频捕获。见 `notes/confirm/299`。

> **2026-12-26 HDMI RX 自动 init 成功：** init 表（1122 `Hal_HDMI_init` + 24 PM + 179 PHY 差异）已集成进 `drivers/misc/mstar_hdmi_rx.c`，内核提交 `ebba0dac6aef`；镜像 `a048f9ffd8fce5411edc5048a9929913`（#288）**启动即自动**得到 HDMI3 盒子 port0 DE-stable（en=0x800f、mode=0x7000、de0=0x24、de=1，连续 3 次），TV alive，无需手工 replay。视频捕获/ timing/packet/HDCP 仍未完成。见 `notes/confirm/298`。

> **2026-12-26 HDMI3 真实盒子 DE-lock 突破：** mainline #286 用 HDMI3 外接盒子，在 port0 加载 vendor EDID/HPD 后，执行零初态 `Hal_HDMI_init` + PM 差异 24 项 + PHY 差异 179 项，**port0 DE-stable 首次成立**（`0x1f2e20c0=0x24` bit5=1，de_stable=1，连续 5 次），TV alive。当前是手动 runtime replay，尚未集成进驱动；视频捕获仍缺 `dtv_driver`/`MTGVSS`/`MI_CAP`。见 `notes/confirm/297`。读取 Android PHY/PM 会触发 Android 重启但可拿到块数据，之后避免再读。

> **2026-12-26 HDMI3 真实盒子：** TV 的 HDMI3 已外接电视盒子；Android 带盒子读数确认 **HDMI3→port0/0x50**（HPD enable=0x800f、mode=0x7000、port0 reg=0x160、DE0=0x1d24 bit5=1；port1/2=0x1d04）。mainline 设置 HPD mode/端口、恢复 Android 带盒子 `0x2e7` 块快照（diff=14）、执行零初态 `Hal_HDMI_init` 后 port0 DE 仍为 0x1d0a/0x0004；缺 HDMI RX PHY/clock/XC 初始化与 `dtv_driver`/`MTGVSS`/`MI_CAP` 视频栈。见 `notes/confirm/294`。当前 TV mainline #284，HPD mode=0x7000，port0..2 HPD high。

> **2026-12-26 HDMI3 真实盒子：** TV 的 HDMI3 已外接电视盒子；Android 带盒子读数确认 **HDMI3→port0/0x50**（HPD enable=0x800f、mode=0x7000、port0 reg=0x160、DE0=0x1d24 bit5=1；port1/2=0x1d04）。树内驱动新增 `port`/`de_stable` 并修正 `hpd_enable`（true 保持低字节 0x0f），内核提交 `b75e73819bde`，镜像 `da89c430...`、#286。mainline port0 加载 vendor EDID/HPD high 后 DE 仍 0x1d0a；零初态 `Hal_HDMI_init` 后 0x0004；Android `0x2e7` 快照恢复也未锁定；`0x1f6a` 局部 132 个 PHY 差异 patch 仍 0x0004。**Android 读取 PHY 窗口会导致重启**：r16 64KB 读取后 uptime=0；859 个目标地址列表读取也重启且输出 0。见 `notes/confirm/294/295/296`。当前 TV mainline #286，盒子连接中。

> **2026-12-26 HDMI RX 视频路径定位：** Android kallsyms 确认 HDMI RX 视频输入捕获走 `dtv_driver` 模块的 `MTGVSS_*` / `MTGVDECEX_HDMI_*`，并依赖闭源 `MI_CAP`/`MI_DISP`/`mik`/`utpa2k` 栈；此前 `DIP OP_CAPTURE` 是 display-output capture，不能当 HDMI RX 捕获。Android `dumpsys tv_input` 当前 `mConnections`/`mHdmiDeviceList` 为空（无外接 HDMI source）。mainline 尚无 `dtv_driver`/MI_CAP 移植。详见 `notes/confirm/293`。**当前 TV mainline #282；HPD/EDID 树内原型可用。**

> **2026-12-26 HDMI RX HPD/EDID 树内原型：** `mstar_hdmi_rx` 已进入 `drivers/misc`，提交 `c9d1f5b6aeb6`；#282 镜像 `3d58de84b96be3416cf0d332a30a5c1a` 启动后自动提供 `/sys/kernel/mstar_hdmi_rx/{hpd_enable,hpd,edid}`，HPD=1、EDID 256/256 md5 匹配，TV alive。详见 `notes/confirm/292`。**边界：** 视频捕获、PHY/MAC 状态机、真实 source DDC/HDCP 尚未实现；historical DIP OP_CAPTURE 不是已证实的 HDMI RX 捕获路径。**安全注意：** snapshot 全量恢复+写回曾导致失联，后续避免该方式（见 note 288/289）。

> **2026-12-24 16:06 I2C/DDCR 调研暂缓：** M7642 HWI2C port3/DDCR 可初始化（物理基址 `0x1f223600`、DDCR pad `0x1f203d5c`、CFG=0x6c），但 0x50 EDID 读在无 HDMI source 时 NACK；port2 也无已确认 ACK 从设备。bus1 是 SWI2C GPIO。暂不提交无法验证的 I2C 驱动，保留 `m7642-build/display-tools/hwi2c-*` 原型和 [58-MSTAR-I2C-HWI2C-RESEARCH-2026-12-24.md](notes/confirm/58-MSTAR-I2C-HWI2C-RESEARCH-2026-12-24.md)。

## 0. 当前状态（2026-12-24）

- **显示线完成**：基础 DRM/KMS（tag `display-base = b93211bd11b5`，镜像
  `51d180d7ddbdb9dbdfa617a08ef38cbe`）、Debian/Wayland（Weston 14.0.2 +
  Flex Launcher 2.2）、AOSP 对齐（tag `display-aosp-full = f72aad79146a`，
  镜像 `8a2b10198c3e894e7d47aa20d0dfdda4`）均已验证。
- **显示补丁**：根 `patches/display-series/`（0001-0004 基础，0005 AOSP）；
  每个补丁目录有 `README.md` + `TECH.md`；索引见 `patches/README.md`。
- **当前基线**：`base006-ns`（no-storage initramfs SSH）和 `base006`（Debian rw）；
  显示工作树 `m7642-build/kernel/display-phase1` 基于 `base006-ns`。
- **输入（遥控）**：第一批已实现：MStar M7642 RCA IR 接收驱动
  (`patches/input-ir/`)，已改为硬件 IRQ（`mst_intc_fiq` child 2 → GIC 130），通过 evdev 验证
  HOME/MUTE/BACK/RIGHT/OK/MENU，并在 Weston/Flex Launcher 中完成 RIGHT 菜单
  导航；其余输入设备（蓝牙遥控、MTK keypad 等）和完整键盘映射待做。
  输入 IRQ 镜像 `out/m7642-input-irq.img` md5 `c48534a29272027567cd6ff134dd280b`。
- **声音 / HDMI**：已按优先级调研，当前暂缓（见
  `notes/confirm/55-MSTAR-AUDIO-HDMI-HWACCEL-RESEARCH-2026-12-24.md`）；
  声音为 MAD DSP/共享内存/mailbox 大工程，HDMI 零源码。
- **硬件加速 GPU**：**已完成真实 GL 硬件加速**（2026-12-26）。
  MStar M7642 Mali-G52 + Panfrost 的 probe、clock/power、4 级页表、
  MMU fault polling、tiler heap fault mapping、EGL/GL 与 runtime PM 已通过验证。
  `weston-simple-egl`（单 context、3 并发 context、runtime PM suspend/resume）
  全程 `gpu sched timeout=0`、`already_owned=0`、soft/hard reset=0。
  当前镜像 `out/m7642-base007ns.img` md5 `c838cb8599eef336613232dceb98a88c`，
  kernel #280；内核提交 `4903c391f9dc`，补丁系列 `patches/07-gpu/`。
  见 `notes/confirm/285-BASE007NS-HWACCEL-REAL-GL-SUCCESS-2026-12-26.md`
  和 `notes/confirm/286-BASE007NS-FOLLOWUP-VERIFY-2026-12-26.md`。
  DVFS/thermal/视频解码未做；音频/HDMI RX/TX 仍未实现。
- **其它 RTC**：已实现 MStar M7642 PM RTC（`patches/rtc-m7642/`），
  已实测读取 epoch/hctosys，并完成 RTC alarm/wakealarm/PM IRQ；镜像 `out/m7642-rtc-alarm.img`（md5 `66dc0c7f...`）。
- **其它 Watchdog**：已启用 `msc313e_wdt` 做 ARCH_MSTAR 兼容（`patches/watchdog-m7642/`），
  实测 `/dev/watchdog`、5 s timeout、keepalive 和 magic close；镜像 `out/m7642-wdt.img`（md5 `f8e0f972...`）。
- **当前 TV**：2026-12-26 最终测试后运行 mainline #280（Weston + Debian chroot，
  `/mnt/data` 已挂载，GPU runtime PM 为 auto/suspended 后可恢复）；Android
  full-cap su 保留。p26 为 base 显示镜像。
- 显示线的完整交付与边界见
  [`notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md`](notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md)。
  以下 2026-12-24 的逐条记录是过程日志，之前的章节为历史背景；冲突时以本节、
  `baseline.md`、`index.md` 和根 `patches/` 为准。


> **2026-12-24 更新。本文是唯一交接入口。**
> **2026-12-24 14:02 补丁目录技术文档：** 根 `patches/` 每个当前目录新增 `TECH.md`（display-series/display-aosp/fcie/dts/emmc-clock-dts），汇总该 patch 的硬件流程、设计原因、已有坑和验证边界；各 README 已链接 TECH.md，不含试错过程。
> **2026-12-24 13:46 清理旧文件：** `Documentation/mstar/m7642/patches` 下最新 upstream 目录（`dts`、`emmc-clock-dts`）已移到根 `patches/`；`upstream-wdt-v3` 后来按决定作废删除；旧 mstar-mci 0001-0042、旧 upstream 迭代、`baseline-artifacts` 及根 `patches/` 下旧快照目录（series/kernel-series/2026-12-05/base003/emmc-speed/usb-mstar-4.9）已删除。`patches/README.md` 已按当前有效目录重写；新布局见 `patches/README.md`。
> **2026-12-24 13:45 显示移植收尾：** 基础 DRM/KMS（display-base `b93211bd`、镜像 `51d180d7...`）、Debian/Wayland（Weston 14 + Flex Launcher）、AOSP 对齐补丁（display-aosp-full `f72aad79`、镜像 `8a2b1019...`，recovery 已验证）和干净 patch series 均已交付；已知边界（GOP MIXER alpha、AOSP/HWC 用户态暂停、输入/音频独立）见 [53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md](notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md)。
> **2026-12-24 13:40 显示 patch series 保存：** 已把显示线成果抽成干净系列 `patches/display-series/`（0001 DTS、0002 gflip、0003 pnl、0004 DRM/KMS base、0005 AOSP/MI_OSD alignment）；从 `base006-ns` 顺序应用 0001-0004 与 `display-base` 字节一致，再加 0005 与 `display-aosp-full` 字节一致。Debian/Wayland 用 0001-0004，AOSP/TV 再加 0005。详见 `patches/display-series/README.md`。
> **2026-12-24 13:33 AOSP patch stack 构建验证：** base tag `b93211bd` 与叠层 tag `f72aad79` 分别构建；AOSP 栈镜像 md5 `8a2b10198c3e894e7d47aa20d0dfdda4` 安装后 recovery/GOP0 fbcon 正常（`aospstack-recovery-20261224-1332.jpg`）。随后恢复 base 镜像 md5 `51d180d7...` 与 stock Android。详见 [52-MSTAR-AOSP-PATCH-STACK-VERIFY-2026-12-24.md](notes/confirm/52-MSTAR-AOSP-PATCH-STACK-VERIFY-2026-12-24.md)。
> **2026-12-24 13:30 输入移出显示：** 用户明确 TV 只有遥控、输入是另一条移植线；已撤销为 uinput/evdev 测试临时打开的 `CONFIG_INPUT_EVDEV/MISC/UINPUT`，重建基础显示镜像 `51d180d7ddbdb9dbdfa617a08ef38cbe`（HEAD `b93211bd11b5`）。Flex Launcher 的显示菜单冒烟仍有效，实际遥控输入后续单列。详见 [51-MSTAR-DISPLAY-INPUT-SEPARATE-2026-12-24.md](notes/confirm/51-MSTAR-DISPLAY-INPUT-SEPARATE-2026-12-24.md)。
> **2026-12-24 13:24 Flex Launcher：** 在 Weston 14（Wayland/DRM/Pixman）上，chroot 内直接 apt（需先把 TV 测试内核时钟设为 2026）安装 Flex Launcher 2.2 及 SDL2/Mesa 软件驱动；`SDL_VIDEODRIVER=wayland LIBGL_ALWAYS_SOFTWARE=1 flex-launcher` 启动成功，相机帧显示 Kodi/Plex/RetroArch/System 全屏菜单。Debian/Wayland 路线已到真实 TV 前端；AOSP patch 未参与。TV 已回 stock Android。详见 [50-MSTAR-DEBIAN-FLEX-LAUNCHER-2026-12-24.md](notes/confirm/50-MSTAR-DEBIAN-FLEX-LAUNCHER-2026-12-24.md)。
> **2026-12-24 13:10 Debian/Weston 冒烟成功：** 用 Debian trixie arm64 + Weston 14.0.2 + seatd/libseat + Mesa GBM/Pixman 的临时 chroot（放在 Android /data，不写 eMMC），在基础驱动镜像 `7ff033c1...` 上成功启动 Weston DRM backend：`/dev/dri/card0`、atomic modesetting、GBM modifiers、Pixman、1920x1080@60、desktop-shell 均正常，相机帧见 `debian-weston2-20261224-1310.jpg`。这验证了 Debian/Wayland 真实用户态路线；AOSP patch 未参与。测试后 TV 已恢复 stock Android。详见 [49-MSTAR-DEBIAN-WAYLAND-WESTON-2026-12-24.md](notes/confirm/49-MSTAR-DEBIAN-WAYLAND-WESTON-2026-12-24.md)。
> **2026-12-24 13:00 syncobj/IN_FENCE + 最新 base/AOSP tag：** 基础驱动新增 `DRIVER_SYNCOBJ|SYNCOBJ_TIMELINE`，`display-base`=`b93211bd11b5`、镜像 `7ff033c1c292f1f11bf91385d4b29279`；`kms-in-fence` 验证 syncobj 信号/导出 sync_file 并作为 primary `IN_FENCE_FD` 提交成功（commit_ms=13）。render node 的 CREATE_DUMB 仍被核心拒绝 EACCES，GBM/Weston 软件路径待真实 Debian 冒烟。AOSP patch 已按当前 base 重生成，tag `display-aosp-full`=`f72aad79146a`；TV 已回 stock Android。详见 [48-MSTAR-DRM-SYNCOBJ-INFENCE-WAYLAND-2026-12-24.md](notes/confirm/48-MSTAR-DRM-SYNCOBJ-INFENCE-WAYLAND-2026-12-24.md)。
> **2026-12-24 12:52 render node/Wayland：** `display-base` 增加 `DRIVER_RENDER`（tag `bbf59e414234`），出现 `/dev/dri/renderD128`；在 render node 上 `CREATE_DUMB` 被核心拒绝 EACCES，GBM/Weston 软件 buffer 路径尚未实测。基础镜像 `ccdca1d09c7e574dc7a21c5ae6a21c62`；AOSP 对齐层 tag `display-aosp-full`=`e038fa2eb53d`，patch 可干净叠在 base 上。TV 已回 stock Android。详见 [47-MSTAR-DRM-RENDER-NODE-WAYLAND-2026-12-24.md](notes/confirm/47-MSTAR-DRM-RENDER-NODE-WAYLAND-2026-12-24.md)。
> **2026-12-24 12:48 基础/AOSP 分层 + Wayland vblank：** 基础驱动 tag `display-base` (`7dd0b7c80898`) 去掉 MI_OSD/AOSP 对齐；AOSP 对齐变成 `patches/display-aosp/0001-drm-mstar-aosp-mi_osd-compat.patch`（apply 到 base 与 `display-aosp-full` 完全一致）。基础驱动增加真正 60Hz hrtimer vblank，并在 CRTC atomic_flush 中 arm/send flip event；基础镜像 `0922518b429026eddb6281ebdd34e615` 双路径 fbcon 可见，normal 上 `WAIT_VBLANK 10` 实测 ~160ms，PAGE_FLIP_EVENT/OUT_FENCE 可达。Debian/Wayland 路线以 base 为准，AOSP 层为可选 patch。详见 [46-MSTAR-DRM-BASE-VS-AOSP-LAYERING-2026-12-24.md](notes/confirm/46-MSTAR-DRM-BASE-VS-AOSP-LAYERING-2026-12-24.md)。
> **2026-12-24 12:20 atomic NONBLOCK+EVENT+OUT_FENCE：** `kms-atomic-event` 验证 `DRM_MODE_ATOMIC_NONBLOCK|DRM_MODE_PAGE_FLIP_EVENT` 双路径均 poll 到 type=2 事件，`OUT_FENCE_PTR` 返回的 sync_file fd 也 signaling；normal 无 overlay 的 primary-only 提交也通过。事件/out-fence 仍基于 fake vblank，不代表真实 VSYNC。镜像仍 `83e275340656d2d7cc7894ee8365c1d5`（HEAD `99bd973f38c5`），TV 已回 stock Android。详见 [45-MSTAR-DRM-ATOMIC-EVENT-OUTFENCE-2026-12-24.md](notes/confirm/45-MSTAR-DRM-ATOMIC-EVENT-OUTFENCE-2026-12-24.md)。
> **2026-12-24 12:15 PAGE_FLIP_EVENT：** 验证 `DRM_MODE_PAGE_FLIP_EVENT` 在 recovery/normal 均回归可 poll 到 `DRM_EVENT_FLIP_COMPLETE`（type=2 length=32）；注意读取 buffer 必须 >=32 字节（8 字节会因事件放回返回 0）。当前无 `drm_vblank_init`，事件是 atomic helper fake vblank，只保证提交完成，不代表真实 VSYNC。镜像仍 `83e275340656d2d7cc7894ee8365c1d5`（HEAD `99bd973f38c5`），TV 已回 stock Android。详见 [44-MSTAR-DRM-PAGEFLIP-EVENT-2026-12-24.md](notes/confirm/44-MSTAR-DRM-PAGEFLIP-EVENT-2026-12-24.md)。
> **2026-12-24 12:12 YUV422/YVYU：** GOP format9 的 16bpp YUV422 实际字节序为 YVYU（初版 YUYV 填红色显示成蓝，确认 U/V 反了）；最终提交 `99bd973f38c5` 暴露 `DRM_FORMAT_YVYU`，recovery/normal 红帧 RGB≈255/83/95。镜像 `83e275340656d2d7cc7894ee8365c1d5`（HEAD `99bd973f38c5`）；TV 已回 stock Android。详见 [43-MSTAR-DRM-YUV422-YVYU-2026-12-24.md](notes/confirm/43-MSTAR-DRM-YUV422-YVYU-2026-12-24.md)。
> **2026-12-24 12:05 RGB565 支持：** 提交 `df373c078966` 暴露 `DRM_FORMAT_RGB565`；`kms-rgb565` 在 recovery/GOP0 与 normal/GOP2 都用 1920x1080 16bpp primary 扫描成功（纯红帧 RGB≈255/82/94），恢复 fbcon 正常。镜像 `6b310afff46bda3394e71a2791377cd3`（HEAD `df373c078966`）；测试后 TV 回 stock Android。详见 [42-MSTAR-DRM-RGB565-2026-12-24.md](notes/confirm/42-MSTAR-DRM-RGB565-2026-12-24.md)。
> **2026-12-24 12:00 PRIME/CMA overlay：** `kms-cma-overlay` 将 `/dev/dma_heap/reserved` 的 CMA dma-buf 经 PRIME 导入后作为 overlay window1 全屏扫描，绿色屏证据 `cma-overlay-green-20261224-1157.jpg`（RGB 0/243.9/0）；关闭后 fbcon 恢复。PRIME 连续 dma-buf 已在 primary+overlay 两条 plane 路径验证。alpha 同 GOP 合成仍受 note37 限制；TV 已回 stock Android。详见 [41-MSTAR-DRM-PRIME-OVERLAY-2026-12-24.md](notes/confirm/41-MSTAR-DRM-PRIME-OVERLAY-2026-12-24.md)。
> **2026-12-24 11:55 PRIME/CMA heap 成功：** 启用 `CONFIG_DMABUF_HEAPS=y`、`CONFIG_DMABUF_HEAPS_CMA=y` 后，`kms-cma` 从 `/dev/dma_heap/reserved` 分配 1920x1080 CMA dma-buf，`PRIME_FD_TO_HANDLE` → ADDFB2 → atomic primary 绿屏成功（RGB 0/243.7/0.1），恢复后 fbcon 正常；normal 路径文字也可见。说明连续 CMA dma-buf 的 PRIME 导入路径已验证；UDMABUF 的失败是 SWIOTLB/非连续映射限制。当前测试镜像 `02bbcd36a23870a14b28666f7ae3b3c4`（HEAD `9de7651b9205`），TV 已恢复 stock Android。详见 [40-MSTAR-DRM-PRIME-CMA-HEAP-2026-12-24.md](notes/confirm/40-MSTAR-DRM-PRIME-CMA-HEAP-2026-12-24.md)。
> **2026-12-24 11:50 PRIME/UDMABUF 测试：** 新增 `kms-prime`，临时启用 `CONFIG_UDMABUF=y`；memfd 需 `MFD_ALLOW_SEALING` + `F_SEAL_SHRINK` 后 UDMABUF_CREATE 成功，但 1920x1080 memfd 的 `PRIME_FD_TO_HANDLE` 失败，dmesg 为 `swiotlb buffer is full (sz: 2752512 bytes)`，尚未进入 gem_prime_import_sg_table。PRIME 导入未验证成功，属测试环境 DMA 映射限制；AOSP 真 gralloc/CMA buffer 仍需另测。详见 [39-MSTAR-DRM-PRIME-UDMABUF-TEST-2026-12-24.md](notes/confirm/39-MSTAR-DRM-PRIME-UDMABUF-TEST-2026-12-24.md)。
> **2026-12-24 11:48 恢复对齐功能：** alpha 根因确认是 GOP MIXER 空桩后，撤销 note36 期间临时关闭的 inactive GOP init / 5-mux OSD / Mode1 / VOPNBL 隔离提交（合并为 `9de7651b9205`）。新镜像 `d6dfb4814735a8cfbd6aab49e0d735a3`（HEAD `9de7651b9205` clean）已完成 recovery/normal 双路径文字视觉回归；alpha 仍只做背景淡入淡出、同 GOP 两层不做混合（见 note37）。TV 已恢复 stock Android。详见 [38-MSTAR-DRM-RESTORE-ALIGN-AFTER-MIXER-2026-12-24.md](notes/confirm/38-MSTAR-DRM-RESTORE-ALIGN-AFTER-MIXER-2026-12-24.md)。
> **2026-12-24 11:45 alpha 根因定位：** `utpa2k.ko` 的 `HAL_GOP_MIXER_EnableOldBlendMode` 等 GOP MIXER 函数是返回 9 的空桩（`SUPPORT_GOP_MIXER` 未编入），故同 GOP 的 window0/window1 没有真 alpha 混合器；`W_ALPHA` 只能让 overlay 对黑/OSD 背景淡入淡出。后续不要再用单个 `W_ALPHA` 位调参；真合成需 SC/OCMIXER 或多 GOP/vendor MI_OSD。详见 [37-MSTAR-DRM-GOP-MIXER-STUB-2026-12-24.md](notes/confirm/37-MSTAR-DRM-GOP-MIXER-STUB-2026-12-24.md)。当前稳定镜像 `f2fa55b498c1850cadcd2a810e887794`（HEAD `c5685ad35e4f`）双路径文字可见，TV stock Android 在线。
> **2026-12-24 11:40 alpha 重新校正：** 用户指出“透明度图里文字没透出但颜色变淡”后，在可见 fbcon 背景上重扫 plane alpha：0x0000 文字可见，0x4000/0x8000/0xc000/0xffff 均无文字透出但亮度变化（R 197/253/255/255）。这说明 `W_ALPHA` 只让 overlay 对黑/底层淡入淡出，并未与 primary/window0 做窗口间半透明合成；note19/21 的 alpha “已闭合”结论按黑屏背景误判，已加更正横幅。当前 stable 镜像 `f2fa55b498c1850cadcd2a810e887794`（HEAD `c5685ad35e4f`）recovery/normal 文字均可见；TV 已回 stock Android。详见 [36-MSTAR-DRM-ALPHA-WINDOW-MIX-2026-12-24.md](notes/confirm/36-MSTAR-DRM-ALPHA-WINDOW-MIX-2026-12-24.md)。
> **2026-12-24 11:08 overlay 颜色回归：** note34 镜像上 640x360 overlay 红色 buffer 显示成蓝色（中心均值 169.6/189.8/255.0），fbcon 白字无法发现。根因是 active GOP 的 `mstar_gop_align_active_extra()`（0x0A0/0x0EC/0x0FC 的 Android GOP0 运行态值）与 Linux 线性 ARGB/C_CSC=0x0D 组合造成通道处理异常；提交 `b7da07b5b4af` 删除该对齐，修复后红色矩形均值 255.0/128.1/130.3。最终镜像 `de23f42b15d1a05b463e5d1c63ae2f45`（HEAD `b7da07b5b4af` clean）recovery（含红 overlay）与 normal 均通过视觉回归；测试后回 stock Android。详见 [35-MSTAR-DRM-ACTIVE-EXTRA-COLOR-2026-12-24.md](notes/confirm/35-MSTAR-DRM-ACTIVE-EXTRA-COLOR-2026-12-24.md)。
> **⚠ 2026-12-24 10:58 黑屏回归修复（覆盖前面若干错误“正常”结论）：** 之前把相机平均亮度当显示成功，实际 note31/32/33 的 `CTRL0=0x4018` 等改动导致黑屏。子代理审计定位：清 DISP_EN 双路径全黑（commit `afb0d557` 恢复置位）；`mstar_gop_align_active_extra` 把 GOP0 值写到 GOP2 致使 normal 黑（`56206dab` gate 到 instance0）；primary blending 恢复为 GOP0 置位/GOP2 关闭（`49a86e5d`）；另有 GOP_MUX 保留 bootloader（`f241295e`）、inactive init 仅 recovery（`cd9c4cc4`）、取消强制 blend（`533da73`）。最终镜像 `6eae8f552b75d2d5f3fb9eaca2f90b50`（HEAD `49a86e5d07b3`）双路径均以相机帧确认 **fbcon 文字可见**（`blend-gop0-recovery-1053.jpg`、`blend-gop0-normal-1054.jpg`）；最终 recovery 上双平面 atomic 合成也通过（on RGB 152/154/255）。当前 TV 已恢复 stock Android。详见 [34-MSTAR-DRM-BLACK-SCREEN-REGRESSION-2026-12-24.md](notes/confirm/34-MSTAR-DRM-BLACK-SCREEN-REGRESSION-2026-12-24.md)。
> **2026-12-24 09:51 GOP_INT/0x424 归因：** kernel 提交 `9f4f63c6a6f4` 将 G_INT 掩码清 bit0/置 bit1（recovery 读回 0x01BA，低字节与 Android normal 0xBA 一致）；用 devmem 证明 `0x1F240424` bit1 写入 0x0806 后仍读 0x0804，是只读状态位而非驱动配置缺口。最终镜像 `ac6fbefad7a0e36cde8ba6531f9c4bcb`（clean 9f4f63c6）双路径显示正常，测试后回 stock Android。详见 [33-MSTAR-DRM-FINAL-INT-STATUS-2026-12-24.md](notes/confirm/33-MSTAR-DRM-FINAL-INT-STATUS-2026-12-24.md)。
> **2026-12-24 09:41 GOP0 最终寄存器 diff：** 当前镜像（`084ed3d5a4c0ccd1486cbcf906193076`/kernel `18743356f1c0`）GOP0 与 Android normal dump 在 0x1F240400..0x1F2406C4 仅剩 8 项差异：GOP_INT 动态位、0x424 bit1（未归因）、MIU_SEL AFBC（线性 buffer 不设）、window priority（overlay 默认在上）、0x4FC bit11 硬件不保留、W_RBLK 地址（各自 framebuffer）、primary W_ALPHA bit15（XRGB 不设 new-alpha-mode）。其余全局/窗口/CSC/GOP_MUX/OSD/Mode1 均一致。详见 [32-MSTAR-DRM-FINAL-REG-DIFF-2026-12-24.md](notes/confirm/32-MSTAR-DRM-FINAL-REG-DIFF-2026-12-24.md)。
> **2026-12-24 09:38 活跃 GOP 对齐：** kernel 提交 `ef30a3924bc3`（活跃 GOP 额外 0x4A0/0x4EC/0x4FC 对齐，primary blending=1）和 `18743356f1c0`（HS_PIPE 非零时清 CTRL0 bit15）。镜像 `084ed3d5a4c0ccd1486cbcf906193076`（clean 18743356）双路径验证：recovery/normal 均 CTRL0=0x4018、0x1F2404A0=0x4000、0x1F2404EC=0x8123、0x1F240600=0x4051，fbcon 正常；0x1F2404FC 读回 0x03FF（bit11 未保留），MIU_SEL AFBC 位与 primary W_ALPHA bit15 保留差异（线性/XRGB buffer）。测试后回 stock Android。详见 [31-MSTAR-DRM-ACTIVE-ALIGN-2026-12-24.md](notes/confirm/31-MSTAR-DRM-ACTIVE-ALIGN-2026-12-24.md)。
> **2026-12-24 09:26 非活跃 GOP vendor 额外 init：** kernel 提交 `20bc96a25f7b` 对非活跃 GOP 补 vendor HAL_GOP_Init/MDrv_GOP_Init per-GOP 写与 SetRegDMA 零分支，并显式 SetVOPNBL(0)。镜像 `dc200278fca89898112e0a39fcded344`（clean 20bc96a2）双路径验证：recovery GOP0/非活跃 GOP1 读回 0xD0FD/0x1000/0x1790（base+0x70/+0xD4/+0xF0），normal GOP2 同样正常，Mode1=0xC2/OSD=0xF800/GOP_MUX=0x81 保持。测试后回 stock Android。详见 [30-MSTAR-DRM-VENDOR-EXTRA-INIT-2026-12-24.md](notes/confirm/30-MSTAR-DRM-VENDOR-EXTRA-INIT-2026-12-24.md)。
> **2026-12-24 09:20 Mode1 对齐：** kernel 提交 `34d0646f6094` 在 GOP init 中置 `0x1F26216C` bits[7:6]（GOP0/mux1 Mode1 enable），保留 VOP path 低2位=2，读回 `0xC2` 与 Android normal 一致。镜像 `33d58c6222137bde95f3c06ca6abd09a`（clean 34d0646）双路径验证：recovery 与 normal 均读回 Mode1=0xC2、GOP_MUX=0x81、OSD=0xF800，fbcon 正常；测试后回 stock Android。当前 GOP_MUX/OSD/Mode1/SetVOPNBL/IPSel 均与 Android normal 数值一致。详见 [29-MSTAR-DRM-MODE1-2026-12-24.md](notes/confirm/29-MSTAR-DRM-MODE1-2026-12-24.md)。
> **2026-12-24 09:15 GOP_MUX 0x81 对齐：** kernel 提交 `d635c1f72185` 在 GOP init 后写 `G_GOP_MUX=0x81` 并按新 map 写 OSD enable（GOP0→mux1/3/4、GOP1→mux0、GOP2→mux2，合计 `0xF800`）。镜像 `09e2e7812c8b418baeb5c08f46c64e7a`（clean d635c1f7）已双路径验证：recovery GOP0 与 normal GOP2 的 GOP_MUX=0x81/OSD=0xF800，fbcon 均正常；寄存器调查确认 GOP_MUX 高位字段读回 0、SetVOPNBL/IPSel 现值已匹配、手工 Mode1=0xC2 在 recovery 不影响显示且未写入驱动。测试后回 stock Android。详见 [28-MSTAR-DRM-GOPMUX-81-2026-12-24.md](notes/confirm/28-MSTAR-DRM-GOPMUX-81-2026-12-24.md)。
> **2026-12-24 09:07 全 GOP 的 OSD enable：** kernel 提交 `216db07cc77f` 把 `mstar_gop_osd_mux_enable` 扩到全部 5 个 mux 字段，并对非活跃 GOP 也执行 OSD enable（SetGOPEnable2SC 子集）。镜像 `46c89af64ceea4798e2ac7a5b6d2d9dc`（clean 216db07）双路径验证：recovery（GOP0/GOP_MUX=0x42）与 normal（GOP2）OSD enable 都读回 `0xF800`，GOP_MUX 仍为 0x42，fbcon 正常；测试后回 stock Android。详见 [27-MSTAR-DRM-ALL-GOP-OSD-2026-12-24.md](notes/confirm/27-MSTAR-DRM-ALL-GOP-OSD-2026-12-24.md)。
> **2026-12-24 09:02 非可见 GOP 批量初始化：** kernel 提交 `9530dc8e9768` 在 `mstar_gop_pipe_init` 后对非活跃 GOP1/GOP2（或正常路径的 GOP0/GOP1）执行硬件 init（CTRL/clock/pixel-base），对应 Android MI_OSD 批量 `MApi_GOP_InitByGOP` 的简化子集；不动窗口、OSD enable、GOP_MUX。镜像 `57b903d7123ebde368a9fa078bfbace9`（clean 9530dc8）已双路径验证：recovery GOP0 下 GOP1/2 初始化为 0xC008、活跃 GOP0=0xC018，OSD=0xD800/GOP_MUX=0x42 不变，fbcon 正常；normal GOP2 下 GOP0/1 初始化且显示正常。测试后回 stock Android 在线。详见 [26-MSTAR-DRM-INACTIVE-GOP-INIT-2026-12-24.md](notes/confirm/26-MSTAR-DRM-INACTIVE-GOP-INIT-2026-12-24.md)。
> **2026-12-24 08:51 DRM zpos/blank：** kernel 提交 `ea89230e4bcc` 给 primary/overlay 暴露标准 `zpos` 属性，并在 CRTC atomic_begin 按 zpos 写 `G_WIN_PRIO`（overlay 上=0x0001，primary 上=0x0010）；镜像 `68b0fd60883ba59c23f483c2206a06c4` 已上板：normal 优先级 0x0001 红色 overlay 可见，swap 优先级 0x0010 被 primary 覆盖；fb blank `echo 1/0` 使 win0 `0x0051→0x0050→0x0051` 并触发 CRTC disable/enable。测试后回 stock Android。详见 [25-MSTAR-DRM-ZPOS-BLANK-2026-12-24.md](notes/confirm/25-MSTAR-DRM-ZPOS-BLANK-2026-12-24.md)。
> **2026-12-24 08:43 normal GOP2 路径闭合：** 用 note15 的一次性 bootcmd（从测试镜像直接 dd 写 MPOOL 两份 Env）冷启，当前 `mstar-drm` 正常选到 `GOP2 (1 GWIN)`，fbcon 可见，KMS PAGE_FLIP 成功（0x9b900000↔0x9c100000）；随后从测试镜像写回 Env 备份并 powercycle，stock Android 恢复在线。note17 的“正常 p8/GOP2 未验证”开放项闭合。详见 [24-NORMAL-GOP2-DRM-2026-12-24.md](notes/confirm/24-NORMAL-GOP2-DRM-2026-12-24.md)。
> **2026-12-24 08:38 GOP 缩放结论：** 厂商 `SetStretchWin/HSCALE/VSCALE` 都按 GOP 实例而非窗口，GOP 只有 per-GOP 全局 scaler，没有 per-window scaler；DRM overlay/primary 保持 1:1 是硬件约束，用户态需先缩放 buffer。driver 无新提交；`kms-overlay` 增加 `src-w/src-h` 验证：320x180→320x180 成功，640x360→320x180 返回 `-ERANGE` 且驱动无更新。测试后回 stock Android 在线。详见 [23-GOP-SCALING-LIMIT-2026-12-24.md](notes/confirm/23-GOP-SCALING-LIMIT-2026-12-24.md)。
> **2026-12-24 08:30 DRM overlay 几何：** kernel 提交 `93d23067f6a8` 支持 overlay 1:1 部分窗口定位（`can_position=true`；源裁剪折入 `W_RBLK`；目的矩形写 `W_HSTR/HEND/VSTR/VEND`；要求不缩放、H 偶对齐、W_RBLK 32B 对齐），并修正 `W_SIZE` 单位（厂商为字节数，旧驱动大 8 倍）及 16bpp 判断。镜像 `out/m7642-disp-gop0win.img` md5 `db53777b1b949910a1cccafd122bae38`（kernel `93d23067f6a8` clean）已上板：640x360+200+100 读回 HSTR=0xC8/HEND=0x348/VSTR=0x64/VEND=0x1CC/W_SIZE=0x002A3000，400x200+1000+600 也显示在右下区域；全屏 fbcon/overlay 正常；08:35 进一步用 quad 图案验证源裁剪（src(960,540) 时 W_RBLK=0x7C4F5700 = 基址+540*7680+960*4，窗口仍为 200x100+320x180）。测试后已回 stock Android 在线。详见 [22-MSTAR-DRM-OVERLAY-GEOMETRY-2026-12-24.md](notes/confirm/22-MSTAR-DRM-OVERLAY-GEOMETRY-2026-12-24.md)。
> **2026-12-24 07:40 DRM plane alpha/blend-mode：** kernel 提交 `6debbc904409`（overlay 接入标准 DRM `alpha` 属性：16-bit 高 8 位写 `W_ALPHA` 低字节，逐像素 alpha 保持 bit15 new-alpha-mode）和 `2cc0069e1601`（两个 plane 暴露 COVERAGE blend mode，消除“pixel format with alpha exposed but blend mode not setup” warning）。镜像 `out/m7642-disp-gop0win.img` md5 `0a33545c862170d623b07d31dc028af9`（kernel HEAD `2cc0069e1601` clean）已上板：plane alpha 0/0x4000/0x8000/0xc000/0xffff 与 pixel alpha 0x00/0x40/0x80/0xc0/0xff 均连续混合，0 透明、0xffff 不透明；alpha=0x8000 相机帧明显粉红混合。测试后已用修复后的 `tools/host/powercycle` 回到 stock Android 在线，p26 仍为该镜像，Env 原厂。详见 [21-MSTAR-DRM-PLANE-ALPHA-2026-12-24.md](notes/confirm/21-MSTAR-DRM-PLANE-ALPHA-2026-12-24.md)。
> **2026-12-24 07:30 米家 IR 根因修复：** 电视遥控挂在 `xiaomi.wifispeaker.oh2p`（did 866227196）下，云端虚拟遥控 DID 在重建遥控或重启音箱后会变；`mihome-ctl ir-send` 读取的 `mi-ir.json` 缓存长期停留在旧 DID（默认状态目录又在只读 `/` 上，`mihome-ctl ir` 无法刷新），旧 DID 要么 `-6 no permit`，要么 code0 但不出红外。新增 `tools/host/mi-ir-send.py`，每次发送前现取 `/v2/irdevice/controllers` 当前 DID 并立即 click（失败刷新重试）；`_mihome.sh ir_power`、`tvpower.sh` 及 run*.sh 已全部改走该 helper。07:22 现取 DID 发 POWER 已把电视从 0 W 唤醒到 82 W、ADB 在线；07:27 helper 发 MUTE 实测 `STREAM_MUSIC` 静音从 false→true。详见 [20-MIHOME-IR-DID-2026-12-24.md](notes/confirm/20-MIHOME-IR-DID-2026-12-24.md)。
> **2026-12-24 06:32 状态：** 电视已由用户恢复并回到 stock Android 在线（ADB 可读、插座约 79 W）；p26 是已测 overlay-alpha 镜像 `5db30ad7fca0cd683feb904b877fe97e`，kernel HEAD `252665c6cae0`，MPOOL Env 原厂。米家 IR 重置后只短暂可用，用户又重置过；**禁止从测试镜像用 busybox reboot -f 回 Android**。详见 [19-MSTAR-DRM-OVERLAY-GOP0WIN1-2026-12-24.md](notes/confirm/19-MSTAR-DRM-OVERLAY-GOP0WIN1-2026-12-24.md)。
> **✅ 2026-12-23 18:40 恢复完成：串口 U-Boot 控制台 `run recoverycmd` 起 Debian，`insmod /lib/modules/7.4.0+/mstar-fcie.ko` 后写回 `/vendor/etc/init/init.fusion.rc`（md5 `8e6eaea0a31e2509227591dbcaa60880`），冷 powercycle 后 stock Android 正常；adb `192.168.10.61:5555` 在线、`sys.boot_completed=1`、`/vendor/etc/boottrace.sh` 不存在。经过与证据见 [INCIDENT-2026-12-23-vendor-init-hook.md](notes/INCIDENT-2026-12-23-vendor-init-hook.md)。**
> **2026-12-23 显示线阶段交接见下一节；2026-12-21 总纲保留为历史。**
> **第一要务：`RULES.md` 文首「绝不整盘裸写 eMMC」。**
> **2026-12-22：display/TCON 已升为第一优先级；phase-0 静态分析见 [DISPLAY-SCAN-STATIC-2026-12-22.md](notes/DISPLAY-SCAN-STATIC-2026-12-22.md)。**
> **2026-12-23：显示模块机理总览与移植蓝图见 [DISPLAY-MECHANISM-MAP.md](notes/DISPLAY-MECHANISM-MAP.md)。**
> **2026-12-23 全流程确认（在板二进制/内存/寄存器）：[notes/confirm/00-FULL-FLOW-CONFIRMATION.md](notes/confirm/00-FULL-FLOW-CONFIRMATION.md)；独立审计：[notes/confirm/07-audit.md](notes/confirm/07-audit.md)；寄存器/内存 CSV：[05-register-inventory.csv](notes/confirm/05-register-inventory.csv)、[05-memory-map.csv](notes/confirm/05-memory-map.csv)。**
> **2026-12-23 19:xx 板卡恢复后的动态验证：[09-DYNAMIC-VERIFY-2026-12-23.md](notes/confirm/09-DYNAMIC-VERIFY-2026-12-23.md)；移植准备：[10-PORT-PREP-2026-12-23.md](notes/confirm/10-PORT-PREP-2026-12-23.md)；HWC/MI_OSD 静态底稿：[11-HWC-MI_OSD-STATIC-2026-12-23.md](notes/confirm/11-HWC-MI_OSD-STATIC-2026-12-23.md)；移植详细底稿：[12-PORT-PREP-DETAIL-2026-12-23.md](notes/confirm/12-PORT-PREP-DETAIL-2026-12-23.md)。关键更新：可见 GOP0 window 的每帧写者是 MI_OSD（`graphic_mi_work`），GFLIP 仅做 GetVsync；`HWC_GWIN_IN_HWWINDOW0` 未被 HWC 读取；Mode1 的 0xC0 由 HWC 启动写入（低 2 位来源未闭合）；CSC 0x30 写者仍待闭合。**
> **2026-12-23 22:xx 首轮 GOP0 window-only 测试：[13-GOP0-WINDOW-ONLY-TEST-2026-12-23.md](notes/confirm/13-GOP0-WINDOW-ONLY-TEST-2026-12-23.md)。BCB recovery 路读回窗口属性与预期一致，但屏幕仍为 recovery bootlogo/雪花，不显示预置测试图；Mode1/GOP_MUX/OSD 运行期写入未出图。板子测试后已冷启回 stock Android。**
> **2026-12-23 22:5x 显示线修复（已上板验证）：** `W_RBLK` 是 **MIU 总线地址**（第 1 DRAM 窗口 `bus = CPU物理 − 0x20000000`），`C_CSC=0x0D` 才给出正确 RGB/灰度。提交 `d3e3832285be`；新镜像 `out/m7642-disp-gop0win.img` md5 `b66a6b1d4f3d96b76ba81b9437b2c09c`（7.4.0+ #4）已通过 BCB 启动、加载新模块；1920×1080 四象限/彩色测试图全屏正确显示，`flips_per_sec=0` 下 `/dev/fb0` 更新实时上屏。详见 [14-DISPLAY-MIU-FIX-2026-12-23.md](notes/confirm/14-DISPLAY-MIU-FIX-2026-12-23.md)。**
> **2026-12-24 双路径 + fbcon：** 驱动提交 `c79876d892e7` 自动选择 bootloader 可见 GOP（normal→GOP2，recovery→GOP0）；DTS 提交 `ec04f91f6761` 增加 `console=tty0`；initramfs 自动 `insmod mstar-gflip`。最终镜像 `out/m7642-disp-gop0win.img` md5 `f33110041ebcf0c101c2f9ee6c4f435e`（kernel git clean）已在 **normal (bootcmd/GOP2)** 与 **recovery (BCB/GOP0)** 两路复测，均自动加载驱动并显示标准 Linux fbcon 文字。详见 [15-FB-DUALPATH-FBCON-2026-12-24.md](notes/confirm/15-FB-DUALPATH-FBCON-2026-12-24.md)。**
> **2026-12-24 标准 DRM 里程碑：** 工作区启用 `CONFIG_DRM_SIMPLEDRM=y`、`CONFIG_DRM_FBDEV_EMULATION=y`、关闭 `CONFIG_FB_SIMPLE`；两路启动均注册 `/dev/dri/card0`，`/dev/fb0=simpledrmdrmfb`，1920×1080 固定模式，fbcon 与直接 `/dev/fb0` 写入均经 DRM fbdev client 到 GOP 扫描内存。镜像 `bec80df0c8aa8568e06c19e12dba1491`；详见 [16-DRM-SIMPLEDRM-FBDEV-2026-12-24.md](notes/confirm/16-DRM-SIMPLEDRM-FBDEV-2026-12-24.md)。仍是固定模式/单主平面软件 blit；下一步自有 mstar DRM/KMS 硬件 CRTC/plane，再 HWC/MI_OSD/AOSP。**
> **2026-12-24 自有 MStar DRM/KMS 首版：** 提交 `9ce894304a0e` 新增 `drivers/gpu/drm/sysfb/mstar_drm.c`（`CONFIG_DRM_MSTAR=y`），标准 `/dev/dri/card0`，`/dev/fb0=mstar-drmdrmfb`，CRTC enable 执行已验证的 GOP 初始化/窗口/scaler/路由序列。recovery（GOP0）与一次 normal file-boot 均显示 fbcon；仍用 sysfb shadow plane/固定 boot 内存，尚无直接 GEM/CMA scanout、page flip、多 GOP/HWC。详见 [17-MSTAR-DRM-2026-12-24.md](notes/confirm/17-MSTAR-DRM-2026-12-24.md)。**
> **2026-12-24 直接 GEM/CMA 扫描 + KMS page flip：** 提交 `a344bbd49227` 把 mstar-drm 主平面改为直接 GEM-DMA/CMA 扫描（无 sysfb shadow blit），`CONFIG_CMA=y`+`CONFIG_DMA_CMA=y`、DTS `cma=32M`。recovery/normal 两路的 fbdev CMA buffer 均打印 `dma 0x9b900000 bus 0x7b900000` 并显示 fbcon；raw KMS `PAGE_FLIP` 翻到第二块 CMA buffer `dma 0x9c100000 bus 0x7c100000`（全屏红）成功并翻回 `orig_fb=40`。镜像 md5 `e1a48bac063bc38b381dd85da097856b`；仍是固定模式单 primary plane，无多 GOP/HWC/AOSP。详见 [18-MSTAR-DRM-GEM-PAGEFLIP-2026-12-24.md](notes/confirm/18-MSTAR-DRM-GEM-PAGEFLIP-2026-12-24.md)。**
> **2026-12-24 GOP0 第二 GWIN 的 DRM overlay：** 提交 `9e5eda098e38`（overlay）+ `7364bb578456`（ARGB8888 format）。GOP0 window1 通过 DRM `SETPLANE` 验证：primary id35，overlay id38，ARGB fb44（dma 0x9c100000 / bus 0x7c100000）全屏显示；关闭后 W_CTRL0 0x4050，primary 恢复。全屏 opaque 成立；alpha 边界由后续 252665 提交推进。镜像 `9e09223ecf964acc10dd463c92c6228c`；见 [19-MSTAR-DRM-OVERLAY-GOP0WIN1-2026-12-24.md](notes/confirm/19-MSTAR-DRM-OVERLAY-GOP0WIN1-2026-12-24.md)。**
> **2026-12-24 GOP new-alpha-mode：** 提交 `252665c6cae0` 把 overlay 的 W_ALPHA 写成 `0x80ff`（bit15 new alpha mode）并 commit。镜像 `5db30ad7fca0cd683feb904b877fe97e` 上板：alpha=0 的 overlay 透明、primary fbcon 可见；alpha=0x80 中间透明度仍待量化。当前 p26 是该镜像，TV 已通过标准 powercycle 回到 Android。详见 note19。**
> **⚠ normal 测试的 Env 恢复：** 一次性 bootcmd 的 `saveenv` 不能保证两份 mboot Env 都恢复；实测会再次落回测试镜像。恢复时串口进 U-Boot 手动跑原厂 boot 命令进 Android，再从 Android 用 `tvroot` 把原厂 Env 写回 MPOOL `seek=736` 和 `seek=752`（md5 `6ea165f94c46f1849206f24dcad2e63e`）。详见 note15 §1。当前板子已恢复 stock Android。
> 事故记录：[INCIDENT-2026-12-11-emmc.md](INCIDENT-2026-12-11-emmc.md)；
> 恢复过程/事故前进度：[RESUME-2026-12-20.md](RESUME-2026-12-20.md)。

## 2026-12-23 显示线阶段交接（最新）

> 本节是 2026-12-23 显示线阶段的交接；下面的 2026-12-21 总纲保留为历史。
> 当前板子：**2026-12-23 18:40 已恢复 stock Android normal；adb `192.168.10.61:5555` 在线，`sys.boot_completed=1`，vendor 的 `init.fusion.rc` 已回原 md5 `8e6eaea0a31e2509227591dbcaa60880`。** 事故与恢复过程见 [INCIDENT-2026-12-23-vendor-init-hook.md](notes/INCIDENT-2026-12-23-vendor-init-hook.md)。本阶段没有整盘写 eMMC。

### 结论与状态

```text
显示：仍未全屏打通。正常路径 GOP2 window0 -> 0x2D100000 只出上半屏；下半屏仍条纹。
无可用硬件显示输出 capture。DIP OP_CAPTURE 能返回成功但不写目标 buffer。
无一套已证实能解释下半屏的显示线。
GOP 选择：mboot 正常路径 env bootlogo_gopidx=2 -> GOP2；recovery logo 路径 -> GOP0；每条 mboot 初始化路径只初始化一个 GOP。
Android 内核 mstar_fb_probe 另行固定以 GOP0（fb0）做初始化（§109）；MI_OSD_Init 的 helper 还会遍历所有非 bootlogo GOP 调 MApi_GOP_InitByGOP（§114）。Android 最终 UI 是 GOP0 window0，GOP2 window 在运行态被禁用。
```

### 已确认 / 已排除

- GOP2 window0 -> `0x2D100000`：上半屏白，下半屏斜/竖条纹；GOP0/GOP1/GOP2 其它窗口、
  OSD、alpha、buffer 地址等已多次排除。
- 正常/recovery 的 GOP 基线差已解释：正常 p8（bootargs 含 `delaylogo=true`）按
  env `bootlogo_gopidx=2` 选 GOP2；recovery 的 `showLogo` 由 `isBootToRecovery()`
  强制 gopidx=0，选 GOP0。两种路径不能互相推断。
- Android 内置 fbdev 的 `mstar_fb_probe`（built-in）固定以 **GOP0** 做初始化并注册
  fb0：`_HAL_GOP_Init(0)` → mirror/OutputColor → SetDstPlane → TransClr → Blending
  → 仅当 `MDrv_GRAPHIC_IsInit(0)` 为假时才 `InitGopPart(0)`（§109）。`IsInit` 读
  GOP0 HS_PIPE；运行态非零，且运行态 GOP0 全局 CTRL0=0x4018（无 InitGopPart 必写
  的 bit15），与 GOP0 没执行 InitGopPart 一致；该值可能由 bootloader 留下，不能
  据此断定 probe 时状态（§88 的归因需动态核实/降级）。
- **Android 实际是多 GOP 初始化（在板二进制，§114）**：`MI_OSD_Init` 的硬件 init
  helper（mik 0x180338）按 `MApi_GOP_GWIN_GetMaxGOPNum()` 遍历全部 GOP，跳过
  bootlogo GOP 后对每个实例调用 `MApi_GOP_InitByGOP()`，并再
  `EnableMultiAlpha`/`MIUSel`。UTPA2k 的 `Ioctl_GOP_Init` 会调
  `HAL_GOP_SetGOPEnable2SC`，它读 GOP_MUX 的 5 个 3-bit 字段并按每个匹配字段写
  0x1F260018 的 bit(15−mux)。GOP_MUX=0x81 时 GOP0→bit14/12/11、GOP1→bit15、
  GOP2→bit13，合起来正好是实测 **0xF800**。所以 Android 正常最终状态 = bootloader
  bootlogo GOP + `MI_OSD_Init` 对非 bootlogo GOP 的循环初始化，并不只是 GOP0/GOP2
  两个实例。Linux `mstar-gflip` 只有一个 `gop_instance`（默认 GOP2），缺少这一整层。
  但 §124：在板 `HAL_GOP_GetMaxGwinNumByGOP` 给出 GOP0/1 各 2 win、GOP2 1 win；
  Android runtime 实际只有 **GOP0 win0 EN=1**，GOP0 win1/GOP1/GOP2 window 都
  disabled。窗口寄存器步长是 **0x80 B**（0x20 个 16-bit 寄存器）：GOP0 win1 基址
  是 `0x1F240680`（CTRL0=0x0060），而 `0x1F240640/644` 是 GOP0 win0 的
  W_SIZE_L/H（`0x7E9000` = 1920x1080x4）。GOP0 win0 完整快照：W_CTRL0=0x4051
  (format5/blending=1)、RBLK=0x30244000、HEND/VEND=0x780/0x438、
  PITCH=0x780、ALPHA=0x80FF、SIZE=0x7E9000。当前驱动
  `mstar_gflip_blending_off` 最终把 bit14 清 0，且只写 W_ALPHA 低字节；这是与
  Android 最终态的显式差异，但早先开 blending/alpha 测试未修复下半屏。
  可见 UI 在 GOP0 win0，GOP2 是 1 GWin 实例（2G/1G 编号与 GWin 数 2/1 对齐，未证明是带宽含义）。
  注意：这条多 GOP 初始化属于 **vendor MI_OSD 路径**；系统 built-in mstar_fb
  （fb0/可见 GOP0）只使用 `_HAL_GOP_Init`，不需要这 21+17 次额外写（§131/§132）。
- §134：Android CSC 是 per-instance：GOP0/GOP1=0x30，GOP2=0x0D；当前驱动
  `mstar_gflip_show` 对所有实例都写 C_CSC=0x000D，DT 指向 GOP0 时会覆盖0x30。
  运行态 GOP0 window format5+CSC0x30，而 built-in `_fb_gwin_update` 用的是
  ABGR8888/format7；§137 在板二进制确认 `_fb_gwin_update` 置 w3=7，且
  `mstar_fb_pan_display` 只在 current->comm=="recovery" 时调用它；§137.4 还确认
  在板 `mstar_fb_probe` 调用图中**没有** `_fb_gwin_update`，probe 只做全局
  init/注册 fb0，因此 normal 可见 window 必由 MI_OSD/HWC 建立。该格式/CSC差异
  需动态确认，不一定与下半屏
  相关；按 vendor “RGB 只清 bit4”的语义，GOP0 候选值可测 0x20（GOP2 基值0x0D），
  而 Android 运行态为0x30。
  另外源码 `gop_instance=2`/未使用 `#define GOP_INSTANCE 2` 与“Default 0”
  注释不一致，DT 缺失时会回退到 GOP2，应清理。注意 GOP 全局 OutputColor
  bit10 是另一条颜色路径，驱动已清 bit10；不要把 window CSC 混同于它（§135.4）。
- §127：`MI_OSD_LayerCreate` 的 GOP 选择来自调用方 layer config 的第一个 u32，
  它直接传给 `MApi_GOP_GWIN_SwitchGOP`（`MI_OSD_LayerCreate` 0x17f3f8/0x17fab4），
  不是从 OsdConfig zorder 反推。`mstar_fbdev_mi` 的 `FB_LAYER_ID=1` 很可能就是
  这个 GOP index，因此 **vendor mstar_fbdev_mi 的 FBDEV0 MI layer 很可能走 GOP1**。
  §128 对齐了表项偏移：`+4` 为 `FB_LAYER_ID`，`+20/+24` 为
  `FB_WINDOW_WIDTH/HEIGHT`，`+28/+32` 在 layer create 前被当前 timing 覆盖；
  `MI_OSD_LayerCreate` config 的 `+0` 正是 `+4` 的 GOP index。
- §129：**必须区分两个 fbdev 路径**：
  - built-in `mstar_fb`：初始化 GOP0 并注册系统 fb0；Android runtime 唯一 active
    的 GOP0 win0（`W_CTRL0=0x4051`，format5=ARGB8888，blending）与这条路径相符；
  - vendor `mstar_fbdev_mi`：`[FBDEV0] FB_LAYER_ID=1`、format8；其 MI layer 很可能
    走 GOP1，但 runtime GOP1 win0 是 disabled，不是可见 UI。
  - 当前 Linux DT `gflip` 节点设 `mstar,gop-instance = <0>`，probe 中覆盖模块参数
    （source 变量仍为 2、旁边注释写 default0，需清理），**当前可见显示路径实际仍是
    GOP0**。不要仅凭 FBDEV0/FB_LAYER_ID=1 把主可见 fbdev 改成 GOP1；GOP1 仅用于
    明确模拟 vendor mstar_fbdev_mi 的 MI layer 时。
  - §130：built-in `mstar_fb_init` 在内核阶段先注册（fb0），vendor
    `mstar_fbdev_mi` 在 early-boot 才 insmod 并注册自己的 framebuffer（通常得到
    下一个空闲 fbN，通常 fb1）；`[FBDEV0]` 是 vendor controller 编号，不等于
    Linux `/dev/fb0`。需在板子恢复后确认 `/sys/class/graphics/fb*` 的实际顺序。
  - §131：参考源码 `mdrv_graphic_io.c` 证实 built-in `mstar_fb` 的
    `_fb_gwin_update()` 硬编码 GOP0/win0、`E_DRV_GOP_COLOR_ABGR8888`、32bpp；
    运行态 GOP0 win0 为 enabled/32bpp 类格式，系统 fb0 路径进一步确认对齐 GOP0。
  - §133：在板 `MHal_GRAPHIC_InitGopPart` 会置 CTRL0 bit15、MULTI_ALPHA
    bit10、BANK_FWR bit7、清 GOP clock disable、按 mux0..2 置 OSD enable；
    没有 SetPipeDelay。运行态 GOP0 HS_PIPE=0x11c（非零）、CTRL0=0x4018
   （bit15=0），说明 Android 的 built-in fb 跳过了 InitGopPart；当前 Linux
    驱动不调用 InitGopPart 与此一致。仅当 HS_PIPE=0 时才需要补这组初始化。
  - **GFLIP（confirm/08）**：Android Image 内置 `/dev/gflip`；`MHal_GFLIP_SetFlipToGop`
    只写 `W_RBLK`/`SUB_RBLK`/TLB/bank，不写 format/CSC/几何/alpha/blending/GOP_MUX；
    libutopia 有 mode=1 走 ioctl / mode!=1 直接 MMIO 的双路径；它是可见 GOP0 window
    **W_RBLK 动态地址**的候选，不是 format/CSC 写者。实际调用进程/模式需动态确认。
- §126：MI_OSD_Init 构造的 GOP_InitInfo 在栈上是 packed 布局：+0 PanelWidth、
  +2 PanelHeight、+4 HStr、+6 EnableVsyncFlip=1、+7 RBAdr（layout 0x16c 的
  field8+field16）、+15 RBLen（layout 0x16c 的 field24）。0x16c=364 与
  `OsdDefine.ini [FBDEV0] FB_MMAP_ID=364` 相同；在板确认 layout 0x16C 名为
  `directfb_frame1`（动态 heap，最大 `0x1200000`），不等于固定的 `MI_GOP_GWIN_RB`。
- **Android 在板启动顺序（init.fusion.rc.orig，md5 8e6e…）**：early-init 加载
  `utpa2k.ko`/`xcker.ko`/`mik.ko`；pre-bspko 写 `start hwcomposer/surfaceflinger`；
  early-boot 才 insmod `mstar_fbdev_mi.ko`/`dtv_driver.ko`。`MI_OSD_Init` 由
  `mstar_fbdev_mi` probe 的 `mstar_FB_InitContext` 触发（§121），不是在 mik 加载时。
  因此 HWC/SF 可能先于 OSD 初始化启动，需用户态等待/重试；静态排查显示首次可见
  状态时按这些 insmod/start 触发点判断。
- mboot 的每条 logo 初始化路径只处理一个 GOP（`MsDrvGOP_Init` 内只有一处
  `MApi_GOP_InitByGOP` 调用，无 GOP0/1/2 循环；该条来自 mboot 参考源码，最终以
  bootloader/Android 二进制为准）；Android 侧的多 GOP 循环在 `MI_OSD_Init`
  的 helper（§114），Linux 若使用 GOP0/GOP1 必须自己补实例初始化，不能只写
  window 寄存器。
- `m_u8LogoGopIdx` 只是 env 缺失时的 fallback：来源是 E_DB_MISC（dbtable index 10），
  不是 Android misc；本机 env 已有 `bootlogo_gopidx=2`，所以当前 GOP2 基线不读它。
- 面板是 `LINK_EXT` + link-ext 51（`LINK_VBY1_10BIT_8LANE`）；mboot 顶层
  `MsDrv_PNL_Init` 该分支走 `0x5555/0x55` + `ForceSetPanelDCLK(2x)` +
  `Init_MISC(4K2K_60HZ)`，不检查 `m_bPanelDualPort`。但低层 `MApi_PNL_Init`
  会读该位：`MApi_PNL_Init_U2` -> helper 0x313c80 -> `_MAPI_PNL_SetMFTMode`，
  返回 mode（link-ext 51 时 dualport=1 -> 2、0 -> 5）并存入 private+0x2F6E。
  link-ext 51 在 `MHal_PNL_Init_MOD` 的短跳表实际落到 0x3392d4（条件写
  `0x1F2064B0=0x22`；该函数另有 0x3388f0 动态写点和 0x10/0x45 分支，且
  `MHal_PNL_Haps_Patch` 另写 0x20，实测 0x0D 无直接常数写点，见 note §96/§100），
  不读该 mode；主路径不写 MOD_4A（`0x1F206494`）。
  因此“缺 VOP_21/MOD_4A 双口位”目前不是已证实原因，MFT mode 最终写哪个硬件
  寄存器尚未确定。
- Android stock 正常全屏实测（2026-12-23）：`0x1F206494=0x0000`（MOD_4A bit1=0）、
  `0x1F223C00=0x5555`、`0x1F223C04=0x0055`、`0x1F206404=0x0FF0`。所以 Android
  全屏并不依赖 MOD_4A[1]。原始 dump：
  [notes/static/display-android-pnl-2026-12-23.txt](notes/static/display-android-pnl-2026-12-23.txt)。
- Linux 实测（2026-12-23，recoverycmd 启动 `our.img` 7.4.0+ #20，**未加载显示
  模块**）：同一组 19 个 PNL/TCON 寄存器与 Android 完全一致，包括 MOD_4A=0、
  通道顺序 `0x89AB/0x4567/0x0123/0x00DC`、`0x1F206420..42C`、
  `0x1F223C00/04=0x5555/0x55`。因此**下半屏不在 PNL/TCON 基线寄存器**。
  raw: [notes/static/display-linux-pnl-2026-12-23.txt](notes/static/display-linux-pnl-2026-12-23.txt)。
  注意这次是 recovery 路径（基线 GOP=GOP0），不是正常 p8（GOP2）。
- 同一轮 SC/TG 对照（Android normal ↔ Linux recovery、无模块）：PNL 全同，但
  SC1 mux `0x1F201754=0x0C→0`、SC1 window `0x1F205C04=0x0630→0`、
  SC window `0x1F264040=0x2C01→0x2001`、OSD `0x1F260018=0xF800→0xD800`、
  GOP_MUX `0x1F2405F8=0x81→0x42`、`0x1F26216C=0xC2→0x02`（低 2 位 VOP path 相同=2，差异 bits[6:7] 候选见 §122）；
  SC2 mux `0x1F201594=0x21` 两侧相同。差别集中在 Android xcker 的输出路由层，
  但本次 Linux 是 recovery，Android 是 normal，需同路径对照才能定因。
  raw: [notes/static/display-android-sctg-2026-12-23.txt](notes/static/display-android-sctg-2026-12-23.txt)、
  [notes/static/display-linux-scmux-2026-12-23.txt](notes/static/display-linux-scmux-2026-12-23.txt)。
- Linux `mstar-pnl` 只回放 SC/TG，没有 PNL 层初始化（DCLK 2x / Init_MISC /
  OutputConfig / LPLL）；其回放表只写 `0x1F201xxx` + `0x1F260xxx-0x1F267xxx`，
  不碰 `0x1F206xxx` / `0x1F223xxx`，因此不会覆盖 mboot 的 PNL/TCON 输出配置。
- Android/Linux 的 panel output config 相同：
  `0x1F223C00=0x5555`、`0x1F223C04=0x55`；mboot 的 `MsDrv_PNL_Init` 也写相同
  `0x5555/0x55`。因此“Linux 漏设 PNL 双口/0x5555”不是已证实原因。
- MIU dual / dual framebuffer 在 utpa2k 中是空实现；DualAID 是 420/GE 路径。
- SC1/SC2 的 mux/window 直接写 Android 值曾测试无可见变化。`Hal_SC_mux_*` 检查
  `MDrv_XC_OPTEE_IsAnyPipe_Active`：为假时仅直接写寄存器；为真时才把
  0x205C04/0x205D84 窗口 RMW 记入 OP-TEE 命令块（§99）。flags 只在
  `MDrv_XC_OPTEE_Control` 置位，xcker/mik 均无 OPTEE 符号，常规显示链不会设置；
  Android normal 是否 active 仍需动态读 +0x5176/+0x52da 确认。
- 运行时 SC mux 路由前是 source-id 索引的派发表：无符号 helper 0x1c5628 调
  `MDrv_XC_Mux_GetPort`（0x1c5550）读 private+0x361c 的 12 B/项记录（首字段低字节
  =count，后两 u32=dispatch source id），再调 `MDrv_XC_mux_dispatch`（§101/§103；
  ftrace 栈中的 `MDrv_XC_Mux_GetPort` 行其实是 helper 的符号解析结果）。该表不是
  UTPA2k 常量，`MApi_XC_Mux_GetPortMappingMatrix_U2` 会写入调用方数据（§101）。
  §106 证实 cmd0x64 经 XCIoctl 分发到该 U2 handler，方向是 memcpy 源缓冲→表
  （名字虽为 Get 实为写表）。§108 已把真实填充链闭合：xcker 的 Init helper
  0x18fe8 先经注册回调查询 config id 0x11（`BOARD_INPUT_MUX_NUM`），再查询
  config id 0 取回整张 12 B/项矩阵，最后用 `MApi_XC_Mux_GetPortMappingMatrix`
  写入；数据来自 `/vendor/tvconfig/config/board.ini [BOARD_INPUT_MUX_TABLE]`。
  Linux 没有这层 XC dispatch；该 3/3 是 source→port 100（MVOP）的**主视频
  mainwin** 路由，不是 GOP/OSD overlay（§108）。
- SC1 mainwin 实测字段 3/3 在 `Hal_SC_mux_dispatch` 中只匹配 0x22365c 一个调用点，
  其条件为 **source id w1=0x64、目的 w2=1**（§104）。§108 已闭合：board.ini 中
  source 0x1c/0x22/0x23/0x24（DTV/Storage/KTV/JPEG）的 `PORT0=100=0x64`，表项
  经 `MDrv_XC_Mux_GetPort` 变为 dispatch 的 source 0x64，随后写出 mainwin 3/3。
  xcker 保存到 private+0x342a 的 input-source 回调仍无直接读者，但已不影响此链。
- `MDrv_XC_MUX_MapInputSourceToVDYMuxPORT`（0x175d80，§107 的硬编码 0x64）
  属于另一条 API/ADC 判定路径，**不是** `MDrv_XC_mux_dispatch` 的 w1 来源；
  dispatch 的 source 来自 `MDrv_XC_Mux_GetPort` 的表项 out2[0]/out2[1]（§103/§108）。
- xcker 启动时在 `MI_DISP_IMPL_XC_Init_EX`/`Init2_EX` 调 `MApi_XC_EX_Mux_Init`
  （回调 `_msAPI_XC_InputSource_InputPort_Mapping`，source 0x17/0x1c/0x25/0x28
  → port 0x50/0x64/0x65/0x6e），并经 helper 0x18fe8 调用
  `MApi_XC_Mux_GetPortMappingMatrix`（12 字节/项）。该 helper 的清零缓冲会在调用前
  由 config id 0 的回调填满（count=0x11=`BOARD_INPUT_MUX_NUM`）；此前“清零表/
  填充者未定位”的结论作废。回调值与 board.ini 的 PORT0 恰好一致。
- DIP capture：`MSOS_Init -> UtopiaInit -> DIP init -> CapOneFrameFast=1`，但 probeRW
  读 `0x42300000`（uncached RAM 洞）、`0x54400000`、`0x54C00000` 均全 0；source/op/window
  循环无结果；`SC1_SCMI` HAL 是空桩。
- 4.9 模块导入：可用二进制修补越过 vermagic/struct module/PLT/`__kflagstab`，但
  `kdrv_xc` 仍缺 39 个符号、`utpa2k` 缺 288 个，不能直接运行。
- xcker 调用图（2026-12-23 静态，note §88）：`MI_DISP_IMPL_XC_InitPanel` 是
  0xfee0 的 0x30 字节薄包装，真正 PNL init 在无符号 helper 0xeac8（`Init_EX`/
  `Init2_EX` 也调用它）；`EnableOverDrive` 只做 PNL OutputConfig/ChannelOrder
  （§136：ChannelOrder 的参数来自 xcker panel struct 572..580，走 USER 分支写
  `0x1F206420..42C`；恢复/无模块 Linux 基线已经是同一组 0x89AB/0x4567/0x0123/0x00DC，
  因此不是当前下半屏的缺失项）。
  `SetWin_EX`/`EnableWindow_EX` 调窗口使能 EX API；`SetConnect_EX` 调 Mux
  Create/EnablePath；`Init_EX`/`Init2_EX` 调 `MApi_XC_EX_Mux_Init`；
  `Init_OSDC` 调 `MApi_XC_OSDC_Control`。
- 目标寄存器归属：`0x1F264040` 直接由 `Hal_SC_enable_window`（`MDrv_XC_EnableWindow`
  调用）；`0x1F26216C` 的 bits[1:0] 由 `MDrv_GOP_VOP_Path_Sel`（`Ioctl_GOP_SetProperty` 调用），bits[6:7] 等候选由 `MDrv_GOP_SetGOPEnable2Mode1`（property 0x0A）或 `HAL_GOP_PowerState` 整字恢复（仅 restore，不能创造新值；§122）；
  `0x1F2405F8` 由 GOP GWIN/MIXER 的 SetMux API（xcker 未直接 import）；
  `0x1F260018` 由 vendor `MHal_GRAPHIC_InitGopPart` 按每个 GOP 实例置
  bit(15−opMux)；`0x1F201754`/`0x1F205C04` 有两个写者：`HAL_SC_ip_set_ipmux`
  和 `Hal_SC_mux_set_mainwin_ip_mux`；运行时 ftrace（§91）实测正常 UI 切换走
  后者（xcker SetConnect_EX→Mux_CreatePath_U2→无符号 helper 0x1c5628→
  MDrv_XC_mux_dispatch→Hal_SC_mux_dispatch；helper 内先调真实
  `MDrv_XC_Mux_GetPort`，见 §103）。xcker 没有直接 import GOP GWIN/MIXER SetMux
  （mik.ko 有）。
  包装 API 的 UtopiaIoctl 命令号已抽出：EnableWindow=0xBC、Main=0xEE、Sub=0xEF、
  Mux_Init=0x57、CreatePath=0x59、DeletePath=0x5A、EnablePath=0x5B、
  GetPathInfo=0x5F、OSDC_Control=0x11E、SetOSDLayer=0xE1、SetIPMux=0x89、
  GOP_GWIN_SetMux=0x8、GOP_SetConfigEx=0x2/0x4。`_XCIoctl`（0x145748）通过
  16 位相对跳表 + XC private 函数指针表分发；按 slot 与静态 U2 指针表顺序对齐：
  Mux 组（0x57/0x59/0x5a/0x5b/0x5f）→ Mux_*_U2；但 CreatePath_U2 会经
  无符号 helper 0x1c5628（内部调 `MDrv_XC_Mux_GetPort`）→ `MDrv_XC_mux_dispatch`
  → `Hal_SC_mux_dispatch` 写 SC mux（§91/§103 实测），只是不走 HAL_SC_ip_set_ipmux；
  0x89 → SetIPMux_U2 → HAL_SC_ip_set_ipmux；0xbc/0xee/0xef → EnableWindow/
  Main/SubWindow_U2 → MDrv_XC_EnableWindow → Hal_SC_enable_window；
  0xe1 → SetOSDLayer_U2；0x11e → OSDC_Control_U2。窗口组相对 Mux 组表基址差
  0x10，但组内顺序/相对偏移完全对齐。
- VOP path 归属（note §89）：GOPIoctl cmd 4 → Ioctl_GOP_SetProperty；该函数入口
  把 w4 存 w19，VOP path 分支（0x35bcac）要求 w4==4 才调 `MDrv_GOP_VOP_Path_Sel`。
  xcker 只在 `MI_DISP_IMPL_XC_Get_CFD_Control` 0x1d078 调一次 SetConfigEx(type 2)，
  生成 property 0xE、w4=1，故不是 VOP path 写者。mik.ko 还 import
  `MApi_GOP_GWIN_SetMux` 和 `MApi_GOP_SetConfigEx`；mik 的 SetConfigEx type 9
  （property 0x25、w4=4）出现在 `MI_OSD_LayerDestroy`/`_MI_OSD_WindowReSize`。
  已解属性跳表（0x35c080→.rodata+0x2469c）确认 property 0x25 → 0x35bcac，
  因此静态链已确认：SetConfigEx(type9)→cmd4/prop0x25/w4=4→
  Ioctl_GOP_SetProperty→MDrv_GOP_VOP_Path_Sel→0x1F26216C bits[1:0]。
  补充修正（§122）：RIU base 实际为 0x1F200000；Android 0xC2/Linux 0x02 的
  差异 bits[6:7] 的候选写者是 `HAL_GOP_SetGOPEnable2Mode1`/property 0x0A 或
  bootloader（`HAL_GOP_PowerState` restore 只搬运旧值，不能产生新值）；原始 0xC0 只能来自这两者，运行时谁设置尚未定位。按 GOP_MUX=0x81 的 field 扫描，0xC0 是 GOP0→mux1 对应的 Mode1 enable 位（§122.2）。在已查的 built-in 内核和现有 Android 用户态库中没有找到 property 0x0A 的启动期调用者；在板 mboot.bin 含 `MDrv/HAL_GOP_SetGOPEnable2Mode1` 低层符号，来源更可能是 bootloader 或未取得的组件（§123）。
  `MApi_GOP_GWIN_SetMux` 的 mik 调用点实际在无名 helper 0x174e80（不在
  `MI_OSD_WindowDisableScroll`；该函数结束于 0x174e30），由
  `MI_OSD_LayerCreate`/`_MI_OSD_DisableBootLogo` 等调用（fbdev/dtv 的
  `mstar_FB_LayerCreate`/`mstar_FB_DisalbeBootlogo`/`MTGOSD_PLA_*`/
  `MTGOSD_BASE_DisableLoaderLogo` 上游调用它们）；第二参数 0xD 是
  `sizeof(GOP_MuxConfig)`。已定位其为全局 GOP_MUX 0x1F2405F8 的 Android
  写者链（note §95），数值与 0x81 吻合；表由 `MI_OSD_Init` 经
  `mi_sys_GetConfigData(0x900, ...)` 填充（上游仍有
  `mstar_FB_InitContext`/`MTGOSD_Init`/`MTGPHOTO4K_Init`）。配置 0x900 的
  0x2C 字节与 tvconfig 备份 `OsdConfig.ini` 的 5 zorder + 5 dst + VQ（44 B）
  同尺寸，前 3 项 `[1,0,2]` 正好产生 0x81；字段顺序已由 `.text.unlikely`
  0x186c8 的 INI 解析冷函数确认（zorder[5]+dst[5]+VQ，见 note §97）；`dfbrc.ini`
  差异相关的 warning 已定位为能力告警而非实际比较（note §98），是否影响显示待查；
  动态闭环待板子恢复。§110 补充：MI_OSD_Init 的 0x902 是
  `ModelConfig_%d:MMAP_PATH` 字符串（16×256 槽），不是 OSD 寄存器表；0x901
  （OsdDefine 的 `[MI]` UI_HD/UI_SD/...）在本模块只被 `MI_CAP_Open` capture 路径读取，
  不能当作主显示初始化的 layer→GOP 映射。但 OsdDefine 的 `[MBOOTLOGO]`/
  `[FBDEV0]` 段由 `mstar_fbdev_mi.ko` 直接读取（§125）：`BOOTLOGO_GOPINDEX=2`、
  `FB_LAYER_ID=1`、`FB_MMAP_ID=364(0x16C)`、`FB_WINDOW_*=1280x720/format8`；
  其中 0x16C 正是 `MI_OSD_Init` 的 `MI_SYS_GetMmapLayout(0x16C)`，所以
  “OsdDefine 只用于 capture”只适用于 `[MI]` 段，不适用于整个文件。
  `MI_OSD_Init` 本身不只建软件上下文/
  显存/回调：其 0x180338 helper 会遍历 GOP 并调 `MApi_GOP_InitByGOP`（§110/§114）。§111 列出真正创建
  UI layer/window 的 `MI_OSD_LayerCreate` / `MI_OSD_WindowCreate` HAL 顺序：
  LayerCreate 不初始化 GOP、不写 VOP path；`MIXER_SetOutputTiming` 在该芯片是
  stub；`CreateWin_Assign_32FB` 会先 SwitchGOP/GetFreeWinID/Map32FB2Win，因此
  “只写 window0 寄存器”不等于 Android 的 OSD 创建动作。§112 进一步确认
  `GOP_GWIN_GetFreeWinID` 按当前 GOP 从运行时基址表扫描空闲 window id
  （bss+0x436fd0，GOP0..5 不同起始 id），所以 Android 的 UI window 是动态分配的，
  不能假设一定是 window0；Linux `mstar-gflip` 当前固定 `GOP_WINDOW=0` 是简化。
- Android ftrace 可用（note §90）：debugfs/tracing 存在，
  `available_filter_functions`（73947 条）含 built-in `MHal_GRAPHIC_InitGopPart`
  以及 `MApi_XC_Set_New_Setting`/`SetIPMux*`/`Hal_SC_mux_set_mainwin_ip_mux`/
  `Hal_SC_enable_window*`。`kptr_restrict=2` 使 kallsyms 地址全 0，但 ftrace 可按名
  过滤；尚未改 boot hook。当前启动期 hook 需设计可回滚方案，运行时可用
  func_stack_trace/function_graph 抓可重新触发的 OSD/window 操作。
- 运行时 ftrace 已成功抓到 SC mux 真实调用链（note §91）：HOME→tvsmartalbum→HOME→
  kookong→HOME 切换期间，`Hal_SC_mux_set_mainwin_ip_mux` 的栈为
  `compat_SyS_ioctl` → `MI_DEV_UserCopyIoctl` → `MI_DISP_ApplySetting` →
  `mi_disp_SetFreeze` → `MI_DISP_IMPL_XC_SetConnect_EX` →
  `MApi_XC_EX_Mux_CreatePath` → `MApi_XC_Mux_CreatePath_U2` →
  无符号 helper 0x1c5628（内部先调 `MDrv_XC_Mux_GetPort`）→
  `MDrv_XC_mux_dispatch` → `Hal_SC_mux_dispatch`。
  （旧栈里显示的 `MDrv_XC_Mux_GetPort` 帧是无符号 helper 的符号解析结果，§103。）
  即 Android 的“设置冻结/应用切换”动作通过 xcker SetConnect 路径写 SC1 mux/window；
  这是单独写最终寄存器不能等效的“动作”之一。raw:
  [notes/static/android-ftrace-runtime-2026-12-23.txt](notes/static/android-ftrace-runtime-2026-12-23.txt)。
  该 13 秒窗口未命中 VOP path/SetIPMux/窗口使能等其它过滤函数。
  function_graph（§93）另见 4 次 `mi_disp_SetFreeze` 调用，耗时约 3.3–282 ms，
  说明这是会阻塞/跨任务切换的完整 ApplySetting 动作，而非单寄存器写。
- 沿栈追到 `MI_DISP_ApplySetting`/`mi_disp_SetFreeze`（mik.ko，note §92）：
  `mi_disp_SetFreeze` 还直接调用 SetConnect_EX、SetPanelTiming、SetWindowInfo、
  GetConnect_EX、SetVideoMute_EX、SetCommand、CFD_Control、SetPqBypass、
  SetSourceOffset、SetWin_EX、EnableGameMode_EX、SetPictureQuality、
  SetHdrGRule 等；`MI_DISP_ApplySetting` 还调用 SetOutputTimingFrameRate、
  ForceSetPanelTiming、ChangeOutputResolution_EX、SetWin_EX 等。Linux 缺的是
  这整段 ApplySetting/SetFreeze 配置动作，不是单个 SC mux 值。
- 运行时覆盖（note §94）：应用启动 + `wm size 1280x720/reset` 期间，
  `MApi_GOP_SetConfigEx` 被 `_MI_OSD_WindowReSize` 调用 209 次（经
  `MI_OSD_LayerSetAttr`/32-bit ioctl），但 `MDrv_GOP_VOP_Path_Sel` **0 次**；
  `MI_DISP_IMPL_XC_SetConnect_EX` 26 次（多数来自 HDMI Rx 内核线程），
  `Hal_SC_mux_set_mainwin_ip_mux` 1 次（§91 的 SetFreeze 路径再次复现）。
  `MI_DISP_IMPL_XC_SetWin_EX`/`MDrv_XC_EnableWindow`/`Hal_SC_enable_window`/
  `MDrv_GOP_GWIN_SetMux` 在该窗口均 0 次。force-stop 应用的 route3 中，
  `MI_OSD_LayerDestroy/Create`、VOP path、窗口使能、GOP_GWIN_SetMux 也全部 0 次。
  raw: [notes/static/android-ftrace-routing2-2026-12-23.txt](notes/static/android-ftrace-routing2-2026-12-23.txt)、
  [notes/static/android-ftrace-routing3-2026-12-23.txt](notes/static/android-ftrace-routing3-2026-12-23.txt)。
  即 VOP path/window enable/GOP_GWIN_SetMux 需开机初始化或特殊 video/3D/窗口模式，
  不是普通 app 切换能触发。
- libutopia 用户态初查：`MApi_XC_SetIPMux`（0x48dd50）就是 `UtopiaIoctl(cmd=0x89)`；
  `MApi_XC_Set_New_Setting`（0x488234）在 libutopia 内只被
  `MApi_XC_Rerout_for_Capture_VOP_Data`（0x488490）调用，后者只被
  `MApi_XC_ReadVOPData` 调用，是 capture/reroute 路径。`/vendor/lib`、
  `/system/lib` 中未发现其它库引用 SetIPMux/Set_New_Setting 字样。Android normal
  的 SC1 mux 0x0C/0x0630 已由 §91 运行时 ftrace 定位为 xcker SetConnect_EX→
  Mux_CreatePath_U2→Hal_SC_mux_set_mainwin_ip_mux，不是这条 SetIPMux 路径。
- `probeRW` 已验证可在 stock Android 读物理内存（`insmod ... addr=... op=r`，`rmmod` 触发），
  是 Android 侧物理读回的可靠工具。

### 当前静态线索（mboot / BSP）

- 正确架构的参考库是 **celtics/clippers**（ARM）；k2/emerald 是 MIPS，不能直接对应 M7642。
  虽然 archive 的 `ar` 报 malformed，但可按 ELF magic 手工抽 object。M7642 utpa2k 更接近 celtics。
- `MApi_GOP_InitByGOP`：`UtopiaOpen(5)` + `UtopiaIoctl`。UTPA2k 的
  `Ioctl_GOP_Init`（0x35a238）不是只调 `SetGOPEnable2SC`，而是完整 API 级初始化：
  `PerClientInit`、`SetVOPNBL`、`MDrv_GOP_Init`（内部 `HAL_GOP_Init` + DRAM addr×2
  + 17 个 HAL 写 + UpdateReg）、`SetIPSel2SC(3)`、`SetGOPEnable2SC`、
  `SetGOPClk`、逐窗口 `EnableGwin`、`InitMux` 等（§113）。Linux `mstar-gflip`
  只实现了其中 `_HAL_GOP_Init` 的子集。§116 进一步统计：在板
  `MDrv_GOP_Init`/`HAL_GOP_Init` 静态上各有 17/21 个 `HAL_GOP_Write16Reg`
  调用点（另有 2 次 `HAL_GOP_SetDram_Addr`），远超 GPL `_HAL_GOP_Init` 的
  约 8 次写；需要把 `(reg,mask,value)` 展开成 RIU 地址表才能得到与在板
  M7642 等价的 GOP init。§117 已把 `HAL_GOP_Init` 的 21 个写展开为物理地址
  （per-GOP global bank、`0x1F2017xx` 固定组、`0x1F26057C`/`0x1F267A34`
  两个高地址参数）。§118 已展开 `MDrv_GOP_Init` 额外 17 个写：其中包含
  GOP0 专用的 `0x11f1c/0x11f5c` 清零循环（两轮、每轮两次 `HAL_GOP_SetDram_Addr`）
  以及若干条件写（bank+0x1f66/1f6a/1f76/0x21f60 等），同样不只是旧 GPL
  `_HAL_GOP_Init` 的等价实现。§119 补充：`Ioctl_GOP_Init` 的条件路径可能调
  `HAL_GOP_InitMux`，把 GOP_MUX 写回 identity `0x4688`，因此完整 GOP init 之后
  必须重新写 OsdConfig 的 `0x81`；`SetIPSel2SC` 写 `0x1F260014`，与 OSD enable
  `0x1F260018` 是两个独立连接寄存器；GOP clock 实际走 `0xb80/0xb82`
  （`0x1F201700/704`）。§120 补齐 `PerClientInit`（GFLIP_Init/RegDMA
  `bank+0x1f0c/1f0e/1f3e`）、`SetVOPNBL(0)` 的 `0x1F26208C bit5=0 / 0x1F261EAC
  bit6=1`，并给出完整 `Ioctl_GOP_Init` 顺序。
- **通用 mboot 源码仅作行为模式参考**（最终判据 = 在板 `mboot.bin` + Android
  二进制）：mboot 参考源码 `MsDrvGop.c` 的流程可参考，但**在板 `mboot.bin`
  的签名/参数来源不同（§115）**：`MsDrvGOP_Init`（0x2744f350）入口 `mov r6,r0`，
  GOP index 由调用方传入，函数内不引用 `bootlogo_gopidx`（该字符串只在
  0x274028c4/0x27426220 两处被引用）；`MsDrvGOP_Show` 也是
  `Show(gopIdx, dst_info, ...)` 形态，buffer info 为 32-bit packed 布局。
  在板二进制的 `MsDrvGOP_Init` 确认调用 `0x274fb974`（`MApi_GOP_InitByGOP`）
  和 `0x274fa4d8`（`SwitchGOP`），并引用 `GOP_SET_MUX`。
- mboot `0x2744f350`（MsDrvGOP_Init 强候选）调用 `0x274fb974` -> `MApi_GOP_InitByGOP`，
  还调用 `MApi_GOP_GWIN_SetForceWrite` / `MApi_GOP_GWIN_SwitchGOP`。
- `0x27474b28 = MsDrv_PNL_Init`，内部写 `0x5555/0x55`；`panel_init` 的 helper
  `0x2743f698`（检查 3840×2160，调用 `MsDrv_PNL_Init`）是 `Init_TCON_Panel` 强候选；
  `panel_pre_init` 的 helper 是 `0x2743f8ac`。
- GOP 实例选择：优先 env `bootlogo_gopidx`（本机各 env dump 均为 2）；env 缺失时才用
  `Read_MiscSetting_ToFlash` 的 `m_u8LogoGopIdx`（`sp+4`）；recovery 路径由
  `isBootToRecovery()` 强制为 0。`m_u8LogoGopIdx` 存在 E_DB_MISC（dbtable index 10），
  不是 Android misc（misc 前 64KB 只有 `boot-adb`）。
- `libimgdisp` 仅 import `MApi_GOP_InitByGOP`，未见直接调用，不能据此断言它是 GOP init 入口。

### 下一步优先级

**移植前先看 [DISPLAY-MECHANISM-MAP.md §7.0](notes/DISPLAY-MECHANISM-MAP.md) 的 A/B 差异矩阵**：当前 `mstar-gflip` 是 target A/B 的混合状态（format5/geometry 像 A，blending off 像 B，CSC 用 GOP2 的 0x0D）。先选定目标，再按对应列补齐。

1. 主可见路径优先对齐 **built-in `mstar_fb`/GOP0**（§131/§132）：`_MDrv_GRAPHIC_Init(GOP0)`
   只是 `_HAL_GOP_Init`，随后 `_fb_gwin_init` 做 mirror off、OutputColor RGB、
   SetGOPDst OP0、EnableTransClr(false)、SetBlending off；`_fb_gwin_update` 固定
   GOP0 win0/32bpp。但 §137 在板二进制确认：normal Android 可见 GOP0 window0
   是 MI_OSD/HWC 设置的 format5+CSC0x30（不是 built-in `_fb_gwin_update` 的
   format7），built-in `mstar_fb_pan_display` 只在 comm=="recovery" 时更新。
   当前驱动写 format5 属于 normal 可见窗口路径，GOP0 全局初始化沿用 built-in；
   需明确目标 A（normal HWC/MI_OSD 可见窗口：format5/CSC0x30）还是目标 B
   （built-in fb 自身：format7/ABGR，recovery 更新）。当前 `mstar-gflip` 已覆盖
   主要寄存器写（init/dst/blending/scaler），但还需补/确认：
   - 显式清 CTRL0 bit12/13（H/V mirror）；当前 bootloader/runtime 值为 0，属健壮性；
   - `MDrv_GRAPHIC_InitGopPart(GOP0)` 的 `IsInit(0)`/HS_PIPE 条件分支（Android 正常态
     因 HS_PIPE 非零跳过，Linux 也要显式处理）；
   - probe 阶段 EnableTransClr(false) 的时序更贴近 vendor（当前在 enable 时清）；
   - CSC 实例差异：当前 `mstar_gflip_show` 固定写 C_CSC=0x000D（GOP2 的值），
     但 Android GOP0=0x30；按 vendor “RGB 只清 bit4”的语义候选值是0x20。
     板恢复后应比较 0x000D/0x0020/0x0030；同时复核 Android GOP0 window 的
     blending bit14=1、W_ALPHA=0x80FF 与当前驱动 blending off 的差异（§124/§134/§135）。
     §139：utpa2k SetColorMatrix 的完整 CSC 表控制字只有 0x001D / 0xE010，
     bit4-only 路径从0x30只能得到0x20；已知路径均不产生0x30，运行态0x30更可能
     是 bootloader 保留或跳过 SetColorMatrix 的路径，优先考虑保留/测试而非硬写0x0D。
   当前 DT `mstar,gop-instance=<0>` 已是正确主可见目标；模块参数默认 2 与注释
   “Default 0”不一致、`#define GOP_INSTANCE 2` 未使用，但 probe 由 DT 覆盖，
   建议清理。对 built-in GOP0 主路径，
   不需要把 vendor `Ioctl_GOP_Init` 的 21+17 次写全部加入。
   - **vendor MI_OSD 多 GOP/GOP1 路径独立**：`mstar_fbdev_mi` 的 FBDEV0
     （`FB_LAYER_ID=1`）很可能走 GOP1；`MI_OSD_Init` 对多 GOP 的循环初始化是
     另一条 MI layer/HWC overlay 路径。只有目标包含 vendor 多层/HWC 时才需补齐
     （§114/§127-§131）。
2. 固定并记录启动路径：正常 p8（`delaylogo=true`，GOP2）与 recovery（GOP0）不要混用结果；
   不要再从 recovery 结果推断正常路径。
3. 面板 PNL/MFT 层：Android/Linux（无模块）19 项 PNL/TCON 寄存器全同，基线差异
   已排除；`m_bPanelDualPort` 的 MFT mode 去向（`MHal_Output_Channel_Order` 的
   USER/实参路径）可以继续静态追，但不再是下半屏首要嫌疑。
4. GOP/SC/TG 输出路由：Android normal ↔ Linux recovery 差异组已拿到（§87），
   xcker 调用图和 ioctl→U2 映射已整理（§88），VOP path 链已确认是
   mik `MI_OSD_LayerDestroy`/`_MI_OSD_WindowReSize` 的 SetConfigEx(type 9)，
   SC mux 路径已由运行时 ftrace 抓到（§91：mi_disp_SetFreeze/MI_DISP_ApplySetting
   → xcker SetConnect_EX→Mux_CreatePath_U2→Hal_SC_mux_set_mainwin_ip_mux），但 §108
   已闭合为 board.ini `[BOARD_INPUT_MUX_TABLE]` 的 DTV/Storage/KTV/JPEG→MVOP
   主视频 mainwin 路由（0x1c/0x22/0x23/0x24 → PORT0 100 → 3/3），**不是 GOP/OSD
   overlay**；不要再把该 SC mainwin 值当 GOP 下半屏候选，也解释了直接写
   0x1F201754/0x1F205C04 为 Android 值为何没有可见变化（它选的是主视频输入）。
   下一步：按 §92 的 ApplySetting/SetFreeze 调用清单在 Linux 侧复现 OSD/GOP
   overlay 的“动作”（或等价序列），而不是只写最终寄存器；VOP path/窗口使能/GOP mux
   在普通 app 切换/wm size/force-stop 均未触发（§94），需要 boot-time trace 或特殊
   video/3D 模式；全局 GOP_MUX 写者已静态定位到 MI_OSD/fbdev 的 SetGopMux helper
   （§95；动态确认待板子恢复）；对同路径差异（正常 p8 或 Android recovery）复核。
   `0x1F262148` 继续作为 no-eye 判据。
5. 继续 mboot 的 `Init_TCON_Panel`/`TCON183` 解析（`0x2743f698`、`0x2743f8ac`），
   并和 Linux `mstar-pnl`/`mstar-gflip` 初始化顺序对比；
6. 若 GOP/SC 路径不足，再处理 SC 命令队列/OP-TEE pipe 或 GOP_SC 连接；
7. 保持 no-eye 工具链：UART/STGEN、寄存器读写、p8 直接恢复、probeRW；无硬件 capture 前不做闭环结论。
8. 动态验证：Android ftrace（function+func_stack_trace）已验证可用，已抓到 SC mux
   运行时栈（§91）；需继续抓 VOP path/窗口使能/开机期调用时，可设计可回滚 boot
   hook 或进一步找可重新触发的操作（§94 已确认普通 app/wm size/force-stop 不触发 VOP path/窗口使能/GOP mux）。

详细证据链：[notes/DISPLAY-SCAN-STATIC-2026-12-22.md](notes/DISPLAY-SCAN-STATIC-2026-12-22.md)；
其它阶段文档：[notes/DISPLAY-CONCLUSION-2026-12-07.md](notes/DISPLAY-CONCLUSION-2026-12-07.md)、
[notes/DISPLAY-OPTIONS.md](notes/DISPLAY-OPTIONS.md)、
[notes/display-write-path.md](notes/display-write-path.md)。

## 2026-12-21 交接总纲

### 一句话

**2026-12-21 base006 已建立：base005 的 307 条内核补丁无冲突搬到 Linux 7.4 final，另加一条 UART0
serial console DTS 补丁；307 条 kernel patch + 1 条 UART 补丁 = 308。Debian rootfs 已从
`rootfs-trixie.tar` + `base006/rootfs-overlay` 重建，base006 镜像、串口 ttyS0、SSH、eth0 均实机验证；
当前电视已切回 Android。** `baseline/base006/` 是本次基线，重建步骤见
`baseline/base006/rootfs-overlay/REBUILD.md`。HDMI2 串口（`/dev/ttyUSB1`，115200 8N1）可用；
**显示仍 blocked；串口不是显示的解法。**

**base006-ns 也已建立并回到底座**：base005-ns 的 no-storage initramfs + Linux 7.4 final；
FCIE 换成最新 13-patch（PLL/CLKGEN0 split clock + mstar-fcie）。DTS 以 **upstream base v3**
（含 FFALCON/M7642 binding）为底，叠加 FCIE 和本基线必要的私有节点：仅保留 UART0，另加
EMAC（DMA window/local MAC/fixed-link）、USB3/PHY3 + usb_dma_pool（MT7663 WiFi）、
m7642-channel（本地 logdump）和串口 bootargs；不再保留 UART2/显示/ramoops/EHCI1,2,4 等。
MCI=n、FCIE=m；init.c 在 carrier 后安装默认路由（默认网关 192.168.10.1，可用 `m7642_gw=` 覆盖）。加载前无 `/dev/mmcblk*`；手动 `busybox insmod mstar-fcie.ko` 后识别 BJTD4R
29.1 GiB / 26 分区，rmmod/insmod 复测通过。见 `baseline/base006-ns/`。
故障前的 FCIE WIP 已提交；arm64 DTS v3 已 rebase 到 v7.4 final，watchdog 改用现有
`mstar,msc313e-wdt` compatible（watchdog v3 binding 暂缓；**base v3 已于 2026-12-22 发送**）；
eMMC PLL 的 DT 模型已定（PLL 独立 clock provider；CLKGEN0 的 mux+gate 归 CLKGEN0 clock
controller），DTS 节点草稿已备，clk v2 两封补丁和 CLKGEN0 clock controller 也已准备（未发）。

### 板子 / 启动 / 串口（接手先看）

- **电视**：原厂 Android 正常（adb `sys.boot_completed=1`，ping 通）；分区表与 mboot 已于 12-20
  写回并校验。Debian 根已按 base006 重建并验证；当前已切回 Android。
- **串口**：HDMI2 2/14/17 → FT2232 通道 B → `/dev/ttyUSB1`，115200 8N1；`sudo modprobe ftdi_sio`
  （当前已加载）。捕获工具 `tools/host/serial-capture.sh`。ATF → U-Boot → 内核日志已实测；
  ser1 内核也输出 `m7642w:` 日志。**用 ISP 工具前先 `sudo modprobe -r ftdi_sio`。**
- **起我们的镜像（2026-12-21 实测）**：env `recoverycmd` 已是文件启动值。Android 侧
  `/factory/su -p` 无块设备写权限，BCB 要用 `tools/tv/tvroot.sh`（init 服务，有完整
  capabilities）写 `misc` 的 `boot-recovery`；镜像放到 `/data/local/root/boot/our.img`，
  然后 `tools/host/powercycle`。12-21 用这条路启动并验证了 base006。
  **串口**：主机侧 `/dev/ttyUSB1` 115200 8N1；容器里通过 `ssh emfox@localhost` + `sudo`
  访问，或直接用 `tools/host/serial-capture.sh`。
- **env 被重置过**：12-20 深夜实测发现 `recoverycmd` 一度是原厂值（`mmc read.p ... recovery ...`），
  结果 `adb reboot recovery` 进了 stock recovery，屏幕“没有指令”；已用 HDMI2 串口进 stock recovery 的
  root shell 把它写回文件启动值（修法见 RESUME §七）。触发原因未实证（头号怀疑是整机包/恢复流程）。
- **当前 Android 的权限坑**：`ro.build.type=user`；`su -c` 只给 uid 2000，`su -p -c` 给 euid 0
  但 SELinux 仍拒绝块设备。**`boot-file.sh` 的 Android `--env` / `arm_bcb` 路径不可用**；
  手动 `adb push` + `su -p -c cp` 后 `adb reboot recovery`。别在这台 Android 上试 `boot-file.sh --env`。
- **Debian rootfs 已重建**：此前整机包清空了 `/data/local/root`；2026-12-21 用
  `rootfs-trixie.tar` + `baseline/base006/rootfs-overlay` 重建并验证 base006。
  步骤见 `baseline/base006/rootfs-overlay/REBUILD.md`。
- **p12 黑匣子**：整机包后未逐项核对，默认按已清空对待。
- **串口 shell 提醒**：`console:/ $` 是 Android 的 shell，不是纯 dmesg；别输入不确定的命令。
  本机铁律仍然是：**写测试只写 by-name 白名单分区，绝不整盘裸写。**

### 代码 / 分支 / 产物

| 物件 | 状态 |
|---|---|
| **`baseline/base006`** | **当前 Debian 基线**：Linux 7.4 final + 307 base005 补丁 + UART0 serial console；308 patches；2026-12-21 实机验证；镜像不入库，md5 `3a9e729e...` |
| **`baseline/base006-ns`** | **当前 no-storage 基线**：v3 DTS 底 + FCIE 13-patch（PLL reg 0x200 / FCIE host BYPASS PHY；v14 7-patch SDR/300k）+ 必要 EMAC/USB3/WiFi 私有节点，MCI=n/FCIE=m；332 patches；2026-12-22 串口/SSH/FCIE 高速枚举与模块重载实测（CLKGEN0 单表；v13 SDR/300k） |
| `linux-full` 分支 `fcie-wip-20261211` @ `25594325` | 事故前 FCIE WIP，已提交（工程态，不是可用驱动） |
| `linux-full` 分支 `serial-console-20261220` @ `5704c954` | **当前主树分支**；在 fcie-wip 之上加 uart0 okay + `console=ttyS0,115200n8 earlycon`；ser1 用它构建 |
| 工作区 `work/ser1` | `base005-ns` + `CONFIG_SERIAL_OF_PLATFORM=y`；`out/m7642-ser1.img` md5 `8d20c4af3e639f7a400002e2876d2236`；已上机，串口实测；无显示 |
| 内核 `ser1` 实测 | `uname` = `7.4.0-rc6+ #2`；dmesg 有 `earlycon: ns16550a0 MMIO32:0x1f201300`、`printk: console [ttyS0] enabled`；串口收到 `m7642w:` |
| `kernel/linux-up-dts` `upstream-dts-v3` @ `1a4cb3e` | clean；DTS v3 4 封 patch 在 `patches/dts/`，已 rebase 到 v7.4；实测 CNTFRQ=12MHz，timer 不写 clock-frequency；**2026-12-22 已发** <20261221175942.4-1-emfox@debian.org> |
| `kernel/linux-up-wdt` `upstream-wdt-v3` @ `9e6e9b07` | 已作废；先期直接使用现有 `mstar,msc313e-wdt`，不再提交 M7642 watchdog binding |
| `kernel/linux-up-clk` `upstream-clk-v1` @ `a52bcc7` | 已发送的 v1 历史；旧 split v2/clkgen0 分支、tag 和 patch 目录已删除；最新 clock 实现以 13patch 的 5 个 clock commit（v7.4 适配在 base006-ns）为准 |
| `kernel/linux-up-dts` 分支 `fcie-upstream-v14` @ `ecbfd1e` | **折叠后的最终 7 patches**：`PHY_MODE_MMC` → clock bindings/drivers（含 300 kHz、PHY provider）→ irqchip → FCIE binding/driver（SDR/regulator/SG）→ DTS；patch 档案 `patches/fcie/`（最终 7patch，旧 v* 中间档案已删除）；未发 |
| `kernel/linux-up-dts` 分支 `emmc-clk-dts-wip` @ `f44f859b9d68` | eMMC PLL + CLKGEN0 两个节点草稿（基于 `upstream-dts-v3`）；patch 在 `patches/emmc-clock-dts/`；未并入 v3/v4 |

- 事故前 leftovers（m7642 仓库）已提交 `660b920`；事故前 FCIE 内核 WIP 已提交 `25594325`。
- 最近文档/补丁提交：`a7a526b`（v3 补丁 sign-off）、`5d86f13`、`70592f6`、`3390a9a`；
  m7642 仓库仍有 **11 个修改 + 32 个未跟踪**（12-11 之后的恢复期 ftd2xx-shim 等工具，故意没混进故障前提交）。
- 上游准备目录：`patches/dts/`、`patches/emmc-clock-dts/`；`patches/upstream-wdt-v3/` 已按决定作废删除；旧 `patches/upstream-clk-v2/`、`patches/upstream-clkgen0-v1/` 已删除。

### 上游 M7642 补丁（对照 `linux-kernel/REPORT.md`）

`REPORT.md` 抓取到 12-19；其中“MStar 三条都卡在电视 MBOOT、需拆机恢复”已过期——MBOOT 已恢复。

| 系列 | 状态 |
|---|---|
| eMMC PLL | v1 已发；旧拆分 v2 已删除。最新版本在 `fcie-upstream-v10` 13patch / base006-ns 的 5 个 clock 提交中：PLL binding + driver 与 CLKGEN0 binding + driver + clock-generator sources；为下一 clock 系列源，未发 |
| CLKGEN0 | 旧拆分 v1 已删除；最新同 13patch 的 5 个 clock 提交（另含 300 kHz clock output follow-up）；eMMC source mux/gate、PLL 1x/2x、clock-generator 固定源与 300 kHz/PLL test bit 已建模；未发 |
| watchdog | v1 → v2；**v3 binding 暂缓**：base DTS v3 直接使用现有 `mstar,msc313e-wdt`；独立 Kconfig（ARCH_MSTAR）、nowayout/identity 后续单独做；未发 |
| arm64 DTS | v1 → v2 → v3；**v3 已发送（2026-12-22）**：rebase 到 v7.4 final；修 Sashiko 项（timer clocks、fixed-clock 名、移除 emmc_pll 节点、watchdog 直接用 msc313e）；前两封保留 Conor Acked-by；无 watchdog 依赖；Message-ID <20261221175942.4-1-emfox@debian.org> |

- DTS v3 已在 v7.4 final 上重新构建 `m7642-ffalcon-65s535d-pro.dtb`（`ARCH_MSTAR=y`），并用现有
  `mstar,msc313e-wdt` binding 验证；`watchdog@1f006000` 无 schema 错误。`dt-validate` 仍报一条：
  `serial@1f201300: reg-shift: 3 is not one of [0,1,2]`（来自通用 `reg.yaml`，32 位
  `sigmastar/mstar-v7.dtsi` 也有同一 `reg-shift = <3>`）。要解决需 dtschema/特定 UART binding 的
  决策，不在 Sashiko 的 8 条里。
- DTS v3 已于 2026-12-22 发送（[lore](https://lore.kernel.org/all/20261221175942.4-1-emfox@debian.org/)），未带 `In-Reply-To`；
  watchdog v3 binding 仍暂缓，未发。

### 下一步（按优先级）

1. **上游**：等待 DTS v3 的反馈；watchdog v3 binding 暂缓；下一 clock 系列从已适配 v7.4 的 base006-ns/13patch 5 个 clock 提交提取（旧 upstream-clk-v2/clkgen0-v1 已删除），待发送；`patches/emmc-clock-dts/` 的节点要等 clock/FCIE binding 进树后并进 DTS 下一版。
2. **板子/主线**：要跑 FCIE、显示等旧用户态实验，先恢复 Debian rootfs；FCIE 主线仍停在
   “CMD9 稳定化”，G1 只是成功过一次，G2/G3 未坐实（见 FCIE-LEDGER + RESUME）。
3. **显示**：仍 blocked。串口只给日志；缺厂方运行期初始化数据、缺 capture、无参考机。
   详见 `notes/DISPLAY-CONCLUSION-2026-12-07.md` 与下方旧 §10.1（仍被其他文档引用）。
4. **安全**：任何写盘前过 RULES 文首「第一要务」；不进 Android 写 block；不用 `boot-file.sh --env`
   在这台厂方 Android 上；串口里不敲不确定命令。

### 文档入口

- 规则：[RULES.md](RULES.md)（文首第一要务）
- 事故：[INCIDENT-2026-12-11-emmc.md](INCIDENT-2026-12-11-emmc.md)
- 事故恢复/事故前接力：[RESUME-2026-12-20.md](RESUME-2026-12-20.md)
- 串口：[notes/uart.md](notes/uart.md) §八
- 厂方运行时 DT / 硬件：[notes/hardware.md](notes/hardware.md)
- 显示：[notes/DISPLAY-CONCLUSION-2026-12-07.md](notes/DISPLAY-CONCLUSION-2026-12-07.md)、
  [notes/DISPLAY-OPTIONS.md](notes/DISPLAY-OPTIONS.md)
- FCIE：[FCIE-LEDGER.md](FCIE-LEDGER.md)
- CLKGEN DTS 参数结论：[notes/clkgenx-dts-parameters.md](notes/clkgenx-dts-parameters.md)
- CLKGEN 寄存器/实测：[notes/clkgen-registers.md](notes/clkgen-registers.md)
- 上游 MStar 补丁：
  [patches/emmc-clock-dts/README.md](patches/emmc-clock-dts/README.md)、
  [notes/emmc-pll-dts-model.md](notes/emmc-pll-dts-model.md)、
  [patches/dts/README.md](patches/dts/README.md)、
  [patches/upstream-clk/README.md](patches/upstream-clk/README.md)
- 上游状态原始报告：`~/coding/linux-kernel/REPORT.md`（12-19 快照，MBOOT 状态已过期）

---

# 附：2026-12-08 旧 CURRENT 快照（历史，不是当前状态）

> 以下章节号（如 §10.1 显示）仍被其他文档引用，故保留。当前状态只看上面的交接总纲。

## 〇、内核源码仓库（2026-12-08 变更）

**默认源改成 `~/coding/m7642-build/kernel/linux-full`** ✓ —— 清华镜像的完整克隆（2.9 GB，含全部历史）。

| 仓库 | 状态 |
|---|---|
| **`linux-full`** | ✅ **默认**（`ws.sh` 的 `SRC`）；完整历史，可 rebase；已迁入全部 9 个分支 |
| `linux-git` | ⚠️ 历史是 shallow（停在 v7.3.5/7.3.8）⟹ **无法 rebase 到 v7.4**；保留只为 reflog，**不要再从它构建** |

为什么换：`linux-git` 是 shallow 克隆，把它 rebase 到 v7.4-rc6 需要完整历史，而 GitHub 代理只有
0.3 MiB/s 且反复被切断；清华镜像 **7–14 MiB/s**，一次就拿到了。

分支已在 `linux-full` 里：`m7642-dev` / `base004-full` / `fcie-base` / `t74-port` / `emmc-clean` 等。

## 〇、文档索引（2026-12-08 整理 —— 先看这张表）

| 文件 | 状态 | 内容 |
|---|---|---|
| **`CURRENT.md`**（本文，原 `HANDOVER.md`）| ✅ **当前唯一入口** | 现状、TODO（§十）、实机状态（§十二）|
| `BASELINE-STANDARD.md` | ✅ 规范 | 一份基线由什么构成、怎么复现、验收闸门 G0–G6 |
| `WORKFLOW.md` | ✅ 规范 | `ws.sh` 的用法与纪律（工作区可复用、增量编译）|
| `RULES.md` | ✅ 必读 | 踩过的雷（含 m7322/t22 厂方代码不能直接套用 m7642 的反例）|
| `notes/0X-*.md` | ✅ 主题文档 | 9 个主题：eMMC/WiFi/USB/启动/显示等 |
| `notes/static/*` | 📦 静态资料 | 不可再生的大日志、历史分析 |
| `baseline/base004/` | ✅ 当前基线 | 304 补丁 + `META`（含 `kernel_base`）+ 指纹 |
| `patches/upstream-batch-1/` | ✅ 已发送 | 4 个上游补丁 + cover letter + `SENT.md` |
| `HANDOFF.md` | ⛔ **已过时**（2026-12-05）| 当时的快照；顶部有横幅指向本文 |
| `HANDOFF-DISPLAY.md` | ⛔ **历史**（2026-12-05）| 显示线；结论以 `notes/DISPLAY-CONCLUSION-2026-12-07.md` 为准 |

> 两条已归档但**内容仍有效**的教训在 `HANDOFF.md` §五（"血的教训"）里，别因为它是旧文档就跳过。


> 最后更新：2026-12-06 27:3x
> 仓库：`git@github.com:emfox/m7642.git`，分支 `master`，最后提交 `ac0e153`
> 本文件写给"下一个对话/下一个人"：读完它就能接着干，不需要重读 3000 行笔记。

---

## 一、一句话现状（2026-12-07，历史；当前见 §0）

> 历史记录：显示已在 2026-12-24 完成，当前状态见 §0。以下 2026-12-07 的“显示 blocked”描述不再有效。

**（历史）eMMC / 网络 / USB / 串口控制台都已工作并发布；显示是当时唯一未完成项。**

* 板子：Debian 13.8 从 **boot 路**启动正常；面板能被 SoC 正常驱动（mboot 的 logo 每次都完美），
  但我们自己的内核**至今没能让面板显示我们的数据** —— 原因、证据与解锁条件见 **§10.1**。
* 12-06 的两处结论更正仍然有效：**OSD 使能位 = `bit(15 − opMux)`**、**mux→实例绑定在 `GOP_MUX(0x1F2405F8)`**
  （本机 `0x42` ⟹ mux0→GOP2、mux1→GOP0、mux2→GOP1），见 §四。
* 12-07 通宵 38 轮的完整证据链： [`notes/DISPLAY-CONCLUSION-2026-12-07.md`](notes/DISPLAY-CONCLUSION-2026-12-07.md)。

## 二、板子与访问

| 项 | 值 |
|---|---|
| 板子 | TCL 65S535D Pro，SoC **MStar M7642**（对外称 MT9652），ARM64，2.6 GB RAM，eMMC |
| 面板 | 3840×2160，V-by-One 8 lane 双口，自带 TCON（`ST6451D02-5`）|
| IP | `192.168.10.61` |
| Debian | `ssh root@192.168.10.61`，key `~/coding/m7642-build/keys/id_m7642`（无密码）|
| Android | `adb connect 192.168.10.61:5555`（厂方镜像，用于救援/取数据）|
| 电源 | 智能插座 + IR（`tools/host/powercycle`），**这是唯一的电源控制手段** |

### 启动的两条路（重要）

1. **boot 槽路**：`mboot` 的 `bootcmd` 从 **p8** 启动（Android 平时走这条）。
   我们用 `tools/host/flash-bootslot.sh` 把自建镜像写进 p8。
2. **recovery 路**：把 BCB 置成 `boot-recovery`，`mboot` 执行 `recoverycmd` 环境变量里的命令 ——
   我们的 `boot-file.sh` 把 recoverycmd 设为
   `ext4load mmc 0:26 0x45000000 /local/root/boot/our.img; run stagecmd; bootm`，
   即**从 Debian 根分区（p26）读一个文件来启动**，不碰任何分区，最安全 ✓

> 日常开发用 **recovery 路**（`tools/host/boot-file.sh <img>`）；
> 要测"Android 平时那条路"才刷 p8。

### 灾难恢复（板子起不来时）

**U 盘救援**（文档 §139.3，唯一有效手段，需物理操作）：

```bash
cp ~/coding/m7642-build/backups/fix/rescue-fast.bin /media/<U盘>/V8-T652T03-LF1V147.bin
md5sum /media/<U盘>/V8-T652T03-LF1V147.bin    # 必须 7e8ef7a725e163672af7fb824b066abc
```
关机状态下**按住机身电源键 → 插电 → 按住 10–15 s** 到出现进度条。
救完板子回 Android；再依次跑 `tools/host/set-env-rec.sh`、`tools/host/boot-file.sh --env`。

---

## 三、已经工作的部分（不要重做）

| 子系统 | 状态 | 笔记 |
|---|---|---|
| eMMC / FCIE | ✅ 最终 7-patch；加载后可枚举 29.1 GiB 卡 | `patches/fcie/`、`baseline/base006-ns/META` |
| 以太网 | ✅ 1000M 工作 | `notes/06-ethernet.md` |
| USB（xHCI/PHY）| ✅ 工作 | `notes/03-usb-phy.md` |
| 串口控制台 | ✅ `ttyS0` | `notes/04-boot-mboot.md` |
| 启动链 / recovery | ✅ 已摸清并工具化 | `notes/04-boot-mboot.md`、`notes/05-recovery.md` |
| **显示** | ✅ **完成（2026-12-24）**：DRM/KMS + Debian/Wayland/Flex Launcher + AOSP 对齐 patch | `patches/display-series/`、`notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md` |

---

## 四、显示：历史结论（**以 §10.1 与结论文档为准**）

> 本节原是 12-06 的"已确认事实/已排除假设"清单。12-07 通宵 38 轮后，
> **最新、最准确的版本是 §10.1** 与 [`notes/DISPLAY-CONCLUSION-2026-12-07.md`](notes/DISPLAY-CONCLUSION-2026-12-07.md)。
> 这里只保留仍然有效的寄存器语义，其余已合并过去。

- **OSD 使能位 = `bit(15 − opMux)`**（mux0=bit15、mux1=bit14、mux2=bit13、mux3=bit12、mux4=bit11），逐位实测成立。
- **mux→实例绑定在 `GOP_MUX`（`0x1F2405F8`）**，5 个 3-bit 字段（bits 0/3/6/9/12）。本机 `0x42`：mux0→GOP2、mux1→GOP0、mux2→GOP1；env `GOP_SET_MUX=2:0:1:3` 的 5 字段理论值与 `0x42` 的关系仍未闭合（见 confirm/00、07/05）。
- **`GOP` 地址字段是 MIU0 相对偏移**，`0x24E00000` 就是对的；`0x44E00000` 会**挂死整机**（越界总线错误）。
- **格式**：12-06 那版"必须 ARGB8888 + CSC bit4=0"只是现象描述；12-07 查明 16bpp 走的是 **fmt 9 = YUV422**，
  把 RGB565 喂进去必然变色（见 §10.1 事实 2）。

## 五、显示：已排除（历史清单，**最新见 §10.1**）

12-06 记下的"不要再试"条目已全部并入 §10.1 的排除清单；另有两条仍值得单独记住：

- `0x44E00000` 作为窗口地址会**挂死整机**；
- "没有 vsync"是早期错误结论，已撤回（12-07 还找到了 60 Hz 帧标志 `0x1F262148` bit9）。

---

## 六、关键寄存器地图（已验证）

```
GOP 实例布局：GOP_REG(off, bank) = RIU + (0x20200 + bank*0x100 + off*2)*2   （16 位寄存器）
  每个实例占 3 个 bank：OFST=全局、OFST+1=窗口、OFST+2=CSC
  实例 → bank：4G=0, 2G=3, 1G=6, 1GX=9, DW=12
  常用：gop0 → bank 0/1/2（0x1F240400 / 0x1F240600 / 0x1F240800）
        gop2 → bank 6/7/8（0x1F241000 / 0x1F241200 / 0x1F241400）

窗口寄存器（stride 0x20 字）：
  0x00 CTRL0   bit0 使能、bits7:4 颜色格式（5=ARGB8888）、bit14 混合
  0x01/0x02    缓冲地址（低/高 16 位）
  0x04 HSTR    0x05 HEND    0x06 VSTR    0x08 VEND
  0x09 pitch   0x0A alpha   0x10/0x11 ring size
全局：
  0x00 CTRL0（bit0 复位、bit10 RGB 输出、bit11 透明色、bit14）
  0x01 CTRL1（bits3:0 目标平面，2=OP0）
  0x08 GOP_INT（bit8 = VS0 状态；bit1 = VS 使能）
  0x0E RDMA_HT（只读）
  0x0F HS_PIPE（= HStart + mux*6 + 0x7C）
  0x7F GOP_BAK_SEL（bit9=FWR、bit12..15/4 = 各实例提交位）
OSD 使能：0x1F260018，**bit = 15 − opMux**（mux0=bit15 … mux4=bit11）
GOP_MUX：0x1F2405F8，5 个 3-bit 字段（bits 0/3/6/9/12），字段 i = "mux i 属于哪个 gop"（本机 0x42 → mux0=gop2, mux1=gop0, mux2=gop1；mux3/4=0）
时钟：0x1F201700（gop0）、0x1F201704（gop2），bits4:2：0=ODCLK、1=IDCLK2、2=IDCLK1
时序块：0x1F262000（+0x10 = HStart，实测 0xA8=168）
MIU：总线地址 = 物理 + 0x40000000（`ARM_MIU0_BUS_BASE`），但 GOP 窗口用的是 MIU0 偏移
```

---

## 七、资产清单（都在本机，可复用）

### 文档与源码

| 路径 | 内容 |
|---|---|
| `Documentation/mstar/m7642/notes/display-write-path.md` | **主笔记 §1–§90（3224 行）**，每一步实验与依据 |
| `Documentation/mstar/m7642/notes/display-vendor-seq.md` | **2026-12-06 反汇编取证**：厂方 probe/pan_display/GFLIP 的完整序列、mux 映射更正、现场快照 |
| `Documentation/mstar/m7642/notes/display-android-report.md` | **结题报告（2026-12-06）**：通路拓扑、已达成项、排除清单、剩余缺口、要继续需要什么 |
| `Documentation/mstar/m7642/notes/display-android-flow.md` | **18 轮自主推进的逐条实测记录 §1–§69**（含三次自我误判的更正、厂方模块结构、SC 写解锁、GPIO 表、MMIO 资源表）|
| `Documentation/mstar/m7642/notes/01..09-*.md` | eMMC/网络/USB/启动/recovery 等分册 |
| `Documentation/mstar/m7642/reference/m7642-hal/` | **TCL 的 GPL 源码**（gflip/graphic/miu/panel 的 HAL + driver 层）|
| `Documentation/mstar/m7642/reference/tcon/` | 面板 ini（`ID183_UD_VB1_8LANE_CSOT_URSA.ini`）+ `TCON183.bin` |
| `Documentation/mstar/m7642/reference/m7642-factory.dts` | 厂方设备树（28 KB）|

### 厂方内核（最有价值的工具）

```
~/coding/m7642-build/tmp/android-kernel.bin    19.7 MB  ← 从 vendor-boot.img 解出的 ARM64 Image
~/coding/m7642-build/tmp/android-kernel.elf    21.7 MB  ← 恢复符号后的 ELF（43,832 符号）
~/coding/m7642-build/tmp/syms.txt             1.7 MB   ← nm 导出的符号表
~/coding/m7642-build/tmp/pylibs/              38 MB    ← vmlinux-to-elf（可对其它镜像复用）
```

反汇编示例（关键函数地址）：

```bash
OD=~/coding/m7642-build/toolchain/gcc13/bin/aarch64-buildroot-linux-gnu-objdump
$OD -d --start-address=0xffffff80088f3024 --stop-address=0xffffff80088f3214 \
    ~/coding/m7642-build/tmp/android-kernel.elf      # _HAL_GOP_Init
```

| 函数 | 地址 |
|---|---|
| `_HAL_GOP_Init` | `0xffffff80088f3024` |
| `_HAL_GOP_UpdateReg` | `0xffffff80088f41b4` |
| `MHal_GOP_SetPipeDelay` | `0xffffff80088f3214` |
| `MHal_GOP_SetOSDBEnable` | `0xffffff80088f44c4` |
| `MHal_GFLIP_SetFlipToGop` | `0xffffff80088f13dc` |
| `MHal_GFLIP_IntEnable` | `0xffffff80088f10d4` |
| `MDrv_GFLIP_ProcessIRQ` | `0xffffff80088ef018` |
| `mstar_fb_probe` | `0xffffff80090dea00` |

> 注：Android 内核里**没有** TCON/TGEN/LPLL 驱动 —— 时序发生器是 mboot 留下的
> **自由运行硬件状态**，内核只配 GOP 窗口 + 面板上电/背光（`KApi_PNL_Cust_*`）。

### 代码

| 路径 | 内容 |
|---|---|
| `~/coding/m7642-build/kernel/linux-git/drivers/video/fbdev/mstar-gflip.c` | **新写的 mainline GOP 驱动**（能 probe、接管 framebuffer；`enable=1` 才生效）|
| `tools/host/gop-show.c` | 寄存器实验工具（`--gop/--win/--addr/--ctrl/--poke/--osdval/--trigger/--poll-int/--restore` …）|
| `tools/host/fb-pattern.c` | 四象限测试图（左上红/右上绿/左下蓝/右下白 + 黄边）|
| `tools/host/mmio-dump.c` | 寄存器/内存 dump |

---

## 八、工作流（命令照抄即可）

```bash
cd ~/coding/m7642

# 构建 + 打包 + 启动（最安全的日常循环）
tools/host/ws.sh build disp1
tools/host/ws.sh image disp1
tools/host/boot-file.sh ~/coding/m7642-build/out/m7642-disp1.img    # recovery 路，约 70 s

# 刷 boot 槽（走 Android 那条路；有风险，先跑 preflight）
tools/host/preflight.sh
python3 tools/host/mk-bootslot.py disp1
tools/host/flash-bootslot.sh ~/coding/m7642-build/out/bootslot-disp1.img

# 电源
tools/host/powercycle
```

板子上的工具（`/root/tools/`）：`gop-show`、`mmio-dump`、`mem-fill`、`fb-pattern`。

---

## 九、纪律与坑（**务必遵守**）

1. **刷机前必跑 `preflight.sh`**；只在用户明确要求时刷 —— 我曾违反，导致板子起不来、需 U 盘救援。
2. **驱动默认关闭**：`mstar-gflip` 只有 `mstar-gflip.enable=1` 才接管；因为写错一个寄存器会在联网前挂死。
3. **不要盲试寄存器地址**：`0x44E00000` 曾把整机挂死。写地址前先算准。
4. **`gop-show --gop N --win M` 的"读取"会把 ctrl 写成 `0x91`** —— 要读请用 `mmio-dump`，
   否则格式会被改回 YUV422（这是长期"绿底"的元凶）。
5. **`--poke` 只允许 GOP 块**；OSD 寄存器要用 `--osdval`。
6. **一次只改一个变量**，改完立刻确认板子还活着（`cat /proc/uptime`）+ 画面变化。
7. 不要建议"拿厂方源码"当方案 —— 厂方 GPL 源码已拿到（就是 `reference/`），缺的是运行期配置数据。**串口现在有了**（HDMI2 2/14/17，见 `notes/uart.md` §八），不再禁止提；但它**不是显示的解**：只给早期日志和交互，不给厂方初始化数据、也不给屏图像回读。

---

## 十、下一步 / TODO（2026-12-07 历史归档；当前入口见 §0）

> 原 `TODO.md`、`notes/SESSION-CURRENT.md`、`notes/PAUSE-2026-12-07-display.md` 已并入本节后删除；
> 已完成/过期条目见 [`notes/TODO-history.md`](notes/TODO-history.md)。

### 10.1 显示线（历史：2026-12-07 blocked；已于 2026-12-24 完成）

> 本节保留 12-07 的阻塞分析作为历史；当前显示已完成，见 §0 和
> [`notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md`](notes/confirm/53-MSTAR-DISPLAY-PORT-COMPLETE-2026-12-24.md)。

> **2026-12-20 续注**：HDMI2 串口已可用，但显示结论不变；见
> [notes/DISPLAY-CONCLUSION-2026-12-07.md](notes/DISPLAY-CONCLUSION-2026-12-07.md) 顶部续注。

**一句话**：面板能被 SoC 正常驱动（mboot 的 logo 每次都完美），但我们自己的内核至今没能让面板显示我们的数据。
缺的不是缓冲、格式、颜色或刷新，而是 **"让 GOP/SC 开始扫描并持续出帧"的那套厂方运行期初始化**。

**确定的事实**（完整证据见 [`notes/DISPLAY-CONCLUSION-2026-12-07.md`](notes/DISPLAY-CONCLUSION-2026-12-07.md)）

| # | 事实 |
|---|---|
| 1 | 面板/链路本身没问题（每次断电重启 mboot 的 logo 都正常）|
| 2 | mboot 的窗口 = `0x24E00000`，格式 = **YUV422 / 16bpp**（CTRL0 fmt 9；mboot 源码 `GFX_FMT_YUV422`）|
| 3 | `BAK_SEL` bit9（**FWR**）= "提交/取帧"位：单独脉冲它 logo 会变斜线；单独改地址/置 ack 位无害 |
| 4 | **60 Hz 帧标志 = `0x1F262148` bit9**（`0x2202 ↔ 0x2002`，200 万次采样 13 次变化）|
| 5 | 基于它的 **vsync 同步提交可安全跑 180 帧**（`tools/host/vsync-flip.c`，`rc=0`，不挂机）|
| 6 | **60 Hz 盲脉冲约 10 秒整机死机**（两次复现，断电 36 s 恢复）|
| 7 | 洋红/黑/白是**面板的"无效/无信号"状态**，不是我们的数据（用从未显示过的纯蓝验证过）|
| 8 | 我们内核下整个显示块 **45 万次采样无周期性活动**（`tools/host/reg-poll.c`）|

**已排除（不要再试）**：换 GOP 实例 / 换 OSD mux / 开关窗口使能 / AFBC 位 / 各种窗口地址（含 −0x80000 补偿）/
抄 Android 的 gop0 全局块、时钟页、DIP 块 / 回放 `sw_db` 与 `XC_Clk` 表 / 用户态 60 Hz 连续翻转、
双缓冲交替、使能位翻转 / 直接写 DFB / "把厂方寄存器写抄过来"这条整体思路。

**阻塞条件**

1. 厂方写点里 **88.7% 的值是运行期计算的**（4777 条里仅 538 条为常量；**GOP 窗口段 0 条**）⟹ 静态回放原理上配不出显示；
2. 可见分区里**没有配置数据库**（`p14` 其实是固件镜像 `m7642/Makefile_melo`）；
3. **DIP/DWIN 捕获是空桩**（`HAL_GOP_DWIN_*` 只有 `mov w0,#9; ret`）⟹ 读不回屏上内容；
4. 所以"我们的数据有没有上屏"**只能靠人眼判断**，而这是唯一剩下的判据。

**要继续，需要下面三选一**

| 条件 | 能做什么 |
|---|---|
| 允许**修改系统分区**（替换 `/tclconfig/ffalcon/boot0.jpg` 等）| 让 mboot 显示我们准备的图，低成本拿到"屏上是我们的内容" |
| 厂商**初始化数据/源码**（SC/GOP/DIP 的 DB 或对应版本代码）| 根治：直接补上运行期配置 |
| 一台**已跑通 Linux 显示的同型机** | dump 全表做参照，反推差异 |

> 注意：**厂方 Android 内核本身就是能显示 Linux**，但它不是这里的“参考机”——它正是我们一直用的运行态 oracle（2287 条非零寄存器、271 条差异、1873 项解锁对比都是它），缺的是 **init 阶段那 99 个写** 和 SC/mixer 的窗口基址表。这里要的是**同型号、已跑通 mainline/我们的内核显示**的机器，或者直接拿到厂方的运行期初始化数据/源码。

**已备好的一发实验**（板上 `/root/`，已 `sync`）

```sh
tools/host/powercycle
ssh root@192.168.10.61 '/root/tools/fb-corners 0x24e00000 1920 1080 4; sh /root/and-tg-262.sh'
```

| 脚本 | 条数 | 内容 |
|---|---|---|
| `and-tg-262.sh` | 60 | TG/时序 |
| `and-sc-261.sh` | 36 | SC |
| `and-scwin-264.sh` | 23 | SC 窗口/系数 |
| `and-dip-267.sh` | 72 | DIP |
| `and-rest.sh` | 17 | 其余 |
| `android-missing.sh` | 244 | 以上全部 |

推荐顺序：`tg-262 → sc-261 → scwin-264 → dip-267 → 全部`。判据：**画面是否从 logo 变成四角标记**。

### 10.2 以太网 macb RX（冻结，但两条具体路径）

不开 `RE`：活 360 s、`tx_pkts=9` ✓；开 `RE`：几秒内整机停 ✗ ⟹ 死在"第一帧被 DMA 进缓冲区"。
描述符、地址、几何、`0x1c/0x15e/0x166`、cache 清理、`NCFGR=0x843`、**整个使能尾部**都已对齐 ✗，
⟹ **差异在 probe 阶段**（`MDev_EMAC_init` 的 `HW_Reg_init` + `MemInit`，含 probe 期 `CTL=0x1c` 自检）。

1. **抓 probe 阶段的厂方寄存器序列**（最有信息量）：同一个 `WritReg32` 钩子，上限放到 2000，
   窗口从 `MDev_EMAC_init` 开始 —— 现在只覆盖 `open` 之后那一段。
2. 或：**把 macb 的 ring 换成厂方 `MemInit` 的布局**（厂方 `RBQP=0x01700000`，我们 `0x0169xxxx`；
   厂方 1 MiB carve-out 里描述符/缓冲区/ring 的相对位置固定，macb 是唯一没对齐的东西之一）。

### 10.3 下一份基线（`base004`）的硬性要求（历史，已被 base006-ns/base006 取代）

1. 补丁序列用"拆分后"的新树导出：`git format-patch --no-signature -o baseline/base004/kernel/patches 988117cc1..HEAD`
   （= **243** 条），**不要**沿用 `base003` 的 198 条；原 200 条历史在 tag `presplit-2026-12-05`。
2. 按驱动的送审包继续用旧的 `patches/base003/`（该快照已删除；8 个桶当时可独立 `git am` 到 `988117cc1`），
   新基线 README 要点明它与 `kernel/patches/`（时序序列）的分工。
3. `base004` 的 `META` / `source.md` 写清：内核树 tip `6d8520bcc`、序列 243 条、原历史的 tag。
4. 判据照 `base003`（Debian 13.8 / `/` rw / PID 1 = sysvinit / eth0 `LOWER_UP` / 在线 > 4 min 不自复位），
   另外**重跑 8 个桶的独立 `git am` 验证**。

### 10.4 待处理的雷

| # | 雷 | 状态 | 怎么处理 |
|---|---|---|---|
| **L1** | 两个大日志归属未定：`notes/confirmed-facts.md`（930 KB）、`notes/UPSTREAM.md`（396 KB），不可再生的原始记录 | ⚠️ 未处理 | 倾向留档到 `notes/logs/`（不读但保命）—— 它们是"某天到底测出了什么"的唯一出处 |
| **L2** | `0x23090000` 被 4 处共用（交接桩 FDT、`M7642_KEEP_PA`、`WTEST_PA`、SMP spin table）| ⚠️ 未修 | 给 SMP spin table 单独一页（覆盖它次核起不来）|
| **L3** | `HANDOVER_PA` 硬编码默认 `0x21680200` 与桩实际落点 `max(len(kern), 0x1400000)` 分歧 | ⚠️ 未修 | 镜像 >20.97 MB 时桩入口变野地址；改成从 `_end` 算 |
| **L4** | **initramfs 大 1 MB 就起不来**（`0x1010000` 起 ✓ / `0x1110000` 不起 ✗），机制未明 | ⚠️ 未解 | 已排除对齐/边界、PA 冲突、`free_initmem`、异步解包；死在 `late_initcall` 之前 ⟹ 需 UART/earlycon。当前靠 `ws.sh` 的 `0x1080000` 守卫兜住 |
| **L7** | `adb` 极不稳（连续两次命令之间常掉设备）| ⚠️ 每次都要绕 | `adb kill-server && start-server && connect && sleep 2`，并在**同一条命令里**紧接着操作 |
| **L8** | `/init` 里"先探测后挂根"会自毁（`sw_reset()` 在 `/data` 挂载前调用）| ✅ 已修（base003）| 挂根 + `switch_root` 提到一切探测之前；改回去会复发 |
| **L9** | Debian 标准件不许手抄进仓（`.depend.start`、`rc/rcS`、`.ko` 等）| ✅ 规矩已立 | 标准件走 apt；仓里只留 `m7642-net` + `init.m7642` |
| **L5** | 文档归并（`notes/` → 9 个主题文件）| ✅ 已停 | 9 个 `0X-*.md` 已生成；原件不删（见 L1）|
| **L6** | `init.c` 的挂载修复已并入 base003 | ✅ 已闭 | — |

### 10.4.1 未完成的隔离验证（2026-12-08 记，诚实记录）

**`73c344609`（GICC 0x2000 + psci-0.2）是否导致启动失败 —— 未验证** ✗

| 观测 | 结果 |
|---|---|
| 该提交（boot 243/244）| **成功启动**，`cpus [4]` ✓ |
| 该提交，当天稍后 | wait-boot timeout ✗（多次）|
| `72f4e43f0`（不含该提交）| wait-boot timeout ✗（一次）|
| base003（12/05，早于该提交）| **成功启动** ✓ |

⟹ 三个观测互相矛盾，**不能归因到这一个提交** ✗。`base004` 排除它只是保守选择 ✓。

**待办（需要实机时做）**：同一台机器、同一配置，只切换这一个提交，各跑 3 次以上，
同时记录复位间隔（见下面那条"每几分钟复位"），否则无法区分"提交有问题"和"板子自己复位"。

### 10.5 命令与工作流

见 §八（`ws.sh` 全套、刷 boot 槽、电源）；电源/上机脚本：`tools/host/powercycle`、
`tools/host/session-start.sh`。

## 十一、关键教训（写给自己）

* 我曾多次把"画面变了"当成"我们的内容显示了"——**彩色 ≠ 正确内容**。
  验证必须问可核对的具体特征（"左上是不是红块"），不能问"变了吗"。
* 我曾基于错误的判据（找状态位跳变）得出"没有 vsync"，后来推翻。
  锁存型状态位要用"清状态→看是否再置位"来判断。
* 把"改代码"和"刷机"捆在一次操作里，导致无法归因 —— 必须分开。

---

## 十二、历史与归档索引

| 想查什么 | 去哪 |
|---|---|
| 显示线完整结论（38 轮）| [`notes/DISPLAY-CONCLUSION-2026-12-07.md`](notes/DISPLAY-CONCLUSION-2026-12-07.md) |
| 显示逐轮实测记录 | [`notes/gop-enable-protocol.md`](notes/gop-enable-protocol.md)（§34 之后是后半场）、[`notes/display-android-flow.md`](notes/display-android-flow.md) |
| 显示"还剩什么可能"（12-06 归档时）| [`notes/DISPLAY-OPTIONS.md`](notes/DISPLAY-OPTIONS.md) |
| 已完成的 TODO 条目与旧状态 | [`notes/TODO-history.md`](notes/TODO-history.md) |
| 全部笔记索引 | [`notes/README.md`](notes/README.md) |
| 规范与基线 | [`RULES.md`](RULES.md)、[`BASELINES.md`](notes/BASELINES.md) |

---

## 十二、实机状态（2026-12-08 22:1x）

**电视已恢复为厂方 Android，实机操作暂停（家人使用中）。**

```
机型     : tcl_m7642
Android  : 9
指纹     : tcl_m7642-user 9 PPR2.180905.006.A1 TVOS-04.16.031.01.12 dev-keys
恢复方式 : 一次冷启动（tools/host/powercycle）
```

**未经用户明确要求，不要再刷机 / 不要 powercycle / 不要 adb 上机。**

恢复之所以只需一次冷启动：BCB 里没有 `boot-recovery` 标志时，`mboot` 走正常 `bootcmd` → p8 出厂 boot 槽；
我们的 `boot-file.sh` / `ws.sh verify` 会先写 `boot-recovery`，所以下一次冷启动才会回到我们的镜像。

已完成的成果都在 git 里，与实机无关：
- `baseline/base004/`（304 补丁 + META 里的 `kernel_base` + 指纹 + 稳定性缺口记录）
- `fcie-base` 分支（寄存器地图 + DT binding）
- `m7642-upstream-mainline`（**已发往邮件列表**的 4 个补丁，series Message-ID `<20261208073144.2257688-1-emfox@debian.org>`）

---

## 十三、FCIE 驱动测试：为什么在核内做不了（2026-12-08）

### 已完成的资产 ✓

| 文件 | 内容 | 状态 |
|---|---|---|
| `drivers/mmc/host/mstar-fcie.c` | **完整的 FCIE 主机驱动**（~500 行）：probe / set_ios / request / PIO 传输 | ✅ 编译通过 |
| `drivers/mmc/host/mstar-fcie-regs.h` | 寄存器地图（236 个，位定义按厂方表核对） | ✅ |
| `Documentation/devicetree/bindings/mmc/mstar,fcie.yaml` | DT binding | ✅ 过 dt_binding_check + yamllint |
| `m7642.dtsi` 的 `fcie` 节点 | 默认 `disabled` | ✅ |

### 死结 ✗

**黑盒（p12）由 mci 驱动写** ⟹ 观察通道依赖被观察的对象 ✗：

```
要看 FCIE 的日志 → 需要黑盒 → 黑盒要 mci → 若 mci 让位给 FCIE（=n）→ 没有黑盒
```

### 实测过的三条路

| 路 | 做法 | 结果 |
|---|---|---|
| **A** | `MCI=n` + `FCIE=y`，只看"能否启动" | 二元信息，**无日志** ✗ |
| **B** | `MCI=m` + `FCIE=y`（模块让位） | **启动失败** ✗，且黑盒随模块消失 ✗ |
| **B′** | `MCI=m` + `FCIE=n`（对照） | **同样失败** ✗ ⟹ 不是 FCIE 的问题 ✓，是 mci 模块化本身 ✗ |
| **C** | **裸机探针**（`probes/fcie/`） | 唯一可行 ✓ —— 不依赖内核、不冲突、有自己的报告页 ✓ |

### mci 模块化的完整记录（技术上成功，实用上不可用）

改成模块需要 6 处改动，**均已验证可编译**（`mstar-mci.ko` 只有 **189 KB**）：

1. `MODULE_LICENSE("Propritery")` ✗ → `"GPL"` ✓（厂方双许可，合法 ✓）
2. 删掉两个**零调用**的缓存函数 ✓（严格等效 ✓，已 grep 确认无调用点）
3. 导出 `dcache_inval_poc` / `dcache_clean_poc`（`arch/arm64/mm/flush.c` ✓）
4. 导出 `kmsg_dump_desc`（`kernel/printk/printk.c` ✓ —— `kmsg_dump()` 的 inline 包装要用 ✓）
5. `early_param` 加 `#ifndef MODULE` ✓（模块里天然无效 ✓）
6. `.remove` 返回 `void` ✓（v7.4 API ✓）

**但**：模块加载后**启动失败** ✗，且失去黑盒 ✗ ⟹ **不作为基线方案** ✓。这些改动保留在 `linux-full` 的工作区里作为记录 ✓，**不要**合并进 base005 ✓。

### 下一步（若要继续 FCIE）

1. **裸机探针** ✓ —— `probes/fcie/` 已有基础 ✓，把 `mstar-fcie.c` 的寄存器序列搬进去 ✓
2. 或者：**给 mci 的模块加载加可见性** ✗ —— 需要先有独立于 mci 的日志通道（串口 / 网络 / 显示）✗，三者目前都不可用 ✓
