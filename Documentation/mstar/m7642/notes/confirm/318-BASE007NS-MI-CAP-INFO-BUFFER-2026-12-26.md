# 318 · MI_CAP INFO_BUFFER 支持调用方 buffer（潜在绕过 MMA 入口）

## 1. 源码证据

UAL `micap_capture_server.c` 中 MI_CAP 240 字节 capture description：

```text
INFO_SIZE         0xf0
INFO_FLAG         0x04   (screenshot path passes 1)
INFO_CROP         0xa0   (x,y,width,height)
INFO_BUFFER       0xb0   64-bit caller buffer, 0 = the kernel allocates
INFO_BUFFER_SIZE  0xb8
INFO_OUTPUT_WIDTH 0xbc
INFO_OUTPUT_HEIGHT 0xc0
INFO_FORMAT       0xc8   (2 = 4 bytes/pixel)
INFO_PITCH        0xd0
```

当前 UAL server 填的是：

```c
put64(info + INFO_BUFFER, 0);
put32(info + INFO_BUFFER_SIZE, source_width * 4 * source_height);
...
put32(info + INFO_FORMAT, 2);
put32(info + INFO_PITCH, source_width * 4);
```

也就是说，`INFO_BUFFER` 非 0 时，MI_CAP 可能直接使用调用方提供的 buffer，
而不是走 `MI_OS_AllocateIommuMemory` / MMA 分配。

## 2. 关键意义

如果 `INFO_BUFFER` 可以接收：

- 物理地址，或
- MStar bus address（PA+0x20000000）,

那么 mainline 可用 CMA 物理 buffer + DIP/MPool 路径，绕过 MMA 分配；
但仍需验证 MI_CAP 是否要求该字段是某个 MMA 映射地址。

## 3. 下一步实验

1. 通过修改 UAL native server 的 `INFO_BUFFER`（或写一个最小 MI_CAP caller）
   设置非 0 的 test buffer；
2. 运行 MI_CAP 后检查该 buffer 是否被写入；
3. 若成功，再确认 MI_CAP 需要的地址类型（PA / BA / VA）；
4. 有可能把 mainline 目标从“移植整个 MMA”缩小为“实现 CMA buffer + MI_CAP
   调用/回调层”。

当前 mainline #290，`de=1`；mainline 视频捕获仍未实现。
