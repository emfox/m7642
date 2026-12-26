# 350 · DIP 捕获/缓冲寄存器路径

## 1. HAL_XC_DIP_SetBuffer

`HAL_XC_DIP_SetBuffer`（0x2103f8，0x10c）：

```text
参数: buffer 描述结构 (x1)
检查 [x19] == 1 且 [x19+16] == 1
用 [x19+12] 计算宽度/对齐因子
写 _XC_RIU_BASE + 0x667000 窗口:
  0x1f667038 = 宽度低 16 位
  0x1f66703c = 因子/高 16 位
  0x1f667098 = 宽度低 16 位
  0x1f66709c = 因子/高 16 位
```

即 DIP 缓冲区寄存器为 `0x1f667038/3c/98/9c`，与已知
`HAL_XC_DIP_SetBuffer` 写点一致。

## 2. HAL_XC_DIP_CpatureOneFrame / cpature2

`HAL_XC_DIP_CpatureOneFrame`（0x204288）调用
`HAL_XC_DIP_CpatureOneFrame2`，然后最多循环 10 次：

```text
HAL_XC_DIP_GetIntrStatus(pipe)
if 非0 -> 返回
MsOS_DelayTask(1)
```

`HAL_XC_DIP_CpatureOneFrame2`（0x203550，0xcfc）写多个 DIP 位，提取到：

```text
0x1f2669b8 bit0x800
0x1f266c0c bits0x100 / 0x200
0x1f242004 bit0x4000
0x1f267808 bits 8..10 (值 0x400)
0x1f266c08 bits 8..10
0x1f2669fc bit0 (SWReset)
0x1f2677fc 等窗口位
```

还依赖 pipe 索引和 DIP 内部状态。

## 3. mainline 定向测试

mainline #290，`de=1`，实测：

```text
0x1f242004 基线 = 0x800
0x1f2669b8 基线 = 0
0x1f242c30 = 0
```

置 DIP clock `0x1f201764=0x11f`，写：

```text
0x1f242004 = 0x4000
0x1f2669b8 = 0x800
```

回读：

```text
0x1f242004 = 0x4000
0x1f2669b8 = 0x800
0x1f242c30..c90 = 0
0x1f266c0c = 0x10
0x1f267808 = 0x400
de=1
```

恢复 `0x1f242004=0x800`、`0x1f2669b8=0`、clock=0x121 后
`de=1`。

## 4. 结论

- DIP 缓冲区寄存器路径明确：`0x1f667038/3c/98/9c`；
- 捕获入口明确：`HAL_XC_DIP_CpatureOneFrame2` + 中断状态轮询；
- `0x1f242004` 不是全 0，mainline 基线为 `0x800`，说明部分 DIP 控制
  已存在；
- 设置 `0x1f242004 bit0x4000` 和 stream bit 仍不能让
  `0x1f242c30` 改变，说明不能只看该状态寄存器判断捕获是否成功；
- 下一步应实际配置一个安全缓冲区（物理/CMA 或 MPool/MMA），写
  `0x1f667038/3c/98/9c`，再执行 `CpatureOneFrame2` 的触发序列并读帧。

当前 TV mainline #290，`de=1`；HDMI 函数未全部逆向，mainline 视频捕获
仍未实现。
