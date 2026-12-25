# 128 · vendor GPU_INT_CLEAR/MASK=0x10581 顺序候选失败

在 FCIE 解锁、TV Android 可恢复的基础上，从稳定 #72 构建新候选：

```c
if (MStar) {
    gpu_write(GPU_INT_CLEAR, 0x00010581);
    gpu_write(GPU_INT_MASK,  0x00010581);
}
```

依据 vendor `kbase_pm_enable_interrupts` 的完整 clear+mask 顺序。
内核提交 `3f1d70c831ab`，镜像 md5
`8b8a3081a39d8b939067ebac3148be33`。

安装后 SSH 可启动一次；随后 GPU 测试命令返回 255，TV 失联；
powercycle 后恢复 Android。与只清 bit10 的 #121 表现相似。

结论：直接照搬 vendor 的 GPU_INT_CLEAR/MASK 0x10581 到当前
Panfrost power_on 尾部会破坏系统稳定性；需要连同 vendor
`kbase_pm` 的完整状态机/中断处理一起移植，不能只加清位和 mask。

TV 当前 Android（`sys.boot_completed=1`），p8 stock；FCIE 模块可加载。
