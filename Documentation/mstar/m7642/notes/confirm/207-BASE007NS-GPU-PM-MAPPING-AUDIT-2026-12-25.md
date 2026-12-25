# 207 · PM 映射审计与 init_registers 精确顺序

主机重启后 WireGuard 接口仍丢失（无 wg0 / 192.168.250.3），TV
192.168.10.61、ESP32 192.168.10.66 都不可达；本轮只能做静态审计。

确认：

```text
gpu-clock@1f000000
  compatible = "mstar,m7642-gpu-clock"
  reg = <0x1f000000 0x800000>
```

`mstar_gpu_clk_of_init()` 映射的是 `0x1f000000`，所以 C 中：

```text
0x221000 -> 0x1f221000
0x627184 -> 0x1f627184
0x206680 -> 0x1f206680
```

映射基址正确，不是 PM 映射错位。

另外把 `mstar_gpu_init_registers()` 的：

```text
0x221000: clear x3, set, clear x2
0x2c207c: clear x2, set
0x2c247c: clear x2, set
```

按 vendor `init_registers` 反汇编精确对齐。之前的两次 reset IRQ
测试在 VPN 断开前仍失败，因此下一条有效测试需等 VPN 恢复。

主机需启动 WireGuard（wg0/192.168.250.3）后，TV/ESP32 才可达；两个 workspace
与镜像保持不变。目标 active。
