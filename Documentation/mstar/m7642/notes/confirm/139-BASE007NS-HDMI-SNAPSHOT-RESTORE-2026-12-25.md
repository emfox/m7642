# 139 · 写回 Android HDMI RX 寄存器快照：3072 寄存器仅 16 个差异

用 Android root `probeRW` dump 的 `0x1f2e7000..+0x3000`（3072 个 32-bit
寄存器）生成 binary snapshot，并在 stable mainline（#102，source
`7d370976eec2`）上用静态 C 程序 `hdmi_restore` mmap `/dev/mem` 写回。

结果：

```text
before: 0x1f2e7000=0 0x7004=0 0x7008=0x100 0x700c=0
after:  0x1f2e7000=0 0x7004=0 0x7008=0x100 0x700c=0
diff: 16 / 3072
```

即 3056 个寄存器写回后与 Android 快照一致；剩余 16 个差异主要是只读/
状态位（如 0x7000/0x7004 保持 0，而 Android 读 5/0xa9）。

这说明：

- mainline 的 HDMI RX 寄存器块不是电源/时钟完全关闭，地址可正常访问；
- 只需要正确的初始化/配置状态，主要困难是后续 HDMI PHY/MAC、HPD/EDID
  和中断/输入数据通路，不是“寄存器写不进去”；
- 该快照可以作为最小 HDMI bring-up 的参考基线，但不能替代可维护的
  `Hal_HDMI_init` 驱动实现。

当前 TV 运行 #102 mainline，p8 stock；摄像头/go2rtc 可用。
