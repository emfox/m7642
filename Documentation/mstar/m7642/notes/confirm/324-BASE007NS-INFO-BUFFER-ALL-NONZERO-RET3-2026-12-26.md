# 324 · INFO_BUFFER 非 0 全拒（PA/VA/MMA 物理均 ret=3）

## 1. 实验

使用 NDK r28c 构建 `micap_server_infobuf_26b3`，把 `INFO_BUFFER`
设为之前 MI_CAP 自己分配的 frame 物理地址 `0x26b3a000`：

```text
INFO_BUFFER = 0x26b3a000
```

运行结果：

```text
Capture opened: cap=0x21000003 display=0x36000000
MI_CAP_CaptureOne ret=3
```

## 2. 汇总

| INFO_BUFFER | MI_CAP_CaptureOne |
|---|---|
| 0（内核分配） | 0，成功返回 frame 0x26b3a000 |
| 物理 0x42300000 | 3 |
| malloc 用户 VA | 3 |
| MMA frame 物理 0x26b3a000 | 3 |

## 3. 结论

- 这个 MI_CAP 版本对任意非 0 `INFO_BUFFER` 都返回 3；
- `INFO_BUFFER` 不能用于 caller buffer，也不能用于绕过 MMA/IOMMU；
- 之前关于 INFO_BUFFER 的期望终止；mainline 视频捕获必须完整处理
  MI_CAP/DIP + MI_SYS/MPool/MMA + MI_DISP/XC 输入路由。

当前 mainline #290，`de=1`；mainline 视频捕获仍未实现。
