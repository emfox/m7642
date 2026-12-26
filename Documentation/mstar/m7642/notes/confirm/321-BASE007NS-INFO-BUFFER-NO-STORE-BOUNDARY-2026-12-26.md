# 321 · INFO_BUFFER 验证边界：server 无显式 store，minimal caller 崩溃

## 1. 二进制检查

`libmtk_micap_capture_server.so`：

- 是 NDK r28c ARM PIE，stripped；
- 动态符号中有 `memset@LIBC`；
- Thumb-2 反汇编中没有找到能明确对应
  `put64(info + 0xb0, 0)` 的显式 `0xb0` store；可能被 memset 后的
  冗余 store 优化掉，也可能栈布局不同。

`memset_infobuf.so` preload 在 memset(n=0xf0) 里写 `info+0xb0=0x42300000`
后，MI_CAP 仍返回 MMA frame 0x26b3a000，0x42300000 全 0。因此可能是：

- preload 的 `memset` 没有成功 interpose（Android bionic 链接/优化），或
- MI_CAP 忽略了 INFO_BUFFER（例如要求特定类型/未映射地址），或
- server 在 memset 后仍有其他方式把字段置 0。

## 2. 最小 caller

`probe_micap_infobuf.so` 在 busybox `sh` 的 LD_PRELOAD constructor 中
调用 MI_SYS_Init/MI_CAP_Init 后崩溃（Android 重启），没有输出 open/cap。
这不能证明 INFO_BUFFER 不支持，只说明该调用环境不可用。

## 3. 下一步

1. 在原生 Android server 进程里以 preload 先验证 `memset` 是否被
   interpose（例如打印/写标记文件）；
2. 或使用 Android NDK 构建一个 native caller，显式设置 INFO_BUFFER 后调用
   CaptureOne；
3. 或直接给 `micap_server` 二进制打补丁，把 INFO_BUFFER 字段置为
   0x42300000（需定位真实栈偏移/指令）；
4. 在确认 INFO_BUFFER 语义前，不再以该字段作为 mainline 方案基础。

当前 TV mainline #290，de=1；mainline 视频捕获仍未实现。
