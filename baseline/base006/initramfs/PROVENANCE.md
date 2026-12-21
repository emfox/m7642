# base002 initramfs 里每个文件的类别与来源

> 与 base001 的差别：`lib/modules/` **整个删除**（19 个 `.ko`，2.3 MB，`CONFIG_MODULES` 关闭 ⟹ 无法加载）；
> `init.c` 换成带挂载修复、且 `/data` **rw 优先**的那一版（= 仓 `probes/initramfs-init.c`）。
> 下面表格里 `lib/modules/*` 的条目按此作废。

规则见 `BASELINE-STANDARD.md` §1.3：**入库 ≠ 可复现**。
A 类必须能由源码重建（G5 校验 md5）；B/C 类只是被 pin 住的输入，校验和一致即认为同一个输入。

| 文件 | 字节 | md5(前12) | 类 | 来源 / 重建方式 |
|---|---|---|---|---|
| `bin/busybox` | 1980720 | 21df83ad6160 | B | **Debian `busybox-static` `1:1.38.0-3+b2`**（二进制自带该标记，280 个 applet）。重建：`apt-get download busybox-static` + `dpkg -x` |
| `bin/sh` | - | symlink | B(链接) | 指向 busybox 的链接 |
| `bin/wpa_cli` | 764040 | 0d940a68bdce | B | wpa_cli v2.11，同 wpa_supplicant |
| `bin/wpa_supplicant` | 2868384 | 60af84d3c5eb | B | **hostap 2.11**（`wpa_cli v2.11` 自证；二进制含 `hostapd_logger` 等符号 ⟹ hostap 树里带 hostapd 的构建）。重建需该构建的 `.config`，未记录 ⟹ B 类待补配置 |
| `bulk-test.c` | 13445 | 96269034bdf7 | A(源码) | 我们自己，eMMC 写测试源码 |
| `etc/load-wifi.sh` | 5514 | e63c26b839e3 | A(文本配置) | 我们自己（文本，可直接对照） |
| `etc/m7642-shell` | 0 | d41d8cd98f00 | A(文本配置) | 我们自己（文本，可直接对照） |
| `etc/wifi-test.sh` | 1918 | af76a0db768a | A(文本配置) | 我们自己（文本，可直接对照） |
| `etc/wpa_supplicant.conf` | 132 | 8eec0415dee3 | A(文本配置) | 我们自己（文本，可直接对照） |
| `init.c` | 113622 | de4ccac0ce1c | A(源码) | 我们自己；**能编译**（2026-12-04 修掉多余 `}` 与一处 rw 挂载后），`reproduce.sh` 现场编译它 |
| `lib/firmware/mediatek/mt7663_n9_rebb.bin` | 445800 | 4fdb777b3b9c | C(固件) | MTK MT7663 固件，来自 MTK 驱动包（本地 m7642 参考树），无源码 |
| `lib/firmware/mediatek/mt7663_n9_v3.bin` | 448440 | d93b4d7b4ca9 | C(固件) | MTK MT7663 固件，来自 MTK 驱动包（本地 m7642 参考树），无源码 |
| `lib/firmware/mediatek/mt7663pr2h.bin` | 278558 | de0c93f345dc | C(固件) | MTK MT7663 固件，来自 MTK 驱动包（本地 m7642 参考树），无源码 |
| `lib/firmware/mediatek/mt7663pr2h_rebb.bin` | 278558 | 05756a5ad781 | C(固件) | MTK MT7663 固件，来自 MTK 驱动包（本地 m7642 参考树），无源码 |
| `lib/firmware/regulatory.db` | 6348 | f90f67fbb0bc | C(固件) | MTK MT7663 固件，来自 MTK 驱动包（本地 m7642 参考树），无源码 |
| `lib/firmware/regulatory.db.p7s` | 1085 | 37d15dd7840f | C(固件) | MTK MT7663 固件，来自 MTK 驱动包（本地 m7642 参考树），无源码 |
| `lib/modules/7.3.5+/aead.ko` | 13224 | cb1065dbef99 | ? | 待补 |
| `lib/modules/7.3.5+/aes.ko` | 14160 | ed45f3b48cbf | ? | 待补 |
| `lib/modules/7.3.5+/ccm.ko` | 19368 | 47cebbdcbd83 | ? | 待补 |
| `lib/modules/7.3.5+/cfg80211.ko` | 615992 | f32d6587dc4b | ? | 待补 |
| `lib/modules/7.3.5+/crypto_skcipher.ko` | 33936 | 1a61facfe5bc | ? | 待补 |
| `lib/modules/7.3.5+/ctr.ko` | 10032 | 0ef241c0d4e9 | ? | 待补 |
| `lib/modules/7.3.5+/ecb.ko` | 8168 | 3468436530fd | ? | 待补 |
| `lib/modules/7.3.5+/gcm.ko` | 19624 | 9f0ae2531561 | ? | 待补 |
| `lib/modules/7.3.5+/libaes.ko` | 69184 | 47cf5ccafaf6 | ? | 待补 |
| `lib/modules/7.3.5+/libarc4.ko` | 4600 | 347efb5998d4 | ? | 待补 |
| `lib/modules/7.3.5+/libgf128hash.ko` | 15296 | 20f352fcbd36 | ? | 待补 |
| `lib/modules/7.3.5+/mac80211.ko` | 867544 | 0fe0f3268a85 | ? | 待补 |
| `lib/modules/7.3.5+/mt7615-common.ko` | 232048 | 9f47c1f1e865 | ? | 待补 |
| `lib/modules/7.3.5+/mt7663u.ko` | 28736 | 89ef1cbe6097 | ? | 待补 |
| `lib/modules/7.3.5+/mt7663-usb-sdio-common.ko` | 18320 | 0696f2edbb8e | ? | 待补 |
| `lib/modules/7.3.5+/mt76-connac-lib.ko` | 91624 | 2fc56a650202 | ? | 待补 |
| `lib/modules/7.3.5+/mt76.ko` | 150352 | 5174cd26dd3a | ? | 待补 |
| `lib/modules/7.3.5+/mt76-usb.ko` | 47696 | 2582f380bd0a | ? | 待补 |
| `lib/modules/7.3.5+/sha256.ko` | 14616 | 51dc6e12ce0d | ? | 待补 |
| `PROVENANCE.md` | 3886 | 9d7adef797de | ? | 待补 |

## `init` 不在这个归档里 ✓

`init` 是 A 类产物：源码 `init.c` 在上面 ✓，**二进制不入库** ✗。
`reproduce.sh` 与 `ws.sh build` 都会先 `rm` 掉任何预编译副本再编译 ✓，并在编译失败时中止 ✓。
这是 2026-12-04 20:0x 相对 `exact1` 的改进 —— `exact1` 里那个 `943032` 字节的 `init` 是 **pin 住的二进制** ✗。
