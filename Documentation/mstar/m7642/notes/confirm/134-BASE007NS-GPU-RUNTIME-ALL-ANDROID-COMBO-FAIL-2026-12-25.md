# 134 · 全 Android-parity 运行态组合测试失败

在稳定 #72（commit `7d370976eec2`，镜像 md5
`5833817c02a768fe2f0974e89008f593`）上，通过 Android 的
`ws.sh verify` 启动后，一次性写：

```text
GPU_INT_CLEAR=0x10581
GPU_INT_MASK=0x10581
GPU_COHERENCY_ENABLE=0x1f
GPU_PWR_KEY=0x2968a819
GPU_PWR_OVERRIDE1=0
```

并立即执行 GPU 测试。结果 SSH 测试命令 30s 超时（rc=124），没有返回；
TV 再次 ping/SSH 不可用；powercycle 后恢复 Android。

这覆盖了之前分别测过的 coherency、override、INT mask/clear 的组合，
仍不能启动 GPU，且会破坏系统稳定性。说明问题不是缺少其中某一个活动态
数值，而是 mainline Panfrost 的 PM/GPIO/中断状态机与 vendor kbase 的
完整顺序不一致。

TV 当前 Android（`sys.boot_completed=1`），p8 stock；FCIE 模块可加载；
go2rtc/摄像头可用。
