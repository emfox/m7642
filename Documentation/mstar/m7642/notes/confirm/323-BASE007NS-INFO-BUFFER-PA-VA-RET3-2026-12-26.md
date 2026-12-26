# 323 · INFO_BUFFER 非 0（PA/VA）均返回 MI_CAP ret=3

## 1. 构建与实验

使用 Android NDK r28c 重新编译 UAL `micap_server`，分别开发两个测试版本：

### A. INFO_BUFFER = 物理地址 0x42300000

运行：

```text
mi_cap_server_infobuf --once infobuf.ppm 480 270 480 270 1 0
```

输出：

```text
Capture opened: cap=0x21000003 display=0x36000000
MI_CAP_CaptureOne ret=3
```

### B. INFO_BUFFER = malloc 得到的用户虚拟地址

运行 `micap_server_infobuf_va`：

```text
Capture opened: cap=0x21000003 display=0x36000000
MI_CAP_CaptureOne ret=3
```

### 对照

INFO_BUFFER=0 时：

```text
Captured one 480x270 frame in 21 ms at physical 0x26b3a000
Frame written ...
```

## 2. 结论

- `INFO_BUFFER` 不是被忽略：物理地址和 VA 都导致 `MI_CAP_CaptureOne ret=3`
  （此前 INFO_BUFFER=0 正常返回 0）；
- 但普通物理地址和普通用户 VA 都被 MI_CAP 拒绝，说明该字段要求的是
  **MI_SYS/MPool/MMA 注册过的地址**（或该版本不支持 caller buffer）；
- 用 CMA 物理地址或普通 VA 通过 `INFO_BUFFER` 绕过 MMA/IOMMU 的路线不成立；
- 之前的 `memset` preload 无效问题已澄清，当前结论来自真正重新编译的
  native server，可信。

## 3. 当前路径

mainline 视频捕获仍然必须解决：

```text
MI_CAP/DIP + MI_SYS/MM Pool/MMA + MI_DISP/XC 输入路由
```

仅通过 `INFO_BUFFER` 无法绕开 MMA 注册层。

当前 TV 已恢复 mainline #290，#de=1；mainline 视频捕获仍未实现。
