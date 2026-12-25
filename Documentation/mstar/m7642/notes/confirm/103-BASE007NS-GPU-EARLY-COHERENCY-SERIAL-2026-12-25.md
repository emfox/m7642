# 103 · base007-ns：#88 coherency 提前 + 串口实测，以及摄像头 fallback 可用性

## 1. #88 实测

候选 `51cbfde501c1`：在稳定 #72 底上，把

```c
gpu_write(pfdev, GPU_COHERENCY_ENABLE, COHERENCY_NONE);
```

放到 `panfrost_gpu_init()` 的 `panfrost_gpu_soft_reset()` 之后、
`panfrost_gpu_init_features()` 之前（对应 vendor `kbase_pm_init_hw`
早期设置 coherency 的顺序）。

镜像 md5 `fac0d5f961faf8ccf9a996b01ee46d7a`，上机 #88。

串口抓取（`logs/serial-round41-test88b-093927.bin`）显示：

```text
32s 左右 eth0/SSH 正常
51s 起 panfrost 提交 job
51.8s  gpu sched timeout, config=0x3b00 / 0x3300, status=0x8 ACTIVE
GPU_INT raw=0x600; JOB raw/stat=0; SHADER_PWRACTIVE=0; L2_PWRACTIVE=1
```

GPU job 仍然 ACTIVE，没有 kernel panic；之前看到的“启动后失联”主要是
SSH/网络时间窗口导致的，不是启动期内核崩溃。串口日志中 31.89s 的
Call trace 是 eth0 `dev_addr_check` warning，不是 GPU 故障。

因此：coherency=NONE 提前设置没有解决 job 启动，但至少验证了它不是
直接导致启动崩溃的根因；仍需继续查 power/clock/状态机互锁。

## 2. 摄像头 fallback 状态

检查结果：

- 主机没有 `/dev/video*`；
- 现有摄像头工具是 `m7642-build/camera/get_frame.sh`，依赖
  `http://192.168.10.100:1984/api/frame.jpeg?src=tv` 的 go2rtc；
- 当前 `192.168.10.100:1984` 不可达（连接超时），所以摄像头抓 console
  暂时不可用；
- 主机有 `ffmpeg`、`v4l2-ctl`；UART 串口 `192.168.10.66:2323` 当前可用，
  本轮已抓到 #88 的完整启动和 GPU job 日志。

因此在 go2rtc 恢复后，可用 `camera/get_frame.sh` 抓屏并做 OCR 作为 UART
之外的 console fallback；当前先用 UART。注意该工具只抓 JPEG 帧，
还需要人工/OCR 读取屏幕上的 fbcon 或 panic 文本。

## 3. 当前状态

TV 当前运行 #88（可 SSH）；p8 stock。稳定候选仍是 #72/#74；#88 未让
GPU job 执行成功。
