# 106 · base007-ns：#84（真正在 power_on 后写 coherency NONE）冻结

## 1. 之前 #88 的读数解释

#88 是在 `panfrost_gpu_soft_reset()` 之后、`panfrost_gpu_init_features()`
之前写 `GPU_COHERENCY_ENABLE=COHERENCY_NONE`。但运行态读回为 0：

```text
pre_coh=0x00000000
```

说明随后的 `panfrost_gpu_power_on()`（或复位/上电流程）把 coherency
寄存器清回 0；#88 并没有真正让 job 在 NONE 模式下运行。

## 2. #84 重新构建和上机

重新构建提交 `002b5429cd48`（coherency NONE 写在
`panfrost_gpu_mstar_quirk()`，该 quirk 在 `panfrost_gpu_power_on()` 内；
保留 override1）：

```text
image md5 5e211144f399db8e9042786d6fa5ea26
```

通过 `ws.sh verify` 上机 #84。

- 启动后能进入 mainline，出现 SSH；
- 随后 TV 再次失联；
- 摄像头抓幅（`logs/camera-round46-84.jpg`）显示 console 停在
  SSH/调试输出后，网络不再可用；
- 串口无新输出，ping 不通；
- powercycle 回 Android。

所以 **coherency=NONE 在 power_on 后真正生效时会冻结系统**；#88 的
“稳定”只是因为 power-on 把它复位成 0，没有测试到该配置。

## 3. 结论

- `GPU_COHERENCY_ENABLE` 不能单独设置为 Android 的 NONE；必须先恢复
  vendor `kbase_cache_set_coherency_mode` 的调用时机、cache/MMU 同步
  和 GPU 上电/复位顺序；
- 目前稳定基线仍是 coherency=默认 0、override1 保留的 #72/#74；
- TV 已通过 cold powercycle 恢复 Android，`sys.boot_completed=1`；
  p8 保持 stock；p26 当前 #84；
- 摄像头 fallback 与 go2rtc 仍可用（主机 `172.21.23.222`，
  API `127.0.0.1:1984`）。
