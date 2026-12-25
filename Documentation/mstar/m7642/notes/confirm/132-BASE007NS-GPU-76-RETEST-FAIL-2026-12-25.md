# 132 · #76（Android INT_MASK + 去 override1）复测仍失败

从 Android 重新构建并安装 commit `6b5c6703f661`：

```text
image md5 9214f74cbe5e51b339bd3a76dc34582c
```

#76 配置包含：

- GPU_SHADER_CONFIG/Android GPU_INT_MASK=0x10581（放在 MStar quirk）；
- 移除 GPU_PWR_OVERRIDE1（Android 值 0）；
- MIU1 0xFFFF、BO sync、无 dma-ranges/coherent；
- 仍保留当时的 START_MMU 组合。

安装后 SSH 启动一次，GPU 测试命令返回 255，TV 失联；powercycle 后恢复
Android。因此此前因网络窗口未完成的 #76 复测也失败；Android 的
`INT_MASK=0x10581 + override1=0` 组合在当前 Panfrost 流程下不稳定。

TV 当前 Android（`sys.boot_completed=1`），p8 stock；FCIE 模块可加载；
go2rtc/摄像头可用。
