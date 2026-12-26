# 374 · 解析 GetIntrStatus/EnableIntr/ClearIntr 实际寄存器并实测轮询

## 1. 由重定位与 .data 得到的 pipe0 寄存器

`HAL_XC_DIP_GetIntrStatus`（0x2033b8）pipe0 路径：

```text
x1 = &utpa2k_bss + 424b68        (global DIP state)
if [x1 + 852] != 0 -> 返回缓存低8位
x0 = [.data + d0d80 + 16] = 0x00120332
x2 = _XC_RIU_BASE (global 0x203538/0x424ee0)
x0 = 2 * 0x120332 = 0x240664
status = *(u16 *)(x2 + 0x240664) // 物理 0x1f240664
[x1+852] = status
return status & 0xff
```

`HAL_XC_DIP_EnableIntr`（0x203090）pipe0 路径：

```text
[RMW low byte at _XC_RIU_BASE + 0x266c20]
  = (old & 0xff00) | mask
```

物理地址：`0x1f266c20`。

`HAL_XC_DIP_ClearIntr`（0x203210）pipe0 路径：

```text
[RMW low byte at _XC_RIU_BASE + 0x266c24]
```

物理地址：`0x1f266c24`。

## 2. mainline 实测

在加载 CMA 模块（PA=0x9c100000）后，基于完整 DIP idle/active + HDMI3
DVI/SC + DIP clock + SetMux + SetBase0 脚本追加：

```text
0x1f266c20 = 0xff       // pipe0 interrupt enable
0x1f266c24 = 0xff       // clear pending
0x1f2669fc = 0xa005 -> 0xa004  // SWReset bit0 脉冲
0x1f267c14 = 0x2        // 触发候选
100 次:
  status = devmem 0x1f240664
  若 status != 0 -> 退出轮询
else:
  devmem 0x1f266c24 = 0xff
```

结果：

```text
poll1..poll100 = 0x00000000
CMA_AFTER nz32 = 0
DIP_STATE 1f242c30..c90 = 0
de_stable = 1
```

已恢复 `0x1f266c20/24/9fc` 等旧值，`de=1`，无 hang。

## 3. 结论

- 已根据反汇编确定 pipe0 的：
  - 状态读寄存器：`0x1f240664`
  - 中断使能寄存器：`0x1f266c20`
  - 中断清除寄存器：`0x1f266c24`
- 即使手动使能、SWReset、触发并轮询 100 次，状态仍全 0，CMA 仍无帧；
- 说明还缺：
  1. `HAL_XC_DIP_Init`/`MDrv_XC_DIP_Init` 的完整初始化；
  2. `CpatureOneFrame2` 的完整寄存器写序列（不是只写几个状态位）；
  3. 其他 DIP 管线/window 配置；
- 轮询失败不是轮询地址错，后续继续反汇编 `HAL_XC_DIP_Init` 和
  `HAL_XC_DIP_CpatureOneFrame2` 的 pipe0 写序列。

## 4. 当前状态

- TV mainline #290，`de=1`；
- cma_probe 已加载，CMA PA=0x9c100000，`nz32=0`；
- 无 DIP 帧。
