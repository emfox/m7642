# 270 · TV 无法远程恢复，bit54 镜像待手动恢复后验证

## 现场

- 60 秒断电后再上电，串口稳定出现 U-Boot 2011.06，DRAM 3072MB，
  随后 `Power Down`；无 U-Boot prompt、无内核日志。
- 已在 U-Boot 输出前从 0.5s 开始每 80ms 发 Ctrl+C（共 149 次），仍无 prompt。
- 已在 plug on 后 0.5s/2s/5s 等不同时机发 IR POWER；仍 U-Boot -> Power Down。
- 无 ping、无 ADB、无 SSH。

## 结论

TV 目前无法通过串口/网络/IR 远程恢复，需要手动恢复（断电、物理按键，
必要时 UART/恢复刷机）。这已经不是 GPU 驱动代码问题。

## 软件侧准备

- 已撤销之前错误的 bit62/页表后处理/错误 MStar PTE quirk 实验；
- 已实现正确的 bit54 MStar PTE quirk（清 SH/nG、置 bit54），
  build/image 成功（md5 733cbc58...，待 TV 验证）；
- 没有把未验证的 bit54 镜像安装到 TV（因为 TV 不可达）。

TV 恢复后运行 `ws.sh verify base007ns`，再提交 Panfrost null job/GL。
目标继续。
