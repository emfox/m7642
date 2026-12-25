# 180 · 在板 kbase 精确版本 r16p0 与源码位置

在板 `analysis/mali_kbase.ko` 内部版本字符串：

```text
K:r16p0-01rel0.584c579e69.20220917(GPL)
version=r16p0-01rel0.584c579e69.20220917 (UK version 11.13)
```

即 Mali Bifrost DDK **r16p0**（GPL），比 Gitee 的通用 Bifrost 源
r18p0 更旧、更精确。

r16p0 源码位置：

- Amlogic mali-driver：`bifrost/r16p0/kernel/drivers/gpu/arm/midgard/...`
  （Kbuild `MALI_RELEASE_NAME ?= "r16p0-01rel0"`）
- Google `kernel/google-modules/gpu` 中有 r16p0 provenance
  `aa8b3ff0f (collaborate/EAC/b_r16p0)`，`MALI_RELEASE_NAME = r16p0-01rel0`。

本机代理情况：

```text
curl -x http://127.0.0.1:7890 https://... -> TLS unexpected eof
curl -x socks5h://127.0.0.1:7890 https://... -> TLS unexpected eof
git -c http.proxy=http://127.0.0.1:7890 clone ... -> GnuTLS handshake failed
```

因此 r16p0 googlesource 源码暂时无法拉到本地。已拿到的是：

```text
analysis/gpu/upstream/mali_kbase_pm_driver_bifrost.c  (r18p0, 3417 lines)
```

它是同代 Bifrost 状态机，可用于结构参考；但最终以在板 r16p0 二进制逐函数
确认，不能直接宣称 r16p0 源码已取得。

当前仍不做寄存器单点写入；下一步继续按 r16p0 二进制 + r18p0 源码结构移植
完整 `kbase_pm_update_state` 状态机。

TV mainline，p8 stock；目标 active。
