# 231 · Android su 不是 full-cap：CapBnd=0xc0

实机 Android（当前 vendor 4.9.118+，SHA/TCL user build）：

```text
/factory/su         -rwsr-sr-x root root
/system/bin/su      -> /factory/su
```

`/factory/su -p -c ...` 能得到：

```text
uid=0(root) gid=0(root) euid=0(root)
context=u:r:shell:s0
CapEff: 0000000000000000
CapBnd: 00000000000000c0
```

不带 `-p` 时仍是 uid=2000(shell)，CapBnd 同样 0xc0。

`0xc0` 只有 CAP_SETUID/CAP_SETGID 位，不含：

```text
CAP_SYS_MODULE(16)
CAP_SYS_ADMIN(21)
CAP_SYS_RAWIO(17)
```

所以：

- `insmod probeRW.ko` 必然 `Operation not permitted`；
- 这不是 probeRW 坏了，历史上 probeRW 在能加载模块的 root 环境里成功过；
- 只替换/修改 `/factory/su` 二进制没有用，setuid root 也补不回 bounding set；
- 当前 PID1 `/init` 是全 cap：

```text
CapPrm: 0000003fffffffff
CapEff: 0000003fffffffff
CapBnd: 0000003fffffffff
```

需要从启动路径获取 full-cap root：

1. 修改 Android 的 adbd/init 启动路径（如 `ro.debuggable=1`/patch adbd/init service），让 shell 进程不从 full 掉到 0xc0；需要写 system/boot 并刷入；
2. 或 boot vendor kernel 时使用自定义 initramfs，PID1 full caps 下直接运行 root shell/probeRW（不依赖 Android su，但需要改 boot image）；
3. 不建议改 su 本身，单独无效。

当前 TV 停在 Android 供继续处理 su；目标仍 blocked。
