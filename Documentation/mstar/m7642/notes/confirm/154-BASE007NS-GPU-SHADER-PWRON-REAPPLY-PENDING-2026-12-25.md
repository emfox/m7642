# 154 · GPU SHADER_PWRON 运行时补写实验待重试

## 已确认

- Android：`GPU_STATUS=0x9`、`SHADER_PRESENT=0x1`、`SHADER_READY=0x1`、
  `SHADER_PWRACTIVE=0x1`；
- mainline：`SHADER_PRESENT=0x1`、`SHADER_READY=0x1`、
  `SHADER_PWRACTIVE=0`；`GPU_PWR_OVERRIDE0/1=0` 在 Android 与 mainline
  一致；
- vendor `kbase_pm_init_hw` 只配置 `0xF00/F04/F08/F0C` + coherency，未发现
  shader power 额外寄存器；
- #92/#93 已把 `GPU_INT` 对齐到 Android，但 job 仍 `ACTIVE`。

## 本轮未完成

在 #93 mainline 上尝试运行时补写：

```text
busybox devmem 0x1f340180 32 1   # SHADER_PWRON_LO
read 0x1f340240                   # SHADER_PWRACTIVE_LO
```

`ws.sh verify` 成功后 SSH 命令未返回，TV 再次失联；结果未取得。需要
下次在串口/摄像头或更稳定的 SSH 窗口内重试：

1. 读 `SHADER_PRESENT/READY/PWRACTIVE`；
2. 写 `SHADER_PWRON_LO=1` 后再读；
3. 若 PWRACTIVE 变 1，说明 power-on 写入时序/被清除；若仍 0，继续查
   MStar 独立 shader 门控。

TV 当前 mainline #93（SSH 失联）；p8 stock；目标 active。
