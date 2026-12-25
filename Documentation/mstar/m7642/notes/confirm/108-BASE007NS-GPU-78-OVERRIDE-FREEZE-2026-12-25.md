# 108 · base007-ns：#78 单独去除 override1 也会冻结（摄像头确认）

之前 #78 只看到 SSH/网络瞬断，没有完成 GPU 测试；本轮重新构建
提交 `9072c9c6e005`（只去掉 MStar `GPU_PWR_OVERRIDE1`，coherency 保持
默认 0，GPU_INT_MASK 保持 Panfrost 稳定值），镜像 md5
`0787694191c227416c053500b47ed93d`，上机 #78。

结果：

- 启动后先进入 mainline，SSH 可见；
- 随后网络丢失；
- 摄像头抓幅 `logs/camera-round48-78.jpg`（主机时间 09:58:24）
  显示 console 停在 09:57:46 左右的 `m7642w`/SSH 日志，画面不再变化；
- 串口无新输出，ping 不通；
- cold powercycle 恢复到 Android。

因此 **在当前 mainline 的 PM/clock 初始化序列下，
`GPU_PWR_OVERRIDE1=0` 本身就会导致系统冻结**，不依赖于把
`GPU_COHERENCY_ENABLE` 改成 NONE。Android 的 override1=0 不能直接
照搬；必须先恢复 vendor 的 PM 状态机/时钟序列，才能安全使用该值。

已恢复到 Android，p8 stock；p26 当前 #78；稳定基线仍为保留
override1 的 #72/#74。之前 #84/#86 的 coherency NONE 冻结结论仍然成立。
