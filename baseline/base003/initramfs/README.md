# 这个目录里没有 `init`

`init` 是 A 类产物（我们自己写的）：源码 `init.c` 在这里 ✓，二进制**不入库** ✗。

`reproduce.sh` 的第一件事就是

```sh
rm -f "$INIRD/init"
aarch64-buildroot-linux-gnu-gcc -static -O2 -o "$INIRD/init" "$INIRD/init.c"
[ "$INIRD/init" -nt "$INIRD/init.c" ] || exit 1
```

所以拿这份归档直接当 `CONFIG_INITRAMFS_SOURCE` **是不行的** ✗ —— 必须先跑 `reproduce.sh`，
或者在工作区里用 `tools/host/ws.sh build`（它同样先删再编 ✓）。

其余文件按 `BASELINE-STANDARD.md` §1.3 分类：`bin/busybox`、`bin/wpa_supplicant`、固件属于 B/C 类
第三方输入，入库并登记在 `PROVENANCE.md` ✓。
