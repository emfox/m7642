# 显示线：一次会话的操作手册

> 2026-12-06 23:3x 版。**你只需要做一件事：看屏幕，回答"左上角是不是红块"。**
> 其余步骤都是脚本，已经验证过。

## 0. 现在的确定事实（这一步不用再做）

Android 9 运行态真值（`probe20` 注入读到的，见 `gop-enable-protocol.md` §16）：

```
0x1F201754 = 0x000C     主窗口输入 mux[5:2] = 3
0x1F205C04 = 0x0630     窗口号[7:4] = 3，另 bits 9,10
0x1F260018 = 0xF800     OSD 三路全开
0x1F2405F8 = 0x0081     GOP_MUX：mux0→gop1、mux1→gop0、mux2→gop2（**每次启动可能不同**）
0x1F264040 = 0x2C01     SC 主窗口使能
```

我们之前试过的槽位是 0/2/7 与 ipmux 1..8，**从来没有把这两个字节同时配成 (3,3)**。

## 1. 已经预置好了（2026-12-06 23:4x）

板子**现在就停在"看屏幕"状态**：HEAD 镜像已上机、`mstar-gflip` 已加载（只它一个）、
四象限图已写进 `0x24E00000`、SC 源选择已写成 Android 的 `(3,3)`：

```
0x1f201754 = 0x000c     0x1f205c04 = 0x0030
GOP_MUX = 0x0042（这次启动的值）⟹ gop2 服务 mux0，OSD bit15 已置，0x1f260018 = 0xd800
SC 主窗口 0x1f264040 = 0x2001
```

**你只要看一眼**：左上角是不是红块？

看完要回 Android（电视恢复可用）：`tools/host/powercycle`

## 1b. 一条命令重放同样的状态

```sh
tools/host/disp-session.sh      # 构建 → 打包 → preflight → 上机 → 加载驱动 → 图案 → mux
```

实测 23:4x 跑通一次（`kimage`/`kernel git` 都记在 `.meta` 里）。

## 1c. 一次完整会话（手工版，约 5 分钟）

```sh
cd ~/coding/m7642

# 1. 确认镜像是最新树的产物（ws.sh 会打印 kernel git: <sha> clean）
tools/host/ws.sh build disp1 && tools/host/ws.sh image disp1

# 2. 上机（板子在 Android 或 Debian 都能跑，约 40 s）
tools/host/boot-file.sh ~/coding/m7642-build/out/m7642-disp1.img

# 3. 加载驱动（只加载 gflip；**不要**加载 mstar-pnl，它是 16 ms 的额外写者）
scp ~/coding/m7642-build/work/disp1/build/drivers/video/fbdev/mstar-gflip.ko \
    root@192.168.10.61:/root/
ssh root@192.168.10.61 'insmod /root/mstar-gflip.ko enable=1; dmesg | tail -5'

# 4. 填四象限图 + 写 Android 的 mux 对
ssh root@192.168.10.61 '/root/tools/fb-pattern 0x24e00000 1920 1080 16'
tools/host/disp-apply-mux.sh
```

第 4 步之后**看屏幕**。

## 2. 判据表（只看这一列）

| 你看到的 | 含义 | 下一步 |
|---|---|---|
| **左上角是红块**（或稳定四色块）| 通了。这就是我们要的 | 收工，把驱动改成默认路径 |
| 画面颜色变了但不对（绿/紫/条纹）| 通了但格式/域不对 | 改 DT 的 framebuffer 为 32bpp ARGB8888 再试 |
| **一点没变**（旧 logo + 雪花）| mux 对不是那一级 | 试 `--exact`，再试下面 §3 |
| 黑屏 | 可能有信号但没内容 | 记下来，先回滚（§5）|

## 3. 无效时的后续（按顺序，一次一个变量）

```sh
# B2：把 0x1F205C04 的 bits 9,10 也按 Android 设上
tools/host/disp-apply-mux.sh 0x000C 0x0030 --exact

# B3：连 GOP_MUX 也按 Android 那次的值（0x81）设，再配对应 OSD 位
#     （注意：GOP_MUX 每次启动可能不同，先读出来再决定）

# B4：换实例：把 DT 的 mstar,gop-instance 从 2 改成 0（Android 实际可见的实例）
#     然后重新 build + image + 上机

# B5：改格式：DT 的 chosen framebuffer 换成 a8r8g8b8（32bpp），驱动会跟着配 fmt=5 + CSC=0
```

## 4. 三条"取真值"的路：现在只剩两条

| 路 | 状态 |
|---|---|
| 自己 `mmap("/dev/miomap")` | ❌ **关闭**。三次三次整机重启；驱动是单一所有者 |
| 蹭厂方进程的映射（`/proc/pid/mem`、ptrace）| ❌ **关闭**。`VM_IO/VM_PFNMAP`，64 位与 32 位 tracer 都 EIO |
| **进程内注入**（`LD_PRELOAD` + freestanding `.so`）| ✅ **可用**，已拿到真值。工具：`tools/host/and-inject.sh` + `tools/host/andprobe/probe20.c` |
| 厂方 `mhal_sc.c` | 未拿到。需要的具体函数：`Hal_SC_mux_dispatch`、`Hal_SC_mux_set_mainwin_ip_mux`、`Hal_SC_enable_window`、`MDrv_XC_Resource_Mapping`、以及 port 表结构（`SC_priv+0x3000+port*12+0x61C/0x620`）|

## 5. 回滚

```sh
# mux 字节
tools/host/disp-apply-mux.sh 0x0000 0x0000
# 驱动
ssh root@192.168.10.61 'rmmod mstar-gflip'
# 回 Android
tools/host/powercycle      # BCB 已空，冷启动走 bootcmd
```

## 6. 风险提示（都实测过）

* 读 `0x1F20xxxx` 一带**可能整机重启**（约 60 s 自恢复，不破坏数据）。注入探针把安全区放前面就是为了这个。
* 任何"画面变了"都要问**具体特征**（"左上是不是红块"），不要问"变了吗"。
* 一次只改一个变量；每写一次先存旧值（`disp-apply-mux.sh` 会存到 `/root/mux-backup.txt`）。
