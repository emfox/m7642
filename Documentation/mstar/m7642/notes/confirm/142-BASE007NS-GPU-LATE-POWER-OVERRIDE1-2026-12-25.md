# 142 · late power_on + 保留 override1 组合仍未得到 GPU 结果

此前 #80/#82 的 late power_on 实验都建立在 override1=0 上，而 #78/#86
已证明 override1=0 自身会失稳；因此新做了组合：

- 稳定 #72 底 + HDMI built-in initcall；
- `mstar_gpu_clk_enable()` 只跑 `init_registers()`；
- `panfrost_gpu_mstar_quirk()` 在 reset 后调用
  `mstar_gpu_power_on_late()`；
- 保留 `GPU_PWR_KEY`/`GPU_PWR_OVERRIDE1=0x200fff`；
- 不改 coherency/INT mask。

内核提交 `8a42386876bd`，镜像 md5
`4fbbd8bd8b967c33fc332ed0690e8d57`。通过 `ws.sh verify` 安装后 SSH
启动一次，GPU 测试命令返回 255，TV 失联；powercycle 后恢复 Android。

由于当前 TV 在启动后也偶发网络/console 掉线，结果不能直接等同于
“GPU job 已启动后冻结”；需要摄像头/串口或启动期自动测试才能确认。
当前 TV Android，p8 stock；FCIE 可加载；摄像头/go2rtc 可用。
