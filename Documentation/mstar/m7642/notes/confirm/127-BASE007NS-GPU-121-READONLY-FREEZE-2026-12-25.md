# 127 · #121 在只读/不跑 GPU 测试时也失联

从 Android 安装 #121（`93f8dd40c72a`，power_on 后清
`GPU_IRQ_POWER_CHANGED_ALL`，md5 `4339bc47140fb0ee06d975496265639b`）后：

- 启动后 SSH 一度可达（SSH_UP at 1）；
- 仅执行只读 `cat /proc/version` / devmem 读 GPU 寄存器的命令未返回完整输出；
- 不运行 GPU 测试脚本，等待 60 秒后 TV ping down，SSH no route；
- 与 #72 稳定运行时不同。

因此 #121 的失联不一定是 GPU job 启动导致，可能清 POWER_CHANGED_ALL
本身破坏了 GPU 电源状态机，或当前 mainline 的 power-on 顺序不适合直接
清该位。候选 #121 失败；不能把“清 power-changed raw”单独作为解。

已 powercycle，TV 当前 Android（`sys.boot_completed=1`），p8 stock。
下一步应回到 vendor `kbase_pm` 的完整状态转换，以及 `GPU_INT_CLEAR/MASK`
与 power-on 顺序的成组实现，而不是单个 clear。
