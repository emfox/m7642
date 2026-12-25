# 254 · 写入 vendor 全部 PM 0x201/0x221 状态后 job 仍不执行

## PM 0x201000 0x800 完整差异

共 47 字差异（mainline-vendor），已全部通过 devmem 写入 mainline：

```text
0x1f20104c 写 0x1003
0x1f201210 写 0x5200
0x1f201214 写 0x62d
0x1f201218 写 0x4a00
0x1f20121c 写 0x155
0x1f201618 写 0x2800
0x1f201620 写 0x2800
... 其余 40 个 0x2013xx/0x2015xx/0x2016xx/0x2017xx 差异
```

读取结果：

```text
0x1f20104c=0x1003
0x1f201210=0x5200
0x1f201618=0x2800
```

随后 Panfrost null job 仍：

```text
JS start: head_next=0, head=0x2000000, status=0x8 ACTIVE
          cfg_next=0x7000, sh_ready=1, sh_active=0
timeout: JOB_MASK=0x70007, JOB raw=0
```

## PM 0x221000 0x200 差异

按 note 235 写入 vendor 全部 15 个差异：

```text
0x221000=0x101, 0x221030=0, 0x22110c=8,
0x221130=0xf00b, 0x221134=0x7a64, ...
0x2211dc=0xffff, 0x2211e0=0xffff
```

读回 `0x1f20104c=0x2002`，job 仍 timeout。

## 结论

- vendor PM 0x201/0x221 的完整状态值不能使 mainline GPU job 执行；
- `0x20104c` 的 vendor 锁定位（bit12）没有因为写 PM 状态而出现；
- 两套 mainline 驱动（Panfrost/kbase）都在 JS0 ACTIVE 后不执行；
- 剩余根因更可能在 vendor 启动阶段/bootloader/MStar PM 固件对 GPU PLL/secure 状态
  的初始化，而不是驱动提交路径或这些可见 PM 寄存器。

TV 当前 mainline（PM 测试值仅运行时有效，reboot 恢复），Android full-cap su 保留。
