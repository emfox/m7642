# 208 · vendor init_registers 偏移集合与 C 对比

VPN 仍未恢复，TV/ESP32 不可达。本轮继续静态核对 `init_registers`：

vendor 反汇编的基址/偏移集合：

```text
0x2c1 + 0xe0c/0xe10
0x2c2 + 0x07c/0x47c
0x221 + 0x0/0x100/0x104/0x12c/0x180/0x184/
         0x1a8/0x1d4/0x1d8/0x1dc/0x1e0
0x202 + 0x5a4
0x206 + 0x680/0x6fc
0x221000 序列
```

mainline `mstar_gpu_init_registers` 当前覆盖同样集合，且没有额外的
`0x2211c4/0x2211cc` 写入；之前 Android 状态里的 11 个额外值已经从
power/init 路径移除。

结论：

- PM 映射 base 正确；
- `init_registers` 寄存器集合与 vendor 对齐；
- 剩余 IRQ 失败不是 init_registers 漏写寄存器；
- 需要恢复 VPN 后继续查 MStar IRQ route。

TV/ESP32 当前不可达；两个 workspace/镜像保持。目标 active。
