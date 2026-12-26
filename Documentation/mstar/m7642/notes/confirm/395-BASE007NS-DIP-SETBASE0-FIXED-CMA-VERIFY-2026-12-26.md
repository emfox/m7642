# 395 · DIP SetBase0 偏移修正后的驱动 CMA 实机验证

## 1. 修复

`drivers/misc/mstar_hdmi_rx.c` 之前把 `0x1f266c40` 等寄存器错写成偏移
`0x2660c40`（多一个 0），导致 SetBase0 写入无效。已修正为：

```text
0x1f266c40/44 = 0x266c40/44
0x1f266cc0/cc4 = 0x266cc0/cc4
```

内核提交：

```text
a5532737d4b7 misc: mstar_hdmi_rx: fix DIP SetBase0 RIU offsets and log CMA
```

同时在 probe 成功分配 CMA 后打印 `DIP CMA pa`。

## 2. 构建与标准安装

镜像：

```text
out/m7642-base007ns.img
md5 73fdfc90f7ea9c779815617c78179f1f
kernel #296 SMP PREEMPT Sat Dec 26 16:02:42 CST 2026
kernel git a5532737d4b7 clean
```

安装严格按 RULES 的 `boot-file.sh` 流程（没有 sysrq、没有手工 BCB）：

- `preflight.sh`: PASS；
- Debian 路径由于最小 initramfs 无 sftp-server/scp，`boot-file.sh` 增加
  ssh-cat fallback（工具提交 `16e1de3`）；
- Debian 上将 p26 的 `/local/root/boot` bind 到 `/boot`，fcie 已加载；
- `boot-file.sh` 输出：

```text
state debian, image md5 73fdfc90...
image in place (md5 73fdfc90...)
recoverycmd: mmc erase.p misc; ... ext4load ... /local/root/boot/our.img; ... bootm
BCB armed, power cycling
back in Debian after 30s
```

启动后：

```text
Linux #296
de_stable=1
hpd=1
dmesg: mstar_hdmi_rx: DIP CMA pa=0x9c100000
```

## 3. driver CMA/SetBase0 实机验证

不加载外部 cma_probe，只做 SC/时钟配置，然后写 `dip_capture`；
由驱动自己的 CMA 执行 SetBase0 并将结果读回：

```text
dip_capture: 0 0
1f266c40=0x8000
1f266c44=0x04E0
1f266cc0=0xBF48
1f266cc4=0x84E0
1f2669f0=0x8000
1f266c0c=0x0110
1f266ca4=0x0000
de=1
```

即 1MB driver CMA `0x9c100000` 的 x1/x2 基址被正确写入；
x1/0x20 => 0x8000/0x04e0，x2=+0x7e900 => 0xbf48/0x84e0，
且 `de=1`。随后寄存器已恢复，`de2=1`。

## 4. 仍缺

- 仍无 `GetIntrStatus` 非零、无 DIP 帧；
- `HAL_XC_DIP_Init`、`HAL_XC_DIP_SetWindow`、`HAL_XC_DIP_SetWinProperty`
  尚未按函数流接入；
- 当前 TV mainline #296，`de=1`；fcie 未在本次启动自动加载；
- cma_probe 未加载，driver CMA 为 0x9c100000。
