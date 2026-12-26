# 403 · DIP 时钟使能对照（0x11f）与 SC EnableCLK 反汇编

## 1. Hal_SC_EnableCLK_for_DIP

`Hal_SC_EnableCLK_for_DIP`（0x223778，0x94）只访问：

```text
SC base + 0x201000 + 1892 = 0x1f201764
```

- pipe enable=0：`byte |= 0x2`，再 `byte |= 0x1`；
- disable：`byte &= ~0x2`，再 `byte &= ~0x1`；
- 没有其它时钟/门控寄存器。
- `MDrv_SC_EnableCLK_for_DIP`（0x175bc8）只是调用 HAL；
  `MApi_XC_EnableCLK_for_DIP` 再加日志。

因此 `0x1f201764` 的 bit0/1 就是该函数的全部时钟动作。

## 2. 0x11f 对照测试

当前 #300 驱动已含 DWIN sw_db 序列；只把配置中的
`0x1f201764` 从 Android 空闲快照值 `0x11c` 改为使能值 `0x11f`，
再调用 `dip_capture`：

```text
dip_capture: 0 0
c40=0x8000 c44=0x04e0
cc0=0xbf48 cc4=0x84e0
266980=0x0003 266984=0x0001 266988=0x0780
26698c=0x0001 266990=0x0438
CMA 0x9c100000 first 8 words = 0
de=1
```

恢复后 `de2=1`，仍无 DIP 状态/帧。

## 3. 结论

DIP clock enable 不是缺失项；0x11c/0x11f 均可，状态仍为 0。
剩余缺口仍在 `HAL_XC_DIP_SetWinProperty`、`HAL_XC_DIP_Init` 以及
VOP/SC/DWIN 显示输入路径，不能只靠时钟寄存器解释。

当前 TV mainline #300，`de=1`；goal active（revision 11）。
