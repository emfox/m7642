# 72 · 2026-12-24 base007 上机实测

测试镜像：标准 `ws.sh` 流程构建

```text
image md5  0c71f6a0cfe15ce34998447b434e967e
kimage md5 c2f28ff992614e2b52f1be849097ce43
image_size 0xf10000
kernel     7.4.0+ #4 SMP PREEMPT Thu Dec 24 22:50:39 CST 2026
config     base006 config + MCI=n, FCIE=y, EMMC_PLL=y, CLKGEN0=y, MST_IRQ=y
```

## 标准 verify

`tools/host/ws.sh verify b007` 返回：

```text
wait-boot: timeout
```

记录在 `work/b007/runs/20261224-230205`。

## 实际启动结果

verify 等待 240s 后手工 SSH 同一运行中的镜像确认：

- Debian 13.8，root `/dev/mmcblk0p26` ext4 rw；
- FCIE built-in：
  - `mmc0: BJTD4R 29.1 GiB`
  - `mstar: 26 partitions from the mboot table`
  - `/dev/mmcblk0p26` 存在；
- 显示：`/dev/fb0` 为 `simple`（`simple-framebuffer chosen:framebuffer@24e00000: fb0: simplefb registered!`）；
  base006 配置未启用 `DRM_MSTAR`，所以没有 `/dev/dri`；
- 启动时间线：
  - 2.26 s `switch_root into /data/local/root`
  - 187.46 s `sysv: sysinit begin`
  - 281.66 s `runlevel2`/eth0
  - SSH 在 281s 后才可用

结论：base007 kernel、FCIE built-in、Debian rootfs、SSH 均能正常工作；
`ws.sh verify` 的 240s 等待上限被当前 Debian rootfs 的慢启动超过，导致超时。
并非 FCIE/内核启动失败。已 powercycle 回 stock Android，`tv-quiz` 保持暂停。
