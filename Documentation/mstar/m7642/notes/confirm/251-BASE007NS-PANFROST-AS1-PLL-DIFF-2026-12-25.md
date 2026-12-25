# 251 · vendor AS1 与 Panfrost AS1 对齐，PLL 候选仍未锁

## vendor 活动态 AS

```text
AS0:
  TRANSCFG=0x42000001
  MEMATTR=0x4c8d/0x888d8f88
AS1:
  TRANSTAB=0x85f1b000
  TRANSCFG=0x42000006
  MEMATTR=0x4c8d/0x888d8f88
```

vendor 的普通 job 使用 AS1；Panfrost 的 AS1 TRANSCFG/MEMATTR 与之相同，
AS0 的 0x42000001 是未用 AS 的其他配置。

## PM 0x201000 0x800 差异

vendor/mainline 完整窗口有 47 个差异，候选 PLL/clock：

```text
0x201210 vendor=0x5200 mainline=0x1000
0x201214 vendor=0x62d  mainline=0x2640
0x201218 vendor=0x4a00 mainline=0x800
0x20121c vendor=0x155  mainline=0x168
0x201618 vendor=0x2800 mainline=0x0
0x201620 vendor=0x2800 mainline=0x0
```

在 mainline 写入这些 vendor 值后：

```text
0x201210.. = 写入生效
0x201618/620 = 0x2800
0x20104c 仍为 0x3（没有 vendor 的锁定位）
```

随后 null job 仍 timeout：

```text
JS_STATUS=0x8 ACTIVE
JS_HEAD=0x2000000
JOB raw=0
JS_CMD=0
```

因此 AS1 配置已确认一致，PLL 候选写入不能让 `0x20104c` 锁定或 job 完成。
下一步仍需 vendor MStar GPU PLL/clock 的具体控制寄存器或源码。

TV 当前 Android（vendor 读 AS 后），full-cap su 保留。
