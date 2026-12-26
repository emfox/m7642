# 322 · memset marker 证明 preload 未生效（0xf0 内联清零）

## 1. 实验

编译 ARM32 `memset_marker.so`，在 `memset` 且 `n == 0xf0` 时通过原始
`write(2, "[memset-f0]\n", 12)` 输出标记，并以：

```text
LD_PRELOAD=/data/local/tmp/memset_marker.so \
  micap_server --once mark.ppm 480 270 480 270 1 0
```

运行。结果：

```text
Capture opened: cap=0x21000003 display=0x36000000
Captured one 480x270 frame in 21 ms at physical 0x26b3a000
Frame written to /data/local/tmp/mark.ppm
```

stderr 中没有 `[memset-f0]`。

## 2. 结论

- `micap_server` 对 240 字节 `info` 的 `memset(info,0,0xf0)` 已被编译器
  内联为栈清零，不会经过 libc/PLT 的 `memset`；
- 因此此前 `memset_infobuf.so` 失败不能证明 `INFO_BUFFER` 被 `put64` 覆盖
  或 MI_CAP 忽略它——preload 根本未被调用；
- 最小 caller 在 LD_PRELOAD constructor 中崩溃；INFO_BUFFER 语义仍未验证；
- 后续测试必须用：
  1. 原生 NDK caller；或
  2. `LD_PRELOAD` interpose `dlsym`，在 `MI_CAP_CaptureOne` 返回前包装；
  3. 或二进制补丁修改 server 的内联清零/INFO_BUFFER 字段。

## 3. 当前状态

当前 TV mainline #290，`de=1`；mainline 视频捕获仍未实现。
