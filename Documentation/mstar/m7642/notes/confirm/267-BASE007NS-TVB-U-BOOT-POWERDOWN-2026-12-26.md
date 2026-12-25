# 267 · TV 当前不可达：U-Boot 后 Power Down，需手动恢复

## 串口证据

60 秒断电后再上电，串口捕获到：

```text
BIST0-OK
OP-TEE/reloader
BL3-1 ...
U-Boot 2011.06-00000-gc44ec26-dirty (Sep 17 2022)
DRAM : 3072MB
...
WOEWBS_GPIO_NUM=255
WOEWBS_PM_GPIO_NUM=255
0x8701
Power Down
```

之后无 U-Boot prompt、无 Linux 日志、无网络/ADB/SSH。串口捕获发送 Ctrl+C 也来不及；
TV 随后无 ping、无 ADB、无 SSH。

## 已尝试恢复

- powercycle（插头 off 12s -> on -> IR）
- 60 秒断电再上电
- 多次仅插头上电 / IR POWER
- serial-esp32 全 boot 捕获和 Ctrl+C
- tvpower.sh status/on

均未恢复到 Android/mainline。

## 当前软件状态

- MStar PTE quirk（SH/nG/bit62）与页表后处理均已撤销；
- 保留 clean 无 `IOMMU_CACHE` 基线；
- round272 已 build/image clean 镜像，但因 TV 不可达未能 verify。

## 需要用户

请手动：

1. 给 TV 完全断电至少 10 秒再上电；
2. 确认 TV 开机并回到 Android（不要 RGB 模式）；
3. 如仍停在 U-Boot/Power Down，需要通过 HDMI2 UART 或物理按键恢复。

TV 恢复后再继续：

- 验证 clean 镜像；
- 用单 bit 串口观测方式测试 vendor PTE 的 SH/nG/bit62；
- identity AS 已证明 job 可完成，最终目标仍是 normal AArch64 MMU 执行 GL。
