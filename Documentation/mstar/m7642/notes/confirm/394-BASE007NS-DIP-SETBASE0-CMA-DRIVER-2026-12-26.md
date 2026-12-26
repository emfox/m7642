# 394 · DIP SetBase0 与驱动 CMA 缓冲区

## 1. 代码改动

内核提交：

```text
50e5550b658b misc: mstar_hdmi_rx: port DIP SetBase0 and allocate CMA buffer
```

`drivers/misc/mstar_hdmi_rx.c` 新增：

- 1MB coherent CMA 缓冲（`dma_alloc_coherent`，x1=PA，x2=PA+0x7e900）；
- `mstar_dip_set_base0(x1, x2)`，pipe0、w3=0 的真实路径：

```text
0x2660c40 = low16(x1/0x20)
0x2660c44 = high16(x1/0x20)
0x2669c0 = 0
0x2669c4 = 0
0x2660cc0 = low16(x2/0x20)
0x2660cc4 = ((high16(x2/0x20) & 0x7fff) | 0x8000)
```

- `dip_capture` sysfs 在 WriteReqNum/SetWinProperty1 前调用
  `mstar_dip_set_base0`；
- 若 CMA 分配失败则跳过，不影响原有 HPD/EDID/DE。

## 2. 编译验证

```text
make -C kernel/linux-full O=work/base007ns/build ARCH=arm64 \
  CROSS_COMPILE=... drivers/misc/mstar_hdmi_rx.o
```

编译通过，无警告。

## 3. eMMC/misc 只读确认

当前 TV 为 #292，fcie 已手动加载：

```text
insmod /lib/modules/7.4.0+/mstar-fcie.ko
mmcblk0: 29.1 GiB, p1..p26
```

只读检查：

```text
misc = /dev/mmcblk0p6 (8 MiB)
p6 起始 64 字节全 0（BCB 当前为空）
```

启动记录（04-boot-mboot.md）确认 mboot 读 misc 偏移 0，strlen==13
且为 `boot-recovery` 时走 recoverycmd；recoverycmd 第一条清 misc，再从
p26 的 `/local/root/boot/our.img` 加载。

## 4. 当前状态

- TV mainline #292，`de=1`；
- fcie 已加载，eMMC 可见；
- cma_probe 已加载，CMA PA=0x9c100000；
- 新 SetBase0/CMA 代码尚未构建/刷入；
- 无 DIP 帧；goal 保持 active。

## 5. 下一步

构建并打包 #293，从 mainline 挂载 p26、替换
`/local/root/boot/our.img`，写 `boot-recovery` 到 p6 后重启进 recovery，
验证新镜像与 driver 自分配 CMA 的 `dip_capture`。
