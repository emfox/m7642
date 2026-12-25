# 140 · HDMI RX 快照内核模块在 mainline #102 加载成功

生成并构建了一个 bring-up 模块：

```text
m7642-build/generated/mstar_hdmi_snapshot/mstar_hdmi_snapshot.c
mstar_hdmi_snapshot.ko (17 KB)
```

模块 `/init` 阶段执行：

```c
ioremap(0x1f2e7000, 0x3000);
for (i = 0; i < 3072; i++)
    writel(mstar_hdmi_regs[i], base + i * 4);
```

在 mainline #102 上 insmod：

```text
insmod_rc=0
mstar_hdmi_snapshot: 3072 HDMI RX regs restored
r7000=0x00000000 r7004=0x00000000 r7008=0x00000100
```

这与用户态 `hdmi_restore` 的结果一致，说明：

- HDMI RX 寄存器快照可以在内核态恢复；
- 0x7000/7004 是只读/状态寄存器，写回后保持 0；
- 0x7008 可写为 0x100。

这还只是 bring-up 模块，不包含：

- 真正的 `Hal_HDMI_init`/PHY/MAC 初始化；
- HPD/EDID、DDC/I2C、HDMI RX 中断与视频输入通路；
- 将其自动放入 base007 initramfs 的启动流程。

但它把 HDMI RX 状态建立从“用户态手动 devmem”推进到了“内核模块可加载执行”。

TV 当前 mainline #102，p8 stock；go2rtc/摄像头可用。
