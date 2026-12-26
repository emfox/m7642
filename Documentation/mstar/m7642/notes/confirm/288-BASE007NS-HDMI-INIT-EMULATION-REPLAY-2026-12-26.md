# 288 · HDMI RX 启动阶段：utpa2k HDMI 初始化链模拟与主线寄存器回放

## 1. 结论

已开始 HDMI RX 移植的第一步：从 `utpa2k.ko` 反汇编并模拟执行
`Hal_HDMI_init`，提取完整写序列，在 mainline #280 上做 `/dev/mem`
寄存器回放。**目前只验证了初始化寄存器序列，不代表 HDMI RX 已可用**；
尚无 mainline HDMI driver、HPD/EDID 或视频捕获通路。

音频路线图已另见
[287-BASE007NS-AUDIO-MAD-DSP2-ROADMAP-2026-12-26.md](287-BASE007NS-AUDIO-MAD-DSP2-ROADMAP-2026-12-26.md)。

## 2. 反汇编/入口关系

在 `m7642-build/analysis/audio-dsp2/utpa2k-full.dis` 中定位：

```text
Hal_HDMI_init              0x294238  size 0x454
_Hal_tmds_PHYInit          0x281c80  size 0x2170
_Hal_tmds_PHYInit2p1Port   0x27ee28  size 0x2e34
_Hal_tmds_MACInit          0x284638  size 0x3ac
_Hal_tmds_H21MACInit       0x283e10  size 0x818
_Hal_tmds_HDMIInit         0x2849f8  size 0xb0
MDrv_HDMI_init_internal    0x193a50  -> Hal_HDMI_init
MDrv_HDMI_init             0x193c40  -> UtopiaIoctl 包装
```

`Hal_HDMI_init` 实际行为：

- 端口 `0x50..0x53` 循环：
  - `0x50/0x51`：`_Hal_tmds_PHYInit` + `_Hal_tmds_MACInit`；
  - `0x52/0x53`：`_Hal_tmds_PHYInit2p1Port` + `_Hal_tmds_MACInit`
    + `_Hal_tmds_H21MACInit`；
- 之后 `_Hal_tmds_HDMIInit(0..3)`（实现内部未使用端口参数）；
- 首部/尾部对 `mstar_pm_base + 0x2e7000` 做多组 16-bit RMW；
- 还会访问 `0x1f225...`、`0x1f2e6...`、`0x1f6a...` 等 MStar RIU/PHY 块。

`MDrv_HDMI_init_internal` 在该路径上只负责资源私有数据/状态并调用
`Hal_HDMI_init`；`MDrv_HDMI_init` 自身走 Utopia ioctl，不能直接加载。

## 3. 模拟器

已在工作区建立专用工具：

```text
m7642-build/analysis/hdmi-tools/
  emulate_hdmi.py
  stubs.S / undef_stubs.S
  link.ld
  linked.elf
  hdmi_trace.json
  hdmi_trace_zero.json
```

实现方式：

- 用 `pyelftools`/GNU aarch64 ld 链接 `utpa2k.ko` 的 `.text/.rodata/.data/.bss`
  到固定地址，stub 未定义的 400 个外部符号；
- Unicorn ARM64 模拟执行 `Hal_HDMI_init(0x50)`，伪 MMIO 基址
  `0x1f000000`，映射 16MB；
- 初始化 `_XC_RIU_BASE` 等 RIU 基址指针为 `0x1f000000`
  （vendor 运行时由 Utopia/RIU 初始化；否则地址退化为 `0x2e7000`）；
- 拦截 MMIO 读写，记录 PC/地址/宽度/值。

结果：

```text
architectures: x86_64 host, ARM64 Unicorn
reads:  1322
writes: 1122 (all 16-bit)
delays: 816 usleep_range(10,10) calls
```

写地址范围：

```text
base+0x1f000000 .. base+0x1f6c3f40
0x1f000000 region:  48 writes
0x1f200000 region: 150 writes
0x1f600000 region: 924 writes
```

已覆盖 PHY/MAC/H21MAC/HDMIInit 全部 helper；零初始态与 Android 快照
预载入态写序列相比只有 5 个最终寄存器值不同：

```text
0x1f2e7254  0x2000 vs 0x2010
0x1f2e7320  0xc000 vs 0xc045
0x1f2e7324  0xc000 vs 0xe707
0x1f2e7334  0x0000 vs 0x7fbf
0x1f2e73a0  0x0400 vs 0x8400
```

## 4. mainline #280 回放结果

工具：

```text
m7642-build/analysis/hdmi-tools/hdmi_init_replay.c
m7642-build/analysis/hdmi-tools/hdmi_init_replay    # static aarch64
```

回放 1122 个 16-bit 写，主函数执行结束无崩溃：

```text
before 7000=0000 7004=0000 7008=0000 7208=ffff 720c=00ff 7324=2440 73a0=8000
after  7000=0000 7004=0000 7008=0000 7208=0000 720c=0000 7324=c105 73a0=0400
writes=1122 delay_positions=12
```

- 32 个被 `Hal_HDMI_init` 触碰的 `0x2e7` 寄存器中 31 个与零初始模拟值一致；
- 唯一差异 `0x1f2e7324`（实际 `0xc105` vs 模拟 `0xc000`）带有状态/自动变化位，
  需要确认其只读/自置位语义。

随后用 `hdmi_dump.c` 导出主线 `0x1f2e7000..+0x3000` 并与 Android
`hdmi-1f2e7000.bin` 比较：

```text
diff = 50 / 3072 32-bit words
```

分类：

- **36/50** 不在 `Hal_HDMI_init` 写地址中：包括首部
  `0x1f2e7000=0x5`、`0x1f2e7004=0xa9`、`0x1f2e7008=0x100` 以及多个
  `0x1f2e76xx/7axx` 值；它们应由其它初始化/状态/时钟路径或只读状态决定，
  不能由当前回放覆盖；
- **14/50** 属于 init 写入范围；其中 5 个差异来自零初始态 vs Android 初始态，
  其余来自 RMW/状态/回放条件；
- `0x1f2e7008` 当前为 0，而旧 Android 快照为 `0x100`；之前 #102 可用快照
  写回，但 #280 没有自动恢复该块，这是下一步需要查清的首部寄存器来源。

## 5. 下一步

1. 在模拟器中以 Android snapshot 为初始态生成/验证“snapshot 初始态写序列”，
   并在 TV 上先恢复 snapshot 再回放，确认差异是否收敛到未触及的状态位；
2. 查找 `0x1f2e7000/4/8` 的实际写入者/时钟/电源条件，不能假设它们由
   `Hal_HDMI_init` 设置；
3. 评估 `MDrv_HDMI_init_internal` 之外的 `HDMI_IF_Initialize`、
   `HDMIRxOpen`、`MDrv_HDMI_EX_*` 是否还承担必要初始化；
4. 序列稳定后再转入 mainline 内核模块：clocks/reset/power、HPD/EDID、
   DDC/IRQ；在此之前不宣称 HDMI RX 功能完成。

TV 当前仍运行 mainline #280；本轮仅做用户态 `/dev/mem` 实验，未改内核。
