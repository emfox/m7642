# 90 · base007-ns：RULES 工具链 root/preflight 修复与 #58 复核

## 1. tvsh/boot-file 的 root 读取修复

Android production `su -c` 在 adb shell（UID 2000）下不提升权限，导致
`tools/host/tvsh.sh` 读取块设备为空，`tvstate`/preflight 显示 boot/dtb
空串。

已将 `tvsh.sh` 改为使用 Android 现成的 root 循环：

```text
/data/local/tmp/tvroot.cmd -> root sh -> /data/local/tmp/tvroot.out
```

并保留旧 `su -c` 作为 fallback；`boot-file.sh` 的 Android 分支的
env 读出、env 写入、BCB、镜像拷贝/md5 也改走 `tvsh`。

验证：

```text
tools/host/tvsh.sh 'id' -> uid=0(root)
tools/host/boot-file.sh --env-check
  -> mmc erase.p misc; mmc rescan; ext4load ...; run stagecmd; bootm ...
tools/host/tvstate.sh --full -> TV-side state matches the baseline
```

## 2. preflight 的 base007 适配

在 `preflight.sh` 中增加：

- `kernel/linux-full` 作为 base007 源树检查（base007-ns 是 HEAD 祖先）；
- 有 `baseline/base007-ns/fingerprints.txt` 时，不再检查旧 `net75`
  归档镜像；
- `tvstate` 全部通过（boot/dtb、recovery、BCB、MPOOL env、WDT）。

本轮 preflight 结果：

```text
== preflight: OK -- safe to flash
```

注意：这只是工具链适配；没有修改 baseline，也没有修改 env。

## 3. #58 镜像再次验证

用 RULES 的 `tools/host/boot-file.sh <img>` 上机 #58（不再 sysrq）：

```text
Linux version 7.4.0+ ... #58 SMP PREEMPT Fri Dec 25 05:15:48 CST 2026
```

运行 GPU 测试前先读/清 GPU 中断：

```text
pre_raw=0x00000600 pre_mask=0x00030081
post_raw=0x00000000 post_stat=0x00000000
```

（`GPU_INT_RAWSTAT` 可清；清完再提交 job 仍超时；且 `panfrost_gpu_soft_reset`
会把 `GPU_INT_MASK` 写回 0x30081，quirk 的 Android 值 0x10581 不能持续保留。）

随后仍然：

```text
gpu sched timeout, js=1, config=0x7300, status=0x8 ACTIVE
gpu dbg: JOB_MASK=0x70007 GPU_INT raw=0x600 stat=0x0
         pwr sh=0x0/0x0 tr=0x0/0x0 l2=0x1/0x0 tiler=0x0/0x0
```

因此清除 GPU power-changed raw status 也不是 job 启动的原因；问题仍指向
MStar shader 电源/时钟或更深层 job 执行条件。

## 4. 当前 TV 状态

- 本轮末 mainline #58 正在运行，SSH 可达；
- ESP32 串口可用；
- RULES 的 sysrq/反复断电做法均未再使用；
- preflight 已 OK，可以继续按规则制作下一张候选镜像。

## 5. 追加：MStar GPU PLL/clock 状态寄存器只读

在 #58 mainline 上强制 `power/control=on` 后读取：

```text
0x1f2c1e0c = 0x003E   0x1f2c1e10 = 0x022E
0x1f2c2444..2450 = 0x0101
0x1f2c2454 = 0x0001   0x1f2c246c = 0x8800
0x1f2c2470 = 0x0807   0x1f2c2070 = 0x0808
0x1f2c207c = 0x010E   0x1f2c247c = 0x010E
```

Android 同期读数为：

```text
0x1f2c2444..2450 = 0x0808
0x1f2c2454 = 0x0020   0x1f2c246c = 0x8600
0x1f2c2470 = 0x0800   0x1f2c2070 = 0x0800
```

用 `busybox devmem ... 16 0x808`（以及 16 位的 0x20/0x8600/0x800）
写这些地址，读回仍保持原值（0x101/1/0x8800/0x807）。因此这些是
PLL/clock 的状态或受保护控制值，不能像普通可写寄存器一样直接覆盖；
仍需找到厂方 GPU PLL/clock manager 的初始化序列，而不是简单写 Android
活动态数值。
